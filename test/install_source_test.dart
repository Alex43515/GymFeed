import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_feed/auth/supabase_auth/email_verification_service.dart';
import 'package:gym_feed/backend/marketing/install_source.dart';
import 'package:gym_feed/singup/onboarding/sign_up_password/sign_up_password_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';

const campaign =
    'utm_source=tiktok&utm_campaign=gymfeed_tiktok_ads&utm_medium=paid_social';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('recognizes only the Play labels from the site', () {
    for (final raw in [
      campaign,
      Uri.encodeComponent(campaign),
      '$campaign&ttclid=private'
    ]) {
      expect(gymFeedPlaySource(raw), 'tiktok_ad');
    }
    for (final channel in ['tiktok', 'meta', 'referral']) {
      expect(
          gymFeedPlaySource(
              'utm_source=$channel&utm_campaign=gymfeed_download'),
          channel);
    }
    for (final raw in [
      '',
      'utm_source=tiktok',
      'ttclid=private',
      'utm_source=google-play&utm_medium=organic',
      '$campaign&utm_source=meta',
      'utm_campaign=gymfeed_tiktok_ads&utm_source=tiktok',
      'utm_campaign=gymfeed_download&utm_source=private',
      '%ZZ'
    ]) {
      expect(gymFeedPlaySource(raw), isNull);
    }
  });

  const signup = 1798000000;
  late SharedPreferences prefs;
  late List<String> calls;
  var reads = 0;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    reads = 0;
    calls = [];
  });
  Future<void> claim(
          {String uid = 'A', int seconds = signup - 60, bool ok = true}) =>
      InstallSource.claim(
        preferences: prefs,
        userId: uid,
        createdAt:
            DateTime.fromMillisecondsSinceEpoch(signup * 1000, isUtc: true),
        read: () async {
          reads++;
          return {'referrer': '$campaign&ttclid=private', 'seconds': seconds};
        },
        submit: (source, time) async {
          calls.add('$source:$time');
          return ok;
        },
      );

  test('a lost response retries only for the original account', () async {
    await claim(ok: false);
    await claim(uid: 'B');
    expect(reads, 1);
    await claim();
    await claim();
    await claim(uid: 'B');
    expect(reads, 2);
    expect(calls, ['tiktok_ad:1797999940', 'tiktok_ad:1797999940']);
    expect(prefs.getKeys().map((k) => prefs.get(k)).toList(), ['done']);
  });
  for (final offset in [-604801, 1]) {
    test('rejects installs outside the signup window ($offset)', () async {
      await claim(seconds: signup + offset);
      await claim(uid: 'B');
      expect(calls, isEmpty);
    });
  }

  test('answer can be omitted and cannot pass arbitrary user input', () {
    for (final field in ['tiktok_ad', 'tiktok_post', 'instagram_post']) {
      expect(
          signupIdentityMetadata(
              discoverySource: field)['gymfeed_discovery_source'],
          field);
    }
    for (final field in [null, 'private', '']) {
      expect(
          signupIdentityMetadata(discoverySource: field)
              .containsKey('gymfeed_discovery_source'),
          false);
    }
  });

  testWidgets(
      'signup source starts blank and can be cleared on a compact screen',
      (tester) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: SignUpPasswordWidget()));
    const key = ValueKey('signup-source');
    final control = find.byKey(key);
    String? value() => tester.widget<DropdownButton<String>>(control).value;
    expect(value(), isNull);
    expect(find.text('How did you find us? (optional)'), findsOneWidget);
    await tester.ensureVisible(control);
    await tester.tap(control);
    await tester.pumpAndSettle();
    await tester.tap(find.text('TikTok ad').last);
    await tester.pumpAndSettle();
    expect(value(), 'tiktok_ad');
    await tester.tap(control);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Skip').last);
    await tester.tap(find.text('Skip').last);
    await tester.pumpAndSettle();
    expect(value(), isNull);
    expect(tester.takeException(), isNull);
  });
}
