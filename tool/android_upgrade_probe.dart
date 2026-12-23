import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

/// Built once from the live app's code and once from this branch. The first
/// start writes what a signed-in phone holds; after the update the same data
/// must still be there, and the plugins behind sign-in, payment, notifications,
/// maps and video must answer. Run by android-upgrade-probe.yml, never shipped.
final session = jsonEncode({
  'access_token': 'a.b.c' * 300,
  'refresh_token': 'probe',
  'user': {'name': 'Šćđžč 🏋️'},
});
const favourites = ['one', 'two', 'Šest'];

final screen = ValueNotifier<Widget>(const Text('probe'));
var failed = 0;

Future<void> check(String name, Future<Object?> Function() action) async {
  try {
    final result = await action().timeout(const Duration(seconds: 40));
    print('PROBE ok $name $result');
  } catch (error) {
    failed++;
    print('PROBE BAD $name $error');
  }
}

void expect(bool right, String what) {
  if (!right) throw what;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(MaterialApp(
    home: Scaffold(
      body: ValueListenableBuilder<Widget>(
        valueListenable: screen,
        builder: (_, child, __) => SizedBox.expand(child: child),
      ),
    ),
  ));
  final prefs = await SharedPreferences.getInstance();
  // A fresh emulator can restart the screen while this is still writing, so the
  // version is saved last and the same version always writes again.
  final version = (await PackageInfo.fromPlatform()).version;
  final written = prefs.getString('ff_probe_version');
  if (written == null || written == version) {
    await prefs.setString('sb-probe-auth-token', session);
    await prefs.setStringList('ff_probe_list', favourites);
    await prefs.setBool('ff_probe_bool', true);
    await prefs.setInt('ff_probe_int', 734201);
    await prefs.setDouble('ff_probe_double', 72.5);
    await prefs.setString('ff_probe_version', version);
    print('PROBE WRITTEN');
    return;
  }

  await check('saved sign-in and settings', () async {
    expect(prefs.getString('sb-probe-auth-token') == session, 'session');
    expect(prefs.getStringList('ff_probe_list')!.join() == favourites.join(),
        'list');
    expect(prefs.getBool('ff_probe_bool') == true, 'bool');
    expect(prefs.getInt('ff_probe_int') == 734201, 'int');
    expect(prefs.getDouble('ff_probe_double') == 72.5, 'double');
    await prefs.setString('ff_probe_new', 'x');
    await prefs.remove('ff_probe_int');
    await prefs.reload();
    expect(prefs.getString('ff_probe_new') == 'x', 'write');
    expect(prefs.getInt('ff_probe_int') == null, 'remove');
    return 'kept';
  });
  await check('notifications', () async {
    await Firebase.initializeApp();
    return (await FirebaseMessaging.instance.getNotificationSettings())
        .authorizationStatus;
  });
  await check('payment', () async {
    // Not a real key, so nothing reaches the live payment account. The refusal
    // must come from RevenueCat itself.
    await Purchases.configure(PurchasesConfiguration('goog_probe'));
    expect(await Purchases.isAnonymous, 'anonymous');
    try {
      await Purchases.getOfferings();
      throw 'offers for a wrong key';
    } on PlatformException catch (error) {
      return 'refused: ${PurchasesErrorHelper.getErrorCode(error)}';
    }
  });
  await check('links and versions', () async {
    final info = await PackageInfo.fromPlatform();
    expect(info.packageName == 'com.flutterflow.gymfeedofficial', 'package');
    await canLaunchUrl(Uri.parse('https://gymfeed.io'));
    return info.version;
  });
  await check('map', () async {
    final ready = Completer<GoogleMapController>();
    screen.value = GoogleMap(
      initialCameraPosition:
          const CameraPosition(target: LatLng(25.77, -80.19), zoom: 12),
      markers: {
        const Marker(markerId: MarkerId('a'), position: LatLng(25.77, -80.19))
      },
      onMapCreated: ready.complete,
    );
    final map = await ready.future;
    // The style call is the one the app makes.
    // ignore: deprecated_member_use
    await map.setMapStyle('[]');
    await Future<void>.delayed(const Duration(seconds: 2));
    return map.getZoomLevel();
  });

  late final VideoPlayerController video;
  await check('video', () async {
    final file = File('${(await getTemporaryDirectory()).path}/clip.mp4');
    final request =
        await HttpClient().getUrl(Uri.parse('http://10.0.2.2:8098/clip.mp4'));
    await (await request.close()).pipe(file.openWrite());
    video = VideoPlayerController.file(file);
    await video.initialize();
    await video.setLooping(true);
    screen.value = VideoPlayer(video);
    await video.play();
    await Future<void>.delayed(const Duration(seconds: 3));
    expect(video.value.position > const Duration(seconds: 1), 'stands still');
    return video.value.size;
  });
  print('PROBE PLAYING');
  await Future<void>.delayed(const Duration(seconds: 25));
  await check('video after a pause', () async {
    await video.play();
    final before = video.value.position;
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    expect(video.value.position != before, 'stands still');
    return video.value.position;
  });
  print('PROBE DONE failed=$failed');
}
