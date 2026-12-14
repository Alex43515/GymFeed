import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:gym_feed/workout/progress/exercise_progress.dart';
import 'package:gym_feed/workout/progress/exercise_progress_widget.dart';
import 'package:gym_feed/workout/routines/workout_routine_flow.dart';
import 'package:gym_feed/workout/routines/workout_routine_models.dart';
import 'package:gym_feed/workout/routines/workout_routine_store.dart';

final today = DateTime(2026, 12, 13, 10);

CompletedSet done(double kg, int reps, {int? seconds, int? effort}) =>
    CompletedSet(
        weightKg: kg,
        reps: reps,
        durationSeconds: seconds,
        effort: effort,
        completed: true);

WorkoutHistoryItem workout(int daysAgo, Map<String, List<CompletedSet>> sets) =>
    WorkoutHistoryItem(
      id: 'w-$daysAgo',
      routineId: 'other-routine',
      name: 'Workout',
      startedAt: today.subtract(Duration(days: daysAgo)),
      durationSeconds: 1800,
      exercises: [
        for (final entry in sets.entries)
          CompletedExercise(name: entry.key, sets: entry.value)
      ],
    );

final routine = WorkoutRoutine(
  id: 'push',
  name: 'Push',
  category: 'Strength',
  createdAt: today,
  exercises: const [
    RoutineExercise(
        name: 'Bench Press', setCount: 2, defaultWeightKg: 40, defaultReps: 10),
    RoutineExercise(name: 'New Move', setCount: 1, defaultWeightKg: 20),
  ],
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(
      {'gymfeed_workout_weight_unit_v1_guest': 'kg'}));

  Finder key(String name) => find.byKey(ValueKey(name));
  String textOf(WidgetTester tester, String name) =>
      tester.widget<Text>(key(name)).data!;

  Future<void> phone(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: home));
    await tester.pumpAndSettle();
  }

  Future<void> openWorkout(WidgetTester tester) =>
      phone(tester, ActiveWorkoutWidget(routine: routine, now: () => today));

  group('records', () {
    final history = [
      workout(7, {
        'bench  press': [done(50, 8), done(45, 10)],
        'Push Up': [done(0, 12)],
        'Plank': [done(0, 0, seconds: 60)],
      }),
    ];
    ExerciseRecord? record(String name, CompletedSet set) => workoutRecords(
        history,
        workout(0, {
          name: [set]
        })).firstOrNull;

    test('compares each exercise in its own way', () {
      expect(record('Bench Press', done(52.5, 5))!.kind,
          ExerciseRecordKind.weight);
      expect(record('Bench Press', done(50, 10))!.kind,
          ExerciseRecordKind.oneRepMax);
      expect(record('Push Up', done(0, 15))!.kind, ExerciseRecordKind.reps);
      expect(record('Plank', done(0, 0, seconds: 75))!.previous, 60);
    });

    test('a first session, a repeat or fewer reps is not a record', () {
      expect(record('Squat', done(100, 5)), isNull);
      expect(record('Bench Press', done(50, 8)), isNull);
      expect(record('Push Up', done(0, 12)), isNull);
      // Long sets have no 1RM estimate, so they cannot beat one.
      expect(record('Bench Press', done(40, 30)), isNull);
    });

    test('skipped sets never count', () {
      const skipped = CompletedSet(weightKg: 90, reps: 5, completed: false);
      expect(record('Bench Press', skipped), isNull);
    });
  });

  testWidgets('PREVIOUS shows the last real result from any routine',
      (tester) async {
    await WorkoutRoutineStore.saveHistory(workout(9, {
      'Bench Press': [done(45, 10)]
    }));
    await WorkoutRoutineStore.saveHistory(workout(2, {
      'Bench Press': [done(50, 8)]
    }));
    await openWorkout(tester);
    expect(textOf(tester, 'previous-Bench Press-1'), '50×8');
    expect(textOf(tester, 'previous-Bench Press-2'), '—');
    // The plan's 20 kg must not look like something already lifted.
    expect(textOf(tester, 'previous-New Move-1'), '—');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a better set shows a record and the effort is saved',
      (tester) async {
    await WorkoutRoutineStore.saveHistory(workout(2, {
      'Bench Press': [done(50, 8)]
    }));
    await openWorkout(tester);
    await tester.enterText(key('active-set-weight-Bench Press-1'), '55');
    await tester.tap(key('complete-Bench Press-1'));
    await tester.pumpAndSettle();
    expect(key('record-Bench Press-1'), findsOneWidget);
    await tester.tap(key('effort-3'));
    await tester.pumpAndSettle();
    expect(find.text('How hard was that set?'), findsNothing);
    expect(find.text('REST'), findsOneWidget);
    expect(find.text('Hard'), findsOneWidget);

    await tester.tap(key('finish-workout'));
    await tester.pumpAndSettle();
    expect(key('workout-records'), findsOneWidget);
    expect(find.text('55 kg'), findsOneWidget);
    expect(find.text('Before: 50 kg'), findsOneWidget);
    final saved = (await WorkoutRoutineStore.loadHistory()).first;
    expect(saved.exercises.first.sets.first.effort, 3);
    expect(tester.takeException(), isNull);
  });

  testWidgets('unchecking a set removes its effort', (tester) async {
    await openWorkout(tester);
    await tester.tap(key('complete-Bench Press-1'));
    await tester.pumpAndSettle();
    await tester.tap(key('effort-4'));
    await tester.pumpAndSettle();
    await tester.tap(key('complete-Bench Press-1'));
    await tester.pumpAndSettle();
    final draft = await WorkoutRoutineStore.loadWorkoutProgress('push', today);
    expect(draft!.exercises.first.sets.first.effort, isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('rest is chosen per exercise and remembered', (tester) async {
    await openWorkout(tester);
    expect(find.text('Rest 1:30'), findsNWidgets(2));
    await tester.tap(key('exercise-rest-Bench Press'));
    await tester.pumpAndSettle();
    await tester.tap(key('rest-option-180'));
    await tester.pumpAndSettle();
    await tester.tap(key('complete-Bench Press-1'));
    await tester.pump();
    expect(find.text('3:00'), findsOneWidget);
    await tester.tap(key('skip-rest'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    await openWorkout(tester);
    expect(find.text('Rest 3:00'), findsOneWidget);
    expect(find.text('Rest 1:30'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('with rest off, only the effort question appears',
      (tester) async {
    await WorkoutRoutineStore.saveRestSeconds('bench press', 0);
    await openWorkout(tester);
    await tester.tap(key('complete-Bench Press-1'));
    await tester.pumpAndSettle();
    expect(find.text('REST'), findsNothing);
    expect(find.text('How hard was that set?'), findsOneWidget);
    await tester.tap(key('close-effort'));
    await tester.pumpAndSettle();
    expect(find.text('How hard was that set?'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('progress lists exercises and opens the chart', (tester) async {
    for (final (daysAgo, kg) in [(21, 40.0), (14, 45.0), (7, 47.5)]) {
      await WorkoutRoutineStore.saveHistory(workout(daysAgo, {
        'Bench Press': [done(kg, 8, effort: 2)]
      }));
    }
    await WorkoutRoutineStore.saveHistory(workout(1, {
      'Plank': [done(0, 0, seconds: 90)]
    }));
    await phone(tester, const WorkoutProgressWidget());
    expect(find.text('47.5 kg'), findsOneWidget);
    await tester.tap(key('progress-exercise-Bench Press'));
    await tester.pumpAndSettle();
    expect(key('exercise-progress-chart'), findsOneWidget);
    await tester.tap(key('progress-metric-volume'));
    await tester.pumpAndSettle();
    expect(find.text('Last time: 380 kg'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await phone(tester, const ExerciseProgressWidget(exerciseName: 'Plank'));
    await tester.pumpAndSettle();
  });

  testWidgets('one workout explains why there is no chart yet', (tester) async {
    await WorkoutRoutineStore.saveHistory(workout(1, {
      'Plank': [done(0, 0, seconds: 90)]
    }));
    await phone(tester, const ExerciseProgressWidget(exerciseName: 'Plank'));
    expect(key('exercise-progress-chart'), findsNothing);
    expect(find.text('1.5 min'), findsNWidgets(2));
    expect(
        find.text('The chart appears after two workouts with this exercise.'),
        findsOneWidget);
  });
}
