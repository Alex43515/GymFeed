import '/workout/routines/workout_routine_models.dart';
import '/workout/routines/workout_routine_store.dart';
import '/workout/routines/workout_units.dart';

const profileStatLabels = <String, String>{
  'posts': 'Posts',
  'followers': 'Followers',
  'following': 'Following',
  'sessions': 'Tracked workouts',
  'streak': 'Current streak (days)',
  'volume': 'Tracked volume',
  'heaviest': 'Heaviest logged set'
};

Map<String, dynamic> buildProfileTrainingStats(
    List<WorkoutHistoryItem> history, WorkoutWeightUnit unit,
    {DateTime? now}) {
  final today = now ?? DateTime.now();
  final dates = history
      .where((h) => h.setsDone > 0)
      .map((h) => WorkoutRoutineStore.dateKey(h.startedAt.toLocal()))
      .toSet();
  var day = DateTime(today.year, today.month, today.day);
  if (!dates.contains(WorkoutRoutineStore.dateKey(day)))
    day = DateTime(day.year, day.month, day.day - 1);
  var streak = 0;
  while (dates.contains(WorkoutRoutineStore.dateKey(day))) {
    streak++;
    day = DateTime(day.year, day.month, day.day - 1);
  }
  final loads = [
    for (final h in history)
      for (final e in h.exercises)
        for (final s in e.sets)
          if (s.completed && !s.isTimed && s.weightKg > 0) s.weightKg
  ];
  final volume = history.fold<double>(0, (sum, h) => sum + h.totalVolume);
  return {
    'sessions': history.length,
    'streak': streak,
    'volume': unit.fromKg(volume).round(),
    'heaviest': loads.isEmpty
        ? null
        : unit.fromKg(loads.reduce((a, b) => a > b ? a : b)),
    'unit': unit.name,
    'shared_at': today.toUtc().toIso8601String()
  };
}
