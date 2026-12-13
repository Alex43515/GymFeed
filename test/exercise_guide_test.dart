import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:gym_feed/ai_workout/starter_plan/starter_plan_service.dart';
import 'package:gym_feed/backend/supabase/repositories/starter_plan_repository.dart';
import 'package:gym_feed/workout/guides/exercise_guide.dart';
import 'package:gym_feed/workout/guides/exercise_guide_service.dart';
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

  test('a failed batch is asked for once more and costs only itself', () async {
    final requested = <List<String>>[];
    final names = [for (var i = 0; i < 25; i++) 'Exercise $i', 'exercise 0'];
    final guides = await generateExerciseGuides(names, (messages, _) {
      final content = messages.last['content'] as String;
      final batch = (jsonDecode(content.split('\n')[1]) as List).cast<String>();
      requested.add(batch);
      if (batch.length < 20) throw StateError('provider down');
      return Future.value(answer(batch));
    });
    expect(requested.map((batch) => batch.length), [20, 5, 5]);
    expect(guides, hasLength(20));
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

  testWidgets('only AI workouts offer the guides saved with the plan',
      (tester) async {
    await ExerciseGuideStore.saveAll(
        {'Goblet Squat': ExerciseGuide.tryParse(rawGuide('Goblet Squat'))!});
    final button = find.byKey(const ValueKey('exercise-guide-Goblet Squat'));
    await phone(tester,
        ActiveWorkoutWidget(routine: routine('routine-1', ['Goblet Squat'])));
    expect(button, findsNothing);
    await tester.pumpWidget(const SizedBox());

    await phone(
        tester,
        ActiveWorkoutWidget(
            routine: routine('coach-1', ['Goblet Squat', 'No guide'])));
    expect(find.byKey(const ValueKey('exercise-guide-No guide')), findsNothing);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('How to do it'), findsOneWidget);
    expect(find.text('Sit down slowly.'), findsOneWidget);
    expect(find.text('Knees falling inward.'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('routine details offer a guide for every AI exercise',
      (tester) async {
    await ExerciseGuideStore.saveAll({
      for (final name in ['Dumbbell Romanian Deadlift', 'Goblet Squat'])
        name: ExerciseGuide.tryParse(rawGuide(name))!
    });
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
