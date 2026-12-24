import 'dart:async';

import 'package:flutter/material.dart';

import '/backend/supabase/database/profile.dart';
import '/backend/supabase/repositories/meal_repository.dart';
import '/backend/supabase/repositories/profile_repository.dart';
import '/backend/supabase/repositories/sticker_repository.dart';
import '/custom_code/widgets/create_ui.dart';
import '/flutter_flow/app_localization.dart';
import '/flutter_flow/flutter_flow_theme.dart';
import '/flutter_flow/place.dart';
import '/workout/progress/exercise_progress.dart';
import '/workout/routines/workout_routine_models.dart';
import '/workout/routines/workout_routine_store.dart';
import '/workout/schedule_training/workout_location_picker.dart';
import 'sticker_answers.dart' show PersonPicture;
import 'sticker_layer.dart';

/// The person's own workouts and meals, people and places, separate so that tests can replace it.
class StickerSource {
  const StickerSource();

  Future<List<WorkoutHistoryItem>> workouts() =>
      WorkoutRoutineStore.loadHistory();
  Future<List<MealScan>> meals() => MealRepository().myScans();

  Future<FFPlace?> place(BuildContext context) => showGymFeedLocationPicker(
    context,
    title: context.uiText('Add location'),
    subtitle: context.uiText('Search for a place, city, or address.'),
  );

  /// People by name. Without one, those this person follows.
  Future<List<Profile>> people(String query) async {
    final profiles = ProfileRepository();
    // These have a meaning in the question to the server.
    final name = query.replaceAll(RegExp(r'[@,()%*"\\]'), '').trim();
    if (name.isNotEmpty) return profiles.search(name);
    final me = StickerRepository.instance.server.user;
    if (me == null) return const [];
    final followed = await profiles.following(me);
    return followed.isEmpty ? profiles.suggested() : followed;
  }
}

/// The name of the place, and where it is. Not where the phone is.
MediaSticker placeSticker(FFPlace place) {
  final name = _short(place.name, 60);
  final area = [
    for (final part in [place.city, place.country])
      if (part.isNotEmpty && part != place.name) part,
  ].join(', ');
  return MediaSticker(
    kind: StickerKind.location,
    data: {
      'title': name.isEmpty ? _short(place.address, 60) : name,
      if (area.isNotEmpty) 'area': _short(area, 60),
      'lat': place.latLng.latitude,
      'lng': place.latLng.longitude,
    },
  );
}

MediaSticker mentionSticker(Profile person) => MediaSticker(
  kind: StickerKind.mention,
  data: {'title': person.username, 'user_id': person.id},
);

/// Never half an emoji. The server counts what an emoji is made of.
String _short(String text, int most) {
  final kept = StringBuffer();
  var length = 0;
  for (final letter in text.trim().characters) {
    length += letter.runes.length;
    if (length > most) break;
    kept.write(letter);
  }
  return kept.toString().trim();
}

/// Only what the card and its details show leaves the phone.
MediaSticker workoutSticker(WorkoutHistoryItem workout) {
  final done = [
    for (final exercise in workout.exercises)
      if (exercise.sets.where((set) => set.completed).length case final sets
          when sets > 0)
        {'name': _short(exercise.name, 60), 'sets': sets},
  ];
  return MediaSticker(
    kind: StickerKind.workout,
    data: {
      'title': _short(workout.name, 60),
      'seconds': workout.durationSeconds,
      'exercise_count': done.length,
      'set_count': workout.setsDone,
      'volume_kg': (workout.totalVolume * 10).round() / 10,
      'exercises': done.take(15).toList(),
    },
  );
}

MediaSticker mealSticker(MealScan meal) => MediaSticker(
  kind: StickerKind.meal,
  data: {
    'title': _short(meal.foodName, 60),
    'calories': meal.calories.round(),
    'protein': meal.proteinG.round(),
    'carbs': meal.carbsG.round(),
    'fat': meal.fatG.round(),
  },
);

MediaSticker recordSticker(ExerciseRecord record) => MediaSticker(
  kind: StickerKind.record,
  data: {
    'title': _short(record.exercise, 60),
    'record': record.kind.name,
    'value': (record.value * 1000).round() / 1000,
    'previous': (record.previous * 1000).round() / 1000,
  },
);

/// Newest first, each exercise once: an older record is no longer the best.
List<ExerciseRecord> recentRecords(List<WorkoutHistoryItem> history) {
  final sorted = [...history]
    ..sort((a, b) => b.startedAt.compareTo(a.startedAt));
  final seen = <String>{}, records = <ExerciseRecord>[];
  for (final workout in sorted.take(40)) {
    for (final record in workoutRecords(history, workout)) {
      if (seen.add(record.exercise.trim().toLowerCase())) records.add(record);
      if (records.length == 20) return records;
    }
  }
  return records;
}

Future<T?> _sheet<T>(BuildContext context, Widget child) =>
    showModalBottomSheet<T>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => child,
    );

/// Asks which sticker to add. Null when they close it.
Future<MediaSticker?> chooseSticker(
  BuildContext context, {
  StickerSource source = const StickerSource(),
  VoidCallback? onPhoto,
  bool story = false,
}) async {
  final kind = await _sheet<Object>(
    context,
    StickerSheet(
      title: 'Add a sticker',
      child: Builder(
        builder: (context) => Column(
          children: [
            for (final (value, icon, name, about) in [
              (
                StickerKind.workout,
                Icons.fitness_center_rounded,
                'Workout',
                'One you finished',
              ),
              (
                StickerKind.record,
                Icons.emoji_events_rounded,
                'New record',
                'Your best result',
              ),
              (
                StickerKind.meal,
                Icons.restaurant_rounded,
                'Meal',
                'Calories and macros',
              ),
              (
                StickerKind.poll,
                Icons.poll_outlined,
                'Poll',
                'Ask your friends',
              ),
              (
                StickerKind.question,
                Icons.chat_bubble_outline_rounded,
                'Question',
                'People answer in their own words',
              ),
              (
                StickerKind.slider,
                Icons.linear_scale_rounded,
                'Emoji slider',
                'How much, from a little to a lot',
              ),
              (
                StickerKind.mention,
                Icons.alternate_email_rounded,
                'Mention',
                'Someone who trains with you',
              ),
              (
                StickerKind.location,
                Icons.location_on_outlined,
                'Location',
                'Your gym or another place',
              ),
              // A post stays for years, long after the day has come.
              if (story)
                (
                  StickerKind.countdown,
                  Icons.timer_outlined,
                  'Countdown',
                  'Until a workout or a big day',
                ),
              if (onPhoto != null)
                (
                  'photo',
                  Icons.add_photo_alternate_outlined,
                  'Photo',
                  'From your gallery',
                ),
            ])
              _Choice(
                key: Key(
                  'sticker-${value is StickerKind ? value.name : value}',
                ),
                icon: icon,
                title: context.uiText(name),
                about: context.uiText(about),
                onTap: () => Navigator.pop(context, value),
              ),
          ],
        ),
      ),
    ),
  );
  if (!context.mounted || kind == null) return null;
  switch (kind) {
    case StickerKind.poll:
      return writePoll(context);
    case StickerKind.countdown:
      return writeCountdown(context);
    case StickerKind.question:
    case StickerKind.slider:
      return writeQuestion(context, kind as StickerKind);
    case StickerKind.mention:
      final person = await _sheet<Profile>(
        context,
        StickerSheet(
          title: 'Mention someone',
          child: _People(source: source),
        ),
      );
      return person == null ? null : mentionSticker(person);
    case StickerKind.location:
      final place = await source.place(context);
      return place == null ? null : placeSticker(place);
    case StickerKind.workout:
      return _pick(
        context,
        title: 'Choose a workout',
        empty: 'Finish a workout first, then you can share it here.',
        load: () async => [
          for (final workout in await source.workouts())
            if (workout.setsDone > 0)
              (workoutSticker(workout), workout.startedAt),
        ],
      );
    case StickerKind.record:
      return _pick(
        context,
        title: 'Choose a record',
        empty:
            'Beat one of your results in a workout, then you can share it here.',
        load: () async => [
          for (final record in recentRecords(await source.workouts()))
            (recordSticker(record), null),
        ],
      );
    case StickerKind.meal:
      return _pick(
        context,
        title: 'Choose a meal',
        empty: 'Log a meal first, then you can share it here.',
        load: () async => [
          for (final meal in await source.meals())
            if (meal.foodName.trim().isNotEmpty)
              (mealSticker(meal), meal.scannedAt ?? meal.createdAt),
        ],
      );
    default:
      onPhoto?.call();
      return null;
  }
}

Future<MediaSticker?> _pick(
  BuildContext context, {
  required String title,
  required String empty,
  required Future<List<(MediaSticker, DateTime?)>> Function() load,
}) => _sheet(
  context,
  StickerSheet(
    title: title,
    child: _Pick(empty: empty, load: load),
  ),
);

class _Pick extends StatefulWidget {
  const _Pick({required this.empty, required this.load});

  final String empty;
  final Future<List<(MediaSticker, DateTime?)>> Function() load;

  @override
  State<_Pick> createState() => _PickState();
}

class _PickState extends State<_Pick> {
  late Future<List<(MediaSticker, DateTime?)>> _items = widget.load();

  IconData _icon(StickerKind kind) => switch (kind) {
    StickerKind.meal => Icons.restaurant_rounded,
    StickerKind.record => Icons.emoji_events_rounded,
    _ => Icons.fitness_center_rounded,
  };

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _items,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return SizedBox(
          height: 160,
          child: Center(
            child: CircularProgressIndicator(
              color: FlutterFlowTheme.of(context).primary,
              strokeWidth: 2.5,
            ),
          ),
        );
      }
      final items = snapshot.data;
      if (items == null || items.isEmpty) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 12),
          child: Column(
            children: [
              Text(
                context.uiText(
                  items == null
                      ? 'This could not be loaded. Try again.'
                      : widget.empty,
                ),
                textAlign: TextAlign.center,
                style: stickerText(context, 14, muted: true),
              ),
              if (items == null) ...[
                const SizedBox(height: 16),
                createChip(
                  context,
                  label: context.uiText('Try again'),
                  selected: false,
                  onTap: () => setState(() {
                    _items = widget.load();
                  }),
                ),
              ],
            ],
          ),
        );
      }
      return ValueListenableBuilder(
        valueListenable: stickerUnit,
        builder: (context, unit, _) => Column(
          children: [
            for (final (i, (sticker, date)) in items.take(30).indexed)
              _Choice(
                key: Key('sticker-item-$i'),
                icon: _icon(sticker.kind),
                title: stickerTitle(sticker),
                about: [
                  if (date != null)
                    MaterialLocalizations.of(context).formatShortDate(date),
                  for (final (value, meaning) in stickerFacts(
                    sticker,
                    unit,
                  ).take(2))
                    '$value ${context.uiText(meaning)}',
                ].join(' · '),
                onTap: () => Navigator.pop(context, sticker),
              ),
          ],
        ),
      );
    },
  );
}

class _Choice extends StatelessWidget {
  const _Choice({
    super.key,
    this.icon,
    this.leading,
    required this.title,
    required this.about,
    required this.onTap,
  });

  final IconData? icon;

  /// Instead of [icon].
  final Widget? leading;
  final String title;
  final String about;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Material(
      color: kCreateSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(kCreateRadius),
        side: const BorderSide(color: kCreateStroke),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              leading ??
                  Icon(
                    icon,
                    color: FlutterFlowTheme.of(context).primary,
                    size: 22,
                  ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: stickerText(
                        context,
                        14.5,
                        weight: FontWeight.w500,
                      ),
                    ),
                    if (about.isNotEmpty)
                      Text(
                        about,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: stickerText(context, 12.5, muted: true),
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

class _People extends StatefulWidget {
  const _People({required this.source});

  final StickerSource source;

  @override
  State<_People> createState() => _PeopleState();
}

class _PeopleState extends State<_People> {
  final _name = TextEditingController();
  Timer? _pause;
  List<Profile>? _found;
  bool _failed = false;

  /// Counts the questions, so that a late answer to an old one is ignored.
  int _asked = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_search());
  }

  @override
  void dispose() {
    _pause?.cancel();
    _name.dispose();
    super.dispose();
  }

  void _changed(String _) {
    _pause?.cancel();
    _pause = Timer(const Duration(milliseconds: 350), _search);
  }

  Future<void> _search() async {
    final asked = ++_asked;
    setState(() {
      _found = null;
      _failed = false;
    });
    try {
      final found = await widget.source.people(_name.text);
      if (!mounted || asked != _asked) return;
      setState(() {
        _found = [
          for (final person in found)
            if (person.username.isNotEmpty) person,
        ];
      });
    } catch (error) {
      debugPrint('People failed: $error');
      if (mounted && asked == _asked) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final found = _found;
    return Column(
      children: [
        TextField(
          key: const Key('mention-search'),
          controller: _name,
          autofocus: true,
          autocorrect: false,
          cursorColor: FlutterFlowTheme.of(context).primary,
          style: stickerText(context, 14.5),
          onChanged: _changed,
          decoration: createInputDecoration(
            context,
            hintText: context.uiText('Search people'),
            prefixIcon: const Icon(
              Icons.search_rounded,
              color: kCreateHint,
              size: 20,
            ),
          ),
        ),
        const SizedBox(height: 12),
        // As tall as a few people, so that the sheet does not jump.
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 220),
          child: found == null || found.isEmpty
              ? SizedBox(
                  height: 220,
                  child: Center(
                    child: found == null && !_failed
                        ? CircularProgressIndicator(
                            color: FlutterFlowTheme.of(context).primary,
                            strokeWidth: 2.5,
                          )
                        : Text(
                            context.uiText(
                              _failed
                                  ? 'This could not be loaded. Try again.'
                                  : 'Nobody found.',
                            ),
                            textAlign: TextAlign.center,
                            style: stickerText(context, 14, muted: true),
                          ),
                  ),
                )
              : Column(
                  children: [
                    for (final person in found)
                      _Choice(
                        key: Key('mention-${person.id}'),
                        leading: PersonPicture(
                          photoUrl: person.photoUrl,
                          name: person.username,
                        ),
                        title: '@${person.username}',
                        about: person.displayName,
                        onTap: () => Navigator.pop(context, person),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

/// Writes a new question or slider, or changes [sticker].
Future<MediaSticker?> writeQuestion(
  BuildContext context,
  StickerKind kind, {
  MediaSticker? sticker,
}) => _sheet(
  context,
  StickerSheet(
    title: kind == StickerKind.slider ? 'Emoji slider' : 'Question',
    child: _QuestionForm(kind: kind, sticker: sticker),
  ),
);

class _QuestionForm extends StatefulWidget {
  const _QuestionForm({required this.kind, this.sticker});

  final StickerKind kind;
  final MediaSticker? sticker;

  @override
  State<_QuestionForm> createState() => _QuestionFormState();
}

class _QuestionFormState extends State<_QuestionForm> {
  static const _emojis = ['🔥', '💪', '😍', '😂', '😅', '🥵', '👏', '💯'];

  late final _question = TextEditingController(
    text: '${widget.sticker?.data['title'] ?? ''}',
  );
  late var _emoji = '${widget.sticker?.data['emoji'] ?? _emojis.first}';

  bool get _slider => widget.kind == StickerKind.slider;

  @override
  void dispose() {
    _question.dispose();
    super.dispose();
  }

  void _done() {
    final data = {
      'title': _short(_question.text, 80),
      if (_slider) 'emoji': _emoji,
    };
    Navigator.pop(
      context,
      widget.sticker?.copyWith(data: data) ??
          MediaSticker(kind: widget.kind, data: data),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = FlutterFlowTheme.of(context);
    final ready = _question.text.trim().isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('question-text'),
          controller: _question,
          autofocus: true,
          maxLength: 80,
          textCapitalization: TextCapitalization.sentences,
          cursorColor: theme.primary,
          style: stickerText(context, 14.5),
          onChanged: (_) => setState(() {}),
          decoration: createInputDecoration(
            context,
            hintText: context.uiText(
              _slider ? 'How hard was this workout?' : 'Ask me anything',
            ),
          ).copyWith(counterText: ''),
        ),
        if (_slider) ...[
          const SizedBox(height: 14),
          Row(
            children: [
              for (final (i, emoji) in _emojis.indexed) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(
                  child: GestureDetector(
                    key: Key('slider-emoji-$i'),
                    onTap: () => setState(() => _emoji = emoji),
                    child: Container(
                      height: 46,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: kCreateSurface,
                        borderRadius: BorderRadius.circular(kCreateFieldRadius),
                        border: Border.all(
                          color: emoji == _emoji
                              ? theme.primary
                              : kCreateStroke,
                          width: emoji == _emoji ? 2 : 1,
                        ),
                      ),
                      child: MediaQuery.withNoTextScaling(
                        child: Text(
                          emoji,
                          style: const TextStyle(fontSize: 21),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
        const SizedBox(height: 20),
        Opacity(
          opacity: ready ? 1 : 0.4,
          child: KeyedSubtree(
            key: const Key('question-done'),
            child: createPrimaryButton(
              context,
              label: context.uiText('Done'),
              onTap: ready ? _done : null,
            ),
          ),
        ),
      ],
    );
  }
}

/// Writes a new countdown, or changes [sticker].
Future<MediaSticker?> writeCountdown(
  BuildContext context, {
  MediaSticker? sticker,
}) => _sheet(
  context,
  StickerSheet(title: 'Countdown', child: _CountdownForm(sticker: sticker)),
);

class _CountdownForm extends StatefulWidget {
  const _CountdownForm({this.sticker});

  final MediaSticker? sticker;

  @override
  State<_CountdownForm> createState() => _CountdownFormState();
}

class _CountdownFormState extends State<_CountdownForm> {
  late final _name = TextEditingController(
    text: '${widget.sticker?.data['title'] ?? ''}',
  );
  late DateTime _at =
      DateTime.tryParse('${widget.sticker?.data['at'] ?? ''}')?.toLocal() ??
      _tomorrow();

  static DateTime _tomorrow() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day + 1, 18);
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _day() async {
    final now = DateTime.now();
    final day = await showDatePicker(
      context: context,
      initialDate: _at.isBefore(now) ? now : _at,
      firstDate: now,
      lastDate: DateTime(now.year + 2),
    );
    if (day == null || !mounted) return;
    setState(
      () => _at = DateTime(day.year, day.month, day.day, _at.hour, _at.minute),
    );
  }

  Future<void> _time() async {
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_at),
    );
    if (time == null || !mounted) return;
    setState(
      () => _at = DateTime(
        _at.year,
        _at.month,
        _at.day,
        time.hour,
        time.minute,
      ),
    );
  }

  void _done() {
    final data = {
      'title': _short(_name.text, 60),
      'at': _at.toUtc().toIso8601String(),
    };
    Navigator.pop(
      context,
      widget.sticker?.copyWith(data: data) ??
          MediaSticker(kind: StickerKind.countdown, data: data),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ready = _name.text.trim().isNotEmpty && _at.isAfter(DateTime.now());
    String two(int value) => '$value'.padLeft(2, '0');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('countdown-name'),
          controller: _name,
          autofocus: widget.sticker == null,
          maxLength: 60,
          textCapitalization: TextCapitalization.sentences,
          cursorColor: FlutterFlowTheme.of(context).primary,
          style: stickerText(context, 14.5),
          onChanged: (_) => setState(() {}),
          decoration: createInputDecoration(
            context,
            hintText: context.uiText('What is coming?'),
          ).copyWith(counterText: ''),
        ),
        const SizedBox(height: 14),
        createCard(
          context,
          child: Column(
            children: [
              createChoiceRow(
                context,
                label: context.uiText('Date'),
                value: '${two(_at.day)}.${two(_at.month)}.${_at.year}.',
                onTap: _day,
              ),
              createInnerDivider(),
              createChoiceRow(
                context,
                label: context.uiText('Time'),
                value: '${two(_at.hour)}:${two(_at.minute)}',
                onTap: _time,
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Opacity(
          opacity: ready ? 1 : 0.4,
          child: KeyedSubtree(
            key: const Key('countdown-done'),
            child: createPrimaryButton(
              context,
              label: context.uiText('Done'),
              onTap: ready ? _done : null,
            ),
          ),
        ),
      ],
    );
  }
}

/// Writes a new poll, or changes [poll].
Future<MediaSticker?> writePoll(BuildContext context, {MediaSticker? poll}) =>
    _sheet(
      context,
      StickerSheet(
        title: 'Poll',
        child: _PollForm(poll: poll),
      ),
    );

class _PollForm extends StatefulWidget {
  const _PollForm({this.poll});
  final MediaSticker? poll;

  @override
  State<_PollForm> createState() => _PollFormState();
}

class _PollFormState extends State<_PollForm> {
  static const _most = 4;

  late final _question = TextEditingController(
    text: '${widget.poll?.data['question'] ?? ''}',
  );
  late final _answers = [
    if (widget.poll?.data['answers'] case final List answers)
      for (final answer in answers) TextEditingController(text: '$answer')
    else ...[TextEditingController(), TextEditingController()],
  ];

  bool get _ready =>
      _question.text.trim().isNotEmpty &&
      _answers.where((answer) => answer.text.trim().isNotEmpty).length >= 2;

  @override
  void dispose() {
    _question.dispose();
    for (final answer in _answers) {
      answer.dispose();
    }
    super.dispose();
  }

  void _done() {
    final data = {
      'question': _short(_question.text, 100),
      'answers': [
        for (final answer in _answers)
          if (answer.text.trim().isNotEmpty) _short(answer.text, 40),
      ],
    };
    Navigator.pop(
      context,
      widget.poll?.copyWith(data: data) ??
          MediaSticker(kind: StickerKind.poll, data: data),
    );
  }

  Widget _field(
    TextEditingController controller,
    String hint,
    int most, {
    required Key key,
    bool focus = false,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextField(
      key: key,
      controller: controller,
      autofocus: focus,
      maxLength: most,
      textCapitalization: TextCapitalization.sentences,
      textInputAction: TextInputAction.next,
      cursorColor: FlutterFlowTheme.of(context).primary,
      style: stickerText(context, 14.5),
      onChanged: (_) => setState(() {}),
      decoration: createInputDecoration(
        context,
        hintText: context.uiText(hint),
      ).copyWith(counterText: ''),
    ),
  );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _field(
        _question,
        'Ask a question',
        80,
        key: const Key('poll-question'),
        focus: widget.poll == null,
      ),
      const SizedBox(height: 6),
      for (final (i, answer) in _answers.indexed)
        _field(
          answer,
          i < 2 ? 'Answer' : 'Answer (optional)',
          28,
          key: Key('poll-option-$i'),
        ),
      if (_answers.length < _most)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: createChip(
            context,
            label: context.uiText('Add an answer'),
            selected: false,
            onTap: () => setState(() => _answers.add(TextEditingController())),
          ),
        ),
      const SizedBox(height: 18),
      Opacity(
        opacity: _ready ? 1 : 0.4,
        child: KeyedSubtree(
          key: const Key('poll-done'),
          child: createPrimaryButton(
            context,
            label: context.uiText('Done'),
            onTap: _ready ? _done : null,
          ),
        ),
      ),
    ],
  );
}
