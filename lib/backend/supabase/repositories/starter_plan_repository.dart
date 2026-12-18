import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;

import '/ai_workout/nutrition_diary/meal_recipe.dart';
import '/backend/supabase/supabase.dart';
import '/workout/guides/exercise_guide.dart';
import '/workout/routines/workout_routine_store.dart';
import '/workout/routines/workout_units.dart';

class StarterPlanAllergyException extends FormatException {
  const StarterPlanAllergyException(super.message, this.allergen);

  final String allergen;
}

List<String> _starterPlanAllergenTerms(String raw) {
  final normalized = raw.trim().toLowerCase();
  if (normalized.isEmpty ||
      const {'none', 'no', 'n/a', 'nothing', 'no allergies'}
          .contains(normalized)) {
    return const [];
  }
  return normalized
      .split(RegExp(r'[,;/\n]|\band\b'))
      .map((term) => term.trim())
      .where((term) => term.isNotEmpty)
      .toSet()
      .toList(growable: false);
}

/// Removes harmless provider disclaimers such as "no peanuts included", then
/// rejects the text if an excluded ingredient is still present. AI output is
/// never trusted as the final allergy-safety boundary.
String sanitizeStarterPlanMealText(
  String text,
  String foodAllergies,
) {
  var sanitized = text.trim();
  for (final allergen in _starterPlanAllergenTerms(foodAllergies)) {
    final forms = <String>{
      allergen,
      if (allergen.endsWith('s') && allergen.length > 1)
        allergen.substring(0, allergen.length - 1),
    }.map(RegExp.escape).join('|');
    final token = '(?:$forms)';
    sanitized = sanitized.replaceAll(
      RegExp(
        '(?:,\\s*)?(?:no|without)\\s+(?:any\\s+)?$token'
        '(?:\\s+(?:included|added))?[.!]?',
        caseSensitive: false,
      ),
      '',
    );
    sanitized = sanitized.replaceAll(
      RegExp('\\b$token[- ]free\\b', caseSensitive: false),
      'allergen-free',
    );
    if (RegExp('\\b$token\\b', caseSensitive: false).hasMatch(sanitized)) {
      throw StarterPlanAllergyException(
        'A generated meal contains an excluded allergen.',
        allergen,
      );
    }
  }
  return sanitized
      .replaceAll(RegExp(r'\s+([,.])'), r'$1')
      .replaceAll(RegExp(r'\s{2,}'), ' ')
      .trim();
}

int _intValue(dynamic value, [int fallback = 0]) {
  if (value is num) return value.round();
  return int.tryParse(value?.toString() ?? '') ?? fallback;
}

double _doubleValue(dynamic value, [double fallback = 0]) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '') ?? fallback;
}

String _text(dynamic value, [String fallback = '']) {
  final result = value?.toString().trim() ?? '';
  return result.isEmpty ? fallback : result;
}

Map<String, dynamic> _map(dynamic value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) {
    return value.map((key, item) => MapEntry(key.toString(), item));
  }
  return const {};
}

List<dynamic> _list(dynamic value) => value is List ? value : const [];

DateTime _dateOnly(DateTime value) =>
    DateTime(value.year, value.month, value.day);

String _dateKey(DateTime value) => '${value.year.toString().padLeft(4, '0')}-'
    '${value.month.toString().padLeft(2, '0')}-'
    '${value.day.toString().padLeft(2, '0')}';

class StarterPlanProfile {
  const StarterPlanProfile({
    required this.age,
    required this.heightCm,
    required this.weightKg,
    required this.gender,
    required this.goal,
    required this.workoutLevel,
    required this.workoutsPerWeek,
    required this.workoutLength,
    required this.workoutPeriod,
    required this.workoutWhere,
    required this.mealsPerDay,
    required this.snacksPerDay,
    required this.foodAllergies,
    this.weightUnit = WorkoutWeightUnit.lb,
  });

  final int age;
  final int heightCm;
  final int weightKg;
  final WorkoutWeightUnit weightUnit;
  final String gender;
  final String goal;
  final String workoutLevel;
  final String workoutsPerWeek;
  final String workoutLength;
  final String workoutPeriod;
  final String workoutWhere;
  final String mealsPerDay;
  final int snacksPerDay;
  final String foodAllergies;

  int get minimumWorkoutsPerWeek {
    final match = RegExp(r'\d+').firstMatch(workoutsPerWeek);
    return _intValue(match?.group(0), 3).clamp(1, 7);
  }

  factory StarterPlanProfile.fromPrivateProfile(
    Map<String, dynamic> row, {
    WorkoutWeightUnit weightUnit = WorkoutWeightUnit.lb,
  }) {
    final birthday = DateTime.tryParse(_text(row['age2']));
    final now = DateTime.now();
    final age = birthday == null
        ? _intValue(row['age'])
        : now.year -
            birthday.year -
            ((now.month < birthday.month ||
                    (now.month == birthday.month && now.day < birthday.day))
                ? 1
                : 0);
    return StarterPlanProfile(
      age: age.clamp(13, 100),
      heightCm: _intValue(row['height_cm']).clamp(100, 250),
      weightKg: _intValue(row['weight_kg']).clamp(30, 350),
      weightUnit: weightUnit,
      gender: _text(row['gender2'], 'not specified'),
      goal: _text(row['goals'], 'general fitness'),
      workoutLevel: _text(row['workout_level'], 'beginner'),
      workoutsPerWeek: _text(row['workouts'], '3 days'),
      workoutLength: _text(row['workout_length'], '45 minutes'),
      workoutPeriod: _text(row['workout_period'], 'flexible'),
      workoutWhere: _text(row['workout_where'], 'gym or home'),
      mealsPerDay: _text(row['meals'], '3'),
      snacksPerDay: _intValue(row['snacks']).clamp(0, 5),
      foodAllergies: _text(row['food_alergies'], 'none stated'),
    );
  }

  String get promptSummary => '''
Age: $age
Gender: $gender
Height: $heightCm cm
Weight: $weightKg kg
Primary goal: $goal
Training level: $workoutLevel
Training frequency: $workoutsPerWeek per week
Preferred session length: $workoutLength
Preferred training time: $workoutPeriod
Training location/equipment context: $workoutWhere
Meals per day: $mealsPerDay
Snacks per day: $snacksPerDay
Food allergies or exclusions: $foodAllergies''';
}

class StarterPlanSet {
  const StarterPlanSet(
      {required this.weightKg, required this.reps, this.durationSeconds});

  final double weightKg;
  final int reps;
  final int? durationSeconds;

  factory StarterPlanSet.fromJson(Map<String, dynamic> json) {
    final seconds = _intValue(json['duration_seconds']);
    if (seconds > 0) {
      return StarterPlanSet(
        weightKg: 0,
        reps: 0,
        durationSeconds: seconds.clamp(1, 86400),
      );
    }
    final weightKg = json.containsKey('weight_kg')
        ? _doubleValue(json['weight_kg'])
        : WorkoutWeightUnit.lb.toKg(_doubleValue(json['weight_lb']));
    return StarterPlanSet(
      weightKg: weightKg.isFinite ? weightKg.clamp(0, 500) : 0,
      reps: _intValue(json['reps'], 10).clamp(1, 100),
    );
  }

  Map<String, dynamic> toJson() => durationSeconds != null
      ? {'duration_seconds': durationSeconds}
      : {'weight_kg': weightKg, 'reps': reps};
}

class StarterPlanExercise {
  const StarterPlanExercise({required this.name, required this.sets});

  final String name;
  final List<StarterPlanSet> sets;

  factory StarterPlanExercise.fromJson(Map<String, dynamic> json) =>
      StarterPlanExercise(
        name: _text(json['name'], 'Exercise'),
        sets: _list(json['sets'])
            .map(_map)
            .where((item) => item.isNotEmpty)
            .map(StarterPlanSet.fromJson)
            .toList(),
      );
}

class StarterPlanWorkout {
  const StarterPlanWorkout({
    required this.id,
    required this.dayIndex,
    required this.name,
    required this.category,
    required this.estimatedMinutes,
    required this.exercises,
  });

  final String id;
  final int dayIndex;
  final String name;
  final String category;
  final int estimatedMinutes;
  final List<StarterPlanExercise> exercises;

  factory StarterPlanWorkout.fromJson(Map<String, dynamic> json) =>
      StarterPlanWorkout(
        id: _text(json['id']),
        dayIndex: _intValue(json['day_index']).clamp(0, 27),
        name: _text(json['name'], 'AI workout'),
        category: _text(json['category'], 'Personalized plan'),
        estimatedMinutes:
            _intValue(json['estimated_minutes'], 45).clamp(10, 180),
        exercises: _list(json['exercises'])
            .map(_map)
            .where((item) => item.isNotEmpty)
            .map(StarterPlanExercise.fromJson)
            .where((item) => item.sets.isNotEmpty)
            .toList(),
      );
}

class StarterPlannedMeal {
  const StarterPlannedMeal({
    required this.id,
    required this.dayIndex,
    required this.mealType,
    required this.name,
    required this.description,
    required this.calories,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
    this.recipe,
  });

  final String id;
  final int dayIndex;
  final String mealType;
  final String name;
  final String description;
  final int calories;
  final int proteinG;
  final int carbsG;
  final int fatG;

  /// Saved with the plan. Plans made before recipes existed have none.
  final MealRecipe? recipe;

  StarterPlannedMeal withRecipe(MealRecipe? value) => StarterPlannedMeal(
        id: id,
        dayIndex: dayIndex,
        mealType: mealType,
        name: name,
        description: description,
        calories: calories,
        proteinG: proteinG,
        carbsG: carbsG,
        fatG: fatG,
        recipe: value,
      );

  factory StarterPlannedMeal.fromJson(Map<String, dynamic> json,
          [Map<String, dynamic> recipes = const {}]) =>
      StarterPlannedMeal(
        id: _text(json['id']),
        dayIndex: _intValue(json['day_index']).clamp(0, 27),
        mealType: _text(json['meal_type'], 'Meal'),
        name: _text(json['name'], 'Planned meal'),
        description: _text(json['description']),
        calories: _intValue(json['calories']).clamp(0, 5000),
        proteinG: _intValue(json['protein_g']).clamp(0, 500),
        carbsG: _intValue(json['carbs_g']).clamp(0, 750),
        fatG: _intValue(json['fat_g']).clamp(0, 300),
        recipe: MealRecipe.tryParse(json['recipe'] ??
            recipes[mealRecipeKey(
                _text(json['name']), _intValue(json['calories']))]),
      );
}

class StarterNutritionGoals {
  const StarterNutritionGoals({
    required this.calories,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
  });

  final int calories;
  final int proteinG;
  final int carbsG;
  final int fatG;

  factory StarterNutritionGoals.fromJson(Map<String, dynamic> json) =>
      StarterNutritionGoals(
        calories: _intValue(json['calories'], 2200).clamp(800, 10000),
        proteinG: _intValue(json['protein_g'], 165).clamp(1, 1000),
        carbsG: _intValue(json['carbs_g'], 250).clamp(1, 1500),
        fatG: _intValue(json['fat_g'], 70).clamp(1, 500),
      );
}

class StarterPlan {
  const StarterPlan({
    required this.userId,
    required this.status,
    required this.periodStart,
    required this.periodEnd,
    required this.workouts,
    required this.meals,
    required this.nutritionGoals,
    required this.generatedAt,
    this.exerciseGuides = const {},
  });

  final String userId;
  final String status;
  final DateTime periodStart;
  final DateTime periodEnd;
  final List<StarterPlanWorkout> workouts;
  final List<StarterPlannedMeal> meals;
  final StarterNutritionGoals nutritionGoals;
  final DateTime? generatedAt;

  /// "How to" instructions by exercise name, one per exercise in the plan.
  final Map<String, ExerciseGuide> exerciseGuides;

  String get syncKey =>
      '$userId:${_dateKey(periodStart)}:${generatedAt?.toUtc().toIso8601String() ?? 'ready'}';

  factory StarterPlan.fromRow(Map<String, dynamic> row) {
    final plan = _map(row['plan']);
    final recipes = _map(plan['meal_recipes']);
    final start =
        DateTime.tryParse(_text(row['period_start'])) ?? DateTime.now();
    return StarterPlan(
      userId: _text(row['user_id']),
      status: _text(row['status'], 'requested'),
      periodStart: _dateOnly(start.toLocal()),
      periodEnd: _dateOnly(DateTime.tryParse(_text(row['period_end'])) ??
          start.add(const Duration(days: 27))),
      workouts: _list(plan['workouts'])
          .map(_map)
          .where((item) => item.isNotEmpty)
          .map(StarterPlanWorkout.fromJson)
          .where((item) => item.id.isNotEmpty && item.exercises.isNotEmpty)
          .toList(),
      meals: _list(plan['meals'])
          .map(_map)
          .where((item) => item.isNotEmpty)
          .map((item) => StarterPlannedMeal.fromJson(item, recipes))
          .where((item) => item.id.isNotEmpty)
          .toList(),
      nutritionGoals:
          StarterNutritionGoals.fromJson(_map(plan['nutrition_goals'])),
      generatedAt: DateTime.tryParse(_text(row['generated_at']))?.toLocal(),
      exerciseGuides: exerciseGuidesFromJson(plan['exercise_guides']),
    );
  }

  List<StarterPlannedMeal> mealsForDate(DateTime date) {
    final index = _dateOnly(date).difference(periodStart).inDays;
    if (index < 0 || index > 27) return const [];
    return meals.where((meal) => meal.dayIndex == index).toList();
  }
}

class StarterPlanRepository {
  StarterPlanRepository({
    SupabaseClient? client,
    Duration pollInterval = const Duration(seconds: 3),
    Duration waitLimit = const Duration(minutes: 7),
  })  : _client = client,
        _pollInterval = pollInterval,
        _waitLimit = waitLimit;

  /// A plan in 'generating' that the server has not touched for this long is
  /// stuck. The starter-plan Edge Function's cron takes it over after the same
  /// window (STALE_SECONDS there).
  static const Duration staleGeneration = Duration(minutes: 7);

  final SupabaseClient? _client;
  final Duration _pollInterval;
  final Duration _waitLimit;

  SupabaseClient get _db => _client ?? supabase;
  String? get _uid => _db.auth.currentUser?.id;

  Future<Map<String, dynamic>?> _loadRow(String uid) async {
    try {
      return await _db
          .from('starter_plans')
          .select()
          .eq('user_id', uid)
          .maybeSingle();
    } on PostgrestException catch (error) {
      // A staged app rollout must not break Train/Diary before migration 0018
      // has been applied to the project.
      if (error.code == '42P01' || error.code == 'PGRST205') return null;
      rethrow;
    }
  }

  Future<StarterPlan?> load() async {
    final uid = _uid;
    if (uid == null) return null;
    final row = await _loadRow(uid);
    return row == null ? null : StarterPlan.fromRow(row);
  }

  Future<StarterPlan?> loadReady() async {
    final plan = await load();
    return plan?.status == 'ready' ? plan : null;
  }

  Future<List<StarterPlannedMeal>> mealsForDate(DateTime date) async {
    final plan = await loadReady();
    return plan?.mealsForDate(date) ?? const [];
  }

  Future<StarterPlanProfile?> loadCurrentProfile() async {
    final uid = _uid;
    if (uid == null) return null;
    final row =
        await _db.from('profile_private').select().eq('id', uid).maybeSingle();
    if (row == null || _uid != uid) return null;
    final unit = await WorkoutRoutineStore.loadWeightUnit();
    if (_uid != uid) return null;
    return StarterPlanProfile.fromPrivateProfile(row, weightUnit: unit);
  }

  /// Asks the server to create the plan, then waits for it.
  ///
  /// The starter-plan Edge Function writes the plan from the saved private
  /// profile, so it is finished even when the app is minimized or closed
  /// meanwhile; a later [load] finds it ready and the athlete gets a push.
  /// [profile] is kept for callers; the server reads the saved profile.
  Future<StarterPlan> requestAndGenerate(
    StarterPlanProfile profile, {
    DateTime? startDate,
    bool force = false,
  }) async {
    final uid = _requireUid();
    final row = await _loadRow(uid);
    final status = _text(row?['status']);
    if (!force && status == 'ready') return StarterPlan.fromRow(row!);

    if (force || !_isRunning(row)) {
      final start = _dateOnly(startDate ?? DateTime.now());
      // Saved before the request, so the server's cron still makes the plan
      // when the request below never arrives (app closed, no signal).
      await _db.from('starter_plans').upsert({
        'user_id': uid,
        'status': 'requested',
        'prompt_version': 2,
        // The server writes loads in this unit's practical steps.
        'weight_unit': profile.weightUnit.name,
        'period_start': _dateKey(start),
        'period_end': _dateKey(start.add(const Duration(days: 27))),
        'last_error': '',
        'requested_at': DateTime.now().toUtc().toIso8601String(),
      }, onConflict: 'user_id');
      try {
        await _db.functions.invoke(
          'starter-plan',
          body: {
            'start_date': _dateKey(start),
            'weight_unit': profile.weightUnit.name,
          },
        );
      } catch (error) {
        debugPrint('Starter-plan request not delivered; the server queue '
            'will start it: $error');
      }
    }
    return _waitForPlan(uid);
  }

  bool _isRunning(Map<String, dynamic>? row) {
    if (_text(row?['status']) != 'generating') return false;
    final updatedAt = DateTime.tryParse(_text(row?['updated_at']));
    if (updatedAt == null) return false;
    return DateTime.now().toUtc().difference(updatedAt.toUtc()) <
        staleGeneration;
  }

  Future<StarterPlan> _waitForPlan(String uid) async {
    final deadline = DateTime.now().add(_waitLimit);
    while (true) {
      final row = await _loadRow(uid);
      final status = _text(row?['status']);
      if (status == 'ready') return StarterPlan.fromRow(row!);
      if (status == 'failed') {
        throw StateError(
            _text(row?['last_error'], 'The starter plan could not be made.'));
      }
      if (!DateTime.now().isBefore(deadline)) {
        throw TimeoutException(
            'The starter plan is still being prepared.', _waitLimit);
      }
      await Future<void>.delayed(_pollInterval);
    }
  }

  String _requireUid() {
    final uid = _uid;
    if (uid == null) {
      throw StateError('No authenticated user for starter-plan generation.');
    }
    return uid;
  }
}
