import 'dart:math' as math;

typedef FeedPlaybackSample = void Function(
    Duration position, Duration duration, bool playing);
typedef FeedWatchCallback = void Function(
    int watchedMs, int durationMs, bool skipped);

/// Counts playhead movement backed by real elapsed time.
class FeedWatchProgress {
  int? _positionMs;
  int? _sampleMs;
  int _watchedMs = 0;
  int _durationMs = 0;

  bool get mostlyWatched => _durationMs > 0 && _watchedMs >= _durationMs * .9;

  void pause() {
    _positionMs = null;
    _sampleMs = null;
  }

  void observe(Duration position, Duration duration, bool playing, int nowMs) {
    if (!playing || duration.inMilliseconds < 1) {
      pause();
      return;
    }
    _durationMs = duration.inMilliseconds;
    final positionMs = position.inMilliseconds;
    final lastPosition = _positionMs;
    final lastSample = _sampleMs;
    if (lastPosition == positionMs) return;
    _positionMs = positionMs;
    _sampleMs = nowMs;
    if (lastPosition == null || lastSample == null) return;
    final elapsed = nowMs - lastSample;
    var advance = positionMs - lastPosition;
    if (advance < 0 && lastPosition >= _durationMs - 750 && positionMs < 750) {
      advance = _durationMs - lastPosition + positionMs;
    }
    // Don't count seeking or time spent waiting for the network.
    if (elapsed > 0 &&
        elapsed <= 2000 &&
        advance > 0 &&
        advance <= elapsed + 350) {
      _watchedMs =
          math.min(_durationMs, _watchedMs + math.min(advance, elapsed));
    }
  }

  void finish(FeedWatchCallback? report, {required bool leftVideo}) {
    if (_watchedMs > 0) {
      report?.call(_watchedMs, _durationMs,
          leftVideo && _watchedMs < math.min(2000, _durationMs * .5));
    }
    _watchedMs = 0;
    _durationMs = 0;
    pause();
  }
}
