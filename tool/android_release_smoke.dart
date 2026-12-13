import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:gym_feed/health/device_health_gateway.dart';
import 'package:gym_feed/workout/progress/rest_alerts.dart';

/// Exercises native plugins in a minified release build, where missing keep
/// rules or API changes close the app without any Dart error. Run by
/// .github/workflows/android-release-smoke.yml.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MaterialApp(home: Scaffold(body: Text('smoke'))));
  await Future<void>.delayed(const Duration(seconds: 3));

  await FlutterLocalNotificationsPlugin().initialize(
      const InitializationSettings(
          android: AndroidInitializationSettings('@drawable/ic_stat_gymfeed'),
          iOS: DarwinInitializationSettings()));
  final scheduled = await RestAlerts.schedule(
      remaining: const Duration(seconds: 5),
      title: 'Rest',
      body: 'Next set',
      countdownTitle: 'Rest');
  print('SMOKE rest scheduled=$scheduled');
  await Future<void>.delayed(const Duration(seconds: 12));
  print('SMOKE rest passed');

  final gateway = DeviceHealthGateway();
  print('SMOKE health ${await gateway.availability()}');
  final now = DateTime.now();
  final day =
      await gateway.readDay(DateTime(now.year, now.month, now.day), now);
  print(
      'SMOKE health unavailable=${day.unavailableMetrics} steps=${day.steps}');
  print('SMOKE ALL PASSED');
}
