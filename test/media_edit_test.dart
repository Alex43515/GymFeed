import 'dart:async';
import 'dart:io' show File;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
// ignore: implementation_imports
import 'package:google_fonts/src/google_fonts_base.dart' as fonts;
import 'package:gym_feed/backend/media/media_color.dart';
import 'package:gym_feed/backend/media/media_drawing.dart';
import 'package:gym_feed/backend/media/media_picture.dart';
import 'package:gym_feed/backend/media/media_text.dart';
import 'package:gym_feed/backend/media/video_cut.dart';
import 'package:gym_feed/backend/media/video_parts.dart';
import 'package:gym_feed/backend/media/video_edit.dart';
import 'package:gym_feed/backend/media/video_export.dart';
import 'package:gym_feed/backend/media/video_preparation.dart';
import 'package:gym_feed/backend/media/voice_recorder.dart';
import 'package:gym_feed/custom_code/widgets/editor_surroundings.dart';
import 'package:gym_feed/custom_code/widgets/media_edit_screen.dart';
import 'package:gym_feed/custom_code/widgets/photos_filter_screen.dart';
import 'package:gym_feed/custom_code/widgets/video_trim_screen.dart';
import 'package:gym_feed/flutter_flow/serbian_ui.dart';
import 'package:pro_image_editor/pro_image_editor.dart';
import 'package:pro_video_editor/pro_video_editor.dart' as video;
import 'package:video_player/video_player.dart';

class _FakeTool implements VideoTool {
  @override
  Future<VideoInfo> read(String path) => throw UnimplementedError();
  @override
  Future<List<Uint8List>> frames(
    String path,
    List<Duration> times,
    Size size,
  ) async => throw UnsupportedError('no pictures');
  @override
  VideoPlayerController player(String path) =>
      throw UnsupportedError('no preview');
  @override
  Stream<double> progress(String id) => const Stream.empty();
  @override
  Future<Uint8List> render(video.VideoRenderData data) =>
      throw UnimplementedError();
  @override
  Future<String?> pick() async => null;
  @override
  Future<List<String>> pickSeveral(int most) => throw UnimplementedError();
  @override
  Future<String> renderFile(video.VideoRenderData data) =>
      throw UnimplementedError();
  @override
  VideoPlayerController voice(String path) => throw UnimplementedError();
  @override
  VoiceRecorder recorder() => throw UnimplementedError();
  @override
  Future<String> save(Uint8List video) async => '/cover.mp4';
  @override
  Future<void> remove(String path) async {}
  @override
  Future<void> cancel(String id) async {}
}

/// Tests have no internet, so every font for texts is Poppins from the app.
class _TestFonts implements AssetManifest {
  static const folder = 'test_fonts/';

  static Future<void> use() async {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    final messenger = binding.defaultBinaryMessenger;
    final poppins = await rootBundle.load('assets/fonts/Poppins-Bold.ttf');
    messenger.setMockMessageHandler('flutter/assets', (message) async {
      final name = const StringCodec().decodeMessage(message)!;
      if (name.startsWith(folder)) return poppins;
      return messenger.delegate.send('flutter/assets', message);
    });
    fonts.assetManifest = _TestFonts();
    GoogleFonts.config.allowRuntimeFetching = false;
  }

  @override
  List<String> listAssets() => [
    for (final font in MediaFont.values)
      for (final weight in const [
        'Regular',
        'Medium',
        'SemiBold',
        'Bold',
        'ExtraBold',
        'Black',
      ])
        '$folder${font.family.replaceAll(' ', '')}-$weight.ttf',
  ];

  @override
  List<AssetMetadata>? getAssetVariants(String key) => null;
}

Future<Uint8List> _picture(int width, int height, Color color) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawColor(color, BlendMode.src);
  final image = await recorder.endRecording().toImage(width, height);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  return bytes!.buffer.asUint8List();
}

/// Real work (pictures, other threads) needs real time to pass.
Future<void> _work(WidgetTester tester, {bool Function()? until}) async {
  for (var i = 0; i < 60; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump(const Duration(milliseconds: 300));
    if (i > 12 && (until?.call() ?? true)) return;
  }
}

Future<List<Object?>> _open(
  WidgetTester tester,
  Future<Object?> Function(BuildContext context) edit, {
  List<LocalizationsDelegate<dynamic>> texts = editorTexts,
}) async {
  final returned = <Object?>[];
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: texts,
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => returned.add(await edit(context)),
          child: const Text('open'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await _work(tester);
  return returned;
}

Future<void> _addText(WidgetTester tester, String text) async {
  await tester.tap(find.byKey(const Key('media-tool-text')));
  await _work(tester);
  await tester.enterText(find.byType(EditableText), text);
  await tester.pump();
}

Future<List<Object?>> _openVideo(
  WidgetTester tester, {
  PicturePicker pick = pickPicture,
}) => _open(
  tester,
  (context) => editVideo(
    context,
    // Ten seconds from the middle.
    parts: const VideoParts([
      VideoPart(
        path: '/a.mov',
        info: VideoInfo(
          size: Size(1080, 1920),
          duration: Duration(seconds: 20),
        ),
        start: Duration(seconds: 5),
        end: Duration(seconds: 15),
      ),
    ]),
    tool: _FakeTool(),
    pick: pick,
  ),
);

/// Red grows to the right and green downwards, so a color tells the place.
Future<Uint8List> _map(int width, int height) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  for (var y = 0; y < height; y += 4) {
    for (var x = 0; x < width; x += 4) {
      canvas.drawRect(
        Rect.fromLTWH(x * 1.0, y * 1.0, 4, 4),
        Paint()
          ..isAntiAlias = false
          ..color = Color.fromARGB(
            255,
            x * 255 ~/ width,
            y * 255 ~/ height,
            128,
          ),
      );
    }
  }
  final image = await recorder.endRecording().toImage(width, height);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  return bytes!.buffer.asUint8List();
}

/// The size of a finished photo and its color at parts of its width and
/// height.
Future<(Size, List<Color>)> _look(Uint8List photo, List<Offset> places) async {
  final codec = await ui.instantiateImageCodec(photo);
  final image = (await codec.getNextFrame()).image;
  final pixels = (await image.toByteData())!;
  return (
    Size(image.width * 1.0, image.height * 1.0),
    [
      for (final place in places)
        () {
          final x = (place.dx * image.width).floor();
          final y = (place.dy * image.height).floor();
          final at = (y * image.width + x) * 4;
          return Color.fromARGB(
            255,
            pixels.getUint8(at),
            pixels.getUint8(at + 1),
            pixels.getUint8(at + 2),
          );
        }(),
    ],
  );
}

/// Where the point at [place] of the finished video comes from.
Offset _source(VideoShape shape, Offset place) {
  final x = shape.mirrored ? 1 - place.dx : place.dx;
  final y = shape.upsideDown ? 1 - place.dy : place.dy;
  final before = switch (shape.turns) {
    1 => Offset(y, 1 - x),
    2 => Offset(1 - x, 1 - y),
    3 => Offset(1 - y, x),
    _ => Offset(x, y),
  };
  return shape.crop.topLeft +
      Offset(before.dx * shape.crop.width, before.dy * shape.crop.height);
}

ProImageEditorState _state(WidgetTester tester) =>
    tester.state<ProImageEditorState>(find.byType(ProImageEditor));

Future<void> _tapTool(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(Key(key)));
  // Laid out at the new place before it is touched.
  await tester.pump();
  await tester.tap(find.byKey(Key(key)));
  await _work(tester);
}

ExportedLayer _exported(TextLayer layer, {Size size = const Size(100, 40)}) =>
    ExportedLayer(
      layer: layer,
      bytes: Uint8List.fromList([1]),
      logicalSize: size,
    );

void main() {
  setUpAll(_TestFonts.use);

  test('every look and font is recognized when a text is opened again', () {
    for (final font in MediaFont.values) {
      for (final look in TextLook.values) {
        final text = MediaText(
          text: 'Čaša šećera, žurka i đaci 💪',
          font: font,
          look: look,
          color: mediaTextColors[2],
          align: TextAlign.right,
        );
        final again = MediaText.of(text.toLayer(maxWidth: 200));
        expect(again.text, text.text);
        expect(again.font, font);
        expect(again.look, look);
        expect(again.color, text.color);
        expect(again.align, TextAlign.right);
      }
    }
  });

  test('a background always leaves the text readable', () {
    for (final color in mediaTextColors) {
      final text = MediaText(color: color, look: TextLook.solid);
      final a = text.textColor.computeLuminance();
      final b = text.background.computeLuminance();
      final contrast = ((a > b ? a : b) + .05) / ((a > b ? b : a) + .05);
      expect(contrast, greaterThan(3), reason: '$color');
    }
  });

  test('a text lands on the same spot of the finished video', () {
    final layers = textsForVideo(
      [
        _exported(
          TextLayer(text: 'a', offset: const Offset(-50, 100))
            ..startTime = const Duration(seconds: 2)
            ..endTime = const Duration(seconds: 4)
            ..animations = TextMotion.pop.animations('a'),
        ),
        _exported(
          TextLayer(text: 'b')
            ..startTime = Duration.zero
            ..endTime = const Duration(seconds: 10),
        ),
      ],
      shown: const Size(270, 480),
      canvas: const Size(1080, 1920),
      length: const Duration(seconds: 10),
    );
    final first = layers.first;
    // The middle is (540, 960); the text moved by -50 and 100, four times.
    expect(first.size, const Size(400, 160));
    expect(first.offset, const Offset(540 - 200 - 200, 960 + 400 - 80));
    expect(first.startTime, const Duration(seconds: 2));
    expect(first.endTime, const Duration(seconds: 4));
    expect(first.animations.single.type, video.LayerAnimationType.scale);
    expect(layers.last.startTime, isNull);
    expect(layers.last.endTime, isNull);
  });

  test('typing becomes one picture after another without gaps', () {
    final layer = TextLayer(text: 'abc')
      ..startTime = const Duration(seconds: 1)
      ..endTime = const Duration(seconds: 5)
      ..animations = TextMotion.typing.animations('abc');
    final layers = textsForVideo(
      [
        ExportedLayer(
          layer: layer,
          bytes: Uint8List.fromList([9]),
          logicalSize: const Size(100, 40),
          revealBytes: {
            for (var i = 0; i < 3; i++)
              ExportedTextState(revealedLength: i): Uint8List.fromList([i]),
          },
        ),
      ],
      shown: const Size(100, 100),
      canvas: const Size(100, 100),
      length: const Duration(seconds: 10),
    );
    expect(layers.length, greaterThan(2));
    expect(layers.first.startTime, const Duration(seconds: 1));
    expect(layers.last.endTime, const Duration(seconds: 5));
    for (var i = 1; i < layers.length; i++) {
      expect(layers[i].startTime, layers[i - 1].endTime);
    }
    expect(layers.every((layer) => layer.animations.isEmpty), isTrue);
  });

  test('a paused text is shown after its animation', () {
    const length = Duration(seconds: 10);
    final layer = TextLayer(text: 'a')
      ..startTime = const Duration(seconds: 2)
      ..endTime = const Duration(seconds: 4)
      ..animations = TextMotion.fade.animations('a');
    expect(
      settledTime(layer, const Duration(seconds: 2), length),
      const Duration(milliseconds: 2400),
    );
    expect(
      settledTime(layer, const Duration(seconds: 4), length),
      lessThan(const Duration(milliseconds: 3600)),
    );
    expect(
      settledTime(layer, const Duration(seconds: 3), length),
      const Duration(seconds: 3),
    );
  });

  test('every choice has a Serbian name', () {
    for (final label in [
      ...MediaFont.values.map((value) => value.label),
      ...TextLook.values.map((value) => value.label),
      ...TextMotion.values.map((value) => value.label),
      ...MediaFilter.values.map((value) => value.label),
      ...MediaAdjustment.values.map((value) => value.label),
      'Any shape',
      ...DrawingTool.values.map((value) => value.label),
      'Draw',
      'Tap anything you added to choose when it shows.',
      'Filter for all photos',
      'Apply to all',
    ]) {
      expect(serbianUi[label], isNotNull, reason: label);
    }
  });

  testWidgets('an unchanged photo stays the same file', (tester) async {
    final photo = (await tester.runAsync(
      () => _picture(300, 400, const Color(0xFF3355AA)),
    ))!;
    final returned = await _open(
      tester,
      (context) => editPhoto(context, photo),
    );
    await tester.tap(find.text('Continue'));
    await _work(tester);
    expect(identical(returned.single, photo), isTrue);
  });

  testWidgets('a file that is no picture goes on without editing', (
    tester,
  ) async {
    final bytes = Uint8List.fromList(List.filled(40, 7));
    final returned = await _open(
      tester,
      (context) => editPhoto(context, bytes),
    );
    expect(identical(returned.single, bytes), isTrue);
  });

  testWidgets('a text becomes part of the photo', (tester) async {
    final photo = (await tester.runAsync(
      () => _picture(600, 800, const Color(0xFF3355AA)),
    ))!;
    final returned = await _open(
      tester,
      (context) => editPhoto(context, photo),
    );
    await _addText(tester, 'MMMM\nMMMM');
    await tester.tap(find.text('Background'));
    await tester.tap(find.byKey(const Key('media-color-4')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('media-text-done')));
    await _work(tester);
    expect(find.text('Edit photo'), findsOneWidget);
    await tester.tap(find.text('Continue'));
    await _work(tester, until: () => returned.isNotEmpty);

    final result = returned.single! as Uint8List;
    final (size, red, blue) = (await tester.runAsync(() async {
      final codec = await ui.instantiateImageCodec(result);
      final image = (await codec.getNextFrame()).image;
      final pixels = (await image.toByteData())!;
      var red = 0, blue = 0;
      for (var i = 0; i < pixels.lengthInBytes; i += 4) {
        final r = pixels.getUint8(i), b = pixels.getUint8(i + 2);
        if (r > 200 && b < 100) red++;
        if (b > 140 && r < 90) blue++;
      }
      final all = image.width * image.height;
      return (
        Size(image.width * 1.0, image.height * 1.0),
        red / all,
        blue / all,
      );
    }))!;
    expect(size, const Size(600, 800));
    expect(red, greaterThan(0.02));
    expect(blue, greaterThan(0.5));
  });

  testWidgets('a drawing ends up where the finger was', (tester) async {
    final photo = (await tester.runAsync(
      () => _picture(600, 800, const Color(0xFF3355AA)),
    ))!;
    final returned = await _open(
      tester,
      (context) => editPhoto(context, photo),
    );
    final shown = _state(tester).sizesManager.decodedImageSize;
    await _tapTool(tester, 'media-tool-draw');
    await tester.tap(find.byKey(const Key('media-color-4')));
    await tester.pump();
    final middle = tester.getCenter(
      find.byKey(const Key('media-drawing-board')),
    );
    Offset at(double x, double y) =>
        middle + Offset((x - 0.5) * shown.width, (y - 0.5) * shown.height);
    Future<void> draw(String tool, Offset from, Offset to) async {
      await tester.tap(find.byKey(Key('media-draw-$tool')));
      await tester.pump();
      final finger = await tester.startGesture(from);
      for (var i = 1; i <= 10; i++) {
        await finger.moveTo(Offset.lerp(from, to, i / 10)!);
      }
      await finger.up();
      await tester.pump();
    }

    await draw('pen', at(0.1, 0.2), at(0.4, 0.2));
    await draw('arrow', at(0.2, 0.9), at(0.8, 0.9));
    await draw('circle', at(0.5, 0.4), at(0.9, 0.6));
    await draw('pen', at(0.1, 0.7), at(0.4, 0.7));
    await tester.tap(find.byKey(const Key('media-draw-undo')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('media-edit-tool-done')));
    await _work(tester);
    final layer = _state(tester).activeLayers.single as PaintLayer;
    expect(layer.items, hasLength(3));

    await tester.tap(find.text('Continue'));
    await _work(tester, until: () => returned.isNotEmpty);
    final (size, colors) = (await tester.runAsync(
      () => _look(returned.single! as Uint8List, const [
        Offset(0.25, 0.2),
        Offset(0.5, 0.9),
        Offset(0.7, 0.4),
        Offset(0.5, 0.5),
        // Inside the circle, and the line that was taken back.
        Offset(0.7, 0.5),
        Offset(0.25, 0.7),
      ]),
    ))!;
    expect(size, const Size(600, 800));
    for (final (i, color) in colors.indexed) {
      final drawn = color.r > 0.75 && color.b < 0.45;
      expect(drawn, i < 4, reason: '$i $color');
    }
  });

  testWidgets('a photo lies on top of another photo', (tester) async {
    final (photo, small) = (await tester.runAsync(
      () async => (
        await _picture(600, 800, const Color(0xFF3355AA)),
        await _picture(200, 100, const Color(0xFFEE2211)),
      ),
    ))!;
    final returned = await _open(
      tester,
      (context) => editPhoto(context, photo, pick: () => readPicture(small)),
    );
    await _tapTool(tester, 'media-tool-photo');
    await _work(tester);
    final editor = _state(tester);
    expect(editor.activeLayers.single, isA<WidgetLayer>());
    await tester.tap(find.text('Continue'));
    await _work(tester, until: () => returned.isNotEmpty);
    final (size, colors) = (await tester.runAsync(
      () => _look(returned.single! as Uint8List, const [
        Offset(0.5, 0.5),
        Offset(0.28, 0.5),
        Offset(0.72, 0.5),
        // Half as wide, and as high as its own shape says.
        Offset(0.22, 0.5),
        Offset(0.5, 0.38),
        Offset(0.5, 0.62),
      ]),
    ))!;
    expect(size, const Size(600, 800));
    for (final (i, color) in colors.indexed) {
      expect(color.r > 0.8 && color.b < 0.2, i < 3, reason: '$i $color');
    }
  });

  testWidgets('a photo on a video has its own time, and can be copied', (
    tester,
  ) async {
    final small = (await tester.runAsync(
      () => _picture(200, 100, const Color(0xFFEE2211)),
    ))!;
    final returned = await _openVideo(tester, pick: () => readPicture(small));
    await _tapTool(tester, 'media-tool-photo');
    await _work(tester);
    final editor = _state(tester);
    if (editor.selectedLayer == null) {
      await tester.tapAt(tester.getCenter(find.byType(ProImageEditor)));
      await _work(tester);
    }
    expect(find.byKey(const Key('media-text-time')), findsOneWidget);
    expect(find.byKey(const Key('media-tool-edit')), findsNothing);
    await _tapTool(tester, 'media-tool-copy');
    expect(editor.activeLayers, hasLength(2));
    await _tapTool(tester, 'media-tool-delete');
    expect(editor.activeLayers, hasLength(1));
    editor.setLayerTimeline(
      index: 0,
      startTime: const Duration(seconds: 2),
      endTime: const Duration(seconds: 4),
    );
    await tester.tap(find.text('Continue'));
    await _work(tester, until: () => returned.isNotEmpty);
    final layer = (returned.single! as VideoEdit).layers.single;
    expect(layer.startTime, const Duration(seconds: 2));
    expect(layer.endTime, const Duration(seconds: 4));
    expect(layer.size!.width, closeTo(540, 12));
    expect(layer.size!.height, closeTo(270, 12));
  });

  testWidgets('a photo that cannot be opened changes nothing', (tester) async {
    await _openVideo(tester, pick: () async => throw StateError('broken'));
    await tester.tap(find.byKey(const Key('media-tool-photo')));
    // The message is gone after four seconds.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('This could not be added. Try again.'), findsOneWidget);
    expect(_state(tester).activeLayers, isEmpty);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a thin drawing is easy to touch, copy and delete', (
    tester,
  ) async {
    final returned = await _openVideo(tester);
    await _tapTool(tester, 'media-tool-draw');
    final board = find.byKey(const Key('media-drawing-board'));
    final middle = tester.getCenter(board);
    await tester.tap(find.byKey(const Key('media-draw-circle')));
    await tester.pump();
    final finger = await tester.startGesture(middle - const Offset(50, 40));
    await finger.moveTo(middle + const Offset(50, 40));
    await finger.up();
    // An arrow without a length is a touch by mistake.
    await tester.tap(find.byKey(const Key('media-draw-arrow')));
    await tester.pump();
    await tester.tapAt(middle);
    await tester.pump();
    await tester.tap(find.byKey(const Key('media-edit-tool-done')));
    await _work(tester);
    final editor = _state(tester);
    expect((editor.activeLayers.single as PaintLayer).items, hasLength(1));

    editor.clearLayerSelection();
    await _work(tester);
    expect(find.byKey(const Key('media-tool-copy')), findsNothing);
    // Ten points beside a line that is six wide.
    await tester.tapAt(middle + const Offset(40, 0));
    await _work(tester);
    expect(find.byKey(const Key('media-text-time')), findsOneWidget);
    expect(find.byKey(const Key('media-tool-edit')), findsNothing);
    await _tapTool(tester, 'media-tool-copy');
    expect(editor.activeLayers, hasLength(2));
    await _tapTool(tester, 'media-tool-delete');
    expect(editor.activeLayers, hasLength(1));

    await tester.tap(find.text('Continue'));
    await _work(tester, until: () => returned.isNotEmpty);
    final layer = (returned.single! as VideoEdit).layers.single;
    // A circle 100 by 80 on the screen, in the middle of 1080 by 1920.
    final center = layer.offset! + layer.size!.center(Offset.zero);
    expect((center - const Offset(540, 960)).distance, lessThan(3));
    expect(layer.size!.width / layer.size!.height, closeTo(114 / 94, 0.03));
  });

  testWidgets('one filter changes every photo', (tester) async {
    final photos = (await tester.runAsync(
      () async => [
        await _picture(300, 400, const Color(0xFFCC2020)),
        await _picture(2000, 1000, const Color(0xFF2020CC)),
      ],
    ))!;
    final returned = await _open(
      tester,
      (context) => choosePhotosFilter(context, photos),
    );
    await tester.tap(find.byKey(const Key('media-filter-warm')));
    await tester.pump();
    await tester.dragUntilVisible(
      find.byKey(const Key('media-filter-mono')),
      find.byType(ListView),
      const Offset(-120, 0),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('media-filter-mono')));
    await tester.pump();
    await tester.tap(find.text('Apply to all'));
    await _work(tester, until: () => returned.isNotEmpty);
    final (look, pictures) = returned.single! as (PhotoLook, List<Uint8List>);
    expect(look.filter, MediaFilter.mono);
    final sizes = <Size>[];
    for (final picture in pictures) {
      final (size, colors) = (await tester.runAsync(
        () => _look(picture, const [Offset(0.5, 0.5)]),
      ))!;
      sizes.add(size);
      expect(colors.single.r, closeTo(colors.single.b, 0.03));
    }
    // No larger than the upload keeps it.
    expect(sizes, const [Size(300, 400), Size(1440, 720)]);
  });

  testWidgets('leaving with a text asks first', (tester) async {
    final photo = (await tester.runAsync(
      () => _picture(300, 400, const Color(0xFF3355AA)),
    ))!;
    final returned = await _open(
      tester,
      (context) => editPhoto(context, photo),
    );
    await _addText(tester, 'Leg day');
    await tester.tap(find.byKey(const Key('media-text-done')));
    await _work(tester);
    await tester.tap(find.byKey(const Key('media-edit-close')));
    await _work(tester);
    expect(find.text('Leave without your changes?'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await _work(tester);
    expect(returned, isEmpty);
    await tester.tap(find.byKey(const Key('media-edit-close')));
    await _work(tester);
    await tester.tap(find.byKey(const Key('media-edit-leave')));
    await _work(tester);
    expect(returned, [null]);
  });

  testWidgets('a video text gets its time and animation', (tester) async {
    final returned = await _openVideo(tester);
    await _addText(tester, 'Novi rekord');
    await tester.tap(find.byKey(const Key('media-text-done')));
    await _work(tester);

    final editor = tester.state<ProImageEditorState>(
      find.byType(ProImageEditor),
    );
    if (editor.selectedLayer == null) {
      await tester.tapAt(tester.getCenter(find.byType(ProImageEditor)));
      await _work(tester);
    }
    expect(find.text('Shows from 0:00.0 to 0:10.0'), findsOneWidget);

    final strip = find.byType(VideoTrimStrip);
    final second = (tester.getSize(strip).width - 2 * 16) / 10;
    final finger = await tester.startGesture(
      tester.getCenter(find.byKey(const Key('video-trim-start'))),
    );
    await finger.moveBy(const Offset(20, 0));
    await finger.moveBy(Offset(second * 3 - 20, 0));
    await finger.up();
    await _work(tester);
    await tester.tap(find.text('Fade'));
    await _work(tester);

    // The whole drag is one step back, and so is the animation.
    expect(TextMotion.of(editor.activeLayers.single), TextMotion.fade);
    editor.undoAction();
    expect(TextMotion.of(editor.activeLayers.single), TextMotion.none);
    editor.undoAction();
    expect(
      editor.activeLayers.single.startTime ?? Duration.zero,
      Duration.zero,
    );
    editor
      ..redoAction()
      ..redoAction();
    await _work(tester);

    await tester.tap(find.text('Continue'));
    await _work(tester, until: () => returned.isNotEmpty);
    final layer = (returned.single! as VideoEdit).layers.single;
    expect(layer.startTime!.inMilliseconds, closeTo(3000, 80));
    expect(layer.endTime, isNull);
    expect(layer.animations.single.type, video.LayerAnimationType.fade);
    final box = layer.offset! & layer.size!;
    expect(box.center.dx, closeTo(540, 4));
    expect(box.center.dy, closeTo(960, 4));
    expect(layer.size!.width, greaterThan(200));
    // Enough pixels to stay sharp in the video.
    final picture = (await tester.runAsync(() async {
      final bytes = await layer.image.safeByteArray();
      return decodeImageFromList(bytes);
    }))!;
    expect(picture.width, greaterThan(layer.size!.width * 0.9));
  });

  test('the app gives the Copy and Paste menu its texts', () {
    // Flutter draws that menu above every page, outside of the editor.
    expect(
      File('lib/main.dart').readAsStringSync(),
      contains('...editorTexts'),
    );
  });

  testWidgets('a copied text can be pasted', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => switch (call.method) {
        'Clipboard.getData' => {'text': 'Nalepljeno'},
        'Clipboard.hasStrings' => {'value': true},
        _ => null,
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    if (kIsWeb) {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.contextMenu,
        (_) async => null,
      );
      await BrowserContextMenu.disableContextMenu();
    }
    await _openVideo(tester);
    await _addText(tester, 'Novi');
    await tester.longPress(find.byType(EditableText));
    await _work(tester);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Paste'));
    await _work(tester);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const Key('media-text-done')));
    await _work(tester);
    final editor = tester.state<ProImageEditorState>(
      find.byType(ProImageEditor),
    );
    expect(
      (editor.activeLayers.single as TextLayer).text,
      contains('Nalepljeno'),
    );
  });

  testWidgets('a text can be changed and deleted', (tester) async {
    await _openVideo(tester);
    await _addText(tester, 'Prvi');
    await tester.tap(find.byKey(const Key('media-text-done')));
    await _work(tester);
    final editor = tester.state<ProImageEditorState>(
      find.byType(ProImageEditor),
    );
    if (editor.selectedLayer == null) {
      await tester.tapAt(tester.getCenter(find.byType(ProImageEditor)));
      await _work(tester);
    }
    await tester.tap(find.byKey(const Key('media-tool-edit')));
    await _work(tester);
    await tester.enterText(find.byType(EditableText), 'Drugi');
    await tester.tap(find.byKey(const Key('media-text-done')));
    await _work(tester);
    final layer = editor.activeLayers.single as TextLayer;
    expect(layer.text, 'Drugi');
    expect(layer.opacity, 1);
    if (editor.selectedLayer == null) {
      await tester.tapAt(tester.getCenter(find.byType(ProImageEditor)));
      await _work(tester);
    }
    await tester.tap(find.byKey(const Key('media-tool-copy')));
    await _work(tester);
    expect(editor.activeLayers, hasLength(2));
    await tester.tap(find.byKey(const Key('media-tool-delete')));
    await _work(tester);
    expect(editor.activeLayers, hasLength(1));
  });

  test('colors join in order and fade from nothing', () {
    expect(combinedColors([]), isNull);
    expect(combinedColors([MediaFilter.original.colors]), isNull);
    expect(fadeColors(MediaFilter.mono.colors, 0), sameColors);
    for (final item in MediaAdjustment.values.where((one) => one.colorsOnly)) {
      expect(combinedColors([item.colors(0)]), isNull, reason: item.name);
      expect(combinedColors([item.colors(1)]), isNotNull, reason: item.name);
    }
    // Black stays black for bright parts, white stays white for dark parts.
    expect(MediaAdjustment.highlights.colors(1)[4], 0);
    final dark = MediaAdjustment.shadows.colors(1);
    expect(dark[0] * 255 + dark[4], closeTo(255, 0.001));
    // Black and white gives three equal channels.
    final mono = MediaFilter.mono.colors;
    expect(mono.sublist(0, 5), mono.sublist(5, 10));
    expect(mono.sublist(0, 5), mono.sublist(10, 15));
  });

  test('a video shape stays inside the video on even pixels', () {
    final shape = VideoShape(
      video: const Size(1080, 1920),
      crop: const Rect.fromLTWH(3.4, 900, 1079.8, 1030.7),
      turns: -1,
      mirrored: true,
    );
    expect(shape.crop.width % 2, 0);
    expect(shape.crop.height % 2, 0);
    expect(shape.crop.right, lessThanOrEqualTo(1080));
    expect(shape.crop.bottom, lessThanOrEqualTo(1920));
    expect(shape.turns, 3);
    expect(shape.size, Size(shape.crop.height, shape.crop.width));
    final data = videoExport(
      segments: [video.VideoSegment(video: video.EditorVideo.file('/a.mov'))],
      canvas: shape.size,
      shape: shape,
      colors: MediaFilter.mono.colors,
    );
    expect(data.transform!.rotateTurns, 3);
    expect(data.transform!.flipX, isTrue);
    expect(data.colorFilters.single.matrix, MediaFilter.mono.colors);
    final plain = videoExport(
      segments: [video.VideoSegment(video: video.EditorVideo.file('/a.mov'))],
      canvas: const Size(1080, 1920),
    );
    expect(plain.transform, isNull);
    expect(plain.colorFilters, isEmpty);
  });

  for (final steps in [
    <String>[],
    ['mirror'],
    ['rotate'],
    ['rotate', 'mirror'],
    ['mirror', 'rotate', 'rotate'],
  ]) {
    testWidgets('a crop with $steps is the same for photos and videos', (
      tester,
    ) async {
      const whole = Size(600, 800);
      final photo = (await tester.runAsync(() => _map(600, 800)))!;
      final returned = await _open(
        tester,
        (context) => editPhoto(context, photo),
      );
      await _tapTool(tester, 'media-tool-crop');
      await tester.tap(find.text('1:1'));
      await _work(tester);
      final crop = _state(tester).cropRotateEditor.currentState!;
      crop.setScale(1.6);
      await tester.dragFrom(
        tester.getCenter(find.byType(ProImageEditor)),
        const Offset(26, 34),
      );
      await _work(tester);
      for (final step in steps) {
        await _tapTool(tester, 'media-crop-$step');
      }
      await _tapTool(tester, 'media-edit-tool-done');
      expect(find.text('Edit photo'), findsOneWidget);

      final done = _state(tester).stateManager.transformConfigs;
      final shape = VideoShape(
        video: whole,
        crop: done.getCropStartOffset(whole) & done.getCropSize(whole),
        turns: done.angleToTurns(),
        mirrored: done.is90DegRotated ? done.flipY : done.flipX,
        upsideDown: done.is90DegRotated ? done.flipX : done.flipY,
      );
      expect(shape.crop.width, lessThan(420));
      expect(shape.crop.width / shape.crop.height, closeTo(1, 0.02));

      await tester.tap(find.text('Continue'));
      await _work(tester, until: () => returned.isNotEmpty);
      const places = [Offset(0.2, 0.3), Offset(0.8, 0.3), Offset(0.4, 0.9)];
      final (size, colors) = (await tester.runAsync(
        () => _look(returned.single! as Uint8List, places),
      ))!;
      expect(size.aspectRatio, closeTo(1, 0.02));
      for (var i = 0; i < places.length; i++) {
        final from = _source(shape, places[i]);
        expect(colors[i].r * 600, closeTo(from.dx, 14), reason: '$i $shape');
        expect(colors[i].g * 800, closeTo(from.dy, 18), reason: '$i $shape');
      }
    });
  }

  testWidgets('filter and adjustments change the photo once done', (
    tester,
  ) async {
    final photo = (await tester.runAsync(
      () => _picture(300, 400, const Color(0xFF3355AA)),
    ))!;
    final returned = await _open(
      tester,
      (context) => editPhoto(context, photo),
    );
    // Cancelled changes leave nothing behind.
    await _tapTool(tester, 'media-tool-filters');
    await _tapTool(tester, 'media-filter-vivid');
    expect(_state(tester).stateManager.activeFilters, hasLength(1));
    await tester.tap(find.byKey(const Key('media-edit-close')));
    await _work(tester);
    expect(_state(tester).stateManager.activeFilters, isEmpty);
    expect(_state(tester).canUndo, isFalse);

    await _tapTool(tester, 'media-tool-filters');
    await tester.dragUntilVisible(
      find.byKey(const Key('media-filter-mono')),
      find.byType(ListView).last,
      const Offset(-120, 0),
    );
    await _tapTool(tester, 'media-filter-mono');
    // Holding the picture shows it without the filter.
    final finger = await tester.startGesture(
      tester.getCenter(find.byType(ProImageEditor)),
    );
    await tester.pump();
    expect(_state(tester).stateManager.activeFilters, isEmpty);
    await finger.up();
    await tester.pump();
    expect(_state(tester).stateManager.activeFilters, hasLength(1));
    await _tapTool(tester, 'media-edit-tool-done');

    await _tapTool(tester, 'media-tool-adjust');
    await tester.tapAt(
      tester.getTopRight(
            find.descendant(
              of: find.byKey(const Key('media-adjust-value')),
              matching: find.byType(Slider),
            ),
          ) +
          const Offset(-30, 20),
    );
    await _work(tester);
    await _tapTool(tester, 'media-edit-tool-done');
    final now = _state(tester).stateManager;
    expect(now.activeFilters.single.name, 'mono');
    expect(now.activeTuneAdjustments.single.id, 'brightness');

    // Both are one step back each, and come back as they were.
    _state(tester).undoAction();
    expect(now.activeTuneAdjustments, isEmpty);
    expect(now.activeFilters.single.name, 'mono');
    _state(tester).redoAction();
    await _work(tester);

    await tester.tap(find.text('Continue'));
    await _work(tester, until: () => returned.isNotEmpty);
    final (size, colors) = (await tester.runAsync(
      () => _look(returned.single! as Uint8List, const [Offset(0.5, 0.5)]),
    ))!;
    expect(size.aspectRatio, closeTo(0.75, 0.01));
    final color = colors.single;
    expect(color.r, closeTo(color.b, 0.03));
    // 0.34 without the brightness.
    expect(color.r, greaterThan(0.42));
  });

  testWidgets('dark edges are drawn into the cropped photo and undone', (
    tester,
  ) async {
    final photo = (await tester.runAsync(
      () => _picture(600, 800, const Color(0xFF8899AA)),
    ))!;
    final returned = await _open(
      tester,
      (context) => editPhoto(context, photo),
    );
    await _tapTool(tester, 'media-tool-crop');
    await tester.tap(find.text('1:1'));
    await _work(tester);
    await _tapTool(tester, 'media-edit-tool-done');
    await _tapTool(tester, 'media-tool-adjust');
    await tester.dragUntilVisible(
      find.byKey(const Key('media-adjust-vignette')),
      find.byType(ListView).last,
      const Offset(-120, 0),
    );
    await _tapTool(tester, 'media-adjust-vignette');
    await tester.tapAt(
      tester.getTopRight(
            find.descendant(
              of: find.byKey(const Key('media-adjust-value')),
              matching: find.byType(Slider),
            ),
          ) +
          const Offset(-26, 20),
    );
    await _work(tester);
    Uint8List? shown() =>
        _state(tester).stateManager.activeBackgroundImage?.byteArray;
    expect(shown(), isNot(photo));
    await _tapTool(tester, 'media-edit-tool-done');
    expect(shown(), isNot(photo));

    _state(tester).undoAction();
    await _work(tester);
    expect(shown(), photo);
    _state(tester).redoAction();
    await _work(tester);

    await tester.tap(find.text('Continue'));
    await _work(tester, until: () => returned.isNotEmpty);
    final (size, colors) = (await tester.runAsync(
      () => _look(returned.single! as Uint8List, const [
        Offset(0.5, 0.5),
        Offset(0.02, 0.02),
      ]),
    ))!;
    expect(size.aspectRatio, closeTo(1, 0.02));
    expect(colors[0].r, closeTo(0x88 / 255, 0.03));
    expect(colors[1].r, lessThan(0.4));
  });

  testWidgets('a cropped and filtered video keeps its text in place', (
    tester,
  ) async {
    final returned = await _openVideo(tester);
    await _tapTool(tester, 'media-tool-crop');
    expect(find.byKey(const Key('media-crop-straighten')), findsNothing);
    await tester.tap(find.text('1:1'));
    await _work(tester);
    await _tapTool(tester, 'media-edit-tool-done');
    await _tapTool(tester, 'media-tool-filters');
    await _tapTool(tester, 'media-filter-clean');
    await _tapTool(tester, 'media-edit-tool-done');
    // Short: the letters of the test font are very wide.
    await _addText(tester, 'Rek');
    await tester.tap(find.byKey(const Key('media-text-done')));
    await _work(tester);
    await tester.tap(find.text('Continue'));
    await _work(tester, until: () => returned.isNotEmpty);
    final edit = returned.single! as VideoEdit;
    expect(edit.shape!.crop.width, closeTo(1080, 4));
    expect(edit.shape!.crop.height, closeTo(1080, 4));
    expect(edit.shape!.crop.top, closeTo(420, 4));
    expect(edit.colors, isNotNull);
    final box = edit.layers.single.offset! & edit.layers.single.size!;
    // In the middle of the cropped picture.
    expect(box.center.dx, closeTo(540, 6));
    expect(box.center.dy, closeTo(540, 6));
    expect(box.width, inInclusiveRange(150, 1000));
  });
}
