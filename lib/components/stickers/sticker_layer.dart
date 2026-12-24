import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '/backend/supabase/repositories/sticker_repository.dart';
import '/custom_code/widgets/create_ui.dart';
import '/flutter_flow/app_localization.dart';
import '/flutter_flow/flutter_flow_theme.dart';
import '/workout/progress/exercise_progress.dart' show ExerciseRecordKind;
import '/workout/routines/workout_routine_store.dart';
import '/workout/routines/workout_units.dart';
import 'sticker_answers.dart';
import 'sticker_cards.dart';

/// The buttons of a video lie there.
const kVideoStickerInsets = EdgeInsets.only(bottom: 58);

/// Where a photo or video lies inside [frame]. It reaches outside the frame
/// when [fit] is cover.
Rect mediaRect(Size frame, double? ratio, BoxFit fit) {
  if (ratio == null || !ratio.isFinite || ratio <= 0 || frame.isEmpty) {
    return Offset.zero & frame;
  }
  final wide = ratio > frame.width / frame.height;
  final byWidth = fit == BoxFit.cover ? !wide : wide;
  final size = byWidth
      ? Size(frame.width, frame.width / ratio)
      : Size(frame.height * ratio, frame.height);
  return Alignment.center.inscribe(size, Offset.zero & frame);
}

/// The middle of a sticker, moved so that all of it stays inside [room].
Offset stickerCenter(MediaSticker sticker, Size size, Rect media, Rect room) {
  final cos = math.cos(sticker.rotation).abs();
  final sin = math.sin(sticker.rotation).abs();
  final half = Offset(
    (size.width * cos + size.height * sin) / 2,
    (size.width * sin + size.height * cos) / 2,
  );
  double keep(double value, double half, double from, double to) =>
      to - from <= half * 2
      ? (from + to) / 2
      : value.clamp(from + half, to - half);
  return Offset(
    keep(media.left + sticker.x * media.width, half.dx, room.left, room.right),
    keep(media.top + sticker.y * media.height, half.dy, room.top, room.bottom),
  );
}

/// One sticker at its place. Used while placing and while looking, so both
/// look the same.
class PlacedSticker extends StatelessWidget {
  const PlacedSticker({
    super.key,
    required this.sticker,
    required this.ratio,
    required this.fit,
    this.insets = EdgeInsets.zero,
    required this.child,
  });

  final MediaSticker sticker;
  final double? ratio;
  final BoxFit fit;

  /// Room for buttons that lie above the photo or video.
  final EdgeInsets insets;
  final Widget child;

  @override
  Widget build(BuildContext context) => CustomSingleChildLayout(
    delegate: _Place(sticker, ratio, fit, insets),
    child: Transform.rotate(
      angle: sticker.rotation,
      child: FittedBox(
        child: SizedBox(
          width: kStickerWidth,
          // The whole card grows with the photo; its text alone may not.
          child: MediaQuery.withNoTextScaling(child: child),
        ),
      ),
    ),
  );
}

class _Place extends SingleChildLayoutDelegate {
  const _Place(this.sticker, this.ratio, this.fit, this.insets);

  final MediaSticker sticker;
  final double? ratio;
  final BoxFit fit;
  final EdgeInsets insets;

  Rect _room(Size size) => insets.deflateRect(Offset.zero & size);

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final size = constraints.biggest, room = _room(size);
    final width = sticker.width * mediaRect(size, ratio, fit).width;
    return BoxConstraints(
      maxHeight: math.max(1, room.height),
    ).tighten(width: math.max(1, math.min(width, room.width * 0.96)));
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) =>
      stickerCenter(
        sticker,
        childSize,
        mediaRect(size, ratio, fit),
        _room(size),
      ) -
      childSize.center(Offset.zero);

  @override
  bool shouldRelayout(_Place old) =>
      old.sticker != sticker ||
      old.ratio != ratio ||
      old.fit != fit ||
      old.insets != insets;
}

/// The weight unit this person uses.
class _Unit extends ValueNotifier<WorkoutWeightUnit> {
  _Unit() : super(WorkoutWeightUnit.kg) {
    WorkoutRoutineStore.weightUnitChanges.addListener(_load);
    _load();
  }

  static final instance = _Unit();

  Future<void> _load() async {
    try {
      value = await WorkoutRoutineStore.loadWeightUnit();
    } catch (_) {
      // Kilograms, as they are stored.
    }
  }
}

/// The unit in which weights are shown, for lists of stickers.
ValueNotifier<WorkoutWeightUnit> get stickerUnit => _Unit.instance;

String _number(num value) {
  final text = value.round().toString();
  return text.replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');
}

String _weight(num kilograms, WorkoutWeightUnit unit) =>
    '${formatWorkoutNumber((unit.fromKg(kilograms.toDouble()) * 10).round() / 10)}'
    ' ${unit.name}';

num _of(MediaSticker sticker, String name) =>
    sticker.data[name] is num ? sticker.data[name] as num : 0;

String stickerTitle(MediaSticker sticker) => switch (sticker.kind) {
  StickerKind.poll => '${sticker.data['question'] ?? ''}',
  StickerKind.mention => '@${sticker.data['title'] ?? ''}',
  _ => '${sticker.data['title'] ?? ''}',
};

List<(String, String)> stickerFacts(
  MediaSticker sticker,
  WorkoutWeightUnit unit,
) {
  switch (sticker.kind) {
    case StickerKind.poll:
    case StickerKind.location:
    case StickerKind.mention:
    case StickerKind.question:
    case StickerKind.slider:
    case StickerKind.countdown:
      return const [];
    case StickerKind.workout:
      final volume = _of(sticker, 'volume_kg');
      return [
        (_number(_of(sticker, 'exercise_count')), 'exercises'),
        ('${_number(math.max(1, _of(sticker, 'seconds') / 60))} min', 'time'),
        if (volume > 0)
          ('${_number(unit.fromKg(volume.toDouble()))} ${unit.name}', 'lifted')
        else
          (_number(_of(sticker, 'set_count')), 'sets'),
      ];
    case StickerKind.meal:
      return [
        (_number(_of(sticker, 'calories')), 'kcal'),
        ('${_number(_of(sticker, 'protein'))} g', 'protein'),
        ('${_number(_of(sticker, 'carbs'))} g', 'carbs'),
      ];
    case StickerKind.record:
      final kind =
          ExerciseRecordKind.values.asNameMap()[sticker.data['record']] ??
          ExerciseRecordKind.weight;
      String show(num value) => switch (kind) {
        ExerciseRecordKind.reps => _number(value),
        ExerciseRecordKind.time =>
          '${formatWorkoutNumber((value / 6).round() / 10)} min',
        _ => _weight(value, unit),
      };
      final value = _of(sticker, 'value'), before = _of(sticker, 'previous');
      return [
        (
          show(value),
          switch (kind) {
            ExerciseRecordKind.reps => 'reps now',
            ExerciseRecordKind.oneRepMax => 'estimated max',
            _ => 'now',
          },
        ),
        (show(before), 'before'),
        ('+${show(value - before)}', 'more'),
      ];
  }
}

/// The card of [sticker], without its place.
class StickerCard extends StatelessWidget {
  const StickerCard({
    super.key,
    required this.sticker,
    this.result,
    this.chosen,
    this.waiting = 0,
    this.onVote,
    this.onShow,
    this.onTap,
    this.numbers,
    this.onHold,
    this.onSlide,
  });

  final MediaSticker sticker;
  final PollResult? result;
  final StickerNumbers? numbers;
  final ValueChanged<bool>? onHold;
  final Future<void> Function(double value)? onSlide;
  final int? chosen;
  final int waiting;
  final ValueChanged<int>? onVote;
  final VoidCallback? onShow;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) =>
      ValueListenableBuilder<WorkoutWeightUnit>(
        valueListenable: _Unit.instance,
        builder: (context, unit, _) {
          final title = stickerTitle(sticker);
          final facts = stickerFacts(sticker, unit);
          return switch (sticker.kind) {
            StickerKind.poll => PollSticker(
              question: title,
              answers: [
                if (sticker.data['answers'] case final List answers)
                  for (final answer in answers) '$answer',
              ],
              result: result,
              chosen: chosen,
              waiting: waiting,
              onVote: onVote,
              onShow: onShow,
            ),
            StickerKind.workout => FactSticker.workout(
              title: title,
              facts: facts,
              onTap: onTap,
            ),
            StickerKind.meal => FactSticker.meal(
              title: title,
              facts: facts,
              onTap: onTap,
            ),
            StickerKind.record => FactSticker.record(
              title: title,
              facts: facts,
            ),
            StickerKind.location => LinkSticker(
              icon: Icons.location_on_rounded,
              title: title,
              about: '${sticker.data['area'] ?? ''}',
              onTap: onTap,
            ),
            StickerKind.mention => LinkSticker(
              icon: Icons.alternate_email_rounded,
              title: title,
              onTap: onTap,
            ),
            StickerKind.question => QuestionSticker(
              question: title,
              numbers: numbers,
              onTap: onTap,
            ),
            StickerKind.slider => SliderSticker(
              question: title,
              emoji: '${sticker.data['emoji'] ?? ''}',
              numbers: numbers,
              waiting: waiting,
              onHold: onHold,
              onSlide: onSlide,
              onShow: onShow,
            ),
            StickerKind.countdown => CountdownSticker(
              title: title,
              at: DateTime.tryParse('${sticker.data['at'] ?? ''}'),
            ),
          };
        },
      );
}

/// All stickers of one photo or video. Lies above it, exactly as large.
class StickerLayer extends StatefulWidget {
  const StickerLayer({
    super.key,
    required this.stickers,
    required this.ratio,
    this.fit = BoxFit.contain,
    this.insets = EdgeInsets.zero,
    this.onBusy,
  });

  final List<MediaSticker> stickers;
  final double? ratio;
  final BoxFit fit;
  final EdgeInsets insets;

  /// True while someone votes or reads, so that a story can wait.
  final ValueChanged<bool>? onBusy;

  @override
  State<StickerLayer> createState() => _StickerLayerState();
}

class _StickerLayerState extends State<StickerLayer> {
  bool _busy = false;

  /// The answer that is being sent.
  (String, int)? _sending;

  /// Own polls and sliders whose numbers the author wants without answering.
  final _shown = <String>{};

  StickerRepository get _repository => StickerRepository.instance;

  Future<void> _while(Future<void> Function() action) async {
    if (_busy) return;
    _busy = true;
    final onBusy = widget.onBusy;
    onBusy?.call(true);
    try {
      await action();
    } finally {
      _busy = false;
      onBusy?.call(false);
    }
  }

  Future<void> _vote(MediaSticker sticker, int answer) => _while(() async {
    if (_repository.resultOf(sticker.id)?.mine == answer) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() => _sending = (sticker.id, answer));
    try {
      await _repository.vote(sticker.id, answer);
    } catch (error) {
      debugPrint('Vote failed: $error');
      _say('Your vote was not counted. Try again.');
    } finally {
      if (mounted) setState(() => _sending = null);
    }
  });

  Future<void> _slide(MediaSticker sticker, double value) => _while(() async {
    unawaited(HapticFeedback.selectionClick());
    try {
      await _repository.slide(sticker.id, value);
    } catch (error) {
      debugPrint('Slider failed: $error');
      _say('Your answer was not sent. Try again.');
    }
  });

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(context.uiText(text))));
  }

  @override
  Widget build(BuildContext context) {
    if (widget.stickers.isEmpty) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: _repository,
      builder: (context, _) => Stack(
        fit: StackFit.expand,
        children: [
          for (final sticker in widget.stickers)
            PlacedSticker(
              key: ValueKey(sticker.id),
              sticker: sticker,
              ratio: widget.ratio,
              fit: widget.fit,
              insets: widget.insets,
              child: _card(sticker),
            ),
        ],
      ),
    );
  }

  Widget _card(MediaSticker sticker) {
    switch (sticker.kind) {
      case StickerKind.poll:
        return _pollCard(sticker);
      case StickerKind.slider:
        final numbers = _repository.numbersOf(sticker.id);
        final hidden =
            numbers != null &&
            numbers.mine == null &&
            !_shown.contains(sticker.id);
        return StickerCard(
          sticker: sticker,
          numbers: hidden ? null : numbers,
          waiting: hidden ? numbers.total : 0,
          onHold: widget.onBusy,
          onSlide: (value) => _slide(sticker, value),
          onShow: () => setState(() => _shown.add(sticker.id)),
        );
      case StickerKind.question:
        final numbers = _repository.numbersOf(sticker.id);
        return StickerCard(
          sticker: sticker,
          numbers: numbers,
          onTap: () => _while(
            () => numbers?.own ?? false
                ? showAnswers(context, sticker)
                : writeAnswer(context, sticker),
          ),
        );
      case StickerKind.location:
        return StickerCard(
          sticker: sticker,
          onTap: () => _while(() => showPlace(context, sticker)),
        );
      case StickerKind.mention:
        return StickerCard(
          sticker: sticker,
          onTap: () => _while(() => openMention(context, sticker)),
        );
      case StickerKind.countdown:
        return StickerCard(sticker: sticker);
      case StickerKind.workout || StickerKind.meal || StickerKind.record:
        return StickerCard(
          sticker: sticker,
          onTap: () => _while(() => showStickerDetails(context, sticker)),
        );
    }
  }

  Widget _pollCard(MediaSticker sticker) {
    final result = _repository.resultOf(sticker.id);
    // Only the author gets numbers without having voted. The own poll looks as
    // it does for others until the author votes or asks for the numbers.
    final hidden =
        result != null && result.mine == null && !_shown.contains(sticker.id);
    return StickerCard(
      sticker: sticker,
      result: hidden ? null : result,
      chosen: _sending?.$1 == sticker.id ? _sending?.$2 : null,
      waiting: hidden ? result.total : 0,
      onVote: (answer) => _vote(sticker, answer),
      onShow: () => setState(() => _shown.add(sticker.id)),
    );
  }
}

/// What the author shared about a workout or a meal.
Future<void> showStickerDetails(BuildContext context, MediaSticker sticker) {
  final meal = sticker.kind == StickerKind.meal;
  final rows = <(String, String)>[
    if (meal) ...[
      (context.uiText('Calories'), '${_number(_of(sticker, 'calories'))} kcal'),
      (context.uiText('Protein'), '${_number(_of(sticker, 'protein'))} g'),
      (context.uiText('Carbs'), '${_number(_of(sticker, 'carbs'))} g'),
      (context.uiText('Fat'), '${_number(_of(sticker, 'fat'))} g'),
    ] else if (sticker.data['exercises'] case final List exercises)
      for (final exercise in exercises.whereType<Map>())
        (
          '${exercise['name'] ?? ''}',
          context.uiText(exercise['sets'] == 1 ? '1 set' : '{0} sets', [
            '${exercise['sets'] ?? 0}',
          ]),
        ),
  ];
  final more = meal ? 0 : _of(sticker, 'exercise_count').toInt() - rows.length;
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (context) => StickerSheet(
      title: stickerTitle(sticker),
      translate: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (rows.isNotEmpty)
            createCard(
              context,
              child: Column(
                children: [
                  for (final (i, (name, value)) in rows.indexed) ...[
                    if (i > 0) createInnerDivider(),
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              name,
                              style: stickerText(context, 14.5),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Text(
                            value,
                            style: stickerText(context, 13.5, muted: true),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          if (more > 0)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                context.uiText('And {0} more', [more]),
                textAlign: TextAlign.center,
                style: stickerText(context, 13, muted: true),
              ),
            ),
        ],
      ),
    ),
  );
}

TextStyle stickerText(
  BuildContext context,
  double size, {
  bool muted = false,
  FontWeight weight = FontWeight.normal,
}) => FlutterFlowTheme.of(context).bodyMedium.override(
  fontFamily: 'Poppins',
  color: muted ? kCreateHint : FlutterFlowTheme.of(context).tertiary,
  fontSize: size,
  letterSpacing: 0,
  fontWeight: weight,
);

/// A bottom sheet with a title, like the others in the app.
class StickerSheet extends StatelessWidget {
  const StickerSheet({
    super.key,
    required this.title,
    required this.child,
    this.translate = true,
  });

  final String title;
  final bool translate;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: MediaQuery.viewInsetsOf(context),
    child: Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.78,
      ),
      decoration: const BoxDecoration(
        color: Color(0xFF141414),
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(top: BorderSide(color: kCreateStroke)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 44,
              height: 4,
              margin: const EdgeInsets.only(top: 10, bottom: 16),
              decoration: BoxDecoration(
                color: const Color(0xFF4B4B4B),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Text(
                translate ? context.uiText(title) : title,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: stickerText(context, 17, weight: FontWeight.w600),
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
                child: child,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
