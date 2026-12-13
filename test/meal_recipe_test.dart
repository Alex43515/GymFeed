import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:gym_feed/ai_workout/nutrition_diary/meal_recipe.dart';
import 'package:gym_feed/ai_workout/nutrition_diary/planned_meal_detail_widget.dart';
import 'package:gym_feed/backend/supabase/repositories/starter_plan_repository.dart';

const meal = StarterPlannedMeal(
  id: 'm1',
  dayIndex: 0,
  mealType: 'Dinner',
  name: 'Quinoa and black beans',
  description: 'Cooked quinoa, black beans, spices; serve warm.',
  calories: 550,
  proteinG: 20,
  carbsG: 90,
  fatG: 10,
);

String recipe({String extra = '1 tsp olive oil'}) => jsonEncode({
      'minutes': 20,
      'ingredients': ['80 g dry quinoa', extra],
      'steps': ['1. Simmer the quinoa for 15 minutes.', 'Stir in the beans.'],
    });

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  MealRecipeService service(List<String> answers, List<String> prompts,
          {String allergies = 'peanuts'}) =>
      MealRecipeService(
        foodAllergies: () async => allergies,
        aiCall: (messages, _) async {
          prompts.add(messages.last['content'] as String);
          return answers[prompts.length - 1];
        },
      );

  test('a recipe is written once and then read from the phone', () async {
    final prompts = <String>[];
    final recipes = service([recipe()], prompts);
    expect((await recipes.load(meal))!.steps.first,
        'Simmer the quinoa for 15 minutes.');
    expect((await recipes.load(meal))!.minutes, 20);
    expect(prompts.single, contains('Food allergies or exclusions: peanuts'));
  });

  test('a recipe with an allergen is never shown or saved', () async {
    final prompts = <String>[];
    final unsafe = recipe(extra: '1 tbsp peanut butter');
    expect(await service([unsafe, unsafe], prompts).load(meal), isNull);
    expect(prompts, hasLength(2));
    final retried = await service([unsafe, recipe()], []).load(meal);
    expect(retried!.ingredients.last, '1 tsp olive oil');
  });

  test('a changed allergy asks for a new recipe', () async {
    await service([recipe()], []).load(meal);
    final prompts = <String>[];
    await service([recipe()], prompts, allergies: 'milk').load(meal);
    expect(prompts, hasLength(1));
  });

  testWidgets('details keep the short text, then show the full recipe',
      (tester) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var fail = true;
    final recipes = MealRecipeService(
      foodAllergies: () async => 'none',
      aiCall: (_, __) async => fail ? throw StateError('offline') : recipe(),
    );
    await tester.pumpWidget(MaterialApp(
      home: PlannedMealDetailWidget(
          meal: meal,
          planDate: DateTime(2026, 10, 13),
          logged: false,
          recipeService: recipes),
    ));
    await tester.pumpAndSettle();
    expect(find.text(meal.description), findsOneWidget);
    fail = false;
    await tester.tap(find.byKey(const ValueKey('retry-meal-recipe')));
    await tester.pumpAndSettle();
    expect(find.text('80 g dry quinoa'), findsOneWidget);
    expect(find.text('Stir in the beans.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
