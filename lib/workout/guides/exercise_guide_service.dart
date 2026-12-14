import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '/workout/routines/workout_routine_models.dart';
import 'exercise_guide.dart';

/// Guides arrive with the plan and are only read from here afterwards. They live apart from routines on purpose: routines are sent to AI Coach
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

/// Workouts written by AI: the monthly plan and AI Coach. Whoever adds their
/// own workout already knows the exercises, so those have no instructions.
bool isAiWorkout(WorkoutRoutine routine) =>
    routine.id.startsWith('ai-') || routine.id.startsWith('coach-');
