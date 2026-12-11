import 'dart:async';
import 'dart:math';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '/flutter_flow/internationalization.dart';
import '/workout/routines/workout_routine_store.dart';
import '../supabase/supabase.dart';
import 'push_notifications_util.dart';

enum ReminderKind { workout, meal, coach, events, starterPlan }

extension ReminderKindColumn on ReminderKind {
  String get column => this == ReminderKind.starterPlan ? 'starter_plan' : name;
}

class ReminderPreferences {
  static const columns =
      'workout,meal,coach,events,starter_plan,workout_minute,coach_days';

  ReminderPreferences([Map<String, dynamic>? data])
      : enabled = {
          for (final kind in ReminderKind.values)
            if (data?[kind.column] == true) kind,
        },
        workoutMinute = (data?['workout_minute'] as int?) ?? 19 * 60,
        days =
            (data?['coach_days'] as List? ?? const []).whereType<int>().toSet();

  final Set<ReminderKind> enabled;
  int workoutMinute;
  final Set<int> days;

  Map<String, dynamic> toJson() => {
        for (final kind in ReminderKind.values)
          kind.column: enabled.contains(kind),
        'workout_minute': workoutMinute,
        'coach_days': days.toList()..sort(),
      };
}

class ReminderService {
  static const _native = MethodChannel('gymfeed/reminders');
  static const _deviceKey = 'gymfeed_reminder_installation';
  static const _accountPrefix = 'gymfeed_reminder_account_';
  static Future<void> _pending = Future.value();
  static Timer? _debounce;

  static bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  static Future<ReminderPreferences> load() async {
    final uid = supabase.auth.currentUser?.id;
    if (uid == null) return ReminderPreferences();
    final row = await supabase
        .from('gymfeed_reminder_settings')
        .select(ReminderPreferences.columns)
        .eq('user_id', uid)
        .maybeSingle();
    return ReminderPreferences(row);
  }

  static Future<void> save(ReminderPreferences prefs) async {
    final uid = supabase.auth.currentUser?.id;
    if (!supported || uid == null) throw StateError('Device unavailable');
    if (prefs.enabled.isEmpty) {
      await _serialize(() async {
        if (supabase.auth.currentUser?.id != uid) return;
        await supabase.rpc('disable_gymfeed_reminders');
        final local = await SharedPreferences.getInstance();
        await local.remove('$_accountPrefix$uid');
      });
      return;
    }
    if (!await registerCurrentDeviceForPush()) {
      throw StateError('Notification permission or registration unavailable');
    }
    await _serialize(() async {
      final ok = await _upload(uid, preferences: prefs);
      if (!ok) throw StateError('Could not register device for reminders');
    });
  }

  /// Coalesce rapid set edits, but always read fresh state for the captured
  /// account. Workout controls stay usable through an offline save.
  static void scheduleSync() {
    if (!supported) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 450), sync);
  }

  static Future<void> sync() async {
    if (!supported) return;
    try {
      final uid = supabase.auth.currentUser?.id;
      if (uid == null) return;
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool('$_accountPrefix$uid') != true) return;
      await _serialize(() => _upload(uid));
    } catch (error) {
      debugPrint('Reminder calendar sync will retry on resume: $error');
    }
  }

  static Future<T> _serialize<T>(Future<T> Function() action) {
    final next = _pending.then((_) => action());
    _pending = next.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return next;
  }

  static Future<bool> _upload(
    String uid, {
    ReminderPreferences? preferences,
  }) async {
    if (supabase.auth.currentUser?.id != uid) return false;
    final prefs = await SharedPreferences.getInstance();
    var device = prefs.getString(_deviceKey);
    if (device == null) {
      final random = Random.secure();
      device = List.generate(
              16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'))
          .join();
      await prefs.setString(_deviceKey, device);
    }
    final token = await FirebaseMessaging.instance.getToken();
    if (token == null) return false;
    final timezone = await _native.invokeMethod<String>('timeZone');
    if (timezone == null) return false;
    final calendar = await WorkoutRoutineStore.reminderCalendar(DateTime.now());
    if (supabase.auth.currentUser?.id != uid) return false;
    final ok = await supabase.rpc('sync_gymfeed_reminders', params: {
      'p_device': device,
      'p_token': token,
      'p_zone': timezone,
      'p_locale':
          FFLocalizations.getStoredLocale()?.languageCode == 'sr' ? 'sr' : 'en',
      'p_calendar': calendar,
      if (preferences != null) 'p_preferences': preferences.toJson(),
    });
    if (ok == true && preferences != null) {
      await prefs.setBool(
          '$_accountPrefix$uid', preferences.enabled.isNotEmpty);
    }
    return ok == true;
  }

  static Future<void> detach() async {
    if (!supported) return;
    _debounce?.cancel();
    final uid = supabase.auth.currentUser?.id;
    if (uid == null) return;
    await _serialize(() async {
      final prefs = await SharedPreferences.getInstance();
      final device = prefs.getString(_deviceKey);
      if (device != null &&
          prefs.getBool('$_accountPrefix$uid') == true &&
          supabase.auth.currentUser?.id == uid) {
        await supabase.rpc('detach_gymfeed_reminder_device',
            params: {'p_device': device}).timeout(const Duration(seconds: 3));
      }
    });
  }

  static Future<void> planView(bool visible, {bool seen = false}) async {
    if (!supported) return;
    try {
      if (supabase.auth.currentUser == null) return;
      await supabase.rpc('set_gymfeed_plan_view',
          params: {'p_visible': visible, 'p_seen': seen});
    } catch (error) {
      debugPrint('Could not sync plan view: $error');
    }
  }
}
