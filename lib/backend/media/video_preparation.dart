import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pro_video_editor/pro_video_editor.dart';
import 'package:video_player/video_player.dart' hide VideoAudioTrack;

import 'video_cut.dart';
import 'video_edit.dart';
import 'video_export.dart';
import 'video_parts.dart';
import 'voice_recorder.dart';

/// The phone's video tool, separate so that tests can replace it.
abstract class VideoTool {
  Future<VideoInfo> read(String path);

  /// Lets the person choose a video from the phone.
  Future<String?> pick();

  /// The same for up to [most] videos at once.
  Future<List<String>> pickSeveral(int most);

  /// One small picture for each of [times].
  Future<List<Uint8List>> frames(String path, List<Duration> times, Size size);
  VideoPlayerController player(String path);

  /// Plays a recorded voice while [player] plays the video.
  VideoPlayerController voice(String path);
  VoiceRecorder recorder();
  Stream<double> progress(String id);

  /// Writes the video that [data] describes and returns its bytes.
  Future<Uint8List> render(VideoRenderData data);

  /// The same, for a video that is only a step on the way. Returns its path.
  Future<String> renderFile(VideoRenderData data);

  /// Keeps a finished video as a file while it is shown. Returns its path.
  Future<String> save(Uint8List video);
  Future<void> remove(String path);
  Future<void> cancel(String id);
}

class PhoneVideoTool implements VideoTool {
  const PhoneVideoTool();

  @override
  Future<VideoInfo> read(String path) async {
    final info =
        await ProVideoEditor.instance.getMetadata(EditorVideo.file(path));
    return VideoInfo(size: info.resolution, duration: info.duration);
  }

  @override
  Future<String?> pick() async =>
      (await ImagePicker().pickVideo(source: ImageSource.gallery))?.path;

  @override
  Future<List<String>> pickSeveral(int most) async {
    if (most < 2) return [if (await pick() case final path?) path];
    final videos = await ImagePicker().pickMultipleMedia(
      limit: most,
      requestFullMetadata: false,
    );
    // Not every phone keeps to the limit.
    return [for (final video in videos.take(most)) video.path];
  }

  @override
  Future<List<Uint8List>> frames(
          String path, List<Duration> times, Size size) =>
      ProVideoEditor.instance.getThumbnails(ThumbnailConfigs(
        video: EditorVideo.file(path),
        outputSize: size,
        timestamps: times,
      ));

  @override
  VideoPlayerController player(String path) =>
      // Not left out: the choice made for a voice would stay.
      VideoPlayerController.file(
        File(path),
        videoPlayerOptions: VideoPlayerOptions(),
      );

  @override
  VideoPlayerController voice(String path) => VideoPlayerController.file(
        File(path),
        // Otherwise Android pauses one when the other starts.
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
      );

  @override
  VoiceRecorder recorder() => PhoneVoiceRecorder();

  @override
  Stream<double> progress(String id) => ProVideoEditor.instance
      .progressStreamById(id)
      .map((update) => update.progress);

  @override
  Future<Uint8List> render(VideoRenderData data) async {
    final path = await renderFile(data);
    try {
      return await File(path).readAsBytes();
    } finally {
      await remove(path);
    }
  }

  @override
  Future<String> renderFile(VideoRenderData data) async {
    final folder = await getTemporaryDirectory();
    // A new name each time: one export may read what another one wrote.
    final path =
        '${folder.path}/${data.id}-${DateTime.now().microsecondsSinceEpoch}.mp4';
    try {
      await ProVideoEditor.instance.renderVideoToFile(path, data);
      return path;
    } catch (_) {
      await remove(path);
      rethrow;
    }
  }

  @override
  Future<String> save(Uint8List video) async {
    final folder = await getTemporaryDirectory();
    final path =
        '${folder.path}/gymfeed-cover-${DateTime.now().microsecondsSinceEpoch}.mp4';
    await File(path).writeAsBytes(video);
    return path;
  }

  @override
  Future<void> remove(String path) async {
    final file = File(path);
    if (await file.exists()) await file.delete();
  }

  @override
  Future<void> cancel(String id) => ProVideoEditor.instance.cancel(id);
}

/// Turns the chosen parts of videos from the phone into the one file GymFeed uploads: at most
/// 60 seconds, H.264, 30 frames per second and without the place where it was
/// recorded.
class VideoPreparation {
  VideoPreparation(
    this.parts, {
    this.edit = const VideoEdit(),
    this.tool = const PhoneVideoTool(),
  });

  final VideoParts parts;
  final VideoEdit edit;
  final VideoTool tool;
  final String id = 'gymfeed-${DateTime.now().microsecondsSinceEpoch}';
  bool _cancelled = false;
  bool _rendering = false;

  /// Null when cancelled.
  Future<Uint8List?> run({void Function(double progress)? onProgress}) async {
    _cancelled = false;
    // The phone places texts and the crop separately on each video, which is
    // wrong when they differ in size. So those are first made into one video.
    final twice =
        parts.mixed && (edit.layers.isNotEmpty || edit.shape != null);
    final voices = parts.heard;
    final volume = voices.isEmpty ? null : parts.volume;
    // An iPhone reads equally large videos of one file as if one camera made
    // them all: the second one comes out green or empty. So there every piece
    // is first written by the phone itself, which makes them really alike.
    final apart = defaultTargetPlatform == TargetPlatform.iOS && parts.alike;
    final steps = 1 + (apart ? 1 : 0) + (twice ? 1 : 0);
    var done = 0.0, share = 1 / steps;
    final updates = tool.progress(id).listen((value) {
      final now = value.clamp(0.0, 1.0);
      onProgress?.call(done + now * share);
    });
    Future<T> retried<T>(Future<T> Function() render) =>
        withOneRenderRetry(() async {
          if (_cancelled) throw const RenderCanceledException();
          return render();
        });
    final written = <String>[];
    String? joined;
    _rendering = true;
    try {
      if (apart) {
        final length = parts.list.fold(
          Duration.zero,
          (sum, part) => sum + (part.end - part.start),
        );
        for (final part in parts.list) {
          share =
              (part.end - part.start).inMicroseconds /
              length.inMicroseconds /
              steps;
          final data = videoExport(
            id: id,
            canvas: part.info.size,
            quality: joiningQuality,
            enableAudio: !parts.muted,
            segments: [_segment(part)],
          );
          written.add(await retried(() => tool.renderFile(data)));
          done += share;
        }
        done = share = 1 / steps;
      }
      final segments = [
        for (final (i, part) in parts.list.indexed)
          (apart
                  ? VideoSegment(video: EditorVideo.file(written[i]))
                  : _segment(part))
              .copyWith(
                volume: twice ? null : volume,
                playbackSpeed: part.speed == 1 ? null : part.speed,
                transition: _fade(i),
              ),
      ];
      if (twice) {
        final data = videoExport(
          id: id,
          canvas: parts.size,
          quality: joiningQuality,
          enableAudio: !parts.muted,
          segments: segments,
        );
        joined = await retried(() => tool.renderFile(data));
        done += share;
      }
      final data = videoExport(
        id: id,
        canvas: edit.shape?.size ?? parts.size,
        enableAudio: !parts.muted || voices.isNotEmpty,
        audioTracks: [
          for (final voice in voices)
            VideoAudioTrack(
              path: voice.path,
              audioStartTime: voice.skip,
              audioEndTime: voice.skip + voice.length,
              startTime: voice.start,
              endTime: voice.end,
            ),
        ],
        layers: edit.layers,
        shape: edit.shape,
        colors: edit.colors,
        segments: joined == null
            ? segments
            : [VideoSegment(video: EditorVideo.file(joined), volume: volume)],
      );
      final bytes = await retried(() => tool.render(data));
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
      if (joined != null) unawaited(tool.remove(joined));
      written.forEach(tool.remove);
    }
  }

  ClipTransition? _fade(int index) => switch (parts.fadeAfter(index)) {
    PartFade.none => null,
    final fade => ClipTransition(
      type: fade == PartFade.black
          ? ClipTransitionType.fadeToBlack
          : ClipTransitionType.fadeToWhite,
      duration: parts.fadeLength(index),
    ),
  };

  static VideoSegment _segment(VideoPart part) => VideoSegment(
    video: EditorVideo.file(part.path),
    startTime: part.start > Duration.zero ? part.start : null,
    endTime: part.end < part.info.duration ? part.end : null,
  );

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

/// Makes a file in which [part] plays backwards. The phone's player cannot do
/// that, so this way the preview shows exactly what the finished video will.
class VideoReversal {
  VideoReversal(this.part, this.tool);

  final VideoPart part;
  final VideoTool tool;
  final String id = 'gymfeed-back-${DateTime.now().microsecondsSinceEpoch}';
  bool _cancelled = false;

  /// Null when cancelled.
  Future<VideoPart?> run({void Function(double progress)? onProgress}) async {
    final updates = tool
        .progress(id)
        .listen((value) => onProgress?.call(value.clamp(0.0, 1.0)));
    try {
      final path = await withOneRenderRetry(() async {
        if (_cancelled) throw const RenderCanceledException();
        return tool.renderFile(videoExport(
          id: id,
          canvas: part.info.size,
          quality: joiningQuality,
          segments: [
            VideoSegment(
              video: EditorVideo.file(part.path),
              startTime: part.start > Duration.zero ? part.start : null,
              endTime: part.end < part.info.duration ? part.end : null,
              reverseVideo: true,
            ),
          ],
        ));
      });
      try {
        if (_cancelled) throw const RenderCanceledException();
        final info = await tool.read(path);
        final taken = part.end - part.start;
        return VideoPart(
          path: path,
          info: info,
          start: Duration.zero,
          end: info.duration < taken ? info.duration : taken,
          speed: part.speed,
          origin: part,
        );
      } catch (_) {
        unawaited(tool.remove(path));
        rethrow;
      }
    } on RenderCanceledException {
      return null;
    } catch (_) {
      if (_cancelled) return null;
      rethrow;
    } finally {
      unawaited(updates.cancel());
    }
  }

  Future<void> cancel() async {
    _cancelled = true;
    try {
      await tool.cancel(id);
    } catch (_) {
      // Already finished; [run] still returns null.
    }
  }
}
