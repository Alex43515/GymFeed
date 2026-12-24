import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:gym_feed/backend/media/video_cut.dart';
import 'package:gym_feed/backend/media/video_edit.dart';
import 'package:gym_feed/backend/media/video_export.dart';
import 'package:gym_feed/backend/media/video_parts.dart';
import 'package:gym_feed/backend/media/video_preparation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pro_video_editor/pro_video_editor.dart';

/// Makes real videos with the export code on an emulator and sends them to the
/// build machine, where scripts/video_tool_check.py measures them. Run by
/// .github/workflows/video-tool-trial.yml.
final host = Platform.isAndroid
    ? 'http://10.0.2.2:8099'
    : 'http://127.0.0.1:8099';

/// The videos to make; empty for all. The iPhone Simulator needs minutes for
/// each one, so there they are divided over several machines.
const only = String.fromEnvironment('ONLY');
bool wanted(String name) => only.isEmpty || only.split(',').contains(name);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MaterialApp(home: Scaffold(body: Text('video trial'))));
  final folder = (await getTemporaryDirectory()).path;
  final editor = ProVideoEditor.instance;
  final client = HttpClient();
  var failed = 0;

  Future<void> report(String line) async {
    print(line);
    try {
      final request = await client.postUrl(Uri.parse('$host/log'));
      final bytes = utf8.encode(line);
      request.contentLength = bytes.length;
      request.add(bytes);
      await (await request.close()).drain<void>();
    } catch (error) {
      print('TRIAL report failed $error');
    }
  }

  Future<String> download(String name) async {
    final response = await (await client.getUrl(
      Uri.parse('$host/$name'),
    )).close();
    if (response.statusCode != 200) throw 'download ${response.statusCode}';
    await response.pipe(File('$folder/$name').openWrite());
    return '$folder/$name';
  }

  Future<void> run(String name, Future<VideoRenderData> Function() data) async {
    if (!wanted(name)) return;
    final watch = Stopwatch()..start();
    try {
      final path = '$folder/$name.mp4';
      final settings = await data();
      var attempts = 0;
      await withOneRenderRetry(() {
        attempts++;
        return editor.renderVideoToFile(path, settings);
      });
      watch.stop();
      final request = await client.putUrl(Uri.parse('$host/$name.mp4'));
      request.contentLength = await File(path).length();
      await request.addStream(File(path).openRead());
      await (await request.close()).drain<void>();
      await report(
        'TRIAL $name ok ${watch.elapsedMilliseconds}ms attempts=$attempts',
      );
    } catch (error) {
      failed++;
      await report('TRIAL $name FAILED $error');
    }
  }

  try {
    final main = EditorVideo.file(await download('source.mp4'));
    final big = EditorVideo.file(await download('big.mp4'));
    final second = EditorVideo.file(await download('second.mp4'));
    final voice = await download('voice.m4a');
    final info = await editor.getMetadata(main);
    await report(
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
        segments: [VideoSegment(video: big)],
        canvas: (await editor.getMetadata(big)).resolution,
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
    // The same numbers are in scripts/video_tool_check.py.
    final shape = VideoShape(
      video: canvas,
      crop: Rect.fromLTWH(
        canvas.width * 0.1,
        canvas.height * 0.3,
        canvas.width * 0.6,
        canvas.height * 0.5,
      ),
      turns: 1,
      mirrored: true,
    );
    await run(
      'shape',
      () async => videoExport(
        canvas: shape.size,
        segments: [
          VideoSegment(video: main, startTime: Duration.zero, endTime: second2),
        ],
        shape: shape,
        // Red becomes green, green becomes blue, blue becomes red.
        colors: const [
          0, 0, 1, 0, 0, //
          1, 0, 0, 0, 0, //
          0, 1, 0, 0, 0, //
          0, 0, 0, 1, 0, //
        ],
        layers: [
          ImageLayer(
            image: EditorLayerImage.memory(await _label()),
            offset: Offset.zero,
            size: Size(shape.size.width / 4, shape.size.height / 4),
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
    // The app's own way: the middle cut out, a wide silent video put between,
    // and a label over all of it.
    final watch = Stopwatch()..start();
    if (wanted('parts')) try {
      const tool = PhoneVideoTool();
      final tall = await tool.read('$folder/source.mp4');
      final wide = await tool.read(await download('wide.mp4'));
      VideoPart part(String name, VideoInfo info, int start, int end,
              [double speed = 1]) =>
          VideoPart(
            speed: speed,
            path: '$folder/$name.mp4',
            info: info,
            start: Duration(seconds: start),
            end: Duration(seconds: end),
          );
      final parts = VideoParts([
        part('source', tall, 0, 2),
        part('wide', wide, 0, 2),
        part('source', tall, 8, 12, 2),
      ]);
      final bytes = await VideoPreparation(
        parts,
        edit: VideoEdit(
          layers: [
            ImageLayer(
              image: EditorLayerImage.memory(await _label()),
              offset: Offset.zero,
              size: parts.size / 4,
            ),
          ],
        ),
      ).run();
      final request = await client.putUrl(Uri.parse('$host/parts.mp4'));
      request.contentLength = bytes!.length;
      request.add(bytes);
      await (await request.close()).drain<void>();
      await report('TRIAL parts ok ${watch.elapsedMilliseconds}ms');
    } catch (error) {
      failed++;
      await report('TRIAL parts FAILED $error');
    }
    // Two pieces that go over into each other through black.
    watch.reset();
    if (wanted('fade')) try {
      final tall = await const PhoneVideoTool().read('$folder/source.mp4');
      final bytes = await VideoPreparation(
        VideoParts([
          for (final start in [0, 8])
            VideoPart(
              path: '$folder/source.mp4',
              info: tall,
              start: Duration(seconds: start),
              end: Duration(seconds: start + 2),
              fade: PartFade.black,
            ),
        ]),
      ).run();
      final request = await client.putUrl(Uri.parse('$host/fade.mp4'));
      request.contentLength = bytes!.length;
      request.add(bytes);
      await (await request.close()).drain<void>();
      await report('TRIAL fade ok ${watch.elapsedMilliseconds}ms');
    } catch (error) {
      failed++;
      await report('TRIAL fade FAILED $error');
    }
    // Seconds 2 to 6 backwards and silenced, with a voice from 1 s to 3 s, as
    // the app does it.
    watch.reset();
    if (wanted('backwards')) try {
      const tool = PhoneVideoTool();
      final back = await VideoReversal(
        VideoPart(
          path: '$folder/source.mp4',
          info: await tool.read('$folder/source.mp4'),
          start: second2,
          end: const Duration(seconds: 6),
        ),
        tool,
      ).run();
      final bytes = await VideoPreparation(
        VideoParts([back!], muted: true).withVoice(
          VoiceOver(
            path: voice,
            start: const Duration(seconds: 1),
            length: second2,
            skip: const Duration(milliseconds: 200),
          ),
        ),
      ).run();
      final request = await client.putUrl(Uri.parse('$host/backwards.mp4'));
      request.contentLength = bytes!.length;
      request.add(bytes);
      await (await request.close()).drain<void>();
      await report('TRIAL backwards ok ${watch.elapsedMilliseconds}ms');
    } catch (error) {
      failed++;
      await report('TRIAL backwards FAILED $error');
    }
    await report('TRIAL DONE failed=$failed');
  } catch (error, stack) {
    await report('TRIAL DONE failed=setup $error $stack');
  }
}

/// A solid magenta label.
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
