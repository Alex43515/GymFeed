import '/flutter_flow/app_localization.dart';
import 'package:flutter/material.dart';

import '/backend/supabase/repositories/meal_repository.dart';
import '/backend/supabase/repositories/starter_plan_repository.dart';
import '/flutter_flow/flutter_flow_util.dart';
import 'meal_recipe.dart';

const _detailBg = Color(0xFF090909);
const _detailSurface = Color(0xFF151515);
const _detailBorder = Color(0xFF292929);
const _detailMuted = Color(0xFF8A8A8A);
const _detailGreen = Color(0xFF1FE276);
const _detailProtein = Color(0xFF2BE782);
const _detailCarbs = Color(0xFF4B9DFF);
const _detailFat = Color(0xFFFFBE4D);

TextStyle _detailText({
  double size = 14,
  Color color = Colors.white,
  FontWeight weight = FontWeight.w400,
  double height = 1.35,
}) =>
    TextStyle(
      fontFamily: 'Poppins',
      fontSize: size,
      color: color,
      fontWeight: weight,
      height: height,
    );

class PlannedMealDetailWidget extends StatelessWidget {
  const PlannedMealDetailWidget({
    super.key,
    required this.meal,
    required this.planDate,
    required this.logged,
  });

  final StarterPlannedMeal meal;
  final DateTime planDate;
  final bool logged;

  @override
  Widget build(BuildContext context) {
    final preparation = meal.description.trim().isEmpty
        ? context.uiText('Use the ingredients and portions from your personalized meal plan. '
            'Prepare them using your preferred safe cooking method.')
        : meal.description.trim();
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(
        textScaler: media.textScaler.clamp(maxScaleFactor: 1.25),
      ),
      child: Scaffold(
        backgroundColor: _detailBg,
        body: SafeArea(
          child: Column(
            children: [
              _Header(onBack: () => Navigator.of(context).pop(false)),
              Expanded(
                child: SingleChildScrollView(
                  key: const ValueKey('planned-meal-detail-scroll'),
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: const Color(0xFF101C15),
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: const Color(0xFF155B34)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 52,
                              height: 52,
                              decoration: BoxDecoration(
                                color: const Color(0xFF123821),
                                borderRadius: BorderRadius.circular(15),
                              ),
                              child: const Icon(
                                Icons.restaurant_menu_rounded,
                                color: _detailGreen,
                                size: 25,
                              ),
                            ),
                            const SizedBox(height: 16),
                            Text(
                              meal.name,
                              key: const ValueKey('planned-meal-detail-name'),
                              style: _detailText(
                                size: 23,
                                weight: FontWeight.w700,
                                height: 1.15,
                              ),
                            ),
                            const SizedBox(height: 7),
                            Text(
                              '${context.uiText(meal.mealType)} · ${context.uiDate('EEEE, MMMM d', planDate)}',
                              style: _detailText(size: 11, color: _detailMuted),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              context.uiText('Personalized AI meal plan'),
                              style: _detailText(
                                size: 10,
                                color: _detailGreen,
                                weight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                      Text(context.uiText('Nutrition'),
                          style:
                              _detailText(size: 17, weight: FontWeight.w700)),
                      const SizedBox(height: 11),
                      Row(
                        children: [
                          Expanded(
                            child: _NutritionTile(
                              label: 'Calories',
                              value: '${meal.calories}',
                              unit: 'kcal',
                              color: _detailGreen,
                            ),
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: _NutritionTile(
                              label: 'Protein',
                              value: '${meal.proteinG}',
                              unit: 'g',
                              color: _detailProtein,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 9),
                      Row(
                        children: [
                          Expanded(
                            child: _NutritionTile(
                              label: 'Carbs',
                              value: '${meal.carbsG}',
                              unit: 'g',
                              color: _detailCarbs,
                            ),
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: _NutritionTile(
                              label: 'Fat',
                              value: '${meal.fatG}',
                              unit: 'g',
                              color: _detailFat,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      _InformationCard(
                        icon: Icons.menu_book_rounded,
                        title: 'How to prepare',
                        child: _Preparation(
                          summary: preparation,
                          recipe: meal.recipe,
                        ),
                      ),
                      const SizedBox(height: 12),
                      _InformationCard(
                        icon: Icons.info_outline_rounded,
                        title: context.uiText('Plan information'),
                        child: Column(
                          children: [
                            _InfoRow(label: 'Meal', value: context.uiText(meal.mealType)),
                            const SizedBox(height: 9),
                            _InfoRow(
                              label: context.uiText('Plan day'),
                              value: context.uiText('{0} of 28', [meal.dayIndex + 1]),
                            ),
                            const SizedBox(height: 9),
                            _InfoRow(
                              label: 'Date',
                              value: context.uiDate('MMM d, yyyy', planDate),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
                decoration: const BoxDecoration(
                  color: _detailBg,
                  border: Border(top: BorderSide(color: _detailBorder)),
                ),
                child: SizedBox(
                  height: 54,
                  width: double.infinity,
                  child: FilledButton.icon(
                    key: const ValueKey('log-planned-meal-from-detail'),
                    onPressed:
                        logged ? null : () => Navigator.of(context).pop(true),
                    style: FilledButton.styleFrom(
                      backgroundColor: _detailGreen,
                      disabledBackgroundColor: const Color(0xFF242424),
                      foregroundColor: _detailBg,
                      disabledForegroundColor: _detailMuted,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                      ),
                    ),
                    icon: Icon(
                      logged
                          ? Icons.check_circle_rounded
                          : Icons.add_circle_outline_rounded,
                      size: 19,
                    ),
                    label: Text(
                      logged
                          ? context.uiText('Already logged')
                          : context.uiText('Log this meal'),
                      style: _detailText(
                        size: 14,
                        color: logged ? _detailMuted : _detailBg,
                        weight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Everything saved with a meal in the diary: amounts, macros and, when it
/// came from a plan, how to make it. Pops `true` to ask for its removal.
class LoggedMealDetailWidget extends StatelessWidget {
  const LoggedMealDetailWidget({super.key, required this.meal});

  final MealScan meal;

  Widget _macro(BuildContext context, String label, double grams,
      int caloriesPerGram, Color color) {
    final calories = grams * caloriesPerGram;
    final share =
        meal.calories <= 0 ? 0.0 : (calories / meal.calories).clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(context.uiText(label),
                    style: _detailText(size: 13, weight: FontWeight.w600)),
              ),
              Text('${calories.round()} kcal',
                  style: _detailText(size: 11, color: _detailMuted)),
              const SizedBox(width: 10),
              Text('${grams.round()} g',
                  style: _detailText(size: 16, weight: FontWeight.w700)),
            ],
          ),
          const SizedBox(height: 7),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: share,
              minHeight: 7,
              backgroundColor: const Color(0xFF242424),
              valueColor: AlwaysStoppedAnimation(color),
            ),
          ),
          const SizedBox(height: 5),
          Text(context.uiText('{0}% of calories', [(share * 100).round()]),
              style: _detailText(size: 10, color: _detailMuted)),
        ],
      ),
    );
  }

  Widget _ingredients(BuildContext context, List<MealIngredient> items) =>
      _InformationCard(
        icon: Icons.restaurant_rounded,
        title: 'Ingredients',
        child: Column(
          children: [
            for (final (index, item) in items.indexed)
              Padding(
                padding: EdgeInsets.only(top: index == 0 ? 0 : 11),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(item.name,
                          style: _detailText(
                              size: 13, color: const Color(0xFFD8D8D8))),
                    ),
                    if (item.grams > 0) ...[
                      const SizedBox(width: 12),
                      Text('${item.grams} g',
                          style:
                              _detailText(size: 13, weight: FontWeight.w700)),
                    ],
                  ],
                ),
              ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final eatenAt = meal.scannedAt;
    final ingredients = meal.ingredients;
    final description = meal.description.trim();
    final confidence = meal.confidencePercent;
    final name =
        meal.foodName.isEmpty ? context.uiText('Scanned meal') : meal.foodName;
    return MediaQuery(
      data: media.copyWith(
        textScaler: media.textScaler.clamp(maxScaleFactor: 1.25),
      ),
      child: Scaffold(
        backgroundColor: _detailBg,
        body: SafeArea(
          child: Column(
            children: [
              _Header(onBack: () => Navigator.of(context).pop(false)),
              Expanded(
                child: ListView(
                  key: const ValueKey('logged-meal-detail-scroll'),
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
                  children: [
                    if (meal.photoUrl case final photo?)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 18),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(22),
                          child: Image.network(
                            photo,
                            height: 220,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) =>
                                const SizedBox.shrink(),
                          ),
                        ),
                      ),
                    Text(name,
                        key: const ValueKey('logged-meal-detail-name'),
                        style: _detailText(
                            size: 23, weight: FontWeight.w700, height: 1.2)),
                    const SizedBox(height: 6),
                    Text(
                      [
                        context.uiText(meal.mealType),
                        if (eatenAt != null)
                          DateFormat('EEEE, MMMM d · HH:mm').format(eatenAt),
                      ].join(' · '),
                      style: _detailText(size: 11, color: _detailMuted),
                    ),
                    const SizedBox(height: 18),
                    _InformationCard(
                      icon: Icons.pie_chart_outline_rounded,
                      title: 'Calories & macros',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              Text('${meal.calories.round()}',
                                  style: _detailText(
                                      size: 36,
                                      color: _detailGreen,
                                      weight: FontWeight.w700,
                                      height: 1.1)),
                              const SizedBox(width: 6),
                              Text('kcal',
                                  style: _detailText(
                                      size: 13, color: _detailMuted)),
                              const Spacer(),
                              if (meal.portionSize.isNotEmpty)
                                Text(meal.portionSize,
                                    style: _detailText(
                                        size: 14, weight: FontWeight.w600)),
                            ],
                          ),
                          _macro(context, 'Protein', meal.proteinG, 4,
                              _detailProtein),
                          _macro(
                              context, 'Carbs', meal.carbsG, 4, _detailCarbs),
                          _macro(context, 'Fat', meal.fatG, 9, _detailFat),
                        ],
                      ),
                    ),
                    if (meal.starterPlanMealId.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      _InformationCard(
                        icon: Icons.menu_book_rounded,
                        title: 'How to prepare',
                        child: _Preparation(
                          summary: description.isEmpty ? name : description,
                          recipe: meal.recipe,
                        ),
                      ),
                    ] else if (ingredients.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      _ingredients(context, ingredients),
                    ] else if (description.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      _InformationCard(
                        icon: Icons.restaurant_rounded,
                        title: 'Ingredients',
                        child: Text(description,
                            style: _detailText(
                                size: 13,
                                color: const Color(0xFFD8D8D8),
                                height: 1.5)),
                      ),
                    ],
                    if (confidence != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                            context.uiText('AI estimate · {0}%', [confidence]),
                            style: _detailText(size: 11, color: _detailMuted)),
                      ),
                    const SizedBox(height: 14),
                    TextButton.icon(
                      key: const ValueKey('remove-logged-meal'),
                      onPressed: () => Navigator.of(context).pop(true),
                      icon: const Icon(Icons.delete_outline_rounded,
                          color: Color(0xFFF07474), size: 19),
                      label: Text(context.uiText('Remove meal'),
                          style: _detailText(
                              size: 13,
                              color: const Color(0xFFF07474),
                              weight: FontWeight.w600)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The plan's one-line description, then the recipe saved with the plan.
class _Preparation extends StatelessWidget {
  const _Preparation({required this.summary, required this.recipe});

  final String summary;
  final MealRecipe? recipe;

  Widget _heading(BuildContext context, String text) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 9),
        child: Text(context.uiText(text),
            style: _detailText(size: 13, weight: FontWeight.w700)),
      );

  Widget _line(String marker, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 9),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 22,
              child: Text(marker,
                  style: _detailText(
                      size: 13,
                      color: _detailGreen,
                      weight: FontWeight.w700,
                      height: 1.5)),
            ),
            Expanded(
              child: Text(text,
                  style: _detailText(
                      size: 13, color: const Color(0xFFD8D8D8), height: 1.5)),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final recipe = this.recipe;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          summary,
          key: const ValueKey('planned-meal-preparation'),
          style: _detailText(
            size: 13,
            color: const Color(0xFFD8D8D8),
            height: 1.55,
          ),
        ),
        if (recipe != null) ...[
          if (recipe.minutes > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(context.uiText('About {0} min', [recipe.minutes]),
                  style: _detailText(size: 11, color: _detailMuted)),
            ),
          _heading(context, 'Ingredients for one serving'),
          for (final ingredient in recipe.ingredients) _line('•', ingredient),
          _heading(context, 'Preparation steps'),
          for (final (index, step) in recipe.steps.indexed)
            _line('${index + 1}', step),
          const SizedBox(height: 4),
          Text(
              context.uiText(
                  'Written by AI. Check every ingredient if you have an allergy.'),
              style: _detailText(size: 10, color: _detailMuted)),
        ],
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 58,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: IconButton(
                key: const ValueKey('planned-meal-detail-back'),
                onPressed: onBack,
                icon: const Icon(
                  Icons.arrow_back_ios_new_rounded,
                  color: Colors.white,
                  size: 21,
                ),
              ),
            ),
            Text(context.uiText('Meal details'),
                style: _detailText(size: 17, weight: FontWeight.w700)),
          ],
        ),
      );
}

class _NutritionTile extends StatelessWidget {
  const _NutritionTile({
    required this.label,
    required this.value,
    required this.unit,
    required this.color,
  });

  final String label;
  final String value;
  final String unit;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: _detailSurface,
          borderRadius: BorderRadius.circular(17),
          border: Border.all(color: _detailBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(context.uiText(label),
                style: _detailText(size: 10, color: _detailMuted)),
            const SizedBox(height: 5),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(value,
                    style: _detailText(
                        size: 22, color: color, weight: FontWeight.w700)),
                const SizedBox(width: 3),
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text(unit,
                      style: _detailText(size: 9, color: _detailMuted)),
                ),
              ],
            ),
          ],
        ),
      );
}

class _InformationCard extends StatelessWidget {
  const _InformationCard({
    required this.icon,
    required this.title,
    required this.child,
  });

  final IconData icon;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(17),
        decoration: BoxDecoration(
          color: _detailSurface,
          borderRadius: BorderRadius.circular(19),
          border: Border.all(color: _detailBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: _detailGreen, size: 19),
                const SizedBox(width: 9),
                Text(context.uiText(title),
                    style: _detailText(size: 14, weight: FontWeight.w700)),
              ],
            ),
            const SizedBox(height: 13),
            child,
          ],
        ),
      );
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Expanded(
              child: Text(context.uiText(label),
                  style: _detailText(size: 11, color: _detailMuted))),
          Text(value,
              textAlign: TextAlign.right,
              style: _detailText(size: 11, weight: FontWeight.w600)),
        ],
      );
}
