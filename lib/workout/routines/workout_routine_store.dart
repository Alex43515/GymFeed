import 'dart:convert';

import '/auth/firebase_auth/auth_util.dart';
import '/backend/supabase/supabase.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/foundation.dart';
import 'workout_routine_models.dart';
import 'workout_units.dart';

class WorkoutRoutineStore {
  WorkoutRoutineStore._();

  static String get _scope => currentUserUid.isEmpty ? 'guest' : currentUserUid;
  static String get _routineKey => 'gymfeed_routines_v1_$_scope';
  static String get _historyKey => 'gymfeed_workout_history_v1_$_scope';
  static String get _weightUnitKey => 'gymfeed_workout_weight_unit_v1_$_scope';
  static final weightUnitChanges = ValueNotifier<int>(0);
  static final reminderCalendarChanges = ValueNotifier<int>(0);
  static bool _reminderWorkoutOpen = false;

  static void setReminderWorkoutOpen(bool open) {
    if (_reminderWorkoutOpen == open) return;
    _reminderWorkoutOpen = open;
    reminderCalendarChanges.value++;
  }

  static Future<WorkoutWeightUnit> loadWeightUnit() async {
    final uid = currentUserUid;
    final key = _weightUnitKey;
    final preferences = await SharedPreferences.getInstance();
    final saved = WorkoutWeightUnit.fromName(preferences.getString(key));
    if (saved != null) return saved;
    final user = uid.isEmpty ? null : supabase.auth.currentUser;
    final metadata = user?.id == uid ? user?.userMetadata : null;
    return WorkoutWeightUnit.fromName(
            metadata?['signup_workout_weight_unit']) ??
        WorkoutWeightUnit.lb;
  }

  static Future<void> saveWeightUnit(WorkoutWeightUnit unit) async {
    final key = _weightUnitKey;
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(key, unit.name);
    weightUnitChanges.value++;
  }

  static const defaultRestSeconds = 90;
  static String get _restKey => 'gymfeed_rest_seconds_v1_$_scope';
  static String get _restPromptKey => 'gymfeed_rest_alert_asked_v1_$_scope';

  /// Chosen rest by normalized exercise name; 0 turns the timer off.
  static Future<Map<String, int>> loadRestSeconds() async {
    final preferences = await SharedPreferences.getInstance();
    try {
      final decoded = jsonDecode(preferences.getString(_restKey) ?? '{}');
      return {
        if (decoded is Map)
          for (final entry in decoded.entries)
            if (entry.value is num)
              '${entry.key}': (entry.value as num).toInt().clamp(0, 600)
      };
    } catch (_) {
      return {};
    }
  }

  static Future<void> saveRestSeconds(String exerciseKey, int seconds) async {
    final all = await loadRestSeconds();
    all[exerciseKey] = seconds;
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_restKey, jsonEncode(all));
  }

  static Future<bool> restAlertAsked() async =>
      (await SharedPreferences.getInstance()).getBool(_restPromptKey) ?? false;

  static Future<void> markRestAlertAsked() async =>
      (await SharedPreferences.getInstance()).setBool(_restPromptKey, true);

  static String _progressKey(String routineId) =>
      'gymfeed_workout_progress_v1_${_scope}_${base64Url.encode(utf8.encode(routineId))}';
  static String get _scheduleKey => 'gymfeed_workout_schedule_v1_$_scope';
  static String get _starterPlanSyncKey =>
      'gymfeed_starter_plan_sync_v1_$_scope';
  static String get _legacyScheduleSeedCleanupKey =>
      'gymfeed_schedule_seed_cleanup_v1_$_scope';

  static String dateKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  static Future<List<WorkoutRoutine>> loadRoutines() async {
    final preferences = await SharedPreferences.getInstance();
    final encoded = preferences.getString(_routineKey);
    if (encoded == null || encoded.isEmpty) {
      final defaults = defaultRoutines();
      await _writeRoutines(preferences, defaults);
      return defaults;
    }
    try {
      final decoded = jsonDecode(encoded);
      if (decoded is! List) throw const FormatException('Invalid routines');
      return decoded
          .whereType<Map>()
          .map((item) => WorkoutRoutine.fromJson(
              item.map((key, value) => MapEntry(key.toString(), value))))
          .where((item) => item.id.isNotEmpty && item.name.isNotEmpty)
          .toList();
    } catch (_) {
      final defaults = defaultRoutines();
      await _writeRoutines(preferences, defaults);
      return defaults;
    }
  }

  static Future<void> saveRoutine(WorkoutRoutine routine) async {
    final preferences = await SharedPreferences.getInstance();
    final routines = await loadRoutines();
    final index = routines.indexWhere((item) => item.id == routine.id);
    if (index == -1) {
      routines.insert(0, routine);
    } else {
      routines[index] = routine;
    }
    await _writeRoutines(preferences, routines);
  }

  /// Materializes a cloud starter plan once per plan version on this device.
  /// Existing routine edits are preserved until a genuinely newer plan arrives.
  static Future<bool> importStarterPlan({
    required String syncKey,
    required List<WorkoutRoutine> routines,
    required Map<String, List<String>> schedule,
  }) async {
    if (syncKey.isEmpty || routines.isEmpty) return false;
    final preferences = await SharedPreferences.getInstance();
    if (preferences.getString(_starterPlanSyncKey) == syncKey) return false;

    final current = await loadRoutines();
    final incomingIds = routines.map((item) => item.id).toSet();
    current.removeWhere((item) => incomingIds.contains(item.id));
    current.insertAll(0, routines);
    await _writeRoutines(preferences, current);

    final currentSchedule = await loadSchedule();
    for (final entry in schedule.entries) {
      final ids = currentSchedule.putIfAbsent(entry.key, () => <String>[]);
      for (final routineId in entry.value) {
        if (!ids.contains(routineId)) ids.add(routineId);
      }
    }
    await _writeSchedule(preferences, currentSchedule);
    await preferences.setString(_starterPlanSyncKey, syncKey);
    return true;
  }

  static String get _planSyncKey => 'gymfeed_training_plan_sync_v1_$_scope';
  static String get _planVideosKey => 'gymfeed_training_plan_videos_v1_$_scope';
  static final _planRoutineId = RegExp(r'^(plan-.+)-v\d+-d\d+$');

  static Future<Map<String, Map<String, String>>> _loadPlanVideos(
      SharedPreferences preferences) async {
    try {
      final decoded = jsonDecode(preferences.getString(_planVideosKey) ?? '{}');
      if (decoded is Map) {
        return decoded.map((plan, videos) => MapEntry(
            '$plan',
            videos is Map
                ? videos.map((name, url) => MapEntry('$name', '$url'))
                : <String, String>{}));
      }
    } catch (_) {
      // Missing videos only hide the "How to" button.
    }
    return <String, Map<String, String>>{};
  }

  /// Explanation video of [exerciseName] when [routineId] is a day of an
  /// enrolled training plan, otherwise null.
  static Future<String?> exerciseVideoUrl(
      String routineId, String exerciseName) async {
    final planKey = _planRoutineId.firstMatch(routineId)?.group(1);
    if (planKey == null) return null;
    final preferences = await SharedPreferences.getInstance();
    final videos = await _loadPlanVideos(preferences);
    final url = videos[planKey]?[exerciseName.trim().toLowerCase()];
    return url == null || url.isEmpty ? null : url;
  }

  static Future<Map<String, String>> loadPlanSyncKeys() async {
    final preferences = await SharedPreferences.getInstance();
    try {
      final decoded = jsonDecode(preferences.getString(_planSyncKey) ?? '{}');
      if (decoded is Map) {
        return decoded.map((key, value) => MapEntry('$key', '$value'));
      }
    } catch (_) {
      // A damaged marker only means the plan is imported again.
    }
    return <String, String>{};
  }

  /// Materializes an enrolled community plan. Routines whose id starts with
  /// [planKey] are replaced, and the plan's calendar entries from [today]
  /// onward are rebuilt; past days stay as they were.
  static Future<bool> importPlan({
    required String planKey,
    required String syncKey,
    required List<WorkoutRoutine> routines,
    required Map<String, List<String>> schedule,
    Map<String, String> videos = const {},
    bool force = false,
    DateTime? today,
  }) async {
    if (planKey.isEmpty || syncKey.isEmpty) return false;
    final preferences = await SharedPreferences.getInstance();
    final syncKeys = await loadPlanSyncKeys();
    if (!force && syncKeys[planKey] == syncKey) return false;

    await _removePlanEntries(preferences, planKey, today ?? DateTime.now());
    final current = await loadRoutines();
    final incomingIds = routines.map((item) => item.id).toSet();
    current.removeWhere((item) => incomingIds.contains(item.id));
    current.insertAll(0, routines);
    await _writeRoutines(preferences, current);

    final currentSchedule = await loadSchedule();
    for (final entry in schedule.entries) {
      final ids = currentSchedule.putIfAbsent(entry.key, () => <String>[]);
      for (final routineId in entry.value) {
        if (!ids.contains(routineId)) ids.add(routineId);
      }
    }
    await _writeSchedule(preferences, currentSchedule);
    syncKeys[planKey] = syncKey;
    await preferences.setString(_planSyncKey, jsonEncode(syncKeys));
    final planVideos = await _loadPlanVideos(preferences);
    planVideos[planKey] = {
      for (final entry in videos.entries)
        entry.key.trim().toLowerCase(): entry.value,
    };
    await preferences.setString(_planVideosKey, jsonEncode(planVideos));
    return true;
  }

  /// Removes an enrolled plan's routines and its upcoming calendar days.
  static Future<void> removePlan(String planKey, {DateTime? today}) async {
    final preferences = await SharedPreferences.getInstance();
    await _removePlanEntries(preferences, planKey, today ?? DateTime.now());
    final syncKeys = await loadPlanSyncKeys();
    syncKeys.remove(planKey);
    await preferences.setString(_planSyncKey, jsonEncode(syncKeys));
    final planVideos = await _loadPlanVideos(preferences);
    if (planVideos.remove(planKey) != null) {
      await preferences.setString(_planVideosKey, jsonEncode(planVideos));
    }
  }

  static Future<void> _removePlanEntries(
      SharedPreferences preferences, String planKey, DateTime today) async {
    final prefix = '$planKey-';
    final fromKey = dateKey(today);
    final schedule = await loadSchedule();
    final pastIds = <String>{};
    for (final entry in schedule.entries) {
      if (entry.key.compareTo(fromKey) >= 0) {
        entry.value.removeWhere((id) => id.startsWith(prefix));
      } else {
        pastIds.addAll(entry.value.where((id) => id.startsWith(prefix)));
      }
    }
    schedule.removeWhere((_, ids) => ids.isEmpty);
    await _writeSchedule(preferences, schedule);
    // Past calendar days keep the workout they showed; only unused plan
    // routines are dropped.
    final routines = await loadRoutines();
    routines.removeWhere(
        (item) => item.id.startsWith(prefix) && !pastIds.contains(item.id));
    await _writeRoutines(preferences, routines);
  }

  static Future<void> deleteRoutine(String routineId) async {
    final preferences = await SharedPreferences.getInstance();
    final routines = await loadRoutines();
    routines.removeWhere((item) => item.id == routineId);
    await _writeRoutines(preferences, routines);
    final schedule = await loadSchedule();
    for (final ids in schedule.values) {
      ids.removeWhere((id) => id == routineId);
    }
    schedule.removeWhere((_, ids) => ids.isEmpty);
    await _writeSchedule(preferences, schedule);
  }

  static Future<void> markRoutinePerformed(
      String routineId, DateTime performedAt) async {
    final preferences = await SharedPreferences.getInstance();
    final routines = await loadRoutines();
    final index = routines.indexWhere((item) => item.id == routineId);
    if (index != -1) {
      routines[index] = routines[index].copyWith(lastPerformedAt: performedAt);
      await _writeRoutines(preferences, routines);
    }
  }

  static Future<List<WorkoutHistoryItem>> loadHistory() async {
    final preferences = await SharedPreferences.getInstance();
    final encoded = preferences.getString(_historyKey);
    if (encoded == null || encoded.isEmpty) return <WorkoutHistoryItem>[];
    try {
      final decoded = jsonDecode(encoded);
      if (decoded is! List) return <WorkoutHistoryItem>[];
      final items = decoded
          .whereType<Map>()
          .map((item) => WorkoutHistoryItem.fromJson(
              item.map((key, value) => MapEntry(key.toString(), value))))
          .toList();
      items.sort((a, b) => b.startedAt.compareTo(a.startedAt));
      return items;
    } catch (_) {
      return <WorkoutHistoryItem>[];
    }
  }

  static Future<void> saveHistory(WorkoutHistoryItem item) async {
    final preferences = await SharedPreferences.getInstance();
    final history = await loadHistory();
    history.removeWhere((entry) => entry.id == item.id);
    history.insert(0, item);
    if (history.length > 100) history.removeRange(100, history.length);
    await preferences.setString(_historyKey,
        jsonEncode(history.map((entry) => entry.toJson()).toList()));
    await markRoutinePerformed(item.routineId, item.startedAt);
    reminderCalendarChanges.value++;
  }

  /// An unfinished workout is kept separately from completed history.
  /// Reopening a workout completed earlier today also shows its logged sets.
  static Future<WorkoutHistoryItem?> loadWorkoutProgress(
          String routineId, DateTime day) async =>
      (await loadWorkoutState(routineId, day))?.workout;

  static Future<SavedWorkoutProgress?> loadWorkoutState(
      String routineId, DateTime day) async {
    final preferences = await SharedPreferences.getInstance();
    final encoded = preferences.getString(_progressKey(routineId));
    WorkoutHistoryItem? draft;
    if (encoded != null) {
      try {
        final item = WorkoutHistoryItem.fromJson(
            (jsonDecode(encoded) as Map).cast<String, dynamic>());
        if (item.routineId == routineId) {
          draft = item;
        }
      } catch (_) {
        // A damaged draft must not prevent the routine from opening.
      }
      if (draft == null) await preferences.remove(_progressKey(routineId));
    }
    final history = await loadHistory();
    if (draft != null) {
      // Finish may have saved history just before the OS terminated the app.
      // A leftover draft must never restart that completed workout's timer.
      final completedIndex = history.indexWhere(
          (item) => item.id == draft!.id && item.routineId == routineId);
      if (completedIndex < 0) {
        return SavedWorkoutProgress(workout: draft, completed: false);
      }
      await preferences.remove(_progressKey(routineId));
      final completed = history[completedIndex];
      if (dateKey(completed.startedAt) == dateKey(day)) {
        return SavedWorkoutProgress(workout: completed, completed: true);
      }
    }
    for (final item in history) {
      if (item.routineId == routineId &&
          dateKey(item.startedAt) == dateKey(day)) {
        return SavedWorkoutProgress(workout: item, completed: true);
      }
    }
    return null;
  }

  static Future<void> saveWorkoutProgress(WorkoutHistoryItem item) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
        _progressKey(item.routineId), jsonEncode(item.toJson()));
    reminderCalendarChanges.value++;
  }

  static Future<void> clearWorkoutProgress(String routineId) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.remove(_progressKey(routineId));
    reminderCalendarChanges.value++;
  }

  static Future<WorkoutRoutine> removeRoutineExercise(
      WorkoutRoutine routine, int index) async {
    final exercises = List<RoutineExercise>.from(routine.exercises);
    final removed = exercises.removeAt(index);
    final updated = routine.copyWith(exercises: exercises);
    await saveRoutine(updated);
    final state = await loadWorkoutState(routine.id, DateTime.now());
    if (state != null && !state.completed) {
      final active = List<CompletedExercise>.from(state.workout.exercises);
      final activeIndex =
          active.indexWhere((item) => item.name == removed.name);
      if (activeIndex >= 0) {
        active.removeAt(activeIndex);
        await saveWorkoutProgress(state.workout.copyWith(exercises: active));
      }
    }
    return updated;
  }

  static Future<Map<String, List<String>>> loadSchedule() async {
    final preferences = await SharedPreferences.getInstance();
    final encoded = preferences.getString(_scheduleKey);
    if (encoded == null || encoded.isEmpty) {
      return <String, List<String>>{};
    }
    try {
      final decoded = jsonDecode(encoded);
      if (decoded is! Map) return <String, List<String>>{};
      final schedule = decoded.map<String, List<String>>((key, value) {
        final ids = value is List
            ? value.map((item) => item.toString()).toSet().toList()
            : <String>[];
        return MapEntry(key.toString(), ids);
      });
      if (!(preferences.getBool(_legacyScheduleSeedCleanupKey) ?? false)) {
        final onlyLegacySeed = schedule.length == 1 &&
            schedule.values.single.length == 1 &&
            schedule.values.single.single == 'default-push-day-a';
        final history = preferences.getString(_historyKey);
        final hasHistory = history != null &&
            history.trim().isNotEmpty &&
            history.trim() != '[]';
        final hasImportedPlan =
            (preferences.getString(_starterPlanSyncKey) ?? '').isNotEmpty;
        if (onlyLegacySeed && !hasHistory && !hasImportedPlan) {
          schedule.clear();
          await _writeSchedule(preferences, schedule);
        }
        await preferences.setBool(_legacyScheduleSeedCleanupKey, true);
      }
      return schedule;
    } catch (_) {
      return <String, List<String>>{};
    }
  }

  static Future<void> scheduleRoutine(DateTime date, String routineId) async {
    final preferences = await SharedPreferences.getInstance();
    final schedule = await loadSchedule();
    final ids = schedule.putIfAbsent(dateKey(date), () => <String>[]);
    if (!ids.contains(routineId)) ids.add(routineId);
    await _writeSchedule(preferences, schedule);
  }

  static Future<void> unscheduleRoutine(DateTime date, String routineId) async {
    final preferences = await SharedPreferences.getInstance();
    final schedule = await loadSchedule();
    final key = dateKey(date);
    schedule[key]?.removeWhere((id) => id == routineId);
    if (schedule[key]?.isEmpty ?? false) schedule.remove(key);
    await _writeSchedule(preferences, schedule);
  }

  static Future<void> _writeRoutines(
    SharedPreferences preferences,
    List<WorkoutRoutine> routines,
  ) =>
      preferences.setString(_routineKey,
          jsonEncode(routines.map((item) => item.toJson()).toList()));

  static Future<void> _writeSchedule(
    SharedPreferences preferences,
    Map<String, List<String>> schedule,
  ) async {
    await preferences.setString(_scheduleKey, jsonEncode(schedule));
    reminderCalendarChanges.value++;
  }

  /// Only the coarse state and an in-app routing ID leave the device.
  static Future<Map<String, dynamic>> reminderCalendar(DateTime today) async {
    final schedule = await loadSchedule();
    final history = await loadHistory();
    final routines = await loadRoutines();
    final routineIds = routines.map((routine) => routine.id).toSet();
    final importedDates = schedule.entries
        .where((entry) => entry.value.any((id) =>
            id.startsWith('plan-') ||
            (id.startsWith('ai-') && !id.startsWith('ai-coach-'))))
        .map((entry) => entry.key)
        .toList()
      ..sort();
    final result = <String, dynamic>{};
    for (var offset = 0; offset < 8; offset++) {
      final day =
          dateKey(DateTime(today.year, today.month, today.day + offset));
      final completed = history
          .where((item) => dateKey(item.startedAt.toLocal()) == day)
          .map((item) => item.routineId)
          .toSet();
      final pending = (schedule[day] ?? const <String>[])
          .where((id) => routineIds.contains(id) && !completed.contains(id));
      final rest = importedDates.isNotEmpty &&
          day.compareTo(importedDates.first) >= 0 &&
          day.compareTo(importedDates.last) <= 0;
      result[day] = {
        if (offset == 0 && _reminderWorkoutOpen)
          'state': 'active'
        else if (pending.isNotEmpty)
          'state': 'pending'
        else if (completed.isNotEmpty)
          'state': 'done'
        else
          'state': rest ? 'rest' : 'free',
        if (pending.isNotEmpty) 'routine': pending.first,
      };
    }
    return result;
  }

  static List<WorkoutRoutine> defaultRoutines() {
    final created = DateTime(2026, 8, 1);
    return [
      WorkoutRoutine(
        id: 'default-push-day-a',
        name: 'Push Day A',
        category: 'Chest · Shoulders · Triceps',
        createdAt: created,
        lastPerformedAt: DateTime(2026, 8, 8),
        exercises: const [
          RoutineExercise(
              name: 'Bench Press',
              setCount: 3,
              defaultWeightKg: 60,
              defaultReps: 10),
          RoutineExercise(
              name: 'Incline DB Press',
              setCount: 3,
              defaultWeightKg: 24,
              defaultReps: 10),
          RoutineExercise(
              name: 'Shoulder Press',
              setCount: 3,
              defaultWeightKg: 40,
              defaultReps: 10),
          RoutineExercise(
              name: 'Cable Fly',
              setCount: 2,
              defaultWeightKg: 18,
              defaultReps: 12),
          RoutineExercise(
              name: 'Triceps Pushdown',
              setCount: 3,
              defaultWeightKg: 25,
              defaultReps: 12),
        ],
      ),
      WorkoutRoutine(
        id: 'default-pull-day-b',
        name: 'Pull Day B',
        category: 'Back · Biceps',
        createdAt: created,
        lastPerformedAt: DateTime(2026, 8, 9),
        exercises: const [
          RoutineExercise(name: 'Pull Up', setCount: 3, defaultReps: 8),
          RoutineExercise(
              name: 'Barbell Row',
              setCount: 3,
              defaultWeightKg: 55,
              defaultReps: 10),
          RoutineExercise(
              name: 'Lat Pulldown',
              setCount: 3,
              defaultWeightKg: 48,
              defaultReps: 10),
          RoutineExercise(
              name: 'Bicep Curl',
              setCount: 3,
              defaultWeightKg: 14,
              defaultReps: 12),
        ],
      ),
      WorkoutRoutine(
        id: 'default-leg-day',
        name: 'Leg Day',
        category: 'Quads · Glutes · Hamstrings',
        createdAt: created,
        lastPerformedAt: DateTime(2026, 8, 6),
        exercises: const [
          RoutineExercise(
              name: 'Squat', setCount: 4, defaultWeightKg: 70, defaultReps: 8),
          RoutineExercise(
              name: 'Leg Press',
              setCount: 3,
              defaultWeightKg: 120,
              defaultReps: 10),
          RoutineExercise(
              name: 'Deadlift',
              setCount: 3,
              defaultWeightKg: 80,
              defaultReps: 8),
        ],
      ),
    ];
  }
}
