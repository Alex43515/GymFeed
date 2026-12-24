import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_feed/backend/media/media_color.dart';
import 'package:gym_feed/backend/media/photo_details.dart';
import 'package:gym_feed/backend/supabase/repositories/sticker_repository.dart';
import 'package:gym_feed/components/stickers/sticker_cards.dart';
import 'package:gym_feed/components/stickers/sticker_choice.dart';
import 'package:gym_feed/custom_code/widgets/media_edit_tools.dart';
import 'package:gym_feed/custom_code/widgets/video_cover_screen.dart';

/// Left half dark grey, right half light grey.
Future<ui.Image> _halves(int width, int height) {
  final recorder = ui.PictureRecorder();
  Canvas(recorder)
    ..drawRect(Rect.fromLTWH(0, 0, width / 2, height.toDouble()),
        Paint()..color = const Color(0xFF606060))
    ..drawRect(
        Rect.fromLTWH(width / 2, 0, width / 2, height.toDouble()),
        Paint()..color = const Color(0xFFA0A0A0));
  return recorder.endRecording().toImage(width, height);
}

Future<int Function(int x, int y)> _red(ui.Image image) async {
  final data = (await image.toByteData())!;
  final width = image.width;
  return (x, y) => data.getUint8((y * width + x) * 4);
}

void main() {
  testWidgets('sharpness makes an edge clearer and leaves even parts alone',
      (tester) async {
    await tester.runAsync(() async {
      final photo = await _halves(1400, 700);
      final sharp =
          await drawPhotoDetails(photo, sharpness: 1).toImage(1400, 700);
      final before = await _red(photo), after = await _red(sharp);
      expect(after(699, 350), lessThan(before(699, 350) - 4));
      expect(after(700, 350), greaterThan(before(700, 350) + 4));
      expect(after(200, 350), closeTo(before(200, 350), 2));
      expect(after(1200, 350), closeTo(before(1200, 350), 2));
    });
  });

  testWidgets('dark edges leave the middle as it was', (tester) async {
    await tester.runAsync(() async {
      final photo = await _halves(400, 600);
      final dark =
          await drawPhotoDetails(photo, vignette: 1).toImage(400, 600);
      final before = await _red(photo), after = await _red(dark);
      expect(after(190, 300), closeTo(before(190, 300), 1));
      expect(after(2, 2), lessThan(before(2, 2) * 0.5));
      expect(after(397, 597), lessThan(before(397, 597) * 0.5));
    });
  });

  testWidgets('the file keeps the size of the photo', (tester) async {
    await tester.runAsync(() async {
      final photo = await _halves(120, 80);
      final png = (await photo.toByteData(format: ui.ImageByteFormat.png))!
          .buffer
          .asUint8List();
      final bytes = await photoWithDetails(png, sharpness: 0.5, vignette: 0.5);
      final codec = await ui.instantiateImageCodec(bytes);
      final image = (await codec.getNextFrame()).image;
      expect((image.width, image.height), (120, 80));
    });
  });

  testWidgets('a cover from the gallery gets the shape of the video',
      (tester) async {
    await tester.runAsync(() async {
      final photo = await _halves(800, 400);
      final Uint8List cover =
          await coverFromPicture(photo, const Size(1080, 1920));
      final codec = await ui.instantiateImageCodec(cover);
      final image = (await codec.getNextFrame()).image;
      expect(image.width / image.height, closeTo(9 / 16, 0.01));
      final red = await _red(image);
      expect(red(10, 100), closeTo(0x60, 6));
      expect(red(image.width - 10, 100), closeTo(0xA0, 6));
    });
  });

  testWidgets('a video offers only what its tool can do', (tester) async {
    Future<void> show(bool colorsOnly) => tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 1200,
              child: MediaAdjustTools(
                values: const {},
                colorsOnly: colorsOnly,
                onChanged: (_) {},
              ),
            ),
          ),
        ));
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await show(true);
    expect(find.byKey(const Key('media-adjust-sharpness')), findsNothing);
    await show(false);
    expect(find.byKey(const Key('media-adjust-sharpness')), findsOneWidget);
    expect(find.byKey(const Key('media-adjust-vignette')), findsOneWidget);
    expect(MediaAdjustment.sharpness.colors(1), sameColors);
  });

  group('countdown', () {
    testWidgets('counts, and says when it has started', (tester) async {
      var now = DateTime.utc(2027, 1, 1, 10);
      Widget card(DateTime? at) => MaterialApp(
            home: Scaffold(
              body: Center(
                child: CountdownSticker(title: 'Trka', at: at, now: () => now),
              ),
            ),
          );
      await tester.pumpWidget(card(DateTime.utc(2027, 1, 3, 12, 30)));
      for (final text in ['2', '02', '30', 'days', 'hours']) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      now = DateTime.utc(2027, 1, 3, 12, 29, 55);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('05'), findsOneWidget);
      expect(find.text('sec'), findsOneWidget);
      now = DateTime.utc(2027, 1, 3, 12, 30);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('It has started!'), findsOneWidget);
      await tester.pumpWidget(card(null));
      expect(find.text('It has started!'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('is offered in a story and not on a post', (tester) async {
      MediaSticker? made;
      Future<void> open(bool story) async {
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async =>
                    made = await chooseSticker(context, story: story),
                child: const Text('open'),
              ),
            ),
          ),
        ));
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
      }

      await open(false);
      expect(find.byKey(const Key('sticker-countdown')), findsNothing);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      await open(true);
      await tester.ensureVisible(find.byKey(const Key('sticker-countdown')));
      await tester.tap(find.byKey(const Key('sticker-countdown')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('countdown-name')), 'Trka');
      await tester.pump();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(made?.kind, StickerKind.countdown);
      expect(made?.data['title'], 'Trka');
      expect('${made?.data['at']}',
          matches(RegExp(r'^20\d\d-\d\d-\d\dT\d\d:\d\d:\d\d(\.\d+)?Z$')));
    });
  });
}
