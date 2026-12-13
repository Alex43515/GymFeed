import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:gym_feed/ai_workout/nutrition_diary/meal_recipe.dart';
import 'package:gym_feed/ai_workout/nutrition_diary/planned_meal_detail_widget.dart';
import 'package:gym_feed/backend/supabase/repositories/meal_repository.dart';
import 'package:gym_feed/backend/supabase/repositories/starter_plan_repository.dart';

StarterPlannedMeal meal(String name, {int calories = 550}) =>
    StarterPlannedMeal(
      id: name,
      dayIndex: 0,
      mealType: 'Dinner',
      name: name,
      description: 'Simmer quinoa, stir in beans and spices; serve warm.',
      calories: calories,
      proteinG: 20,
      carbsG: 90,
      fatG: 10,
    );

Map<String, dynamic> recipe([String extra = '1 tsp olive oil']) => {
      'minutes': 20,
      'ingredients': ['80 g dry quinoa', extra],
      'steps': ['1. Simmer the quinoa for 15 minutes.', 'Stir in the beans.'],
    };

/// The meals listed in a request, as the AI sees them.
List<Map<String, dynamic>> asked(List<Map<String, dynamic>> messages) =>
    (jsonDecode((messages.last['content'] as String).split('\n')[1]) as List)
        .cast<Map<String, dynamic>>();

void main() {
  test('a month needs one recipe per dish, not one per day', () async {
    final batches = <int>[];
    final recipes = await generateMealRecipes([
      for (var day = 0; day < 28; day++)
        for (final dish in ['A', 'B', 'C']) meal('$dish${day % 5}'),
      meal('A0', calories: 800),
    ], 'peanuts', (messages, _) async {
      expect(messages.last['content'], contains('exclusions: peanuts'));
      final meals = asked(messages);
      batches.add(meals.length);
      return jsonEncode({
        'recipes': [
          for (final item in meals) {'id': item['id'], ...recipe()}
        ]
      });
    });
    expect(batches, [12, 4]);
    expect(recipes, hasLength(16));
    expect(recipes[mealRecipeKey('a0 ', 800)]!.steps.first,
        'Simmer the quinoa for 15 minutes.');
  });

  test('only missing and unsafe recipes are asked for once more', () async {
    final requests = <List<String>>[];
    final recipes = await generateMealRecipes(
        [meal('Bowl'), meal('Curry'), meal('Soup')], 'peanuts',
        (messages, _) async {
      final meals = asked(messages);
      requests.add([for (final item in meals) item['name'] as String]);
      return jsonEncode({
        'recipes': [
          for (final item in meals)
            if (item['name'] != 'Soup')
              {
                'id': item['id'],
                ...recipe(item['name'] == 'Curry' ? '1 tbsp peanut butter' : '')
              }
        ]
      });
    });
    expect(requests, [
      ['Bowl', 'Curry', 'Soup'],
      ['Curry', 'Soup']
    ]);
    expect(recipes.keys, [mealRecipeKey('Bowl', 550)]);
  });

  test('an unavailable provider leaves the plan without recipes', () async {
    expect(
        await generateMealRecipes(
            [meal('Bowl')], 'none', (_, __) => throw StateError('offline')),
        isEmpty);
  });

  test('every day with the same dish gets the recipe saved in the plan', () {
    final plan = StarterPlan.fromRow({
      'user_id': 'u',
      'status': 'ready',
      'period_start': '2026-12-13',
      'plan': {
        'meals': [
          for (var day = 0; day < 2; day++)
            {'id': 'm$day', 'day_index': day, 'name': 'Bowl', 'calories': 550}
        ],
        'meal_recipes': {mealRecipeKey('Bowl', 550): recipe()},
      },
    });
    expect(plan.meals.map((item) => item.recipe!.minutes), [20, 20]);
  });

  testWidgets('planned and logged meals show the saved recipe at once',
      (tester) async {
    tester.view.physicalSize = const Size(390, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final planned = meal('Bowl').withRecipe(MealRecipe.tryParse(recipe()));
    for (final page in <Widget>[
      PlannedMealDetailWidget(
          meal: planned, planDate: DateTime(2026, 12, 13), logged: false),
      LoggedMealDetailWidget(
          meal: MealScan({
        'id': 'log',
        'dish_name': 'Bowl',
        'description': planned.description,
        'gemini_parse': jsonEncode(
            {'starter_plan_meal_id': 'm1', 'recipe': planned.recipe!.toJson()}),
      })),
    ]) {
      await tester.pumpWidget(MaterialApp(home: page));
      await tester.pump();
      expect(find.text(planned.description), findsOneWidget);
      expect(find.text('80 g dry quinoa'), findsOneWidget);
      expect(find.text('Stir in the beans.'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    }
    expect(tester.takeException(), isNull);
  });
}
