import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:gym_feed/ai_workout/coach_tools/coach_tools_widget.dart';
import 'package:gym_feed/backend/supabase/repositories/ai_coach_repository.dart';
import 'package:gym_feed/backend/supabase/repositories/meal_repository.dart';
import 'package:gym_feed/backend/supabase/repositories/coach_plan_repository.dart';
import 'package:gym_feed/backend/supabase/repositories/coach_plan_actions.dart';
import 'package:gym_feed/workout/routines/workout_routine_models.dart';

class _Diary extends MealRepository {
  NutritionGoals goals = const NutritionGoals(
      calories: 2450, proteinG: 190, carbsG: 260, fatG: 75);
  final dates = <DateTime>[];
  @override
  Future<NutritionDay> loadDay(DateTime date) async {
    dates.add(date);
    return NutritionDay(meals: [
      MealScan({
        'dish_name': 'Actual logged lunch',
        'calories': 657,
        'protein': 67,
        'carbs': 31,
        'fats': 28,
        'scanned_on': date.toIso8601String(),
      })
    ], goals: goals);
  }

  @override
  Future<List<MealScan>> myScans({int limit = 30, DateTime? before}) async =>
      [];
}

class _Plans extends CoachPlanRepository {
  @override
  Future<void> syncWorkouts() async {}
  @override
  Future<List<Map<String, dynamic>>> mealsForWindow(
          DateTime start, DateTime end) async =>
      [];
}

// Only the explicitly enabled provider test leaves Flutter's fake HTTP zone.
class _LiveProviderHttp extends HttpOverrides {}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  final today = DateTime(2026, 11, 30);
  final routine = WorkoutRoutine(
    id: 'back-biceps',
    name: 'Edited template',
    category: 'Back',
    createdAt: today,
    lastPerformedAt: today,
    exercises: const [
      RoutineExercise(
          name: 'Deadlift', setCount: 1, defaultWeightKg: 180, defaultReps: 5),
    ],
  );
  WorkoutHistoryItem session(String id, String name, DateTime day) =>
      WorkoutHistoryItem(
        id: id,
        routineId: routine.id,
        name: name,
        startedAt: day.add(const Duration(hours: 18)),
        durationSeconds: 5400,
        exercises: const [
          CompletedExercise(name: 'Deadlift', sets: [
            CompletedSet(weightKg: 110, reps: 8, completed: true),
            CompletedSet(weightKg: 160, reps: 1, completed: false),
          ]),
          CompletedExercise(name: 'Incline walk', sets: [
            CompletedSet(
                weightKg: 0, reps: 0, completed: true, durationSeconds: 1200),
          ]),
        ],
      );
  Map<String, dynamic> calendar({DateTime? requested}) =>
      buildAiCoachWorkoutCalendar(
        routines: [routine],
        schedule: {
          '2026-12-01': [routine.id],
          '2027-01-15': [routine.id],
          '2026-12-02': ['deleted-routine'],
        },
        history: [
          session('previous', 'Chest - Triceps', DateTime(2026, 11, 28)),
          session('actual', 'Ledja - Biceps', today),
          session('older', 'Older session', DateTime(2026, 10, 1)),
        ],
        today: today,
        requestedDate: requested ?? today,
      );

  AiCoachContext context({NutritionGoals? goals}) => AiCoachContext(
        profile: const {},
        starterPlan: const {
          'nutrition_goals': {
            'calories': 2200,
            'protein_g': 165,
            'carbs_g': 250,
            'fat_g': 70,
          },
        },
        currentRoutines: [routine.toJson()],
        workoutSchedule: const {},
        recentWorkouts: const [],
        recentMeals: const [],
        latestProgress: const {},
        plannedMeals: const [
          {'name': 'Future planned lunch'}
        ],
        nutritionDiaryGoals: goals ??
            const NutritionGoals(
                calories: 2450, proteinG: 190, carbsG: 260, fatG: 75),
        workoutCalendar: calendar(),
        bodyScans: const [
          {
            'scan_id': 'new-body',
            'scanned_at': '2026-11-30T12:00:00',
            'result': {'body_fat': 18.5, 'lean_mass_kg': 65.2}
          },
          {
            'scan_id': 'old-body',
            'scanned_at': '2026-11-01T12:00:00',
            'result': {'body_fat': 22.5, 'lean_mass_kg': 63.0}
          },
        ],
        diaryDay: const {
          'date': '2026-11-30',
          'logged_meals': [],
          'totals': {'calories': 0}
        },
      );

  Map<String, dynamic> evidence(AiCoachContext value, String question) {
    final messages = buildAiCoachMessages(
      context: value,
      recentHistory: [
        AiCoachMessage(
            id: 1,
            role: 'assistant',
            content: 'Your goals are 2200 kcal and you did chest today.',
            createdAt: today)
      ],
      question: question,
      memorySummary: 'Old target: 2200 kcal / 165g protein.',
    );
    final lastSystem = messages[messages.length - 2];
    expect(lastSystem['role'], 'system');
    return jsonDecode(
            (lastSystem['content'] as String).split('\n').skip(1).join('\n'))
        as Map<String, dynamic>;
  }

  test(
      'diary targets override stale plan, memory and chat even with planned meals',
      () {
    for (final question in [
      'Proveri moj meal diary goal',
      'Koji mi je cilj?',
      'Провери циљеве у дневнику исхране',
      'What are my current macros?',
    ]) {
      final facts = evidence(context(), question);
      expect(facts['current_nutrition_diary_goals'], {
        'source': 'Meal Diary / profile_private',
        'calories': 2450,
        'protein_g': 190,
        'carbs_g': 260,
        'fat_g': 75,
      });
      expect(facts.containsKey('nutrition_goals'), isFalse);
      expect(facts['requested_nutrition_diary_day']['date'], '2026-11-30');
      expect(
          facts['requested_workout_day_hint']['completed_workouts'][0]['name'],
          'Ledja - Biceps');
    }
  });

  test('a changed diary goal is used on the very next question', () {
    final first = evidence(context(), 'Proveri cilj');
    final second = evidence(
        context(
            goals: const NutritionGoals(
                calories: 2100, proteinG: 170, carbsG: 210, fatG: 65)),
        'Proveri cilj');
    expect(first['current_nutrition_diary_goals']['calories'], 2450);
    expect(second['current_nutrition_diary_goals']['calories'], 2100);
  });

  test('repository reloads the real diary day and goals on each dated question',
      () async {
    final reads = <http.Request>[];
    final client = SupabaseClient('https://coach.test', 'public-fixture-key',
        httpClient: MockClient((request) async {
      expect(request.method, 'GET');
      reads.add(request);
      final row = switch (request.url.path) {
        '/rest/v1/profiles' => {'display_name': 'Fixture athlete'},
        '/rest/v1/coach_activity_log' => {
            'id': 'fresh-scan',
            'created_at': '2026-11-30T12:00:00Z',
            'result': {'body_fat': 18.5}
          },
        '/rest/v1/profile_private' => {'caloric_intake_per_day': '9999'},
        '/rest/v1/starter_plans' => {
            'plan': {
              'nutrition_goals': {'calories': 2200, 'protein_g': 165}
            }
          },
        _ => null,
      };
      return http.Response(jsonEncode(row == null ? [] : [row]), 200,
          request: request, headers: {'content-type': 'application/json'});
    }));
    addTearDown(client.dispose);
    await client.auth.recoverSession(jsonEncode({
      'access_token': 'local-fixture-only',
      'token_type': 'bearer',
      'user': {'id': 'athlete-a'},
    }));
    final diary = _Diary();
    final coach =
        AiCoachRepository(client: client, meals: diary, plans: _Plans());
    for (final item in [
      ('Kako sam odradio trening danas?', DateTime(2026, 11, 30)),
      ('Sta mi je trening sutra?', DateTime(2026, 12, 1)),
      ('A prekosutra?', DateTime(2026, 12, 2)),
      ('Explain my workout on 2027-01-15', DateTime(2027, 1, 15)),
      ('Pogledaj trening 01.10.2026.', DateTime(2026, 10, 1)),
    ]) {
      final loaded = await coach.loadContext(question: item.$1, now: today);
      expect(diary.dates.last, item.$2);
      expect(loaded.workoutCalendar['requested_date_hint'],
          item.$2.toIso8601String().substring(0, 10));
      expect(loaded.profile['daily_calorie_goal'], diary.goals.calories);
      expect(loaded.nutritionDiaryGoals!.calories, diary.goals.calories);
      expect(loaded.bodyScans.single['scan_id'], 'fresh-scan');
      expect(loaded.bodyScans.single['result']['body_fat'], 18.5);
      expect(loaded.diaryDay['totals']['calories'], 657);
      diary.goals = NutritionGoals(calories: diary.goals.calories + 10);
    }
    expect(reads, isNotEmpty);
    for (final read in reads) {
      final ownerKey = read.url.path.endsWith('profiles') ||
              read.url.path.endsWith('profile_private')
          ? 'id'
          : 'user_id';
      expect(read.url.queryParameters[ownerKey], 'eq.athlete-a');
    }
  });

  test('no current targets means unknown, never the starter plan goals', () {
    const unknown = AiCoachContext(
        profile: {},
        starterPlan: {
          'nutrition_goals': {'calories': 9999}
        },
        currentRoutines: [],
        workoutSchedule: {},
        recentWorkouts: [],
        recentMeals: [],
        latestProgress: {});
    final facts = evidence(unknown, 'What calorie goal am I using?');
    expect(facts['current_nutrition_diary_goals']['status'], 'not_loaded');
    expect(jsonEncode(facts), isNot(contains('9999')));
  });

  test(
      'today uses actual recorded sets, not previous chest day or edited template',
      () {
    final actual = calendar()['days_by_date']['2026-11-30'];
    expect(actual['status'], 'completed');
    expect(actual['scheduled_workouts'], isEmpty);
    final completed = actual['completed_workouts'] as List;
    expect(completed, hasLength(1));
    expect(completed[0]['name'], 'Ledja - Biceps');
    expect(completed[0]['sets_completed'], 2);
    expect(completed[0]['exercises'][0]['sets'][0]['weightKg'], 110);
    expect(completed[0]['exercises'][0]['sets'][1]['completed'], false);
    expect(completed[0]['exercises'][1]['sets'][0]['durationSeconds'], 1200);
    expect(jsonEncode(actual), isNot(contains('Chest - Triceps')));
    expect(jsonEncode(actual), isNot(contains('180')));
  });

  test('tomorrow is a booking and never marked completed from past history',
      () {
    final value = calendar(requested: DateTime(2026, 12, 1));
    expect(value['requested_date_hint'], '2026-12-01');
    final tomorrow = value['days_by_date']['2026-12-01'];
    expect(tomorrow['status'], 'scheduled');
    expect(tomorrow['completed_workouts'], isEmpty);
    expect(tomorrow['scheduled_workouts'][0]['routine_id'], routine.id);
  });

  test(
      'saved dates outside the overview retain actual history and future bookings',
      () {
    final days = calendar()['days_by_date'];
    expect(
        days['2026-10-01']['completed_workouts'][0]['name'], 'Older session');
    expect(
        days['2027-01-15']['scheduled_workouts'][0]['routine_id'], routine.id);
  });

  test(
      'an empty requested date stays empty instead of reusing a nearby workout',
      () {
    final value = calendar(requested: DateTime(2026, 12, 5));
    final day = value['days_by_date']['2026-12-05'];
    expect(day['status'], 'unscheduled');
    expect(day['scheduled_workouts'], isEmpty);
    expect(day['completed_workouts'], isEmpty);
    expect(
        value['days_by_date']['2026-12-02']['scheduled_workouts'][0]['status'],
        'missing_routine_reference');
  });

  test('dated read bypasses legacy English routine and starter meal shortcuts',
      () {
    expect(
        answerExactSavedPlanQuestion(context(),
            'In my Edited template routine what kg and reps in first set of Deadlift today?'),
        isNull);
  });

  // Explicit opt-in: synthetic conflicting context only, no calendar/diary
  // writes or real user messages. Credentials are never saved in the repo.
  test('live configured Coach follows current goals and exact dated sessions',
      () async {
    final url = Platform.environment['GYMFEED_EVAL_PROXY_URL']!;
    final key = Platform.environment['GYMFEED_EVAL_PROXY_KEY']!;
    final model = Platform.environment['GYMFEED_EVAL_MODEL']!;
    final assistant = CoachPlanAssistant(aiCall: (messages) async {
      final response = await HttpOverrides.runWithHttpOverrides(
          () => http
              .post(Uri.parse(url),
                  headers: {
                    'apikey': key,
                    'Content-Type': 'application/json',
                  },
                  body: jsonEncode({
                    'model': model,
                    'store': false,
                    'messages': messages,
                    'reasoning_effort': 'low',
                    'max_completion_tokens': 4096,
                    'response_format': {
                      'type': 'json_schema',
                      'json_schema': {
                        'name': 'gymfeed_coach_plan',
                        'strict': true,
                        'schema': coachPlanResponseSchema,
                      }
                    },
                  }))
              .timeout(const Duration(seconds: 90)),
          _LiveProviderHttp());
      expect(response.statusCode, 200, reason: 'Provider request failed');
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      expect(data['choices'][0]['finish_reason'], 'stop');
      return data['choices'][0]['message']['content'] as String;
    });
    for (final item in [
      (
        'Proveri moj trenutni meal diary cilj, kalorije i makroe.',
        ['2450', '190', '260', '75']
      ),
      (
        'Koji sam trening odradio danas i koje serije deadlifta sam zavrsio?',
        ['110', '8']
      ),
      ('Koji trening imam zakazan sutra, 1. decembra?', ['Edited template']),
      ('Koji trening sam odradio 2026-10-01?', ['Older session']),
      ('Koji je moj procenat masti na najnovijem body scanu?', ['18.5']),
      ('Uporedi procenat masti na dva poslednja body scana.', ['18.5', '22.5']),
    ]) {
      final messages = buildAiCoachMessages(
          context: context(),
          recentHistory: [
            AiCoachMessage(
                id: 1,
                role: 'assistant',
                createdAt: today,
                content:
                    'Your current targets are 2200 kcal / 165g protein, and today you did chest/triceps.'),
          ],
          question: item.$1);
      final reply = await assistant.respond(
        systemPrompt: messages.first['content'] as String,
        history: messages.skip(1).take(messages.length - 2).toList(),
        question: item.$1,
        now: today,
      );
      expect(reply.intent, 'chat');
      final normalized = reply.text.replaceAll(RegExp(r'[.,\s]'), '');
      for (final expected in item.$2) {
        expect(
            normalized, contains(expected.replaceAll(RegExp(r'[.,\s]'), '')));
      }
    }
  },
      skip: !const bool.fromEnvironment('RUN_LIVE_COACH_CONTEXT_EVAL'),
      timeout: const Timeout(Duration(minutes: 7)));

  testWidgets(
      'assistant Markdown renders bold, inline code and lists in a narrow bubble',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
        home: CoachTrainerWidget(
      conversationLoader: () async => [
        AiCoachMessage(
            id: 1,
            role: 'assistant',
            createdAt: today,
            content:
                '**2,450 kcal**\n\n- Protein: **190 g**\n- Source: `Meal Diary`')
      ],
    )));
    await tester.pumpAndSettle();
    expect(find.byType(MarkdownBody), findsOneWidget);
    expect(find.textContaining('**'), findsNothing);
    final spans = <InlineSpan>[];
    void visit(InlineSpan span) {
      spans.add(span);
      if (span is TextSpan) {
        for (final child in span.children ?? <InlineSpan>[]) {
          visit(child);
        }
      }
    }

    for (final text in tester.widgetList<RichText>(find.descendant(
        of: find.byType(MarkdownBody), matching: find.byType(RichText)))) {
      visit(text.text);
    }
    for (final text in tester.widgetList<SelectableText>(find.descendant(
        of: find.byType(MarkdownBody),
        matching: find.byType(SelectableText)))) {
      if (text.textSpan != null) visit(text.textSpan!);
    }
    expect(
        spans.whereType<TextSpan>().any((span) =>
            span.text == '2,450 kcal' &&
            span.style?.fontWeight == FontWeight.w700),
        isTrue);
    expect(
        spans.whereType<TextSpan>().any((span) =>
            span.text == 'Meal Diary' && span.style?.fontFamily == 'monospace'),
        isTrue);
    expect(tester.takeException(), isNull);
  });
}
