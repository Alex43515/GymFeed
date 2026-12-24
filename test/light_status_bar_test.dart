import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_feed/components/light_status_bar.dart';

void main() {
  testWidgets('the clock stays white on Android with the light theme',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(brightness: Brightness.light),
      builder: (_, child) => LightStatusBar(child: child!),
      home: const Scaffold(backgroundColor: Colors.black),
    ));
    await tester.pumpAndSettle();
    expect(SystemChrome.latestStyle?.statusBarIconBrightness, Brightness.light);
    debugDefaultTargetPlatformOverride = null;
  }, skip: kIsWeb);
}
