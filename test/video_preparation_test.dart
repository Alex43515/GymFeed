import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_feed/backend/media/video_cut.dart';
import 'package:gym_feed/backend/media/video_edit.dart';
import 'package:gym_feed/backend/media/video_parts.dart';
import 'package:gym_feed/backend/media/video_preparation.dart';
import 'package:gym_feed/custom_code/widgets/video_prepare_screen.dart';
import 'package:gym_feed/custom_code/widgets/video_trim_screen.dart';
import 'package:gym_feed/flutter_flow/uploaded_file.dart';
import 'package:pro_video_editor/pro_video_editor.dart';
import 'package:video_player/video_player.dart';

class _FakeTool implements VideoTool {
  _FakeTool({this.seconds = 12});

  final int seconds;
  final updates = StreamController<double>.broadcast();
  final renders = <VideoRenderData>[];
  final results = <Completer<Uint8List>>[];
  final cancelled = <String>[];
  final joined = <VideoRenderData>[];
  final removed = <String>[];

  /// The next videos the person adds.
  final picks = <String>[];

  @override
  Future<String?> pick() async => picks.isEmpty ? null : picks.removeAt(0);

  @override
  Future<String> renderFile(VideoRenderData data) async {
    joined.add(data);
    return '/joined.mp4';
  }

  @override
  Future<String> save(Uint8List video) async => '/cover.mp4';
  @override
  Future<void> remove(String path) async => removed.add(path);

  @override
  Future<VideoInfo> read(String path) async {
    if (seconds == 0) throw StateError('broken file');
    return VideoInfo(
      size: path == '/wide.mov' ? const Size(1920, 1080) : const Size(2160, 3840),
      duration: Duration(seconds: seconds),
    );
  }

  // The preview and the small pictures may fail; cutting still works.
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
  Stream<double> progress(String id) => updates.stream;

  @override
  Future<Uint8List> render(VideoRenderData data) {
    renders.add(data);
    results.add(Completer<Uint8List>());
    return results.last.future;
  }

  @override
  Future<void> cancel(String id) async {
    cancelled.add(id);
    results.last.completeError(const RenderCanceledException());
  }
}

final _video = Uint8List.fromList([1, 2, 3]);
final _stalled = PlatformException(
  code: 'RENDER_ERROR',
  message: 'Render export stalled after 20s',
);

/// Opens the trimming screen from a button and keeps what came back.
Future<List<FFUploadedFile?>> _trim(WidgetTester tester, VideoTool tool) async {
  final returned = <FFUploadedFile?>[];
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async =>
              returned.add(await prepareVideo(context, '/a.mov', tool: tool)),
          child: const Text('open'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await _settle(tester);
  return returned;
}

/// The same, and goes on to the preparation with the whole video.
Future<List<FFUploadedFile?>> _open(WidgetTester tester, VideoTool tool) async {
  final returned = await _trim(tester, tool);
  await _continue(tester);
  return returned;
}

/// Past the trimming screen and the editing screen.
Future<void> _continue(WidgetTester tester) async {
  await tester.tap(find.text('Continue'));
  await _settle(tester);
  expect(find.text('Edit video'), findsOneWidget);
  await tester.tap(find.text('Continue'));
  await _settle(tester);
}

/// A quick drag, with no holding still.
Future<void> _drag(WidgetTester tester, String grip, double dx) async {
  final finger = await tester.startGesture(
    tester.getCenter(find.byKey(Key(grip))),
  );
  await finger.moveBy(Offset(dx.sign * 20, 0));
  await finger.moveBy(Offset(dx - dx.sign * 20, 0));
  await finger.up();
  await tester.pump();
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  testWidgets('shows progress and returns the smaller video', (tester) async {
    final tool = _FakeTool();
    final returned = await _open(tester, tool);
    expect(find.text('Preparing video'), findsOneWidget);
    tool.updates.add(0.42);
    await tester.pump();
    await tester.pump();
    expect(find.text('42%'), findsOneWidget);

    final data = tool.renders.single;
    expect(data.qualityConfig!.resolution, const Size(720, 1280));
    expect(data.videoSegments!.single.endTime, isNull);

    tool.results.single.complete(_video);
    await _settle(tester);
    expect(returned.single!.bytes, _video);
    expect(returned.single!.name, 'gymfeed-video.mp4');
    expect(find.text('Preparing video'), findsNothing);
  });

  testWidgets('a long video starts with its first minute', (tester) async {
    final tool = _FakeTool(seconds: 95);
    final returned = await _trim(tester, tool);
    expect(find.text('60.0 seconds selected'), findsOneWidget);
    expect(find.text('A post can have up to 60 seconds.'), findsOneWidget);
    await _continue(tester);
    final segment = tool.renders.single.videoSegments!.single;
    expect(segment.startTime, isNull);
    expect(segment.endTime, const Duration(seconds: 60));
    tool.results.single.complete(_video);
    await _settle(tester);
    expect(returned.single!.bytes, _video);
  });

  testWidgets('both ends can be cut and the sound turned off', (tester) async {
    final tool = _FakeTool();
    await _trim(tester, tool);
    // A quarter of the pictures is 3 of the 12 seconds.
    final quarter =
        (tester.getSize(find.byType(VideoTrimStrip)).width - 2 * 16) / 4;
    await _drag(tester, 'video-trim-start', quarter);
    await _drag(tester, 'video-trim-end', -quarter);
    expect(find.text('12.0 seconds selected'), findsNothing);
    await tester.tap(find.byKey(const Key('media-tool-sound')));
    await tester.pump();
    await _continue(tester);

    final data = tool.renders.single;
    final segment = data.videoSegments!.single;
    expect(data.enableAudio, isFalse);
    expect(segment.startTime!.inMilliseconds, closeTo(3000, 50));
    expect(segment.endTime!.inMilliseconds, closeTo(9000, 50));
  });

  testWidgets('a busy phone is not mistaken for a held finger', (tester) async {
    final tool = _FakeTool();
    await _trim(tester, tool);
    final quarter =
        (tester.getSize(find.byType(VideoTrimStrip)).width - 2 * 16) / 4;
    final finger = await tester.startGesture(
      tester.getCenter(find.byKey(const Key('video-trim-start'))),
    );
    // The app froze for 600 ms, but the finger moved after 30 ms.
    await tester.pump(const Duration(milliseconds: 600));
    await finger.moveBy(
      Offset(quarter, 0),
      timeStamp: const Duration(milliseconds: 30),
    );
    await finger.up();
    await tester.pump();
    await _continue(tester);
    expect(
      tool.renders.single.videoSegments!.single.startTime!.inMilliseconds,
      closeTo(3000, 50),
    );
  });

  testWidgets('holding a handle makes it move in small steps', (tester) async {
    final tool = _FakeTool();
    await _trim(tester, tool);
    // 120 pixels at 15%, in milliseconds of the 12 second video.
    final small =
        120 *
        0.15 *
        12000 /
        (tester.getSize(find.byType(VideoTrimStrip)).width - 2 * 16);
    final finger = await tester.startGesture(
      tester.getCenter(find.byKey(const Key('video-trim-start'))),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await finger.moveBy(
      const Offset(20, 0),
      timeStamp: const Duration(milliseconds: 600),
    );
    await finger.moveBy(
      const Offset(100, 0),
      timeStamp: const Duration(milliseconds: 620),
    );
    await finger.up();
    await tester.pump();
    await _continue(tester);
    expect(
      tool.renders.single.videoSegments!.single.startTime!.inMilliseconds,
      closeTo(small, small / 2),
    );
  });

  /// Shows the moment at [place] of the pictures' width.
  Future<void> look(WidgetTester tester, double place) async {
    final strip = tester.getRect(find.byType(VideoTrimStrip));
    await tester.tapAt(
      Offset(strip.left + 16 + (strip.width - 32) * place, strip.center.dy),
    );
    await tester.pump();
  }

  Future<void> tool(WidgetTester tester, String name) async {
    await tester.tap(find.byKey(Key('media-tool-$name')));
    await _settle(tester);
  }

  List<(int, int)> cuts(VideoRenderData data) => [
    for (final segment in data.videoSegments!)
      (
        (segment.startTime ?? Duration.zero).inSeconds,
        (segment.endTime ?? const Duration(seconds: 12)).inSeconds,
      ),
  ];

  testWidgets('the middle of a video can be split out and deleted', (
    tester,
  ) async {
    final fake = _FakeTool();
    await _trim(tester, fake);
    // At the very beginning there is nothing to split.
    await tool(tester, 'split');
    expect(find.byKey(const Key('video-parts')), findsNothing);

    await look(tester, 0.25);
    await tool(tester, 'split');
    await look(tester, 0.75);
    await tool(tester, 'split');
    expect(find.byKey(const Key('video-part-2')), findsOneWidget);
    expect(find.text('12.0 seconds selected'), findsOneWidget);

    await tester.tap(find.byKey(const Key('video-part-1')));
    await tester.pump();
    await tool(tester, 'delete-part');
    expect(find.text('6.0 seconds selected'), findsOneWidget);

    await tester.tap(find.byKey(const Key('video-trim-undo')));
    await tester.pump();
    expect(find.text('12.0 seconds selected'), findsOneWidget);
    await tester.tap(find.byKey(const Key('video-trim-redo')));
    await tester.pump();

    await _continue(tester);
    expect(cuts(fake.renders.single), [(0, 3), (9, 12)]);
  });

  testWidgets('the speed of a part can be chosen and undone', (tester) async {
    final tool = _FakeTool();
    await _trim(tester, tool);
    await tester.tap(find.byKey(const Key('media-tool-speed')));
    await tester.pump();
    await tester.tap(find.text('2x'));
    await tester.pump();
    expect(find.text('6.0 seconds selected'), findsOneWidget);
    await tester.tap(find.byKey(const Key('video-trim-undo')));
    await tester.pump();
    expect(find.text('12.0 seconds selected'), findsOneWidget);
    await tester.tap(find.text('0.5x'));
    await tester.pump();
    expect(find.text('24.0 seconds selected'), findsOneWidget);
    await _continue(tester);
    expect(tool.renders.single.videoSegments!.single.playbackSpeed, 0.5);
    tool.results.single.complete(_video);
    await _settle(tester);
  });

  testWidgets('one drag is one step back', (tester) async {
    await _trim(tester, _FakeTool());
    await _drag(tester, 'video-trim-end', -100);
    expect(find.text('12.0 seconds selected'), findsNothing);
    await tester.tap(find.byKey(const Key('video-trim-undo')));
    await tester.pump();
    expect(find.text('12.0 seconds selected'), findsOneWidget);
  });

  testWidgets('a held part can be dragged to another place', (tester) async {
    final fake = _FakeTool();
    await _trim(tester, fake);
    await look(tester, 0.5);
    await tool(tester, 'split');
    final finger = await tester.startGesture(
      tester.getCenter(find.byKey(const Key('video-part-1'))),
    );
    await tester.pump(const Duration(milliseconds: 700));
    for (var i = 0; i < 10; i++) {
      await finger.moveBy(const Offset(-10, 0));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await finger.up();
    await _settle(tester);
    await _continue(tester);
    expect(cuts(fake.renders.single), [(6, 12), (0, 6)]);
  });

  testWidgets('another video can be added after the first', (tester) async {
    final fake = _FakeTool()..picks.add('/wide.mov');
    await _trim(tester, fake);
    await tool(tester, 'add-video');
    expect(find.text('24.0 seconds selected'), findsOneWidget);
    await _continue(tester);
    // Nothing was drawn on it, so one export is enough.
    expect(fake.joined, isEmpty);
    final data = fake.renders.single;
    expect(data.videoSegments, hasLength(2));
    expect(data.qualityConfig!.resolution, const Size(720, 1280));
  });

  testWidgets('a full minute has no room for another video', (tester) async {
    final fake = _FakeTool(seconds: 95)..picks.add('/b.mov');
    await _trim(tester, fake);
    await tool(tester, 'add-video');
    expect(
      find.text('A post can have up to 60 seconds. Shorten a part first.'),
      findsOneWidget,
    );
    expect(fake.picks, hasLength(1));
  });

  testWidgets('videos of different sizes are joined before a text is added', (
    tester,
  ) async {
    const long = Duration(seconds: 10);
    const tall = VideoInfo(size: Size(2160, 3840), duration: long);
    const wide = VideoInfo(size: Size(1920, 1080), duration: long);
    const parts = VideoParts([
      VideoPart(path: '/a', info: tall, start: Duration.zero, end: long),
      VideoPart(path: '/b', info: wide, start: Duration.zero, end: long),
    ]);
    expect(parts.size, const Size(1080, 1920));
    final fake = _FakeTool();
    final progress = <double>[];
    final result = VideoPreparation(
      parts,
      edit: VideoEdit(layers: [ImageLayer(image: EditorLayerImage.memory(_video))]),
      tool: fake,
    ).run(onProgress: progress.add);
    await tester.pump();
    expect(fake.joined.single.videoSegments, hasLength(2));
    expect(fake.joined.single.imageLayers, isNull);
    expect(
      fake.joined.single.qualityConfig!.resolution,
      const Size(1080, 1920),
    );
    final last = fake.renders.single;
    expect(last.videoSegments, hasLength(1));
    expect(last.imageLayers, hasLength(1));
    fake.updates.add(0.5);
    await tester.pump();
    expect(progress.last, 0.75);
    fake.results.single.complete(_video);
    await tester.pump();
    expect(await result, _video);
    expect(fake.removed, ['/joined.mp4']);
  });

  testWidgets('going back from editing keeps the cut', (tester) async {
    final tool = _FakeTool();
    final returned = await _trim(tester, tool);
    await tester.tap(find.byKey(const Key('media-tool-sound')));
    await tester.pump();
    await tester.tap(find.text('Continue'));
    await _settle(tester);
    await tester.tap(find.byKey(const Key('media-edit-close')));
    await _settle(tester);
    expect(find.text('Trim video'), findsOneWidget);
    expect(find.text('Sound off'), findsOneWidget);
    expect(returned, isEmpty);
    expect(tool.renders, isEmpty);
  });

  testWidgets('closing the trimming screen adds nothing', (tester) async {
    final tool = _FakeTool();
    final returned = await _trim(tester, tool);
    await tester.tap(find.byKey(const Key('video-trim-close')));
    await _settle(tester);
    expect(returned, [null]);
    expect(tool.renders, isEmpty);
  });

  testWidgets('a broken file says so instead of crashing', (tester) async {
    final tool = _FakeTool(seconds: 0);
    await _trim(tester, tool);
    expect(find.text('This video could not be opened'), findsOneWidget);
    expect(find.text('Continue'), findsNothing);
  });

  testWidgets('cancel stops the phone and adds nothing', (tester) async {
    final tool = _FakeTool();
    final returned = await _open(tester, tool);
    await tester.tap(find.byKey(const Key('video-prepare-cancel')));
    await _settle(tester);
    expect(returned, [null]);
    expect(tool.cancelled, hasLength(1));
    expect(tool.renders, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a stall is retried alone, a second one offers Retry', (
    tester,
  ) async {
    final tool = _FakeTool();
    final returned = await _open(tester, tool);
    tool.results[0].completeError(_stalled);
    await _settle(tester);
    expect(tool.renders, hasLength(2));
    expect(find.text('Preparing video'), findsOneWidget);

    tool.results[1].completeError(_stalled);
    await _settle(tester);
    expect(find.text('The video could not be prepared'), findsOneWidget);
    expect(returned, isEmpty);

    await tester.tap(find.byKey(const Key('video-prepare-continue')));
    await _settle(tester);
    tool.results[2].complete(_video);
    await _settle(tester);
    expect(returned.single!.bytes, _video);
  });
}
