import '/flutter_flow/app_localization.dart';
import 'package:flutter/material.dart';

import 'training_plan_models.dart';

// Same palette as the Train and routine screens.
const planBg = Color(0xFF0B0B0B);
const planCard = Color(0xFF141414);
const planBorder = Color(0xFF282828);
const planMuted = Color(0xFF8B8B8B);
const planGreen = Color(0xFF1FE276);
const planAmber = Color(0xFFFFB547);

String planRatingText(BuildContext context, TrainingPlan plan) {
  if (plan.ratingCount == 0 || plan.ratingAvg == null) {
    return context.uiText('No ratings yet');
  }
  final average = plan.ratingAvg!.toStringAsFixed(1);
  return plan.ratingCount == 1
      ? context.uiText('{0} · 1 rating', [average])
      : context.uiText('{0} · {1} ratings', [average, plan.ratingCount]);
}

String planLengthText(BuildContext context, TrainingPlan plan) =>
    plan.dayCount == 1
        ? context.uiText('1 day')
        : context.uiText('{0} days', [plan.dayCount]);

/// One thing from [TrainingPlan.submitProblems], in the language of the app.
String planProblemText(BuildContext context, String problem) {
  final one = RegExp(r'^a video for (.+)$').firstMatch(problem);
  if (one != null) return context.uiText('a video for {0}', [one[1]]);
  final many = RegExp(r'^videos for (\d+) exercises$').firstMatch(problem);
  if (many != null) return context.uiText('videos for {0} exercises', [many[1]]);
  return context.uiText(problem);
}

TextStyle planText({
  double size = 14,
  Color color = Colors.white,
  FontWeight weight = FontWeight.w400,
  double height = 1.3,
}) =>
    TextStyle(
      fontFamily: 'Poppins',
      fontSize: size,
      color: color,
      fontWeight: weight,
      height: height,
    );

const planMonths = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];
const planWeekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String planDateLabel(BuildContext context, DateTime date) =>
    MaterialLocalizations.of(context).formatMediumDate(date);

/// Caps text scaling like the other Train screens so layouts stay intact.
Widget planScaled(BuildContext context, Widget child) {
  final media = MediaQuery.of(context);
  return MediaQuery(
    data:
        media.copyWith(textScaler: media.textScaler.clamp(maxScaleFactor: 1.3)),
    child: child,
  );
}

Widget planTopBar(
  BuildContext context, {
  required String title,
  String? subtitle,
  Widget? action,
  IconData icon = Icons.arrow_back_ios_new_rounded,
}) =>
    SizedBox(
      height: 62,
      child: Row(
        children: [
          IconButton(
            tooltip: context.uiText('Back'),
            onPressed: () => Navigator.maybePop(context),
            icon: Icon(icon, color: Colors.white, size: 20),
          ),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(context.uiText(title),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: planText(size: 16, weight: FontWeight.w700)),
                if (subtitle != null)
                  Text(context.uiText(subtitle), style: planText(size: 10, color: planMuted)),
              ],
            ),
          ),
          SizedBox(width: 96, child: action),
        ],
      ),
    );

Widget planChip(String label, {Color color = planMuted, Color? background}) =>
    Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: background ?? const Color(0xFF1B1B1B),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: planBorder),
      ),
      child: Builder(
        builder: (context) => Text(context.uiText(label),
            style: planText(size: 10, color: color, weight: FontWeight.w600)),
      ),
    );

Color planStatusColor(String status) => switch (status) {
      'published' => planGreen,
      'in_review' => planAmber,
      'rejected' => const Color(0xFFFF6B6B),
      _ => planMuted,
    };

InputDecoration planInput(String hint) => InputDecoration(
      hintText: hint,
      hintStyle: planText(size: 13, color: planMuted),
      filled: true,
      fillColor: planCard,
      contentPadding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(15),
        borderSide: const BorderSide(color: planBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(15),
        borderSide: const BorderSide(color: planBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(15),
        borderSide: const BorderSide(color: planGreen),
      ),
    );

Widget _daysBadge(BuildContext context, TrainingPlan plan) => Container(
      color: const Color(0xFF123821),
      alignment: Alignment.center,
      child: Text(context.uiText('{0}\nDAYS', [plan.dayCount]),
          textAlign: TextAlign.center,
          style: planText(
              size: 11,
              color: planGreen,
              weight: FontWeight.w800,
              height: 1.1)),
    );

class TrainingPlanCard extends StatelessWidget {
  const TrainingPlanCard({
    super.key,
    required this.plan,
    required this.onTap,
    this.showStatus = false,
  });

  final TrainingPlan plan;
  final VoidCallback onTap;
  final bool showStatus;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 11),
      child: Material(
        color: planCard,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          key: ValueKey('training-plan-card-${plan.id}'),
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: planBorder),
            ),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: SizedBox(
                    width: 64,
                    height: 64,
                    child: plan.coverUrl.isNotEmpty
                        ? Image.network(plan.coverUrl,
                            fit: BoxFit.cover,
                            errorBuilder: (context, error, stack) =>
                                _daysBadge(context, plan))
                        : _daysBadge(context, plan),
                  ),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(plan.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: planText(size: 14, weight: FontWeight.w700)),
                      const SizedBox(height: 2),
                      Text(
                          showStatus
                              ? '${context.uiText(plan.goalLabel)} · '
                                  '${context.uiText(plan.levelLabel)}'
                              : context.uiText('by {0}',
                                  [plan.seller?.label ?? 'GymFeed athlete']),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: planText(size: 11, color: planMuted)),
                      const SizedBox(height: 7),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          if (plan.isFeatured && !showStatus)
                            planChip(context.uiText('Featured'),
                                color: planBg, background: planAmber),
                          if (showStatus)
                            planChip(context.uiText(plan.statusLabel),
                                color: planStatusColor(plan.status))
                          else
                            planChip(context.uiText(plan.goalLabel)),
                          planChip(planLengthText(context, plan)),
                          planChip(context.uiText(plan.priceLabel),
                              color: planGreen),
                          if (plan.ratingCount > 0 && plan.ratingAvg != null)
                            planChip(
                                '★ ${plan.ratingAvg!.toStringAsFixed(1)} (${plan.ratingCount})',
                                color: planAmber),
                          if (plan.enrollmentCount > 0)
                            planChip(context.uiText(
                                '{0} following', [plan.enrollmentCount])),
                        ],
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded, color: planMuted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
