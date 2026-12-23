import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_feed/backend/media/media_text.dart';
import 'package:gym_feed/backend/media/video_cut.dart';
import 'package:gym_feed/backend/media/video_preparation.dart';
import 'package:gym_feed/custom_code/widgets/media_edit_screen.dart';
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
  Future<void> cancel(String id) async {}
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
  Future<Object?> Function(BuildContext context) edit,
) async {
  final returned = <Object?>[];
  await tester.pumpWidget(
    MaterialApp(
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

Future<List<Object?>> _openVideo(WidgetTester tester) => _open(
  tester,
  (context) => editVideo(
    context,
    '/a.mov',
    info: const VideoInfo(
      size: Size(1080, 1920),
      duration: Duration(seconds: 20),
    ),
    // Ten seconds from the middle.
    cut: const VideoCut(
      total: Duration(seconds: 20),
      start: Duration(seconds: 5),
      end: Duration(seconds: 15),
    ),
    tool: _FakeTool(),
  ),
);

ExportedLayer _exported(TextLayer layer, {Size size = const Size(100, 40)}) =>
    ExportedLayer(
      layer: layer,
      bytes: Uint8List.fromList([1]),
      logicalSize: size,
    );

void main() {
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
    final layer = (returned.single! as List<video.ImageLayer>).single;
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
}
