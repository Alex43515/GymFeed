import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:shared_preferences/shared_preferences.dart';

import '/ai_workout/plan_text_ai.dart';
import '/workout/routines/workout_routine_models.dart';
import 'exercise_guide.dart';

/// Guides live apart from routines on purpose: routines are sent to AI Coach
/// with every question and are shared in posts, so they must stay small.
class ExerciseGuideStore {
  ExerciseGuideStore._();

  static const _key = 'exercise_guides_v1';
  static const _maxGuides = 400;

  static Future<Map<String, ExerciseGuide>> loadAll() async {
    final preferences = await SharedPreferences.getInstance();
    try {
      return Map.of(exerciseGuidesFromJson(
          jsonDecode(preferences.getString(_key) ?? '{}')));
    } catch (_) {
      return {};
    }
  }

  static Future<void> saveAll(Map<String, ExerciseGuide> guides) async {
    if (guides.isEmpty) return;
    final all = await loadAll();
    for (final entry in guides.entries) {
      final key = exerciseGuideKey(entry.key);
      all.remove(key);
      all[key] = entry.value;
    }
    while (all.length > _maxGuides) {
      all.remove(all.keys.first);
    }
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_key, jsonEncode(exerciseGuidesToJson(all)));
  }
}

/// Workouts written by AI: the starter plan and AI Coach. Exercises people add
/// themselves keep working without a guide.
bool isAiWorkout(WorkoutRoutine routine) =>
    routine.id.startsWith('ai-') || routine.id.startsWith('coach-');

class ExerciseGuideService {
  ExerciseGuideService({PlanTextAiCall? aiCall})
      : _aiCall = aiCall ?? askPlanTextAi;

  final PlanTextAiCall _aiCall;

  static const _batchSize = 20;

  static int maxTokensFor(int exercises) => 400 + exercises * 350;

  /// Asks AI for guides in small batches. A failed batch is left out, so one
  /// bad answer never costs the others.
  static Future<Map<String, ExerciseGuide>> generate(
      Iterable<String> names, PlanTextAiCall aiCall) async {
    final unique = uniqueExerciseNames(names);
    final batches = [
      for (var start = 0; start < unique.length; start += _batchSize)
        unique.skip(start).take(_batchSize).toList(),
    ];
    final results = await Future.wait(batches.map((batch) async {
      try {
        final raw = await aiCall(
            exerciseGuideMessages(batch), maxTokensFor(batch.length));
        return parseExerciseGuides(raw ?? '', batch);
      } catch (error) {
        debugPrint('Exercise guides unavailable: $error');
        return const <String, ExerciseGuide>{};
      }
    }));
    return {for (final result in results) ...result};
  }

  /// Saves guides for every listed exercise that does not have one yet and
  /// returns all guides on the device.
  Future<Map<String, ExerciseGuide>> ensure(Iterable<String> names) async {
    final saved = await ExerciseGuideStore.loadAll();
    final missing = uniqueExerciseNames(names)
        .where((name) => !saved.containsKey(exerciseGuideKey(name)))
        .toList();
    if (missing.isEmpty) return saved;
    final created = await generate(missing, _aiCall);
    await ExerciseGuideStore.saveAll(created);
    return {...saved, ...created};
  }
}
