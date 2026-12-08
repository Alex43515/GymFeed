import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:gym_feed/workout/routines/workout_routine_flow.dart';
import 'package:gym_feed/workout/routines/workout_routine_models.dart';
import 'package:gym_feed/workout/routines/workout_routine_store.dart';
import 'package:gym_feed/workout/training_home/training_home_widget.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(
        {'gymfeed_workout_weight_unit_v1_guest': 'kg'});
  });

  void configurePhone(WidgetTester tester) {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Widget phoneApp(Widget home) => MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(2),
          ),
          child: child!,
        ),
        home: home,
      );

  test('an empty Train calendar stays empty instead of inventing Push Day A',
      () async {
    final schedule = await WorkoutRoutineStore.loadSchedule();

    expect(schedule, isEmpty);
  });

  test('legacy automatic Push Day A schedule seed is removed once', () async {
    SharedPreferences.setMockInitialValues({
      'gymfeed_workout_schedule_v1_guest':
          '{"2026-08-13":["default-push-day-a"]}',
    });

    final schedule = await WorkoutRoutineStore.loadSchedule();

    expect(schedule, isEmpty);
  });

  testWidgets('Train page shows design routines and has no floating add button',
      (tester) async {
    configurePhone(tester);

    await tester.pumpWidget(phoneApp(
      TrainingHomeWidget(trainingsLoader: () async => const []),
    ));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Push Day A'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Push Day A'), findsWidgets);
    final routines = await WorkoutRoutineStore.loadRoutines();
    expect(routines.map((item) => item.name),
        containsAll(const ['Push Day A', 'Pull Day B', 'Leg Day']));
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('new-routine')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byKey(const ValueKey('new-routine')), findsOneWidget);
    expect(find.byType(FloatingActionButton), findsNothing);
    expect(tester.takeException(), isNull);
  });

  Future<void> seedSearchRoutines() async {
    for (var index = 24; index >= 0; index--) {
      await WorkoutRoutineStore.saveRoutine(WorkoutRoutine(
        id: 'search-$index',
        name: 'Search routine ${index.toString().padLeft(2, '0')}',
        category: 'Strength',
        createdAt: DateTime(2026, 11, 26),
        exercises: const [RoutineExercise(name: 'Squat')],
      ));
    }
  }

  testWidgets('Train searches beyond the first ten routines and loads more',
      (tester) async {
    configurePhone(tester);
    await seedSearchRoutines();
    await tester.pumpWidget(phoneApp(
      TrainingHomeWidget(trainingsLoader: () async => const []),
    ));
    await tester.pumpAndSettle();
    final scroll = find.byType(Scrollable).first;
    final search = find.byKey(const ValueKey('training-routine-search'));
    await tester.scrollUntilVisible(search, 300, scrollable: scroll);
    final newRoutine = find.byKey(const ValueKey('new-routine'));
    final first = find.byKey(const ValueKey('routine-card-search-0'));
    expect(tester.getTopLeft(newRoutine).dy,
        lessThan(tester.getTopLeft(search).dy));
    expect(find.byKey(const ValueKey('routine-card-search-10')), findsNothing);
    await tester.enterText(search, ' ROUTINE 24 ');
    await tester.pumpAndSettle();
    expect(
        find.byKey(const ValueKey('routine-card-search-24')), findsOneWidget);
    expect(first, findsNothing);
    await tester.enterText(search, 'no matching plan');
    await tester.pumpAndSettle();
    expect(find.text('No routines match your search.'), findsOneWidget);
    await tester.enterText(search, '');
    await tester.pumpAndSettle();
    final showMore = find.byKey(const ValueKey('training-routines-show-more'));
    await tester.scrollUntilVisible(showMore, 300, scrollable: scroll);
    await tester.tap(showMore);
    await tester.pumpAndSettle();
    final twentieth = find.byKey(const ValueKey('routine-card-search-19'));
    await tester.scrollUntilVisible(twentieth, 300, scrollable: scroll);
    expect(twentieth, findsOneWidget);
    expect(find.byKey(const ValueKey('routine-card-search-20')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Add workout searches the whole routine library before adding',
      (tester) async {
    configurePhone(tester);
    await seedSearchRoutines();
    await tester.pumpWidget(phoneApp(
      TrainingHomeWidget(trainingsLoader: () async => const []),
    ));
    await tester.pumpAndSettle();
    final add = find.byKey(const ValueKey('add-scheduled-workout-empty'));
    await tester.scrollUntilVisible(add, 250,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(add);
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('schedule-routine-search')), 'ROUTINE 24');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('schedule-routine-search-24')));
    await tester.pumpAndSettle();
    final schedule = await WorkoutRoutineStore.loadSchedule();
    expect(schedule.values.any((ids) => ids.contains('search-24')), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('routine builder adds an exercise and persists the new routine',
      (tester) async {
    configurePhone(tester);

    await tester.pumpWidget(phoneApp(Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: FilledButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => const RoutineBuilderWidget(),
            )),
            child: const Text('Open builder'),
          ),
        ),
      ),
    )));

    await tester.tap(find.text('Open builder'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('routine-name')), 'Upper Power');
    await tester.tap(find.byKey(const ValueKey('add-routine-exercise')));
    await tester.pumpAndSettle();
    await tester
        .tap(find.byKey(const ValueKey('exercise-library-Bench Press')));
    await tester.pumpAndSettle();

    expect(find.text('Bench Press'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('increase-sets-Bench Press')));
    await tester.tap(find.text('Bench Press'));
    await tester.pumpAndSettle();
    expect(find.text('Set targets'), findsOneWidget);
    await tester.enterText(
        find.byKey(const ValueKey('routine-set-weight-1')), '62.5');
    await tester.enterText(
        find.byKey(const ValueKey('routine-set-reps-1')), '8');
    await tester.enterText(
        find.byKey(const ValueKey('routine-set-weight-2')), '60');
    await tester.enterText(
        find.byKey(const ValueKey('routine-set-reps-2')), '10');
    await tester.tap(find.byKey(const ValueKey('save-routine-sets')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('add-routine-exercise')));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('custom-exercise-name')), 'Sled March');
    await tester.tap(find.byKey(const ValueKey('add-custom-exercise')));
    await tester.pumpAndSettle();
    expect(find.text('Sled March'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('save-routine')));
    await tester.pumpAndSettle();

    final routines = await WorkoutRoutineStore.loadRoutines();
    final saved = routines.singleWhere((item) => item.name == 'Upper Power');
    expect(saved.exercises.map((item) => item.name),
        containsAll(const ['Bench Press', 'Sled March']));
    expect(saved.exercises.first.setCount, 4);
    expect(saved.exercises.first.setTargets, hasLength(4));
    expect(saved.exercises.first.setTargets.first.weightKg, 62.5);
    expect(saved.exercises.first.setTargets.first.reps, 8);
    expect(saved.exercises.first.setTargets[1].weightKg, 60);
    expect(saved.exercises.first.setTargets[1].reps, 10);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'calendar schedules and removes workouts on future and past dates',
      (tester) async {
    configurePhone(tester);
    await tester.pumpWidget(phoneApp(
      TrainingHomeWidget(trainingsLoader: () async => const []),
    ));
    await tester.pumpAndSettle();

    final today = DateTime.now();
    final monday = DateTime(today.year, today.month, today.day)
        .subtract(Duration(days: today.weekday - 1));
    final futureDate = monday.add(const Duration(days: 7));

    await tester.tap(find.byKey(const ValueKey('calendar-next-week')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('add-scheduled-workout-empty')),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const ValueKey('add-scheduled-workout-empty')));
    await tester.pumpAndSettle();
    await tester
        .tap(find.byKey(const ValueKey('schedule-routine-default-pull-day-b')));
    await tester.pumpAndSettle();

    var schedule = await WorkoutRoutineStore.loadSchedule();
    expect(schedule[WorkoutRoutineStore.dateKey(futureDate)],
        contains('default-pull-day-b'));

    await tester.ensureVisible(
        find.byKey(const ValueKey('remove-scheduled-default-pull-day-b')));
    await tester.pumpAndSettle();
    await tester
        .tap(find.byKey(const ValueKey('remove-scheduled-default-pull-day-b')));
    await tester.pumpAndSettle();
    schedule = await WorkoutRoutineStore.loadSchedule();
    expect(schedule[WorkoutRoutineStore.dateKey(futureDate)] ?? const [],
        isNot(contains('default-pull-day-b')));

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('calendar-previous-week')),
      -250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester
        .ensureVisible(find.byKey(const ValueKey('calendar-previous-week')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('calendar-previous-week')));
    await tester.tap(find.byKey(const ValueKey('calendar-previous-week')));
    await tester.pumpAndSettle();
    final pastDate = monday.subtract(const Duration(days: 7));
    expect(
      find.byKey(
          ValueKey('calendar-date-${WorkoutRoutineStore.dateKey(pastDate)}')),
      findsOneWidget,
    );
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('add-scheduled-workout-empty')),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const ValueKey('add-scheduled-workout-empty')));
    await tester.pumpAndSettle();
    await tester
        .tap(find.byKey(const ValueKey('schedule-routine-default-push-day-a')));
    await tester.pumpAndSettle();
    schedule = await WorkoutRoutineStore.loadSchedule();
    expect(schedule[WorkoutRoutineStore.dateKey(pastDate)],
        contains('default-push-day-a'));
    await tester.ensureVisible(
        find.byKey(const ValueKey('remove-scheduled-default-push-day-a')));
    await tester.pumpAndSettle();
    await tester
        .tap(find.byKey(const ValueKey('remove-scheduled-default-push-day-a')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('finished calendar workout shows the added timed exercise',
      (tester) async {
    configurePhone(tester);
    const walk = 'Incline Walk Pace 4 Incline 9';
    final now = DateTime.now();
    final routine = WorkoutRoutine(
      id: 'chest-day',
      name: 'Grudi TRICEPS',
      category: 'Strength',
      createdAt: now,
      exercises: const [
        RoutineExercise(
            name: 'Bench Press',
            setCount: 1,
            defaultWeightKg: 79,
            defaultReps: 5),
        RoutineExercise(name: 'Flys', setCount: 1),
      ],
    );
    await WorkoutRoutineStore.saveRoutine(routine);
    await WorkoutRoutineStore.scheduleRoutine(now, routine.id);
    final nextWeek = DateTime(now.year, now.month, now.day + 7);
    await WorkoutRoutineStore.scheduleRoutine(nextWeek, routine.id);
    await tester.pumpWidget(phoneApp(
      TrainingHomeWidget(trainingsLoader: () async => const []),
    ));
    await tester.pumpAndSettle();

    Finder key(String name) => find.byKey(ValueKey(name));
    Future<void> reveal(Finder finder) async {
      await tester.scrollUntilVisible(finder, 260,
          scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
    }

    await reveal(key('start-today-workout'));
    await tester.tap(key('start-today-workout'));
    await tester.pumpAndSettle();
    await reveal(key('complete-Bench Press-1'));
    await tester.tap(key('complete-Bench Press-1'));
    await tester.pumpAndSettle();
    await tester.tap(key('skip-rest'));
    await tester.pumpAndSettle();

    await reveal(key('active-add-exercise'));
    await tester.tap(key('active-add-exercise'));
    await tester.pumpAndSettle();
    await tester.enterText(key('custom-exercise-name'), walk);
    await tester.tap(key('add-custom-exercise'));
    await tester.pumpAndSettle();

    final time = find.descendant(
      of: key('active-tracking-$walk'),
      matching: find.text('Time'),
    );
    await reveal(time);
    await tester.tap(time);
    await tester.pumpAndSettle();
    final minutes = key('active-set-minutes-$walk-1');
    await reveal(minutes);
    await tester.enterText(minutes, '20');
    await tester.tap(key('complete-$walk-1'));
    await tester.pumpAndSettle();

    await tester.tap(key('finish-workout'));
    await tester.pumpAndSettle();
    await reveal(find.text(walk));
    expect(find.text('20 min'), findsOneWidget);
    expect(find.text('79 kg × 5 reps'), findsOneWidget);
    expect(find.text('Flys'), findsNothing);

    // The system back action still returns to a refreshed calendar.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(ActiveWorkoutWidget), findsNothing);
    expect(key('start-today-workout'), findsNothing);
    expect(find.textContaining('Completed · 2 exercises'), findsOneWidget);

    await reveal(key('view-today-workout'));
    await tester.tap(key('view-today-workout'));
    await tester.pumpAndSettle();
    await reveal(find.text(walk));
    expect(find.text('20 min'), findsOneWidget);
    await tester.tap(key('workout-summary-done'));
    await tester.pumpAndSettle();

    final history = await WorkoutRoutineStore.loadHistory();
    expect(history.single.exercisesDone, 2);
    expect(history.single.timedSeconds, 1200);
    await reveal(key('training-tab-history'));
    await tester.tap(key('training-tab-history'));
    await tester.pumpAndSettle();
    await reveal(key('history-workout-${history.single.id}'));
    await tester.tap(key('history-workout-${history.single.id}'));
    await tester.pumpAndSettle();
    await reveal(find.text(walk));
    expect(find.text('20 min'), findsOneWidget);
    await tester.tap(key('workout-summary-done'));
    await tester.pumpAndSettle();

    final saved = (await WorkoutRoutineStore.loadRoutines())
        .firstWhere((item) => item.id == routine.id);
    expect(saved.exercises.map((item) => item.name), ['Bench Press', 'Flys']);
    await tester.drag(find.byType(ListView).first, const Offset(0, 850));
    await tester.pumpAndSettle();
    await reveal(key('calendar-next-week'));
    await tester.tap(key('calendar-next-week'));
    await tester.pumpAndSettle();
    final nextWeekDate =
        key('calendar-date-${WorkoutRoutineStore.dateKey(nextWeek)}');
    await reveal(nextWeekDate);
    await tester.tap(nextWeekDate);
    await tester.pumpAndSettle();
    expect(key('view-today-workout'), findsNothing);
    expect(key('start-today-workout'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('active workout logs sets, runs rest controls, and saves history',
      (tester) async {
    configurePhone(tester);
    final routine = WorkoutRoutineStore.defaultRoutines().first;

    await tester.pumpWidget(phoneApp(ActiveWorkoutWidget(routine: routine)));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('complete-Bench Press-1')));
    await tester.pump();
    expect(find.text('REST'), findsOneWidget);
    expect(find.text('1:30'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('rest-plus-15')));
    await tester.pump();
    expect(find.text('1:45'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('skip-rest')));
    await tester.pump();
    expect(find.text('REST'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('finish-workout')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Workout complete'), findsOneWidget);

    final history = await WorkoutRoutineStore.loadHistory();
    expect(history, hasLength(1));
    expect(history.single.name, 'Push Day A');
    expect(history.single.setsDone, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('checked sets survive closing and reopening a workout',
      (tester) async {
    configurePhone(tester);
    final routine = WorkoutRoutineStore.defaultRoutines().first;

    await tester.pumpWidget(phoneApp(Builder(
      builder: (context) => Scaffold(
        body: FilledButton(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<bool>(
            builder: (_) => ActiveWorkoutWidget(routine: routine),
          )),
          child: const Text('Open workout'),
        ),
      ),
    )));
    await tester.tap(find.text('Open workout'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('active-set-weight-Bench Press-1')), '72.5');
    await tester.tap(find.byKey(const ValueKey('complete-Bench Press-1')));
    await tester.pumpAndSettle();

    final progress = await WorkoutRoutineStore.loadWorkoutProgress(
        routine.id, DateTime.now());
    expect(progress?.exercises.first.sets.first.completed, isTrue);
    expect(progress?.exercises.first.sets.first.weightKg, 72.5);

    await tester.tap(find.byTooltip('Save and close'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open workout'));
    await tester.pumpAndSettle();

    final complete = tester.widget<IconButton>(
        find.byKey(const ValueKey('complete-Bench Press-1')));
    expect(complete.tooltip, 'Set complete');
    final weight = tester.widget<TextField>(
        find.byKey(const ValueKey('active-set-weight-Bench Press-1')));
    expect(weight.controller?.text, '72.5');
    expect(tester.takeException(), isNull);
  });

  test('a workout finished today can be reopened without duplicating history',
      () async {
    final startedAt = DateTime.now();
    final workout = WorkoutHistoryItem(
      id: 'today-workout',
      routineId: 'default-push-day-a',
      name: 'Push Day A',
      startedAt: startedAt,
      durationSeconds: 45,
      exercises: const [
        CompletedExercise(name: 'Bench Press', sets: [
          CompletedSet(weightKg: 60, reps: 10, completed: true),
        ]),
      ],
    );
    await WorkoutRoutineStore.saveHistory(workout);

    final restored = await WorkoutRoutineStore.loadWorkoutProgress(
        workout.routineId, startedAt);
    expect(restored?.id, workout.id);
    expect(restored?.setsDone, 1);
    await WorkoutRoutineStore.saveHistory(restored!);
    expect(await WorkoutRoutineStore.loadHistory(), hasLength(1));
    expect(
        await WorkoutRoutineStore.loadWorkoutProgress(
            workout.routineId, startedAt.add(const Duration(days: 1))),
        isNull);
  });

  testWidgets('saved routine exercise opens its set editor and persists edits',
      (tester) async {
    configurePhone(tester);
    final routine = WorkoutRoutine(
      id: 'editable-routine',
      name: 'Editable routine',
      category: 'Custom',
      createdAt: DateTime(2026, 8, 12),
      exercises: const [
        RoutineExercise(name: 'Bench Press', setCount: 3),
      ],
    );
    await WorkoutRoutineStore.saveRoutine(routine);

    await tester.pumpWidget(phoneApp(RoutineDetailWidget(routine: routine)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bench Press'));
    await tester.pumpAndSettle();

    expect(find.text('Set targets'), findsOneWidget);
    await tester.enterText(
        find.byKey(const ValueKey('routine-set-weight-1')), '75');
    await tester.enterText(
        find.byKey(const ValueKey('routine-set-reps-1')), '6');
    await tester.tap(find.byKey(const ValueKey('save-routine-sets')));
    await tester.pumpAndSettle();

    final saved = (await WorkoutRoutineStore.loadRoutines())
        .singleWhere((item) => item.id == routine.id);
    expect(saved.exercises.single.setTargets.first.weightKg, 75);
    expect(saved.exercises.single.setTargets.first.reps, 6);
    expect(tester.takeException(), isNull);
  });

  testWidgets('active workout prefills each saved set target', (tester) async {
    configurePhone(tester);
    final routine = WorkoutRoutine(
      id: 'target-routine',
      name: 'Target routine',
      category: 'Custom',
      createdAt: DateTime(2026, 8, 11),
      exercises: const [
        RoutineExercise(
          name: 'Bench Press',
          setCount: 2,
          defaultWeightKg: 62.5,
          defaultReps: 8,
          setTargets: [
            RoutineSetTarget(weightKg: 62.5, reps: 8),
            RoutineSetTarget(weightKg: 60, reps: 10),
          ],
        ),
      ],
    );

    await tester.pumpWidget(phoneApp(ActiveWorkoutWidget(routine: routine)));
    await tester.pumpAndSettle();

    TextField field(String key) =>
        tester.widget<TextField>(find.byKey(ValueKey(key)));
    expect(field('active-set-weight-Bench Press-1').controller?.text, '62.5');
    expect(field('active-set-reps-Bench Press-1').controller?.text, '8');
    expect(field('active-set-weight-Bench Press-2').controller?.text, '60');
    expect(field('active-set-reps-Bench Press-2').controller?.text, '10');

    await tester.tap(find.byKey(const ValueKey('delete-set-Bench Press-2')));
    await tester.pump();
    expect(
        find.byKey(const ValueKey('delete-set-Bench Press-2')), findsNothing);
    expect(find.text('1 sets'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
