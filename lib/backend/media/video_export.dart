import 'package:flutter/services.dart';
import 'package:pro_video_editor/pro_video_editor.dart';

import 'media_color.dart';
import 'video_edit.dart';

/// Turns a video from the phone into the one file GymFeed uploads. Bunny makes
/// the smaller versions from it.
class VideoExportQuality {
  const VideoExportQuality({required this.shortSide, required this.bitrate});

  final int shortSide;
  final int bitrate;

  static const high = VideoExportQuality(shortSide: 1080, bitrate: 8000000);

  /// Slow or mobile network, and whenever the server sends no settings.
  static const standard = VideoExportQuality(shortSide: 720, bitrate: 4000000);
}

/// For a video that is made into another one afterwards, so that the second
/// time costs no visible quality.
const joiningQuality = VideoExportQuality(shortSide: 1080, bitrate: 16000000);

const maxExportFrameRate = 30;
const maxPostVideoDuration = Duration(seconds: 60);

/// Full volume to the ear. Anything but exactly 1 makes Android re-encode the
/// original sound; when it only copies the sound, exports hang at 100%.
const originalSoundVolume = 0.999;

/// The exported size: same shape as [source], short side at most [shortSide],
/// never enlarged, and even on both sides because H.264 needs that.
Size videoExportSize(Size source, int shortSide) {
  if (source.width <= 0 || source.height <= 0) {
    throw ArgumentError.value(source, 'source', 'has no size');
  }
  final scale = (shortSide / source.shortestSide).clamp(0.0, 1.0);
  double even(double side) =>
      ((side * scale) / 2).round().clamp(1, 1 << 20) * 2;
  return Size(even(source.width), even(source.height));
}

/// How long [segments] play after their cuts and speed changes.
/// [durations] are the full lengths of the source videos, in the same order.
Duration exportedDuration(
  List<VideoSegment> segments,
  List<Duration> durations,
) {
  assert(segments.length == durations.length);
  var total = Duration.zero;
  for (var i = 0; i < segments.length; i++) {
    final segment = segments[i];
    final length =
        (segment.endTime ?? durations[i]) -
        (segment.startTime ?? Duration.zero);
    total += length * (1 / (segment.playbackSpeed ?? 1));
  }
  return total;
}

/// Settings for one export. [canvas] is the size of the first video after
/// [shape], which sets the shape of the whole post.
VideoRenderData videoExport({
  required List<VideoSegment> segments,
  required Size canvas,
  VideoExportQuality quality = VideoExportQuality.standard,
  List<ImageLayer> layers = const [],
  List<VideoAudioTrack> audioTracks = const [],
  bool enableAudio = true,
  VideoShape? shape,
  ColorMatrix? colors,
  String? id,
}) => VideoRenderData(
  id: id,
  videoSegments: [
    for (final segment in segments)
      segment.volume == null
          ? segment.copyWith(volume: originalSoundVolume)
          : segment,
  ],
  imageLayers: layers.isEmpty ? null : layers,
  transform: shape?.export,
  colorFilters: [if (colors != null) ColorFilter(matrix: colors)],
  audioTracks: audioTracks,
  enableAudio: enableAudio,
  qualityConfig: VideoQualityConfig.custom(
    bitrate: quality.bitrate,
    resolution: videoExportSize(canvas, quality.shortSide),
  ),
  maxFrameRate: maxExportFrameRate,
  toneMapHdrToSdr: true,
  // Lets the video start playing before all of it has arrived.
  shouldOptimizeForNetworkUse: true,
);

/// Runs [render] and, when the phone's encoder stalls, once more.
///
/// The Android tool gives up after 20 seconds without progress, which a slow
/// device can hit while it finishes the file. A cancelled export and every
/// other error are passed on.
Future<T> withOneRenderRetry<T>(Future<T> Function() render) async {
  try {
    return await render();
  } on PlatformException catch (error) {
    if (!(error.message ?? '').contains('stalled')) rethrow;
    return render();
  }
}
