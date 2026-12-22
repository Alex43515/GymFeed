import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:gym_feed/backend/media/video_export.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pro_video_editor/pro_video_editor.dart';

/// Makes real videos with the export code on an emulator and sends them to the
/// build machine, where scripts/video_tool_check.py measures them. Run by
/// .github/workflows/video-tool-trial.yml.
const host = 'http://10.0.2.2:8099';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MaterialApp(home: Scaffold(body: Text('video trial'))));
  final folder = (await getTemporaryDirectory()).path;
  final editor = ProVideoEditor.instance;
  final client = HttpClient();
  var failed = 0;

  Future<String> download(String name) async {
    final response = await (await client.getUrl(
      Uri.parse('$host/$name'),
    )).close();
    if (response.statusCode != 200) throw 'download ${response.statusCode}';
    await response.pipe(File('$folder/$name').openWrite());
    return '$folder/$name';
  }

  Future<void> run(String name, Future<VideoRenderData> Function() data) async {
    final watch = Stopwatch()..start();
    try {
      final path = '$folder/$name.mp4';
      await editor.renderVideoToFile(path, await data());
      watch.stop();
      final request = await client.putUrl(Uri.parse('$host/$name.mp4'));
      request.contentLength = await File(path).length();
      await request.addStream(File(path).openRead());
      await (await request.close()).drain<void>();
      print('TRIAL $name ok ${watch.elapsedMilliseconds}ms');
    } catch (error) {
      failed++;
      print('TRIAL $name FAILED $error');
    }
  }

  try {
    final main = EditorVideo.file(await download('source.mp4'));
    final second = EditorVideo.file(await download('second.mp4'));
    final voice = await download('voice.m4a');
    final info = await editor.getMetadata(main);
    print(
      'TRIAL source ${info.resolution} rotation=${info.rotation} '
      '${info.duration} ${info.frameRate}fps',
    );
    final canvas = info.resolution;
    const second2 = Duration(seconds: 2);

    await run(
      'compress720',
      () async => videoExport(
        segments: [VideoSegment(video: main)],
        canvas: canvas,
      ),
    );
    await run(
      'compress1080',
      () async => videoExport(
        segments: [VideoSegment(video: main)],
        canvas: canvas,
        quality: VideoExportQuality.high,
      ),
    );
    await run(
      'trim',
      () async => videoExport(
        canvas: canvas,
        segments: [
          VideoSegment(
            video: main,
            startTime: second2,
            endTime: const Duration(seconds: 7),
          ),
        ],
      ),
    );
    await run(
      'speed',
      () async => videoExport(
        canvas: canvas,
        segments: [VideoSegment(video: main, playbackSpeed: 2)],
      ),
    );
    await run(
      'join',
      () async => videoExport(
        canvas: canvas,
        segments: [
          VideoSegment(video: main, endTime: const Duration(seconds: 3)),
          VideoSegment(video: second),
        ],
      ),
    );
    await run(
      'mute',
      () async => videoExport(
        canvas: canvas,
        enableAudio: false,
        segments: [VideoSegment(video: main)],
      ),
    );
    await run(
      'layer',
      () async => videoExport(
        canvas: canvas,
        segments: [VideoSegment(video: main)],
        layers: [
          ImageLayer(
            image: EditorLayerImage.memory(await _label()),
            startTime: second2,
            endTime: const Duration(seconds: 5),
            offset: Offset(canvas.width / 4, canvas.height / 4),
            size: Size(canvas.width / 2, canvas.width / 4),
          ),
        ],
      ),
    );
    await run(
      'voice',
      () async => videoExport(
        canvas: canvas,
        segments: [VideoSegment(video: main, volume: 0.3)],
        audioTracks: [VideoAudioTrack(path: voice, startTime: second2)],
      ),
    );
    print('TRIAL DONE failed=$failed');
  } catch (error, stack) {
    print('TRIAL DONE failed=setup $error $stack');
  }
}

/// A solid magenta label, a colour the test video does not contain.
Future<Uint8List> _label() async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRRect(
    RRect.fromRectAndRadius(
      const Rect.fromLTWH(0, 0, 400, 200),
      const Radius.circular(20),
    ),
    Paint()..color = const Color(0xFFFF00FF),
  );
  final image = await recorder.endRecording().toImage(400, 200);
  return (await image.toByteData(
    format: ui.ImageByteFormat.png,
  ))!.buffer.asUint8List();
}
