import 'package:flutter/material.dart';

import '/custom_code/widgets/create_ui.dart';
import '/flutter_flow/app_localization.dart';
import '/flutter_flow/flutter_flow_theme.dart';

/// Every card is drawn this wide and then made larger or smaller as a whole,
/// so it looks the same on every phone.
const double kStickerWidth = 260;

const _gold = Color(0xFFE8B33A);

/// The answers a poll has so far.
class PollResult {
  const PollResult({this.votes = const [], this.mine});

  final List<int> votes;

  /// The answer of the person who is looking.
  final int? mine;

  int get total => votes.fold(0, (sum, count) => sum + count);
  int percent(int answer) => total == 0 || answer >= votes.length
      ? 0
      : (votes[answer] * 100 / total).round();
}

class PollSticker extends StatelessWidget {
  const PollSticker({
    super.key,
    required this.question,
    required this.answers,
    this.result,
    this.chosen,
    this.waiting = 0,
    this.onVote,
    this.onShow,
  });

  final String question;
  final List<String> answers;

  /// Null until the person votes: numbers would influence the answer.
  final PollResult? result;

  /// An answer that was just pressed and is being sent.
  final int? chosen;

  /// How many votes the author can look at with [onShow] without voting.
  final int waiting;
  final ValueChanged<int>? onVote;
  final VoidCallback? onShow;

  @override
  Widget build(BuildContext context) {
    final result = this.result;
    return _Card(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            question,
            textAlign: TextAlign.center,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: _style(context, size: 16, weight: FontWeight.w600),
          ),
          const SizedBox(height: 12),
          for (final (i, answer) in answers.indexed) ...[
            if (i > 0) const SizedBox(height: 8),
            _answer(context, i, answer, result),
          ],
          if (result != null) ...[
            const SizedBox(height: 10),
            Text(
              context.uiText(result.total == 1 ? '1 vote' : '{0} votes', [
                result.total,
              ]),
              textAlign: TextAlign.center,
              style: _style(
                context,
                size: 11.5,
                color: const Color(0xFFB4B4B4),
              ),
            ),
          ] else if (waiting > 0 && onShow != null)
            GestureDetector(
              key: const Key('poll-show'),
              behavior: HitTestBehavior.opaque,
              onTap: onShow,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
                child: Text(
                  '${context.uiText(waiting == 1 ? '1 vote' : '{0} votes', [waiting])}'
                  ' · ${context.uiText('Show results')}',
                  textAlign: TextAlign.center,
                  style: _style(context, size: 12.5, weight: FontWeight.w500),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _answer(
    BuildContext context,
    int index,
    String answer,
    PollResult? result,
  ) {
    final mine = result?.mine == index;
    final color = mine ? kCreateOnAccent : null;
    final weight = mine ? FontWeight.w600 : FontWeight.w500;
    return Semantics(
      button: onVote != null,
      selected: mine,
      child: GestureDetector(
        key: Key('poll-answer-$index'),
        behavior: HitTestBehavior.opaque,
        onTap: onVote == null ? null : () => onVote!(index),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(kCreateFieldRadius),
          child: SizedBox(
            height: 44,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(
                  color: mine
                      ? FlutterFlowTheme.of(
                          context,
                        ).primary.withValues(alpha: 0.45)
                      : const Color(0xFF2C2C2C),
                ),
                // Always there, so that it grows when the numbers appear.
                AnimatedFractionallySizedBox(
                  duration: const Duration(milliseconds: 350),
                  curve: Curves.easeOut,
                  alignment: AlignmentDirectional.centerStart,
                  widthFactor: (result?.percent(index) ?? 0) / 100,
                  child: ColoredBox(
                    color: mine
                        ? FlutterFlowTheme.of(context).primary
                        : const Color(0xFF474747),
                  ),
                ),
                if (chosen == index)
                  DecoratedBox(
                    key: const Key('poll-chosen'),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(kCreateFieldRadius),
                      border: Border.all(
                        color: FlutterFlowTheme.of(context).primary,
                        width: 2,
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Text(
                          answer,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: result == null
                              ? TextAlign.center
                              : TextAlign.start,
                          style: _style(
                            context,
                            size: 14,
                            color: mine && result!.percent(index) < 40
                                ? null
                                : color,
                            weight: weight,
                          ),
                        ),
                      ),
                      if (result != null)
                        Text(
                          '${result.percent(index)}%',
                          style: _style(
                            context,
                            size: 14,
                            color: mine && result.percent(index) < 90
                                ? null
                                : color,
                            weight: FontWeight.w600,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A finished workout, a meal or a record: an icon, a name and its numbers.
class FactSticker extends StatelessWidget {
  const FactSticker.workout({
    super.key,
    required this.title,
    required this.facts,
    this.action = 'View workout',
    this.onTap,
  }) : label = 'Workout',
       icon = Icons.fitness_center_rounded,
       gold = false;

  const FactSticker.meal({
    super.key,
    required this.title,
    required this.facts,
    this.action = 'View meal',
    this.onTap,
  }) : label = 'Meal',
       icon = Icons.restaurant_rounded,
       gold = false;

  const FactSticker.record({
    super.key,
    required this.title,
    required this.facts,
    this.onTap,
  }) : label = 'New record',
       icon = Icons.emoji_events_rounded,
       action = null,
       gold = true;

  final String label;
  final IconData icon;
  final String title;

  /// Up to three numbers, each with what it means.
  final List<(String, String)> facts;
  final String? action;
  final bool gold;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final accent = gold ? _gold : FlutterFlowTheme.of(context).primary;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: _Card(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, color: accent, size: 21),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.uiText(label),
                        style: _style(
                          context,
                          size: 11.5,
                          color: gold ? _gold : const Color(0xFFB4B4B4),
                          weight: gold ? FontWeight.w600 : FontWeight.normal,
                        ),
                      ),
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: _style(
                          context,
                          size: 15.5,
                          weight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                for (final (value, meaning) in facts)
                  Expanded(
                    child: Column(
                      children: [
                        _Fitted(
                          child: Text(
                            value,
                            style: _style(
                              context,
                              size: 18,
                              weight: FontWeight.w600,
                            ),
                          ),
                        ),
                        _Fitted(
                          child: Text(
                            context.uiText(meaning),
                            style: _style(
                              context,
                              size: 11,
                              color: const Color(0xFFB4B4B4),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            if (action != null) ...[
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    context.uiText(action!),
                    style: _style(context, size: 12.5, weight: FontWeight.w500),
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 17,
                    color: FlutterFlowTheme.of(context).tertiary,
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Keeps a long number away from the one beside it.
class _Fitted extends StatelessWidget {
  const _Fitted({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 5),
    child: FittedBox(fit: BoxFit.scaleDown, child: child),
  );
}

class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    width: kStickerWidth,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: const Color(0xF0151515),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: const Color(0x1FFFFFFF)),
    ),
    child: child,
  );
}

TextStyle _style(
  BuildContext context, {
  required double size,
  Color? color,
  FontWeight weight = FontWeight.normal,
}) {
  final theme = FlutterFlowTheme.of(context);
  return theme.bodyMedium.override(
    fontFamily: 'Poppins',
    color: color ?? theme.tertiary,
    fontSize: size,
    letterSpacing: 0,
    fontWeight: weight,
  );
}
