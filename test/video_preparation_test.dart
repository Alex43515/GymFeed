import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_feed/backend/media/video_preparation.dart';
import 'package:gym_feed/custom_code/widgets/video_prepare_screen.dart';
import 'package:gym_feed/flutter_flow/uploaded_file.dart';
import 'package:pro_video_editor/pro_video_editor.dart';

class _FakeTool implements VideoTool {
  _FakeTool({this.seconds = 12});

  final int seconds;
  final updates = StreamController<double>.broadcast();
  final renders = <VideoRenderData>[];
  final results = <Completer<Uint8List>>[];
  final cancelled = <String>[];

  @override
  Future<({Size size, Duration duration})> read(String path) async =>
      (size: const Size(2160, 3840), duration: Duration(seconds: seconds));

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
    code: 'RENDER_ERROR', message: 'Render export stalled after 20s');

/// Opens the screen from a button and keeps what it returned.
Future<List<FFUploadedFile?>> _open(WidgetTester tester, VideoTool tool) async {
  final returned = <FFUploadedFile?>[];
  await tester.pumpWidget(MaterialApp(
    home: Builder(
      builder: (context) => TextButton(
        onPressed: () async =>
            returned.add(await prepareVideo(context, '/a.mov', tool: tool)),
        child: const Text('open'),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  return returned;
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 300));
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

  testWidgets('a long video is cut to its first minute only after a yes',
      (tester) async {
    final tool = _FakeTool(seconds: 95);
    final returned = await _open(tester, tool);
    expect(find.text('This video is longer than 60 seconds'), findsOneWidget);
    expect(tool.renders, isEmpty);

    await tester.tap(find.byKey(const Key('video-prepare-continue')));
    await _settle(tester);
    expect(tool.renders.single.videoSegments!.single.endTime,
        const Duration(seconds: 60));
    tool.results.single.complete(_video);
    await _settle(tester);
    expect(returned.single!.bytes, _video);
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

  testWidgets('a stall is retried alone, a second one offers Retry',
      (tester) async {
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

  testWidgets('a clip a moment over a minute is trimmed without a question',
      (tester) async {
    final preparation = VideoPreparation('/a.mov', tool: _OverByHalf());
    expect(await preparation.run(), _video);
  });
}

class _OverByHalf extends _FakeTool {
  @override
  Future<({Size size, Duration duration})> read(String path) async => (
        size: const Size(1080, 1920),
        duration: const Duration(milliseconds: 60500),
      );

  @override
  Future<Uint8List> render(VideoRenderData data) async {
    expect(data.videoSegments!.single.endTime, const Duration(seconds: 60));
    return _video;
  }
}
