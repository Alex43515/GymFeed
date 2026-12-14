import 'package:flutter/material.dart';
import 'package:gym_feed/health/device_health_gateway.dart';

/// Reads health data in a minified release build, where missing keep rules or
/// API changes close the app without any Dart error. Run by
/// .github/workflows/android-release-smoke.yml.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MaterialApp(home: Scaffold(body: Text('smoke'))));
  await Future<void>.delayed(const Duration(seconds: 3));

  final gateway = DeviceHealthGateway();
  print('SMOKE health ${await gateway.availability()}');
  final now = DateTime.now();
  final day =
      await gateway.readDay(DateTime(now.year, now.month, now.day), now);
  print(
      'SMOKE health unavailable=${day.unavailableMetrics} steps=${day.steps}');
  print('SMOKE ALL PASSED');
}
