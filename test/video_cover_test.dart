import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_feed/backend/media/video_cut.dart';
import 'package:gym_feed/backend/media/video_preparation.dart';
import 'package:gym_feed/backend/media/voice_recorder.dart';
import 'package:gym_feed/custom_code/widgets/video_cover_screen.dart';
import 'package:pro_video_editor/pro_video_editor.dart' show VideoRenderData;
import 'package:video_player/video_player.dart';

class _Tool implements VideoTool {
  final asked = <(Duration, Size)>[];
  final removed = <String>[];
  bool broken = false;

  @override
  VideoPlayerController voice(String path) => throw UnimplementedError();
  @override
  VoiceRecorder recorder() => throw UnimplementedError();
  @override
  Future<String> save(Uint8List video) async => '/cover.mp4';
  @override
  Future<VideoInfo> read(String path) async => VideoInfo(
        size: const Size(1080, 1920),
        duration: const Duration(milliseconds: 10100),
      );
  @override
  Future<List<Uint8List>> frames(
      String path, List<Duration> times, Size size) async {
    if (times.length > 1) return [];
    asked.add((times.single, size));
    if (broken) throw StateError('no picture');
    return [Uint8List.fromList([5])];
  }

  @override
  Future<void> remove(String path) async => removed.add(path);
  @override
  VideoPlayerController player(String path) =>
      throw UnsupportedError('no preview');
  @override
  Future<String?> pick() => throw UnimplementedError();
  @override
  Future<List<String>> pickSeveral(int most) => throw UnimplementedError();
  @override
  Stream<double> progress(String id) => const Stream.empty();
  @override
  Future<Uint8List> render(VideoRenderData data) => throw UnimplementedError();
  @override
  Future<String> renderFile(VideoRenderData data) => throw UnimplementedError();
  @override
  Future<void> cancel(String id) async {}
}

void main() {
  Future<List<Uint8List?>> open(WidgetTester tester, _Tool tool) async {
    final returned = <Uint8List?>[];
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => returned
              .add(await chooseVideoCover(context, Uint8List(3), tool: tool)),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return returned;
  }

  testWidgets('returns the picture at the chosen moment', (tester) async {
    final tool = _Tool();
    final returned = await open(tester, tool);
    await tester.tap(find.byKey(const Key('video-cover-strip')));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(returned.single, [5]);
    expect(tool.asked.single.$1.inMilliseconds, closeTo(5000, 60));
    expect(tool.asked.single.$2, const Size(1080, 1920));
    expect(tool.removed, ['/cover.mp4']);
  });

  testWidgets('dragging past the end stays inside the video', (tester) async {
    final tool = _Tool()..broken = true;
    final returned = await open(tester, tool);
    await tester.drag(
        find.byKey(const Key('video-cover-strip')), const Offset(900, 0));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(tool.asked.single.$1, const Duration(seconds: 10));
    // A failure keeps the screen open.
    expect(find.text('This picture could not be saved. Try another.'),
        findsOneWidget);
    await tester.tap(find.byKey(const Key('video-cover-close')));
    await tester.pumpAndSettle();
    expect(returned, [null]);
    expect(tool.removed, ['/cover.mp4']);
  });
}
