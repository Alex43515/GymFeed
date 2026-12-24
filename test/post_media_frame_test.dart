import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_feed/components/post_media_frame/post_media_frame.dart';

Size frameFor(double? ratio, {bool expanded = false, double maxHeight = 660}) =>
    postMediaFrameSize(
      width: 390,
      maxHeight: maxHeight,
      mediaRatio: ratio,
      expanded: expanded,
    );

Widget host(PostMediaFrame frame) => MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Center(child: SizedBox(width: 390, child: frame)),
        ),
      ),
    );

void usePhoneScreen(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.reset);
}

void main() {
  setUp(MediaAspectRatioCache.clear);

  group('frame size', () {
    test('follows the media between 3:4 and 1.91:1', () {
      for (final ratio in [3 / 4, 4 / 5, 1.0, 16 / 9, 1.91]) {
        final size = frameFor(ratio);
        expect(size.width, 390);
        expect(size.width / size.height, closeTo(ratio, 0.001));
      }
    });

    test('limits very tall and very wide media in a list', () {
      expect(frameFor(9 / 16).height, closeTo(520, 0.01));
      expect(frameFor(3).height, closeTo(390 / 1.91, 0.01));
    });

    test('single post keeps the full shape but never exceeds the limit', () {
      expect(frameFor(3, expanded: true).height, closeTo(130, 0.01));
      expect(
        frameFor(9 / 16, expanded: true, maxHeight: 800).height,
        closeTo(390 * 16 / 9, 0.01),
      );
      expect(frameFor(9 / 16, expanded: true, maxHeight: 600).height, 600);
    });

    test('missing or broken sizes use the fallback', () {
      for (final ratio in [null, 0.0, -1.0, double.nan, double.infinity]) {
        expect(frameFor(ratio).height, closeTo(390 / 0.8, 0.01));
      }
      expect(mediaAspectRatio(1080, 1350), closeTo(0.8, 0.001));
      expect(mediaAspectRatio(0, 10), isNull);
      expect(mediaAspectRatio(null, 10), isNull);
    });
  });

  testWidgets(
      'a 9:16 photo is shown whole in the GymFeed card, a 4:5 one fills it',
      (tester) async {
    usePhoneScreen(tester);

    await tester.pumpWidget(host(const PostMediaFrame(
      photoUrl: 'https://example.com/tall.jpg',
      aspectRatio: 9 / 16,
    )));
    BoxFit? fit() =>
        tester.widget<CachedNetworkImage>(find.byType(CachedNetworkImage)).fit;
    expect(fit(), BoxFit.contain);
    expect(
        tester
            .widget<ClipRRect>(find.descendant(
                of: find.byKey(const Key('post-media-frame')),
                matching: find.byType(ClipRRect)))
            .borderRadius,
        BorderRadius.circular(20));
    expect(tester.getSize(find.byKey(const Key('post-media-frame'))).height,
        closeTo(520, 0.5));

    await tester.pumpWidget(host(const PostMediaFrame(
      key: Key('second'),
      photoUrl: 'https://example.com/portrait.jpg',
      aspectRatio: 4 / 5,
    )));
    expect(fit(), BoxFit.cover);
    expect(tester.getSize(find.byKey(const Key('post-media-frame'))).height,
        closeTo(487.5, 0.5));
  });

  testWidgets('a remembered shape is used on the first frame', (tester) async {
    usePhoneScreen(tester);
    MediaAspectRatioCache.write('https://example.com/square.jpg', 1);
    await tester.pumpWidget(
        host(const PostMediaFrame(photoUrl: 'https://example.com/square.jpg')));
    expect(tester.getSize(find.byKey(const Key('post-media-frame'))),
        const Size(390, 390));
  });

  testWidgets('tap uses the handler, or opens the whole photo', (tester) async {
    usePhoneScreen(tester);
    var taps = 0;
    await tester.pumpWidget(host(PostMediaFrame(
      photoUrl: 'https://example.com/a.jpg',
      aspectRatio: 1,
      onTap: () => taps++,
    )));
    await tester.tap(find.byType(PostMediaFrame));
    await tester.pump(const Duration(seconds: 1));
    expect(taps, 1);
    expect(find.byType(FullScreenPostMedia), findsNothing);

    await tester.pumpWidget(host(const PostMediaFrame(
      key: Key('details'),
      photoUrl: 'https://example.com/b.jpg',
      aspectRatio: 1,
    )));
    await tester.tap(find.byType(PostMediaFrame));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(FullScreenPostMedia), findsOneWidget);
    await tester.tap(find.byKey(const Key('post-media-close')));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(FullScreenPostMedia), findsNothing);
  });
}
