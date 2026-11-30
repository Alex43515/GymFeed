import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:gym_feed/ai_workout/coach_tools/coach_food_scanner_experience.dart';
import 'package:gym_feed/ai_workout/premium/ai_usage_gate.dart';
import 'package:gym_feed/backend/supabase/repositories/coach_vision_repository.dart';

Map<String, dynamic> _meal(List<Map<String, dynamic>> ingredients,
        {double calories = 600}) =>
    {
      'name': 'Chicken and rice',
      'portion_size': '380 g',
      'total_weight_g': 380.0,
      'calories': calories,
      'protein_g': 40.0,
      'carbs_g': 60.0,
      'fat_g': 15.0,
      'confidence': .8,
      'ingredients': ingredients,
    };

class _FakeVision extends CoachVisionRepository {
  _FakeVision()
      : super(
          openAiVision: (_, __) async => null,
          geminiVision: (_, __, ___) async => null,
        );

  String? typed;
  List<Map<String, dynamic>>? recalculatedWith;

  @override
  Future<CoachVisionResult> analyzeFoodText(String description) async {
    typed = description;
    return CoachVisionResult(
      data: _meal([
        {'name': 'Chicken', 'grams': 150.0},
        {'name': 'Rice', 'grams': 100.0},
        {'name': 'Salad', 'grams': 80.0},
      ]),
      provider: 'openai',
      model: 'test',
    );
  }

  @override
  Future<CoachVisionResult> recalculateFood({
    required String mealName,
    required List<Map<String, dynamic>> ingredients,
  }) async {
    recalculatedWith = [for (final i in ingredients) Map.of(i)];
    return CoachVisionResult(
      data: _meal(recalculatedWith!, calories: 812),
      provider: 'openai',
      model: 'test',
    );
  }
}

List<String> _ingredientNames(WidgetTester tester) => tester
    .widgetList<EditableText>(find.descendant(
      of: find.byWidgetPredicate((widget) =>
          widget is TextFormField &&
          (widget.key as ValueKey<String>?)
                  ?.value
                  .startsWith('scan-ingredient-name-') ==
              true),
      matching: find.byType(EditableText),
    ))
    .map((field) => field.controller.text)
    .toList();

void main() {
  testWidgets(
      'typed meal is estimated, removing a row removes that row, and '
      'recalculate uses one AI request with the edited grams', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    final vision = _FakeVision();
    var claims = 0;
    await tester.pumpWidget(MaterialApp(
      home: CoachFoodScannerExperience(
        visionRepository: vision,
        useGate: () async {
          claims++;
          return const AiUseDecision(AiUseResult.premium, counted: true);
        },
        refundUse: () async {},
      ),
    ));

    await tester.tap(find.byKey(const ValueKey('type-meal-button')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('typed-meal-input')),
        '150 g chicken, rice and a salad');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('typed-meal-submit')));
    await tester.pumpAndSettle();

    expect(vision.typed, '150 g chicken, rice and a salad');
    expect(claims, 1);
    expect(_ingredientNames(tester), ['Chicken', 'Rice', 'Salad']);

    // Remove the middle row: Rice must disappear, not the last row.
    final removeRice = find.byWidgetPredicate((widget) =>
        widget is IconButton &&
        (widget.key as ValueKey<String>?)
                ?.value
                .startsWith('remove-scan-ingredient-') ==
            true);
    await tester.tap(removeRice.at(1));
    await tester.pumpAndSettle();
    expect(_ingredientNames(tester), ['Chicken', 'Salad']);

    // Correct the chicken amount and recalculate.
    final chickenGrams = find.byWidgetPredicate((widget) =>
        widget is TextFormField &&
        (widget.key as ValueKey<String>?)
                ?.value
                .startsWith('scan-ingredient-grams-') ==
            true);
    await tester.enterText(chickenGrams.first, '250');
    final recalculate = find.byKey(const ValueKey('recalculate-scan'));
    await tester.ensureVisible(recalculate);
    await tester.tap(recalculate);
    await tester.pumpAndSettle();

    expect(claims, 2);
    expect(vision.recalculatedWith, [
      {'name': 'Chicken', 'grams': 250.0},
      {'name': 'Salad', 'grams': 80.0},
    ]);
    expect(find.text('812'), findsOneWidget);
  });

  test('recalculate keeps the user grams and fills missing ones', () async {
    late String prompt;
    final repository = CoachVisionRepository(
      openAiText: (value) async {
        prompt = value;
        return '''
        {"name":"Rice bowl","total_weight_g":330,"calories":700,
        "protein_g":45,"carbs_g":80,"fat_g":12,"confidence":0.9,
        "ingredients":[{"name":"Rice","grams":200},
        {"name":"Chicken","grams":130},{"name":"Olive oil","grams":10}]}
        ''';
      },
      geminiText: (_) async => null,
    );

    final result = await repository.recalculateFood(
      mealName: 'My bowl',
      ingredients: [
        {'name': 'Rice', 'grams': 200.0},
        {'name': 'Chicken', 'grams': 0.0},
        {'name': '', 'grams': 50.0},
      ],
    );

    expect(prompt, contains('- Rice: 200 g'));
    expect(prompt, contains('- Chicken: amount not given'));
    expect(result.data['name'], 'My bowl');
    expect(result.data['calories'], 700);
    expect(result.data['ingredients'], [
      {'name': 'Rice', 'grams': 200.0},
      {'name': 'Chicken', 'grams': 130.0},
    ]);
    expect(result.data['total_weight_g'], 330);
  });

  test('typed meal falls back to Gemini when OpenAI fails', () async {
    final repository = CoachVisionRepository(
      openAiText: (_) async => throw Exception('down'),
      geminiText: (prompt) async {
        expect(prompt, contains('Meal description: 2 eggs and toast'));
        expect(
            prompt, contains('application output language is English (en-US)'));
        return '{"name":"Eggs and toast","total_weight_g":180,'
            '"calories":320,"protein_g":16,"carbs_g":25,"fat_g":15,'
            '"confidence":0.7,"ingredients":[{"name":"Eggs","grams":110},'
            '{"name":"Toast","grams":70}]}';
      },
    );

    final result = await repository.analyzeFoodText('2 eggs and toast');

    expect(result.provider, 'gemini');
    expect(result.data['calories'], 320);
    expect(result.data['ingredients'], hasLength(2));
  });

  test(
      'non-English meal input retains English output instructions on both providers',
      () async {
    final prompts = <String>[];
    final repo = CoachVisionRepository(
      openAiText: (prompt) async {
        prompts.add(prompt);
        throw Exception('unavailable');
      },
      geminiText: (prompt) async {
        prompts.add(prompt);
        return '{"name":"Chicken and rice","total_weight_g":350,'
            '"calories":500,"protein_g":40,"carbs_g":50,"fat_g":10,'
            '"confidence":0.8,"ingredients":[{"name":"Chicken","grams":150},'
            '{"name":"Rice","grams":200}]}';
      },
    );
    final result =
        await repo.analyzeFoodText('150 g de pollo con 200 g de arroz');
    expect(prompts.length, 2);
    for (final prompt in prompts) {
      expect(
          prompt, contains('application output language is English (en-US)'));
      expect(prompt, contains('150 g de pollo con 200 g de arroz'));
      expect(prompt, isNot(contains("names in\nthe user's language")));
    }
    expect(result.data['name'], 'Chicken and rice');
    expect(result.data['ingredients'], [
      {'name': 'Chicken', 'grams': 150.0},
      {'name': 'Rice', 'grams': 200.0},
    ]);
  });
}
