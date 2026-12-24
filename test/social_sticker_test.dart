import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_feed/backend/supabase/database/profile.dart';
import 'package:gym_feed/backend/supabase/repositories/content_safety_repository.dart';
import 'package:gym_feed/backend/supabase/repositories/notification_repository.dart';
import 'package:gym_feed/backend/supabase/repositories/sticker_repository.dart';
import 'package:gym_feed/backend/supabase/repositories/story_repository.dart';
import 'package:gym_feed/components/content_safety/report_content_sheet.dart';
import 'package:gym_feed/components/post_media_frame/post_media_frame.dart';
import 'package:gym_feed/components/stickers/sticker_answers.dart';
import 'package:gym_feed/components/stickers/sticker_choice.dart';
import 'package:gym_feed/components/stickers/sticker_layer.dart';
import 'package:gym_feed/components/stickers/sticker_screen.dart';
import 'package:gym_feed/flutter_flow/lat_lng.dart';
import 'package:gym_feed/flutter_flow/place.dart';
import 'package:gym_feed/flutter_flow/serbian_ui.dart';
import 'package:gym_feed/pages/core_pages/story/story_widget.dart';
import 'package:gym_feed/pages/misc/notifications/notifications_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Server extends StickerServer {
  @override
  String? user = 'me';
  final rows = <Map<String, Object?>>[];
  final numbers_ = <String, Map<String, Object?>>{};
  final slides = <double>[];
  final sent = <String>[];
  var written = <Map<String, Object?>>[];
  String? name = 'new_name';
  Object? fails;

  @override
  Future<List<dynamic>> load(String column, List<String> ids) async =>
      rows.where((row) => ids.contains(row[column])).toList();

  @override
  Future<List<dynamic>> results(List<String> ids) async => const [];

  @override
  Future<List<dynamic>> numbers(List<String> ids) async => [
    for (final id in ids)
      if (numbers_[id] case final row?) {'sticker_id': id, ...row},
  ];

  @override
  Future<List<dynamic>> slide(String id, double value) async {
    if (fails case final error?) throw error;
    slides.add(value);
    numbers_[id] = {
      'total': 4,
      'average': .5,
      'mine': value,
      'own': numbers_[id]?['own'] ?? false,
    };
    return numbers([id]);
  }

  @override
  Future<List<dynamic>> answer(String id, String text) async {
    if (fails case final error?) throw error;
    sent.add(text);
    numbers_[id] = {'total': sent.length, 'own': false};
    return numbers([id]);
  }

  @override
  Future<List<dynamic>> answers(String id) async {
    if (fails case final error?) throw error;
    return written;
  }

  @override
  Future<void> deleteAnswer(String id) async {
    if (fails case final error?) throw error;
    written = [
      for (final row in written)
        if (row['id'] != id) row,
    ];
  }

  @override
  Future<String?> username(String userId) async => name;
}

MediaSticker _sticker(StickerKind kind, Map<String, dynamic> data) =>
    MediaSticker(kind: kind, x: .5, y: .5, data: data);

MediaSticker _slider() =>
    _sticker(StickerKind.slider, {'title': 'How hard was it?', 'emoji': '🔥'});
MediaSticker _question() =>
    _sticker(StickerKind.question, {'title': 'Ask me anything'});

class _Source extends StickerSource {
  _Source();
  final asked = <String>[];

  @override
  Future<FFPlace?> place(BuildContext context) async => const FFPlace(
    name: 'Iron Gym',
    city: 'Miami',
    country: 'United States',
    address: 'Iron Gym, 1st Street, Miami, United States',
    latLng: LatLng(25.7, -80.2),
  );

  @override
  Future<List<Profile>> people(String query) async {
    asked.add(query);
    return [
      for (final name in ['ana', 'marko'])
        if (name.contains(query))
          Profile({'id': 'id-$name', 'username': name, 'display_name': name}),
    ];
  }
}

class _Stories extends Fake implements StoryDataSource {
  @override
  String get currentUserId => 'me';
  @override
  Future<void> recordView(String storyId) async {}
  @override
  Future<List<StoryViewerProfile>> viewerProfiles(String storyId) async => [];
}

Future<void> _phone(WidgetTester tester, Widget home) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: home));
  await tester.pump();
}

Widget _layer(MediaSticker sticker, {ValueChanged<bool>? onBusy}) => Scaffold(
  body: SizedBox(
    width: 380,
    height: 500,
    child: StickerLayer(stickers: [sticker], ratio: .76, onBusy: onBusy),
  ),
);

Widget _story(List<String> ids, {String? first, String author = 'coach'}) =>
    StoryWidget(
      repository: _Stories(),
      initialStoryId: first,
      groups: [
        StoryGroup(
          author: StoryAuthor(
            id: author,
            username: 'coach',
            displayName: '',
            photoUrl: '',
          ),
          stories: [
            for (final id in ids)
              StoryItem(
                id: id,
                userId: author,
                photoUrl: 'https://x/story.jpg',
                createdAt: DateTime.now(),
                expiresAt: DateTime.now().add(const Duration(hours: 1)),
              ),
          ],
        ),
      ],
    );

void main() {
  late _Server server;
  final track = find.byKey(const Key('slider-track'));
  final average = find.byKey(const Key('slider-average'));

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    server = _Server();
    StickerRepository.instance = StickerRepository(server: server);
    MediaAspectRatioCache.clear();
    MediaAspectRatioCache.write('https://x/story.jpg', .5625);
  });

  group('slider', () {
    testWidgets('shows the average only after an answer, which can change', (
      tester,
    ) async {
      final busy = <bool>[];
      await _phone(tester, _layer(_slider(), onBusy: busy.add));
      expect(average, findsNothing);
      final box = tester.getRect(track);
      final finger = await tester.startGesture(
        box.centerLeft + const Offset(15, 0),
      );
      for (var i = 0; i < 8; i++) {
        await finger.moveBy(Offset(box.width / 10, 0));
        await tester.pump();
      }
      expect(busy, [true]);
      expect(average, findsNothing);
      await finger.up();
      await tester.pumpAndSettle();
      expect(busy.last, isFalse);
      expect(server.slides.single, inInclusiveRange(.6, .95));
      expect(average, findsOneWidget);
      expect(find.text('Average 50% · 4 answers'), findsOneWidget);
      // The card is taller now, so the track is in another place.
      await tester.tapAt(tester.getRect(track).centerLeft + const Offset(2, 0));
      await tester.pumpAndSettle();
      expect(server.slides.last, 0);
    });

    testWidgets('goes back and says so when nothing was sent', (tester) async {
      server.fails = StateError('offline');
      await _phone(tester, _layer(_slider()));
      await tester.tapAt(tester.getCenter(track));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Your answer was not sent. Try again.'), findsOneWidget);
      expect(average, findsNothing);
    });

    testWidgets('its author can look without answering', (tester) async {
      final slider = _slider();
      server.numbers_[slider.id] = {'total': 3, 'average': .8, 'own': true};
      await _phone(tester, _layer(slider));
      await tester.pumpAndSettle();
      expect(average, findsNothing);
      await tester.tap(find.text('3 answers · Show results'));
      await tester.pumpAndSettle();
      expect(find.text('Average 80% · 3 answers'), findsOneWidget);
      expect(server.slides, isEmpty);
    });

    testWidgets('moves inside a carousel without turning the page', (
      tester,
    ) async {
      final pages = PageController();
      addTearDown(pages.dispose);
      await _phone(
        tester,
        PageView(
          controller: pages,
          children: [_layer(_slider()), const SizedBox()],
        ),
      );
      await tester.drag(track, const Offset(-90, 0));
      await tester.pumpAndSettle();
      expect(server.slides, hasLength(1));
      expect(pages.page, 0);
      await tester.drag(find.byType(PageView), const Offset(-300, 200));
      await tester.dragFrom(const Offset(350, 40), const Offset(-300, 0));
      await tester.pumpAndSettle();
      expect(pages.page, 1);
    });

    testWidgets('a story waits for the finger', (tester) async {
      final slider = _slider();
      server.rows.add({...slider.toRow(), 'story_id': 's1'});
      await _phone(tester, _story(['s1', 's2']));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      final finger = await tester.startGesture(tester.getCenter(track));
      await finger.moveBy(const Offset(30, 0));
      await tester.pump();
      await finger.moveBy(const Offset(10, 0));
      await tester.pump(const Duration(seconds: 9));
      expect(track, findsOneWidget);
      await finger.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(server.slides, hasLength(1));
      await tester.pump(const Duration(seconds: 6));
      await tester.pump(const Duration(milliseconds: 100));
      expect(track, findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('question', () {
    testWidgets('an answer is sent, and the card says so', (tester) async {
      final busy = <bool>[];
      await _phone(tester, _layer(_question(), onBusy: busy.add));
      await tester.tap(find.text('Write an answer'));
      await tester.pumpAndSettle();
      expect(busy, [true]);
      expect(find.textContaining('your answer and your name'), findsOneWidget);
      await tester.tap(find.byKey(const Key('answer-send')));
      await tester.pumpAndSettle();
      expect(server.sent, isEmpty);
      await tester.enterText(find.byKey(const Key('answer-text')), ' Squats ');
      await tester.pump();
      await tester.tap(find.byKey(const Key('answer-send')));
      await tester.pumpAndSettle();
      expect(server.sent, ['Squats']);
      expect(find.byKey(const Key('answer-text')), findsNothing);
      expect(find.text('Answer sent'), findsOneWidget);
      expect(busy, [true, false]);
    });

    testWidgets('a problem keeps what was written', (tester) async {
      server.fails = StateError('You already sent five answers');
      await _phone(tester, _layer(_question()));
      await tester.tap(find.byKey(const Key('question-open')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('answer-text')), 'Six');
      await tester.pump();
      await tester.tap(find.byKey(const Key('answer-send')));
      await tester.pumpAndSettle();
      expect(find.text('You already sent five answers here.'), findsOneWidget);
      expect(find.text('Six'), findsOneWidget);
    });

    testWidgets('its author reads, opens and deletes answers', (tester) async {
      final opened = <String>[];
      final before = openStickerProfile;
      openStickerProfile = (_, name) async => opened.add(name);
      addTearDown(() => openStickerProfile = before);
      final question = _question();
      server
        ..numbers_[question.id] = {'total': 2, 'own': true}
        ..written = [
          for (final name in ['ana', 'marko'])
            {
              'id': name,
              'user_id': 'id-$name',
              'username': name,
              'photo_url': '',
              'body': 'By $name',
            },
        ];
      await _phone(tester, _layer(question));
      await tester.pumpAndSettle();
      await tester.tap(find.text('2 answers'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('By ana'));
      expect(opened, ['ana']);
      await tester.tap(find.byKey(const Key('answer-report-ana')));
      await tester.pumpAndSettle();
      final report = tester.widget<ReportContentSheet>(
        find.byType(ReportContentSheet),
      );
      expect(
        [report.contentId, report.authorId, report.evidence],
        ['ana', 'id-ana', 'By ana'],
      );
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('answer-delete-marko')));
      await tester.pumpAndSettle();
      expect(server.written, hasLength(2));
      await tester.tap(find.byKey(const Key('answer-delete-yes-marko')));
      await tester.pumpAndSettle();
      expect(server.written.single['id'], 'ana');
      expect(find.text('By marko'), findsNothing);
    });
  });

  testWidgets('a mention opens the person, also after a new name', (
    tester,
  ) async {
    final opened = <String>[];
    final before = openStickerProfile;
    openStickerProfile = (_, name) async => opened.add(name);
    addTearDown(() => openStickerProfile = before);
    final mention = _sticker(StickerKind.mention, {
      'title': 'old_name',
      'user_id': 'a',
    });
    await _phone(tester, _layer(mention));
    await tester.tap(find.text('@old_name'));
    await tester.pumpAndSettle();
    server.name = null;
    await tester.tap(find.text('@old_name'));
    await tester.pumpAndSettle();
    expect(opened, ['new_name', 'old_name']);
  });

  testWidgets('a place opens its map', (tester) async {
    await _phone(
      tester,
      _layer(placeSticker(await _Source().place(_Element()) as FFPlace)),
    );
    expect(find.text('Miami, United States'), findsOneWidget);
    await tester.tap(find.text('Iron Gym'));
    await tester.pumpAndSettle();
    expect(find.text('Open in maps'), findsOneWidget);
  });

  group('placing', () {
    List<MediaSticker>? result;
    late _Source source;

    Future<void> choose(
      WidgetTester tester,
      StickerKind kind, {
      List<MediaSticker> stickers = const [],
    }) async {
      result = null;
      source = _Source();
      await _phone(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await placeStickers(
              context,
              pictures: const [StickerPicture(ratio: .8)],
              stickers: stickers,
              source: source,
            ),
            child: const Text('open'),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      if (stickers.isNotEmpty) return;
      final choice = find.byKey(Key('sticker-${kind.name}'));
      await tester.ensureVisible(choice);
      await tester.pumpAndSettle();
      await tester.tap(choice);
      await tester.pumpAndSettle();
    }

    Future<void> done(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('stickers-done')));
      await tester.pumpAndSettle();
    }

    testWidgets('a slider has a question and an emoji', (tester) async {
      await choose(tester, StickerKind.slider);
      await tester.tap(find.byKey(const Key('question-done')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('question-text')), 'Legs?');
      await tester.tap(find.byKey(const Key('slider-emoji-1')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('question-done')));
      await tester.pumpAndSettle();
      await done(tester);
      expect(result!.single.kind, StickerKind.slider);
      expect(result!.single.data, {'title': 'Legs?', 'emoji': '💪'});
    });

    testWidgets('a person is found by name', (tester) async {
      await choose(tester, StickerKind.mention);
      expect(find.text('@ana'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('mention-search')), 'mar');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(source.asked, ['', 'mar']);
      expect(find.text('@ana'), findsNothing);
      await tester.tap(find.text('@marko'));
      await tester.pumpAndSettle();
      await done(tester);
      expect(result!.single.data, {'title': 'marko', 'user_id': 'id-marko'});
    });

    testWidgets('a place keeps its name and where it is', (tester) async {
      await choose(tester, StickerKind.location);
      await done(tester);
      expect(result!.single.data, {
        'title': 'Iron Gym',
        'area': 'Miami, United States',
        'lat': 25.7,
        'lng': -80.2,
      });
    });

    testWidgets('a question changes until someone answers', (tester) async {
      final question = _question();
      await choose(tester, StickerKind.question, stickers: [question]);
      await tester.tap(find.byKey(Key('placed-${question.id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('media-tool-edit')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('question-text')), 'Other?');
      await tester.pump();
      await tester.tap(find.byKey(const Key('question-done')));
      await tester.pumpAndSettle();
      expect(find.text('Other?'), findsOneWidget);
      server.numbers_[question.id] = {'total': 1, 'own': true};
      StickerRepository.instance = StickerRepository(server: server)
        ..numbersOf(question.id);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('media-tool-edit')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.textContaining('already answered'), findsOneWidget);
    });
  });

  testWidgets('a notification can open the story it is about', (tester) async {
    server.rows.add({..._question().toRow(), 'story_id': 's2'});
    await _phone(tester, _story(['s1', 's2'], first: 's2'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const Key('question-open')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  group('reporting a story', () {
    final flag = find.byKey(const ValueKey('report-story'));

    Future<void> open(WidgetTester tester, List<String> ids) async {
      await _phone(tester, _story(ids));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(flag);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    testWidgets('keeps the story that is shown, and waits', (tester) async {
      await open(tester, ['s1', 's2']);
      await tester.pump(const Duration(seconds: 9));
      final report = tester.widget<ReportContentSheet>(
        find.byType(ReportContentSheet),
      );
      expect(report.contentId, 's1');
      expect(report.authorId, 'coach');
      expect(report.evidence, 'https://x/story.jpg');
      Navigator.pop(tester.element(find.byType(ReportContentSheet)), false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(flag, findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('closes the stories of someone who is blocked', (tester) async {
      await open(tester, ['s1', 's2']);
      Navigator.pop(tester.element(find.byType(ReportContentSheet)), true);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(flag, findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('is not there on the own story', (tester) async {
      await _phone(tester, _story(['s1'], author: 'me'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(flag, findsNothing);
      expect(find.byKey(const ValueKey('delete-story')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    test('says what it was, in kinds the live database knows', () {
      expect(ReportedContentType.story.databaseValue, 'account');
      expect(ReportedContentType.answer.databaseValue, 'account');
      expect(
        reportDetails(ReportedContentType.answer, 'Bad words', 'Please look'),
        '[answer] Bad words\nPlease look',
      );
      expect(reportDetails(ReportedContentType.post, '', 'x'), 'x');
    });
  });

  test('notifications say what happened', () {
    String text(String type, {String? story}) => NotificationsWidget.actionOf(
      AppNotification({'type': type, 'story_id': story}),
    );
    expect(text('mention'), 'mentioned you in a post');
    expect(text('mention', story: 's'), 'mentioned you in a story');
    expect(text('answer'), 'answered your question');
    expect(text('tag'), 'tagged you in a post');
    expect(text('like'), 'liked your post');
    expect(text('comment'), 'commented on your post');
    expect(text('follow'), 'started following you');
    // The names that the database and older versions use.
    expect(text('Post_Like'), 'liked your post');
    expect(text('Comment_Like'), 'liked your comment');
    expect(text('Post_Comment'), 'commented on your post');
    expect(
      NotificationsWidget.actionOf(
        AppNotification({'type': 'mention', 'post_id': 'p', 'comment_id': 'c'}),
      ),
      'mentioned you in a comment',
    );
    // The first version called everything it did not know a like.
    expect(text('something new'), 'sent you a new notification');

    IconData sign(String type) =>
        NotificationsWidget.signOf(AppNotification({'type': type})).$1;
    expect(sign('like'), Icons.favorite_rounded);
    for (final type in ['tag', 'mention', 'answer', 'Post_Comment', 'follow', 'x']) {
      expect(sign(type), isNot(Icons.favorite_rounded), reason: type);
      expect(serbianUi[text(type)], isNotNull, reason: type);
    }
  });
}

class _Element extends Fake implements BuildContext {}
