import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

/// Sound and notification at the end of a rest. Flutter timers stop when the
/// phone is locked, so the alert is handed to the system for that time.
class RestAlerts {
  RestAlerts._();

  static const _alertId = 734201;
  static const _countdownId = 734202;

  static final _plugin = FlutterLocalNotificationsPlugin();

  static bool get _supported =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  static AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();

  static const _alertDetails = NotificationDetails(
    android: AndroidNotificationDetails(
      'gymfeed_rest_v1',
      'Rest timer',
      channelDescription: 'Tells you when the rest between sets is over.',
      icon: '@drawable/ic_stat_gymfeed',
      importance: Importance.high,
      priority: Priority.high,
      category: AndroidNotificationCategory.alarm,
      visibility: NotificationVisibility.public,
      timeoutAfter: 60000,
    ),
    iOS: DarwinNotificationDetails(
        presentAlert: true, presentSound: true, presentBadge: false),
  );

  /// Whether the alert can arrive on time while the phone is locked. Android
  /// only allows that after the person turns on "Alarms & reminders".
  static Future<bool> worksWhenLocked() async {
    if (!_supported || Platform.isIOS) return true;
    try {
      return await _android?.canScheduleExactNotifications() ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> openLockedPhoneSetting() async {
    if (!_supported || !Platform.isAndroid) return;
    try {
      await _android?.requestExactAlarmsPermission();
    } catch (error) {
      debugPrint('Could not open the alarm setting: $error');
    }
  }

  static Future<void> showNow(String title, String body) =>
      _quietly(() => _plugin.show(_alertId, title, body, _alertDetails));

  /// Called when the app goes to the background during a rest. Returns whether
  /// the system will give the alert on time.
  static Future<bool> schedule({
    required Duration remaining,
    required String title,
    required String body,
    required String countdownTitle,
  }) async {
    if (!_supported || remaining.inSeconds < 1) return false;
    final endsAt = DateTime.now().add(remaining);
    final exact = await worksWhenLocked();
    if (Platform.isAndroid) {
      await _quietly(() => _plugin.show(
            _countdownId,
            countdownTitle,
            body,
            NotificationDetails(
              android: AndroidNotificationDetails(
                'gymfeed_rest_countdown_v1',
                'Rest countdown',
                icon: '@drawable/ic_stat_gymfeed',
                importance: Importance.low,
                priority: Priority.low,
                playSound: false,
                enableVibration: false,
                channelShowBadge: false,
                visibility: NotificationVisibility.public,
                ongoing: true,
                onlyAlertOnce: true,
                usesChronometer: true,
                chronometerCountDown: true,
                when: endsAt.millisecondsSinceEpoch,
                timeoutAfter: remaining.inMilliseconds,
              ),
            ),
          ));
    }
    if (!exact) return false;
    return _quietly(() => _plugin.zonedSchedule(
          _alertId,
          title,
          body,
          tz.TZDateTime.from(endsAt, tz.UTC),
          _alertDetails,
          androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
        ));
  }

  static Future<void> cancel() => _quietly(() async {
        await _plugin.cancel(_countdownId);
        await _plugin.cancel(_alertId);
      });

  static Future<bool> _quietly(Future<void> Function() action) async {
    if (!_supported) return false;
    try {
      await action();
      return true;
    } catch (error) {
      debugPrint('Rest alert unavailable: $error');
      return false;
    }
  }
}
