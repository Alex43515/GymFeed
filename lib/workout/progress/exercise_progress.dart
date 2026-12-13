import 'dart:math' as math;

import '/workout/guides/exercise_guide.dart' show exerciseGuideKey;
import '/workout/routines/workout_routine_models.dart';

/// How hard a set felt, saved with the set as 1 to 4.
const workoutEffortLabels = ['Easy', 'Good', 'Hard', 'Max'];

String? workoutEffortLabel(int? effort) =>
    effort == null || effort < 1 || effort > workoutEffortLabels.length
        ? null
        : workoutEffortLabels[effort - 1];

/// Epley estimate of the heaviest single repetition. Null when the set is too
/// long for the estimate to mean anything.
double? estimatedOneRepMax(double weightKg, int reps) {
  if (weightKg <= 0 || reps < 1 || reps > 12) return null;
  return reps == 1 ? weightKg : weightKg * (1 + reps / 30);
}

/// Completed sets of one exercise in one workout.
class ExerciseSession {
  const ExerciseSession({required this.date, required this.sets});

  final DateTime date;
  final List<CompletedSet> sets;

  bool get isTimed => sets.any((set) => set.isTimed);
  double get topWeight => _max(sets.map((set) => set.weightKg));
  int get topReps => _max(sets.map((set) => set.reps.toDouble())).round();
  int get totalReps => sets.fold(0, (sum, set) => sum + set.reps);
  int get topSeconds =>
      _max(sets.map((set) => (set.durationSeconds ?? 0).toDouble())).round();
  double get volume => sets.fold(0, (sum, set) => sum + set.volume);
  double get oneRepMax =>
      _max(sets.map((set) => estimatedOneRepMax(set.weightKg, set.reps) ?? 0));

  static double _max(Iterable<double> values) => values.fold(0, math.max);
}

/// Sessions with at least one completed set, oldest first.
List<ExerciseSession> exerciseSessions(
  Iterable<WorkoutHistoryItem> history,
  String exerciseName, {
  DateTime? before,
  String? excludeId,
}) {
  final key = exerciseGuideKey(exerciseName);
  final sessions = <ExerciseSession>[];
  for (final workout in history) {
    if (workout.id == excludeId ||
        (before != null && !workout.startedAt.isBefore(before))) {
      continue;
    }
    final sets = workout.exercises
        .where((exercise) => exerciseGuideKey(exercise.name) == key)
        .expand((exercise) => exercise.sets)
        .where((set) => set.completed)
        .toList(growable: false);
    if (sets.isNotEmpty) {
      sessions.add(ExerciseSession(date: workout.startedAt, sets: sets));
    }
  }
  return sessions..sort((a, b) => a.date.compareTo(b.date));
}

enum ExerciseRecordKind { weight, oneRepMax, reps, time }

class ExerciseRecord {
  const ExerciseRecord({
    required this.exercise,
    required this.kind,
    required this.value,
    required this.previous,
  });

  final String exercise;
  final ExerciseRecordKind kind;
  final double value;
  final double previous;
}

// Pounds are stored as kilograms, so equal weights can differ by a hair.
const _tolerance = 0.01;

/// The strongest kind of record [current] sets over [earlier], if any. The
/// first session of an exercise is a starting point, not a record.
ExerciseRecord? exerciseRecord(String exercise, ExerciseSession current,
    Iterable<ExerciseSession> earlier) {
  final comparable =
      earlier.where((session) => session.isTimed == current.isTimed).toList();
  if (comparable.isEmpty) return null;
  ExerciseRecord? beats(
      ExerciseRecordKind kind, double Function(ExerciseSession) read) {
    final value = read(current);
    final previous = comparable.map(read).fold<double>(0, math.max);
    return value > previous + _tolerance && previous > 0
        ? ExerciseRecord(
            exercise: exercise, kind: kind, value: value, previous: previous)
        : null;
  }

  if (current.isTimed) {
    return beats(ExerciseRecordKind.time, (s) => s.topSeconds.toDouble());
  }
  return beats(ExerciseRecordKind.weight, (s) => s.topWeight) ??
      beats(ExerciseRecordKind.oneRepMax, (s) => s.oneRepMax) ??
      // More repetitions only count as a record without added weight.
      (current.topWeight <= 0 && comparable.every((s) => s.topWeight <= 0)
          ? beats(ExerciseRecordKind.reps, (s) => s.topReps.toDouble())
          : null);
}

List<ExerciseRecord> workoutRecords(
    Iterable<WorkoutHistoryItem> history, WorkoutHistoryItem workout) {
  final records = <ExerciseRecord>[];
  final seen = <String>{};
  for (final exercise in workout.exercises) {
    if (!seen.add(exerciseGuideKey(exercise.name))) continue;
    final current = exerciseSessions([workout], exercise.name);
    if (current.isEmpty) continue;
    final record = exerciseRecord(
        exercise.name,
        current.single,
        exerciseSessions(history, exercise.name,
            before: workout.startedAt, excludeId: workout.id));
    if (record != null) records.add(record);
  }
  return records;
}
