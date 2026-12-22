import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:path_provider/path_provider.dart';
import 'package:pro_video_editor/pro_video_editor.dart';

import 'video_export.dart';

/// Longer than a post may be. The person can keep the first
/// [maxPostVideoDuration].
class VideoTooLong implements Exception {
  const VideoTooLong(this.duration);
  final Duration duration;
}

/// The phone's video tool, separate so that tests can replace it.
abstract class VideoTool {
  Future<({Size size, Duration duration})> read(String path);
  Stream<double> progress(String id);

  /// Writes the video that [data] describes and returns its bytes.
  Future<Uint8List> render(VideoRenderData data);
  Future<void> cancel(String id);
}

class PhoneVideoTool implements VideoTool {
  const PhoneVideoTool();

  @override
  Future<({Size size, Duration duration})> read(String path) async {
    final info =
        await ProVideoEditor.instance.getMetadata(EditorVideo.file(path));
    return (size: info.resolution, duration: info.duration);
  }

  @override
  Stream<double> progress(String id) => ProVideoEditor.instance
      .progressStreamById(id)
      .map((update) => update.progress);

  @override
  Future<Uint8List> render(VideoRenderData data) async {
    final folder = await getTemporaryDirectory();
    final file = File('${folder.path}/${data.id}.mp4');
    try {
      await ProVideoEditor.instance.renderVideoToFile(file.path, data);
      return await file.readAsBytes();
    } finally {
      if (await file.exists()) await file.delete();
    }
  }

  @override
  Future<void> cancel(String id) => ProVideoEditor.instance.cancel(id);
}

/// Turns one video from the phone into the file GymFeed uploads: at most
/// 60 seconds, H.264, 30 frames per second and without the place where it was
/// recorded.
class VideoPreparation {
  VideoPreparation(this.path, {this.tool = const PhoneVideoTool()});

  final String path;
  final VideoTool tool;
  final String id = 'gymfeed-${DateTime.now().microsecondsSinceEpoch}';
  bool _cancelled = false;
  bool _rendering = false;

  /// Phones often record a moment more than the chosen minute.
  static const _tolerance = Duration(seconds: 1);

  /// Null when cancelled. Throws [VideoTooLong] unless [keepFirstMinute].
  Future<Uint8List?> run({
    bool keepFirstMinute = false,
    void Function(double progress)? onProgress,
  }) async {
    _cancelled = false;
    final info = await tool.read(path);
    if (_cancelled) return null;
    if (info.duration > maxPostVideoDuration + _tolerance && !keepFirstMinute) {
      throw VideoTooLong(info.duration);
    }
    final data = videoExport(
      id: id,
      canvas: info.size,
      segments: [
        VideoSegment(
          video: EditorVideo.file(path),
          endTime:
              info.duration > maxPostVideoDuration ? maxPostVideoDuration : null,
        ),
      ],
    );
    final updates = tool
        .progress(id)
        .listen((value) => onProgress?.call(value.clamp(0.0, 1.0)));
    _rendering = true;
    try {
      final bytes = await withOneRenderRetry(() async {
        if (_cancelled) throw const RenderCanceledException();
        return tool.render(data);
      });
      if (_cancelled) return null;
      if (bytes.isEmpty) throw StateError('The prepared video is empty.');
      return bytes;
    } on RenderCanceledException {
      return null;
    } catch (_) {
      if (_cancelled) return null;
      rethrow;
    } finally {
      _rendering = false;
      // Not awaited: a finished video must not depend on this.
      unawaited(updates.cancel());
    }
  }

  Future<void> cancel() async {
    _cancelled = true;
    if (!_rendering) return;
    try {
      await tool.cancel(id);
    } catch (_) {
      // Already finished; [run] still returns null.
    }
  }
}
