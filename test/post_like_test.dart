import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_feed/backend/backend.dart';
import 'package:gym_feed/components/post_card/like_burst.dart';
import 'package:gym_feed/components/post_card/post_like_mixin.dart';
import 'package:gym_feed/components/post_media_frame/post_media_frame.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

// ignore: subtype_of_sealed_class
class _Ref implements DocumentReference<Object?> {
  _Ref(this.id);

  @override
  final String id;

  @override
  String get path => 'posts/$id';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Video extends VideoPlayerPlatform {
  final calls = <String>[];

  @override
  Future<void> init() async {}
  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async => 1;
  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => Stream.value(
    VideoEvent(
      eventType: VideoEventType.initialized,
      duration: const Duration(seconds: 10),
      size: const Size(80, 100),
    ),
  );
  @override
  Widget buildViewWithOptions(VideoViewOptions options) =>
      const ColoredBox(color: Colors.blue);
  @override
  Future<void> play(int playerId) async => calls.add('play');
  @override
  Future<void> pause(int playerId) async => calls.add('pause');
  @override
  Future<void> setLooping(int playerId, bool looping) async {}
  @override
  Future<void> setVolume(int playerId, double volume) async {}
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}
  @override
  Future<Duration> getPosition(int playerId) async =>
      const Duration(seconds: 1);
  @override
  Future<void> seekTo(int playerId, Duration position) async {}
  @override
  Future<void> dispose(int playerId) async {}
}

class _Card extends StatefulWidget {
  const _Card({this.allowed = true, this.video = false, this.onTap});
  final bool allowed;
  final bool video;
  final VoidCallback? onTap;
  @override
  State<_Card> createState() => _CardState();
}

class _CardState extends State<_Card> with PostLikeMixin<_Card> {
  final saves = <bool>[];
  Completer<void>? wait;

  @override
  final PostsRecord likePost = PostsRecord.getDocumentFromData(
    <String, dynamic>{},
    _Ref('p'),
  );
  @override
  bool get likesAllowed => widget.allowed;
  @override
  bool get commentsAllowed => true;
  @override
  Future<void> saveLike(String postId, bool like) async {
    saves.add(like);
    await wait?.future;
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      SizedBox(
        width: 360,
        height: 450,
        child: PostMediaFrame(
          photoUrl: widget.video ? '' : 'https://example.invalid/a.jpg',
          videoUrl: widget.video ? 'https://example.invalid/a.mp4' : '',
          aspectRatio: 0.8,
          onTap: widget.onTap,
          onDoubleTap: doubleTapLike,
          overlays: [LikeBurst(taps: likeBursts)],
        ),
      ),
      Text('$likeCount $liked'),
    ],
  );
}

Future<_CardState> _show(WidgetTester tester, _Card card) async {
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: card)));
  return tester.state(find.byType(_Card));
}

Future<void> _doubleTap(WidgetTester tester) async {
  final middle = tester.getCenter(find.byType(PostMediaFrame));
  await tester.tapAt(middle);
  await tester.pump(const Duration(milliseconds: 80));
  await tester.tapAt(middle);
  await tester.pump();
}

/// Lets the picture, tap and video timers finish.
Future<void> _finish(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 12));
  while (tester.takeException() != null) {}
}

void main() {
  for (final video in [false, true]) {
    testWidgets('double tap likes a ${video ? 'video' : 'photo'} at once', (
      tester,
    ) async {
      var opened = 0;
      final card = await _show(
        tester,
        _Card(video: video, onTap: () => opened++),
      );
      card.wait = Completer<void>();
      await _doubleTap(tester);
      await tester.pump(const Duration(milliseconds: 16));

      // Shown while the server has not answered yet.
      expect(find.text('1 true'), findsOneWidget);
      expect(find.byKey(const Key('like-burst')), findsOneWidget);
      expect(card.saves, [true]);
      expect(opened, 0);

      card.wait!.complete();
      await tester.pump(const Duration(milliseconds: 1100));
      expect(find.byKey(const Key('like-burst')), findsNothing);
      await _finish(tester);
    });

    testWidgets('one tap on a ${video ? 'video' : 'photo'} opens the post', (
      tester,
    ) async {
      var opened = 0;
      final card = await _show(
        tester,
        _Card(video: video, onTap: () => opened++),
      );
      await tester.tapAt(
        tester.getTopLeft(find.byType(PostMediaFrame)) + const Offset(60, 60),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(opened, 1);
      expect(card.saves, isEmpty);
      await _finish(tester);
    });
  }

  testWidgets('a second double tap keeps the like', (tester) async {
    final card = await _show(tester, const _Card());
    await _doubleTap(tester);
    await tester.pump(const Duration(milliseconds: 500));
    await _doubleTap(tester);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('1 true'), findsOneWidget);
    expect(find.byKey(const Key('like-burst')), findsOneWidget);
    expect(card.saves, [true]);
    await _finish(tester);
  });

  testWidgets('a tap while saving is saved afterwards', (tester) async {
    final card = await _show(tester, const _Card());
    card.wait = Completer<void>();
    unawaited(card.setLike('p', true));
    unawaited(card.setLike('p', false));
    await tester.pump();
    expect(find.text('0 false'), findsOneWidget);
    expect(card.saves, [true]);
    card.wait!.complete();
    await tester.pump();
    await tester.pump();
    expect(card.saves, [true, false]);
    expect(card.liked, isFalse);
    await _finish(tester);
  });

  testWidgets('a failed like is taken back', (tester) async {
    final card = await _show(tester, const _Card());
    card.wait = Completer<void>();
    await _doubleTap(tester);
    expect(find.text('1 true'), findsOneWidget);
    card.wait!.completeError(PlatformException(code: 'offline'));
    await tester.pump();
    await tester.pump();
    expect(find.text('0 false'), findsOneWidget);
    expect(find.byType(SnackBar), findsOneWidget);
    await _finish(tester);
  });

  testWidgets('no like when the owner turned likes off', (tester) async {
    final card = await _show(tester, const _Card(allowed: false));
    await _doubleTap(tester);
    await tester.pump(const Duration(milliseconds: 50));
    expect(card.saves, isEmpty);
    expect(find.byKey(const Key('like-burst')), findsNothing);
    await _finish(tester);
  });

  testWidgets('a photo is opened at the size of the screen', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(400, 860), devicePixelRatio: 3),
        child: Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      ),
    );
    // Fills the card.
    expect(
      postPhotoPixels(context, frame: const Size(376, 470), mediaRatio: 0.8),
      1128,
    );
    // A tall one is shown narrower than the card.
    expect(
      postPhotoPixels(context, frame: const Size(376, 500), mediaRatio: 9 / 16),
      844,
    );
  });

  testWidgets('double tap on the play button of a running video likes it', (
    tester,
  ) async {
    final before = VideoPlayerPlatform.instance;
    final video = _Video();
    VideoPlayerPlatform.instance = video;
    addTearDown(() => VideoPlayerPlatform.instance = before);

    final card = await _show(tester, const _Card(video: true));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 700));
    final play = find.byKey(const Key('feed-video-play-pause'));
    expect(play, findsOneWidget);
    video.calls.clear();

    await _doubleTap(tester);
    await tester.pump(const Duration(milliseconds: 400));
    expect(card.liked, isTrue);
    expect(video.calls, isEmpty);

    // One tap there still plays or pauses.
    await tester.tap(play);
    await tester.pump(const Duration(milliseconds: 400));
    expect(video.calls, hasLength(1));
    expect(card.saves, [true]);
    await _finish(tester);
  });
}
