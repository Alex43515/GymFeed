import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:gym_feed/ai_workout/starter_plan/starter_plan_service.dart';
import 'package:gym_feed/backend/supabase/repositories/starter_plan_repository.dart';
import 'package:gym_feed/workout/guides/exercise_guide.dart';
import 'package:gym_feed/workout/guides/exercise_guide_service.dart';
import 'package:gym_feed/workout/guides/exercise_guide_sheet.dart';
import 'package:gym_feed/workout/routines/workout_routine_flow.dart';
import 'package:gym_feed/workout/routines/workout_routine_models.dart';
import 'package:gym_feed/workout/routines/workout_routine_store.dart';

Map<String, dynamic> rawGuide(String name) => {
      'name': name,
      'muscles': ['Quads', 'Glutes'],
      'steps': ['1. Stand tall.', 'Sit down slowly.', 'Stand back up.'],
      'mistakes': ['Knees falling inward.'],
    };

String answer(Iterable<String> names) =>
    jsonEncode({'guides': names.map(rawGuide).toList()});

WorkoutRoutine routine(String id, List<String> names) => WorkoutRoutine(
      id: id,
      name: 'Leg day',
      category: 'Legs',
      createdAt: DateTime(2026, 12, 13),
      exercises: [
        for (final name in names) RoutineExercise(name: name, setCount: 1)
      ],
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> phone(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: home));
    await tester.pumpAndSettle();
  }

  test('an answer is cleaned and limited to the requested exercises', () {
    final guides = parseExerciseGuides(
        '```json\n${jsonEncode({
              'guides': [
                rawGuide('goblet  squat'),
                rawGuide('Something else'),
                {
                  'name': 'Plank',
                  'steps': ['Only one step.']
                },
              ]
            })}\n```',
        ['Goblet Squat', 'Plank']);
    expect(guides.keys, ['goblet squat']);
    expect(guides.values.single.steps.first, 'Stand tall.');
  });

  test('each exercise is requested once and a failed batch costs only itself',
      () async {
    final requested = <List<String>>[];
    final names = [for (var i = 0; i < 25; i++) 'Exercise $i', 'exercise 0'];
    final guides = await ExerciseGuideService.generate(names, (messages, _) {
      final content = messages.last['content'] as String;
      final batch = (jsonDecode(content.split('\n')[1]) as List).cast<String>();
      requested.add(batch);
      if (batch.length < 20) throw StateError('provider down');
      return Future.value(answer(batch));
    });
    expect(requested.map((batch) => batch.length), [20, 5]);
    expect(guides, hasLength(20));
  });

  test('only missing guides are requested and they stay on the device',
      () async {
    var calls = 0;
    final service = ExerciseGuideService(aiCall: (messages, _) async {
      calls++;
      return answer(['Squat', 'Lunge']);
    });
    await service.ensure(['Squat', 'Lunge']);
    final again = await service.ensure(['SQUAT ', 'lunge']);
    expect(calls, 1);
    expect(again.keys, containsAll(['squat', 'lunge']));
  });

  test('starter plan guides reach the device and not the routine itself',
      () async {
    Map<String, dynamic> row(Map<String, dynamic> extra) => {
          'user_id': 'user-1',
          'status': 'ready',
          'period_start': '2026-12-13',
          'generated_at': '2026-12-13T10:00:00Z',
          'plan': {
            'workouts': [
              {
                'id': 'w0',
                'day_index': 0,
                'name': 'Legs',
                'exercises': [
                  {
                    'name': 'Goblet Squat',
                    'sets': [
                      {'weight_kg': 10, 'reps': 12}
                    ]
                  }
                ]
              }
            ],
            ...extra,
          },
        };
    // Plans made before this feature have no guides and still import.
    expect(StarterPlan.fromRow(row({})).exerciseGuides, isEmpty);

    await StarterPlanService().syncWorkoutPlan(StarterPlan.fromRow(row({
      'exercise_guides': {'goblet squat': rawGuide('Goblet Squat')}
    })));
    expect(await ExerciseGuideStore.loadAll(), contains('goblet squat'));
    final saved = (await WorkoutRoutineStore.loadRoutines())
        .singleWhere((item) => item.name == 'Legs');
    expect(isAiWorkout(saved), isTrue);
    expect(jsonEncode(saved.toJson()), isNot(contains('Sit down slowly')));
  });

  testWidgets('sheet recovers from a failed request', (tester) async {
    var fail = true;
    final service = ExerciseGuideService(aiCall: (messages, _) async {
      if (fail) throw StateError('offline');
      return answer(['Squat']);
    });
    await phone(
        tester,
        Scaffold(
            body: ExerciseGuideSheet(exerciseName: 'Squat', service: service)));
    expect(
        find.text('Instructions are not available right now.'), findsOneWidget);
    fail = false;
    await tester.tap(find.byKey(const ValueKey('retry-exercise-guide')));
    await tester.pumpAndSettle();
    expect(find.text('Sit down slowly.'), findsOneWidget);
    expect(find.text('Knees falling inward.'), findsOneWidget);
  });

  testWidgets('a saved guide opens without waiting for the others',
      (tester) async {
    await ExerciseGuideStore.saveAll(
        {'Squat': ExerciseGuide.tryParse(rawGuide('Squat'))!});
    var calls = 0;
    await phone(
        tester,
        Scaffold(
            body: ExerciseGuideSheet(
          exerciseName: 'Squat',
          workoutExercises: const ['Squat', 'Lunge'],
          service: ExerciseGuideService(aiCall: (_, __) async {
            calls++;
            return null;
          }),
        )));
    expect(find.text('Sit down slowly.'), findsOneWidget);
    expect(calls, 0);
  });

  testWidgets('a custom exercise has no button, an AI exercise opens its guide',
      (tester) async {
    await ExerciseGuideStore.saveAll(
        {'Goblet Squat': ExerciseGuide.tryParse(rawGuide('Goblet Squat'))!});
    await phone(
        tester,
        ActiveWorkoutWidget(
            routine: routine('routine-1', ['Goblet Squat', 'My own move'])));
    expect(
        find.byKey(const ValueKey('exercise-guide-My own move')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('exercise-guide-Goblet Squat')));
    await tester.pumpAndSettle();
    expect(find.text('How to do it'), findsOneWidget);
    expect(find.text('Quads · Glutes'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('routine details offer a guide for every AI exercise',
      (tester) async {
    await phone(
        tester,
        RoutineDetailWidget(
            routine: routine('ai-2026-12-13-w0',
                ['Dumbbell Romanian Deadlift', 'Goblet Squat'])));
    expect(
        find.byKey(const ValueKey('detail-guide-Dumbbell Romanian Deadlift')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('detail-guide-Goblet Squat')),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
