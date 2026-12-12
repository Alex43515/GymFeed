import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_feed/backend/marketing/meta_app_events.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('flutter.oddbit.id/facebook_app_events');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<MethodCall> calls;
  String? appId;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    MetaAppEvents.resetForTest();
    calls = [];
    appId = '123';
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getApplicationId') return appId;
      calls.add(call);
      return null;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  String ago(Duration age) =>
      DateTime.now().toUtc().subtract(age).toIso8601String();

  test('only devices set to the US and on US time are measured', () {
    expect(MetaAppEvents.isAdAudience('US', const Duration(hours: -5)), isTrue);
    expect(MetaAppEvents.isAdAudience('US', const Duration(hours: -4)), isTrue);
    expect(MetaAppEvents.isAdAudience('US', const Duration(hours: 1)), isFalse);
    expect(
        MetaAppEvents.isAdAudience('CA', const Duration(hours: -5)), isFalse);
    expect(
        MetaAppEvents.isAdAudience(null, const Duration(hours: -5)), isFalse);
  });

  test('nothing is sent outside the audience or without a Meta app id',
      () async {
    Future<void> useApp() async {
      await MetaAppEvents.reportSignup(
          userId: 'u1', createdAt: ago(Duration.zero));
      await MetaAppEvents.reportPurchase(amount: 9.99, currency: 'USD');
      await MetaAppEvents.reportTrial();
    }

    await useApp(); // never started
    await MetaAppEvents.startForTest(adAudience: false);
    await useApp();
    appId = '';
    await MetaAppEvents.startForTest(adAudience: true);
    await useApp();
    messenger.setMockMethodCallHandler(channel, null); // native SDK missing
    await MetaAppEvents.startForTest(adAudience: true);
    await useApp();
    expect(calls, isEmpty);
  });

  test('a new account is reported once and carries no personal data', () async {
    await MetaAppEvents.startForTest(adAudience: true);
    expect(calls.single.method, 'activateApp');
    calls.clear();

    for (var i = 0; i < 2; i++) {
      await MetaAppEvents.reportSignup(
          userId: 'u1', createdAt: ago(const Duration(minutes: 5)));
    }
    expect(calls, hasLength(1));
    expect(calls.single.arguments['name'], 'fb_mobile_complete_registration');
    expect(calls.single.arguments.toString(), isNot(contains('u1')));
  });

  test('existing members signing in are not signups', () async {
    await MetaAppEvents.startForTest(adAudience: true);
    calls.clear();
    await MetaAppEvents.reportSignup(
        userId: 'old', createdAt: ago(const Duration(days: 3)));
    await MetaAppEvents.reportSignup(userId: 'x', createdAt: null);
    expect(calls, isEmpty);
  });

  test('purchase carries only amount and currency', () async {
    await MetaAppEvents.startForTest(adAudience: true);
    calls.clear();
    await MetaAppEvents.reportPurchase(amount: 9.99, currency: 'USD');
    expect(calls.single.method, 'logPurchase');
    expect(calls.single.arguments, {'amount': 9.99, 'currency': 'USD'});
  });

  test('Android and iOS use the same Meta app, fully set or fully empty', () {
    Map<String, String> read(String path) => {
          for (final line in File(path).readAsLinesSync())
            if (line.startsWith('META_'))
              line.split('=').first.trim():
                  line.substring(line.indexOf('=') + 1).trim(),
        };
    final android = read('android/gradle.properties');
    expect(android.keys, {'META_APP_ID', 'META_CLIENT_TOKEN'});
    expect(read('ios/Flutter/Meta.xcconfig'), android);
    expect(
        android['META_APP_ID']!.isEmpty, android['META_CLIENT_TOKEN']!.isEmpty);
  });
}
