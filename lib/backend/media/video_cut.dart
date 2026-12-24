import 'dart:ui';

import 'video_export.dart';

/// What the phone knows about one picked video.
class VideoInfo {
  const VideoInfo({required this.size, required this.duration});

  final Size size;
  final Duration duration;
}

/// The part of a video that goes into the post. The file on the phone is
/// never changed, so whatever was cut away can be brought back.
class VideoCut {
  const VideoCut({
    required this.total,
    required this.start,
    required this.end,
    this.longest = maxPostVideoDuration,
  });

  /// The whole video, or as much from its beginning as [longest] allows.
  VideoCut.whole(this.total, {this.longest = maxPostVideoDuration})
      : start = Duration.zero,
        end = _shorter(total, longest);

  final Duration total;
  final Duration start;
  final Duration end;

  /// How long this part may become.
  final Duration longest;

  static const shortest = Duration(seconds: 1);

  Duration get length => end - start;
  Duration get _least => _shorter(total, shortest);

  static Duration _shorter(Duration a, Duration b) => a < b ? a : b;
  static Duration _between(Duration value, Duration low, Duration high) =>
      value < low ? low : (value > high ? high : value);

  /// Moves the beginning. The end follows when the part would get too long.
  VideoCut withStart(Duration value) {
    final next = _between(value, Duration.zero, end - _least);
    return _with(start: next, end: _shorter(end, next + longest));
  }

  /// Moves the end. The beginning follows when the part would get too long.
  VideoCut withEnd(Duration value) {
    final next = _between(value, start + _least, total);
    final earliest = next - longest;
    return _with(start: start > earliest ? start : earliest, end: next);
  }

  /// Moves the whole part without changing its length.
  VideoCut movedTo(Duration value) {
    final next = _between(value, Duration.zero, total - length);
    return _with(start: next, end: next + length);
  }

  VideoCut _with({required Duration start, required Duration end}) =>
      VideoCut(total: total, start: start, end: end, longest: longest);
}
