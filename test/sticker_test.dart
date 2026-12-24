import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_feed/backend/supabase/repositories/meal_repository.dart';
import 'package:gym_feed/backend/supabase/repositories/post_media_repository.dart';
import 'package:gym_feed/backend/supabase/repositories/sticker_repository.dart';
import 'package:gym_feed/backend/supabase/repositories/story_repository.dart';
import 'package:gym_feed/components/post_media_frame/post_media_frame.dart';
import 'package:gym_feed/components/stickers/sticker_choice.dart';
import 'package:gym_feed/components/stickers/sticker_layer.dart';
import 'package:gym_feed/components/stickers/sticker_screen.dart';
import 'package:gym_feed/custom_code/widgets/media_edit_screen.dart'
    show MediaPlace;
import 'package:gym_feed/custom_code/widgets/post_media_controller.dart';
import 'package:gym_feed/pages/core_pages/story/story_widget.dart';
import 'package:gym_feed/workout/routines/workout_routine_models.dart';
import 'package:gym_feed/workout/routines/workout_units.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

class _Server extends StickerServer {
  @override
  String? user = 'me';
  final rows = <Map<String, Object?>>[];
  final loads = <(String, List<String>)>[];
  final asked = <List<String>>[];
  final saved = <Map<String, Object?>>[];

  /// What the server would say to someone who may see it.
  final results_ = <String, (List<int>, int?)>{};
  Object? fails;

  @override
  Future<List<dynamic>> load(String column, List<String> ids) async {
    loads.add((column, ids));
    if (fails case final error?) throw error;
    return rows.where((row) => ids.contains(row[column])).toList();
  }

  @override
  Future<void> save({
    String? postId,
    String? storyId,
    required List<Map<String, Object?>> items,
  }) async {
    if (fails case final error?) throw error;
    saved.add({'post': postId, 'story': storyId, 'items': items});
  }

  List<dynamic> _rows(List<String> ids) => [
    for (final id in ids)
      if (results_[id] case final result?)
        {'sticker_id': id, 'votes': result.$1, 'mine': result.$2},
  ];

  @override
  Future<List<dynamic>> results(List<String> ids) async {
    asked.add(ids);
    return _rows(ids);
  }

  Completer<void>? slow;

  @override
  Future<List<dynamic>> vote(String id, int answer) async {
    await slow?.future;
    if (fails case final error?) throw error;
    results_[id] = (answer == 0 ? [3, 1] : [2, 2], answer);
    return _rows([id]);
  }
}

MediaSticker _poll({
  String? id,
  int position = 0,
  double x = .5,
  double y = .5,
}) => MediaSticker(
  id: id,
  kind: StickerKind.poll,
  position: position,
  x: x,
  y: y,
  data: const {
    'question': 'Leg day?',
    'answers': ['Yes', 'No'],
  },
);

Map<String, Object?> _row(
  MediaSticker sticker, {
  String? post,
  String? story,
}) => {...sticker.toRow(), 'post_id': post, 'story_id': story};

CompletedSet _set(double weight, {bool done = true}) =>
    CompletedSet(weightKg: weight, reps: 5, completed: done);

WorkoutHistoryItem _workout(String id, int day, double weight) =>
    WorkoutHistoryItem(
      id: id,
      routineId: 'r',
      name: 'Push day',
      startedAt: DateTime(2026, 12, day),
      durationSeconds: 2880,
      exercises: [
        CompletedExercise(
          name: 'Bench press',
          sets: [_set(weight), _set(weight)],
        ),
        CompletedExercise(name: 'Skipped', sets: [_set(20, done: false)]),
      ],
    );

class _Source extends StickerSource {
  const _Source({this.none = false});
  final bool none;

  @override
  Future<List<WorkoutHistoryItem>> workouts() async =>
      none ? const [] : [_workout('b', 20, 62.5), _workout('a', 10, 60)];

  @override
  Future<List<MealScan>> meals() async => none
      ? const []
      : [
          MealScan(const {
            'dish_name': 'Chicken',
            'calories': 430,
            'protein': 38,
            'carbs': 21,
            'fats': 12,
          }),
        ];
}

class _Stories extends Fake implements StoryDataSource {
  @override
  String get currentUserId => 'me';
  @override
  Future<void> recordView(String storyId) async {}
}

Future<void> _phone(WidgetTester tester, Widget home) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: home));
  await tester.pump();
}

void main() {
  late _Server server;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    server = _Server();
    StickerRepository.instance = StickerRepository(server: server);
    MediaAspectRatioCache.clear();
  });

  group('storage', () {
    test(
      'asks once for many posts, and keeps what an old app cannot show away',
      () async {
        final poll = _poll();
        server.rows.addAll([
          _row(poll, post: 'a'),
          {..._row(_poll(), post: 'a'), 'kind': 'later'},
        ]);
        final repository = StickerRepository.instance;
        repository
          ..ofPost('a')
          ..ofPost('b')
          ..ofStory('s');
        await pumpEventQueue();
        expect(repository.ofPost('a').map((s) => s.id), [poll.id]);
        expect(repository.ofPost('b'), isEmpty);
        await pumpEventQueue();
        expect(server.loads.map((load) => load.$1), ['post_id', 'story_id']);
        expect(server.loads.first.$2, ['a', 'b']);
      },
    );

    test('works without the table, and does not keep asking', () async {
      server.fails = const PostgrestException(message: 'x', code: 'PGRST205');
      final repository = StickerRepository.instance;
      await repository.preparePosts(['a']);
      repository.ofPost('b');
      await pumpEventQueue();
      expect(server.loads, hasLength(1));
      expect(await repository.loadPost('a'), isEmpty);
    });

    test('changing a post fails when its stickers are unknown', () async {
      server.fails = StateError('offline');
      expect(StickerRepository.instance.loadPost('a'), throwsStateError);
    });

    test('another account never sees the vote of this one', () async {
      final poll = _poll();
      server.rows.add(_row(poll, post: 'a'));
      server.results_[poll.id] = ([1, 0], 0);
      final repository = StickerRepository.instance;
      await repository.preparePosts(['a']);
      expect(repository.resultOf(poll.id)?.mine, 0);
      server
        ..user = 'other'
        ..results_.clear();
      expect(repository.resultOf(poll.id), isNull);
    });

    test('numbers are asked again after a minute', () async {
      var now = DateTime(2026);
      final repository = StickerRepository(server: server, now: () => now);
      server.results_['p'] = ([1, 0], 0);
      repository.resultOf('p');
      await pumpEventQueue();
      repository.resultOf('p');
      await pumpEventQueue();
      expect(server.asked, hasLength(1));
      now = now.add(const Duration(minutes: 2));
      server.results_['p'] = ([1, 4], 0);
      repository.resultOf('p');
      await pumpEventQueue();
      expect(repository.resultOf('p')!.votes, [1, 4]);
    });
  });

  test('stickers follow their photo when it moves or goes', () {
    final media = PostMediaController();
    media.start(
      const [PostMediaItem(photoUrl: 'a'), PostMediaItem(photoUrl: 'b')],
      stickers: [_poll(position: 1)],
    );
    expect(media.stickersChanged, isFalse);
    media.move(1, 0);
    expect(media.stickers.single.position, 0);
    expect(media.stickersChanged, isTrue);
    media.remove(media.drafts.first);
    expect(media.stickers, isEmpty);
    expect(media.stickersChanged, isTrue);
  });

  test('only finished sets and the shown numbers are shared', () {
    final data = workoutSticker(_workout('a', 1, 60)).data;
    expect(data['exercises'], [
      {'name': 'Bench press', 'sets': 2},
    ]);
    expect(data['volume_kg'], 600);
    expect(data.toString(), isNot(contains('Skipped')));
    final record = recentRecords([
      _workout('b', 20, 62.5),
      _workout('a', 10, 60),
    ]).single;
    expect(stickerFacts(recordSticker(record), WorkoutWeightUnit.kg), [
      ('62.5 kg', 'now'),
      ('60 kg', 'before'),
      ('+2.5 kg', 'more'),
    ]);
  });

  group('place', () {
    test('a story that shows a part keeps the sticker inside', () {
      const frame = Size(400, 800);
      final media = mediaRect(frame, 1, BoxFit.cover);
      expect(media, const Rect.fromLTWH(-200, 0, 800, 800));
      final center = stickerCenter(
        _poll(x: 0, y: 1),
        const Size(200, 100),
        media,
        Offset.zero & frame,
      );
      expect(center, const Offset(100, 750));
    });

    testWidgets('sits on the photo, not on the bars beside it', (tester) async {
      await _phone(
        tester,
        Center(
          child: SizedBox(
            width: 300,
            height: 400,
            child: StickerLayer(
              stickers: [_poll(x: .5, y: .5).copyWith(width: 1)],
              ratio: .5,
            ),
          ),
        ),
      );
      // The photo is 200 wide there.
      expect(tester.getRect(find.byType(StickerCard)).width, closeTo(200, .1));
      final middle = tester.getCenter(find.byType(StickerCard));
      expect((middle - const Offset(195, 422)).distance, lessThan(1));
    });
  });

  group('looking', () {
    Widget layer(MediaSticker sticker, {ValueChanged<bool>? onBusy}) =>
        Scaffold(
          body: SizedBox(
            width: 380,
            height: 500,
            child: StickerLayer(
              stickers: [sticker],
              ratio: .76,
              onBusy: onBusy,
            ),
          ),
        );

    testWidgets('numbers show only after voting, and a vote can change', (
      tester,
    ) async {
      final poll = _poll();
      final busy = <bool>[];
      await _phone(tester, layer(poll, onBusy: busy.add));
      expect(find.textContaining('%'), findsNothing);
      await tester.tap(find.byKey(const Key('poll-answer-0')));
      await tester.pumpAndSettle();
      expect(find.text('75%'), findsOneWidget);
      expect(find.text('4 votes'), findsOneWidget);
      expect(busy, [true, false]);
      await tester.tap(find.byKey(const Key('poll-answer-1')));
      await tester.pumpAndSettle();
      expect(find.text('50%'), findsNWidgets(2));
    });

    testWidgets('a vote that fails says so and shows no numbers', (
      tester,
    ) async {
      server.fails = StateError('offline');
      await _phone(tester, layer(_poll()));
      await tester.tap(find.byKey(const Key('poll-answer-0')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(
        find.text('Your vote was not counted. Try again.'),
        findsOneWidget,
      );
      expect(find.textContaining('%'), findsNothing);
    });

    testWidgets('the author votes too, and only then sees numbers', (
      tester,
    ) async {
      final poll = _poll();
      server.results_[poll.id] = ([0, 0], null);
      await _phone(tester, layer(poll));
      await tester.pumpAndSettle();
      expect(find.textContaining('%'), findsNothing);
      expect(find.byKey(const Key('poll-show')), findsNothing);
      await tester.tap(find.byKey(const Key('poll-answer-0')));
      await tester.pumpAndSettle();
      expect(server.results_[poll.id]!.$2, 0);
      expect(find.text('75%'), findsOneWidget);
    });

    testWidgets('the author can look without voting', (tester) async {
      final poll = _poll();
      server.results_[poll.id] = ([1, 3], null);
      await _phone(tester, layer(poll));
      await tester.pumpAndSettle();
      expect(find.textContaining('%'), findsNothing);
      await tester.tap(find.text('4 votes · Show results'));
      await tester.pumpAndSettle();
      expect(find.text('75%'), findsOneWidget);
      expect(server.results_[poll.id]!.$2, isNull);
    });

    testWidgets('the pressed answer is marked until it is counted', (
      tester,
    ) async {
      server.slow = Completer();
      await _phone(tester, layer(_poll()));
      await tester.tap(find.byKey(const Key('poll-answer-1')));
      await tester.pump();
      expect(find.byKey(const Key('poll-chosen')), findsOneWidget);
      expect(find.textContaining('%'), findsNothing);
      server.slow!.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('poll-chosen')), findsNothing);
      expect(find.text('50%'), findsNWidgets(2));
    });

    testWidgets('a workout opens what was shared', (tester) async {
      await _phone(tester, layer(workoutSticker(_workout('a', 1, 60))));
      await tester.tap(find.text('Push day'));
      await tester.pumpAndSettle();
      expect(find.text('Bench press'), findsOneWidget);
      expect(find.text('2 sets'), findsOneWidget);
    });
  });

  testWidgets('a vote on a story counts and does not skip it', (tester) async {
    final poll = _poll();
    server.rows.add(_row(poll, story: 's1'));
    const photo = 'https://x/story.jpg';
    MediaAspectRatioCache.write(photo, .5625);
    await _phone(
      tester,
      StoryWidget(
        repository: _Stories(),
        groups: [
          StoryGroup(
            author: const StoryAuthor(
              id: 'coach',
              username: 'coach',
              displayName: '',
              photoUrl: '',
            ),
            stories: [
              for (final id in ['s1', 's2'])
                StoryItem(
                  id: id,
                  userId: 'coach',
                  photoUrl: photo,
                  createdAt: DateTime.now(),
                  expiresAt: DateTime.now().add(const Duration(hours: 1)),
                ),
            ],
          ),
        ],
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byKey(const Key('poll-answer-0')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('75%'), findsOneWidget);
    expect(find.byKey(const ValueKey('story-stickers-s1')), findsOneWidget);
    // Beside it, a tap still goes on.
    await tester.tapAt(const Offset(380, 200));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('75%'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  group('placing', () {
    List<MediaSticker>? result;

    Future<void> open(
      WidgetTester tester, {
      List<MediaSticker> stickers = const [],
      int pictures = 1,
      MediaPlace place = MediaPlace.post,
      StickerSource source = const _Source(),
      Future<StickerPicture?> Function(BuildContext, int)? addPhoto,
    }) async {
      result = null;
      await _phone(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await placeStickers(
              context,
              pictures: [
                for (var i = 0; i < pictures; i++)
                  const StickerPicture(ratio: .8, canAddPhoto: true),
              ],
              stickers: stickers,
              place: place,
              source: source,
              addPhoto: addPhoto,
            ),
            child: const Text('open'),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    Future<void> done(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('stickers-done')));
      await tester.pumpAndSettle();
    }

    testWidgets('a poll needs a question and two answers', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('sticker-poll')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('poll-question')), 'Ready?');
      await tester.enterText(find.byKey(const Key('poll-option-0')), 'Yes');
      await tester.pump();
      await tester.tap(find.byKey(const Key('poll-done')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('poll-question')), findsOneWidget);
      await tester.enterText(find.byKey(const Key('poll-option-1')), ' No ');
      await tester.pump();
      await tester.tap(find.byKey(const Key('poll-done')));
      await tester.pumpAndSettle();
      expect(find.text('Ready?'), findsOneWidget);
      await done(tester);
      expect(result!.single.data, {
        'question': 'Ready?',
        'answers': ['Yes', 'No'],
      });
    });

    testWidgets('a sticker is dragged, but never off the photo', (
      tester,
    ) async {
      final poll = _poll().copyWith(width: .6);
      await open(tester, stickers: [poll]);
      final card = find.byKey(Key('placed-${poll.id}'));
      final before = tester.getCenter(card);
      await tester.drag(card, const Offset(0, -80));
      await tester.pumpAndSettle();
      expect(tester.getCenter(card).dy, closeTo(before.dy - 80, 25));
      await tester.drag(card, const Offset(-900, 0));
      await tester.pumpAndSettle();
      final stage = tester.getRect(find.byKey(const Key('sticker-stage')));
      expect(tester.getRect(card).left, greaterThanOrEqualTo(stage.left - .5));
      await done(tester);
      expect(result!.single.y, lessThan(.5));
      expect(result!.single.id, poll.id);
    });

    testWidgets('two fingers make it smaller', (tester) async {
      final poll = _poll().copyWith(width: .9);
      await open(tester, stickers: [poll]);
      final middle = tester.getCenter(find.byKey(Key('placed-${poll.id}')));
      final one = await tester.startGesture(middle - const Offset(100, 0));
      final two = await tester.startGesture(middle + const Offset(100, 0));
      for (var i = 0; i < 5; i++) {
        await one.moveBy(const Offset(10, 0));
        await two.moveBy(const Offset(-10, 0));
        await tester.pump();
      }
      await one.up();
      await two.up();
      await tester.pumpAndSettle();
      await done(tester);
      expect(result!.single.width, inInclusiveRange(.35, .75));
    });

    testWidgets('each photo has its own, and one can be deleted', (
      tester,
    ) async {
      final first = _poll();
      await open(tester, stickers: [first], pictures: 2);
      await tester.tap(find.byKey(const Key('sticker-page-1')));
      await tester.pumpAndSettle();
      expect(find.byKey(Key('placed-${first.id}')), findsNothing);
      await tester.tap(find.byKey(const Key('media-tool-add-sticker')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('sticker-record')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('sticker-item-0')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('sticker-page-0')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('placed-${first.id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('media-tool-delete')));
      await tester.pumpAndSettle();
      await done(tester);
      expect(result!.map((s) => (s.kind, s.position)), [
        (StickerKind.record, 1),
      ]);
    });

    testWidgets(
      'a meal is chosen from the list, and nothing yet is explained',
      (tester) async {
        await open(tester);
        await tester.tap(find.byKey(const Key('sticker-meal')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Chicken'));
        await tester.pumpAndSettle();
        expect(find.text('430'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
        await open(tester, source: const _Source(none: true));
        await tester.tap(find.byKey(const Key('sticker-workout')));
        await tester.pumpAndSettle();
        expect(find.textContaining('Finish a workout first'), findsOneWidget);
      },
    );

    testWidgets('a poll with votes keeps its question', (tester) async {
      final poll = _poll();
      server.results_[poll.id] = ([1, 0], null);
      StickerRepository.instance.resultOf(poll.id);
      await open(tester, stickers: [poll]);
      await tester.tap(find.byKey(Key('placed-${poll.id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('media-tool-edit')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.textContaining('People have already voted'), findsOneWidget);
    });

    testWidgets('leaving a story asks first and returns nothing', (
      tester,
    ) async {
      await open(tester, place: MediaPlace.story);
      expect(find.text('Share to story'), findsOneWidget);
      await tester.tap(find.byKey(const Key('stickers-close')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      expect(find.text('Share to story'), findsOneWidget);
      await tester.tap(find.byKey(const Key('stickers-close')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('stickers-leave')));
      await tester.pumpAndSettle();
      expect(result, isNull);
      expect(find.text('open'), findsOneWidget);
    });

    testWidgets('a photo on the photo opens the editor for that one', (
      tester,
    ) async {
      final pages = <int>[];
      await open(
        tester,
        addPhoto: (_, page) async {
          pages.add(page);
          return const StickerPicture(ratio: 1, canAddPhoto: true);
        },
      );
      await tester.ensureVisible(find.byKey(const Key('sticker-photo')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('sticker-photo')));
      await tester.pumpAndSettle();
      expect(pages, [0]);
    });
  });
}
