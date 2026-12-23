import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_feed/components/post_media_frame/post_media_frame.dart';
import 'package:gym_feed/custom_code/widgets/feed_video_player.dart';
import 'package:gym_feed/pages/core_pages/feed/feed_model.dart';

void main() {
  testWidgets('a slow answer holds Home for at most 0.3 seconds',
      (tester) async {
    final slow = Completer<void>();
    var shown = false;
    unawaited(FeedModel.waitForExtras([slow.future, Future<void>.value()])
        .then((_) => shown = true));
    await tester.pump(const Duration(milliseconds: 250));
    expect(shown, isFalse);
    await tester.pump(const Duration(milliseconds: 60));
    expect(shown, isTrue);
    slow.complete();
    await tester.pump();
  });

  testWidgets('a quick answer does not hold Home', (tester) async {
    var shown = false;
    unawaited(FeedModel.waitForExtras([Future<void>.value()])
        .then((_) => shown = true));
    await tester.pump();
    expect(shown, isTrue);
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('a video cover is opened at the size of the screen',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 340,
          child: PostMediaFrame(
            videoUrl: 'https://example.invalid/a.mp4',
            thumbnailUrl: 'https://example.invalid/a.jpg',
            aspectRatio: 4 / 5,
          ),
        ),
      ),
    ));
    expect(
        tester
            .widget<FeedVideoPlayer>(find.byType(FeedVideoPlayer))
            .thumbnailPixels,
        1020);
    final cover = tester.widget<CachedNetworkImage>(find.descendant(
        of: find.byType(FeedVideoPlayer),
        matching: find.byType(CachedNetworkImage)));
    expect(cover.memCacheWidth, 1020);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 11));
  });
}
