import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '/custom_code/widgets/create_ui.dart';
import '/flutter_flow/app_localization.dart';
import '/flutter_flow/flutter_flow_theme.dart';

/// Every card is drawn this wide and then made larger or smaller as a whole,
/// so it looks the same on every phone.
const double kStickerWidth = 260;

const _gold = Color(0xFFE8B33A);

/// The answers a poll has so far.
@immutable
class PollResult {
  const PollResult({this.votes = const [], this.mine});

  final List<int> votes;

  /// The answer of the person who is looking.
  final int? mine;

  int get total => votes.fold(0, (sum, count) => sum + count);
  int percent(int answer) => total == 0 || answer >= votes.length
      ? 0
      : (votes[answer] * 100 / total).round();

  @override
  bool operator ==(Object other) =>
      other is PollResult &&
      other.mine == mine &&
      listEquals(other.votes, votes);

  @override
  int get hashCode => Object.hash(mine, Object.hashAll(votes));
}

/// What a question or a slider has so far.
@immutable
class StickerNumbers {
  const StickerNumbers({
    this.total = 0,
    this.average,
    this.mine,
    this.own = false,
  });

  /// How many people moved the slider, or how many answers a question has.
  /// Someone else's question only counts the answers of this person.
  final int total;

  /// Between 0 and 1.
  final double? average;
  final double? mine;

  /// Whether this person placed the sticker.
  final bool own;

  @override
  bool operator ==(Object other) =>
      other is StickerNumbers &&
      other.total == total &&
      other.average == average &&
      other.mine == mine &&
      other.own == own;

  @override
  int get hashCode => Object.hash(total, average, mine, own);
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

/// A place or a person: one row that opens it.
class LinkSticker extends StatelessWidget {
  const LinkSticker({
    super.key,
    required this.icon,
    required this.title,
    this.about = '',
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String about;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final accent = FlutterFlowTheme.of(context).primary;
    return Semantics(
      button: onTap != null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: _Card(
          child: Row(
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
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: _style(
                        context,
                        size: 15.5,
                        weight: FontWeight.w600,
                      ),
                    ),
                    if (about.isNotEmpty)
                      Text(
                        about,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _style(
                          context,
                          size: 11.5,
                          color: const Color(0xFFB4B4B4),
                        ),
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

/// How long until something starts. Counts by itself while it is seen.
class CountdownSticker extends StatefulWidget {
  const CountdownSticker({
    super.key,
    required this.title,
    required this.at,
    this.now = DateTime.now,
  });

  final String title;
  final DateTime? at;
  final DateTime Function() now;

  @override
  State<CountdownSticker> createState() => _CountdownStickerState();
}

class _CountdownStickerState extends State<CountdownSticker> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final left = widget.at?.difference(widget.now()) ?? Duration.zero;
    final over = left <= Duration.zero;
    String two(int value) => '$value'.padLeft(2, '0');
    final parts = [
      if (left.inDays > 0) ('${left.inDays}', 'days'),
      (two(left.inHours % 24), 'hours'),
      (two(left.inMinutes % 60), 'min'),
      if (left.inDays == 0) (two(left.inSeconds % 60), 'sec'),
    ];
    return _Card(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.title,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: _style(context, size: 16, weight: FontWeight.w600),
          ),
          const SizedBox(height: 12),
          if (over)
            Text(
              context.uiText('It has started!'),
              textAlign: TextAlign.center,
              style: _style(
                context,
                size: 18,
                color: FlutterFlowTheme.of(context).primary,
                weight: FontWeight.w600,
              ),
            )
          else
            Row(
              children: [
                for (final (i, (value, name)) in parts.indexed) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF2C2C2C),
                        borderRadius: BorderRadius.circular(kCreateFieldRadius),
                      ),
                      child: Column(
                        children: [
                          Text(
                            value,
                            style: _style(
                              context,
                              size: 24,
                              weight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            context.uiText(name),
                            style: _style(
                              context,
                              size: 11,
                              color: const Color(0xFFB4B4B4),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
        ],
      ),
    );
  }
}

/// The line under a question, a slider or a poll.
class _Line extends StatelessWidget {
  const _Line(this.text, {super.key, this.onTap});

  final String text;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: _style(
          context,
          size: onTap == null ? 11.5 : 12.5,
          color: onTap == null ? const Color(0xFFB4B4B4) : null,
          weight: onTap == null ? FontWeight.normal : FontWeight.w500,
        ),
      ),
    ),
  );
}

String _answers(BuildContext context, int count) =>
    context.uiText(count == 1 ? '1 answer' : '{0} answers', [count]);

/// A question that people answer in their own words.
class QuestionSticker extends StatelessWidget {
  const QuestionSticker({
    super.key,
    required this.question,
    this.numbers,
    this.onTap,
  });

  final String question;
  final StickerNumbers? numbers;

  /// Writes an answer, or opens the answers for the author.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final numbers = this.numbers ?? const StickerNumbers();
    final sent = !numbers.own && numbers.total > 0;
    return Semantics(
      button: onTap != null,
      child: GestureDetector(
        key: const Key('question-open'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: _Card(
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
              Container(
                height: 44,
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: const Color(0xFF2C2C2C),
                  borderRadius: BorderRadius.circular(kCreateFieldRadius),
                ),
                child: _Fitted(
                  child: Row(
                    children: [
                      if (sent) ...[
                        Icon(
                          Icons.check_rounded,
                          size: 17,
                          color: FlutterFlowTheme.of(context).primary,
                        ),
                        const SizedBox(width: 6),
                      ],
                      Text(
                        numbers.own
                            ? numbers.total == 0
                                  ? context.uiText('No answers yet')
                                  : _answers(context, numbers.total)
                            : context.uiText(
                                sent ? 'Answer sent' : 'Write an answer',
                              ),
                        style: _style(
                          context,
                          size: 14,
                          color: numbers.own || sent
                              ? null
                              : const Color(0xFFB4B4B4),
                          weight: FontWeight.w500,
                        ),
                      ),
                    ],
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

/// An emoji that people pull as far as they feel.
class SliderSticker extends StatefulWidget {
  const SliderSticker({
    super.key,
    required this.question,
    required this.emoji,
    this.numbers,
    this.waiting = 0,
    this.onHold,
    this.onSlide,
    this.onShow,
  });

  final String question;
  final String emoji;

  /// Null until the person answers: the average would influence them.
  final StickerNumbers? numbers;

  /// How many answers the author can look at with [onShow].
  final int waiting;

  /// True while a finger moves the emoji.
  final ValueChanged<bool>? onHold;

  /// Sends the place. The emoji goes back when this fails.
  final Future<void> Function(double value)? onSlide;
  final VoidCallback? onShow;

  @override
  State<SliderSticker> createState() => _SliderStickerState();
}

class _SliderStickerState extends State<SliderSticker> {
  static const _thumb = 38.0;

  /// Where the finger is, and then the place that is being sent.
  double? _moving;
  bool _sending = false;

  void _move(Offset place, double width) => setState(
    () =>
        _moving = ((place.dx - _thumb / 2) / (width - _thumb)).clamp(0.0, 1.0),
  );

  void _cancel() {
    widget.onHold?.call(false);
    setState(() => _moving = null);
  }

  Future<void> _send() async {
    final value = _moving;
    if (value == null) return;
    _sending = true;
    try {
      await widget.onSlide!(value);
    } finally {
      _sending = false;
      widget.onHold?.call(false);
      if (mounted) setState(() => _moving = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = FlutterFlowTheme.of(context);
    final numbers = widget.numbers, average = numbers?.average;
    return _Card(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.question,
            textAlign: TextAlign.center,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: _style(context, size: 16, weight: FontWeight.w600),
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, box) {
              final width = box.maxWidth, room = width - _thumb;
              final value = _moving ?? numbers?.mine ?? 0;
              final free = widget.onSlide != null && !_sending;
              return Semantics(
                slider: true,
                value: '${(value * 100).round()}%',
                child: GestureDetector(
                  key: const Key('slider-track'),
                  behavior: HitTestBehavior.opaque,
                  onTapUp: free
                      ? (details) {
                          _move(details.localPosition, width);
                          _send();
                        }
                      : null,
                  onHorizontalDragStart: free
                      ? (details) {
                          widget.onHold?.call(true);
                          _move(details.localPosition, width);
                        }
                      : null,
                  onHorizontalDragUpdate: free
                      ? (details) => _move(details.localPosition, width)
                      : null,
                  onHorizontalDragEnd: free ? (_) => _send() : null,
                  onHorizontalDragCancel: free
                      ? () {
                          if (_moving != null) _cancel();
                        }
                      : null,
                  child: SizedBox(
                    height: 46,
                    child: Stack(
                      alignment: AlignmentDirectional.centerStart,
                      children: [
                        Container(
                          height: 12,
                          decoration: BoxDecoration(
                            color: const Color(0xFF2C2C2C),
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                        Container(
                          height: 12,
                          width: value * room + _thumb / 2,
                          decoration: BoxDecoration(
                            color: theme.primary,
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                        if (average != null)
                          Positioned(
                            key: const Key('slider-average'),
                            left: average * room + _thumb / 2 - 2,
                            child: Container(
                              width: 4,
                              height: 24,
                              decoration: BoxDecoration(
                                color: theme.tertiary,
                                borderRadius: BorderRadius.circular(2),
                                border: Border.all(
                                  color: const Color(0xFF151515),
                                  width: .5,
                                ),
                              ),
                            ),
                          ),
                        Positioned(
                          left: value * room,
                          child: SizedBox.square(
                            dimension: _thumb,
                            child: FittedBox(
                              child: Text(
                                widget.emoji,
                                style: const TextStyle(fontSize: 30),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
          if (average != null)
            _Line(
              '${context.uiText('Average {0}%', [(average * 100).round()])}'
              ' · ${_answers(context, numbers!.total)}',
            )
          else if (widget.waiting > 0 && widget.onShow != null)
            _Line(
              '${_answers(context, widget.waiting)}'
              ' · ${context.uiText('Show results')}',
              key: const Key('slider-show'),
              onTap: widget.onShow,
            ),
        ],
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
