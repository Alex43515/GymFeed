import 'dart:async';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import 'video_parts.dart';
import 'video_preparation.dart';

/// Plays [VideoParts] one after the other, as they will be in the finished
/// video. Everything but the picture keeps working when the phone cannot play
/// a file.
class VideoPartsPlayer extends ChangeNotifier {
  VideoPartsPlayer(this.tool, this._parts);

  final VideoTool tool;

  VideoParts get parts => _parts;
  VideoParts _parts;

  /// The part that is shown.
  int get index => _index;
  int _index = 0;

  /// The place in that part's own file when the player last told us, and how
  /// long ago that was.
  Duration _known = Duration.zero;
  final _since = Stopwatch();

  bool get playing => _playing;
  bool _playing = false;

  /// Whether there is a picture.
  bool get ready => _shown != null;
  VideoPlayerController? _shown;
  VideoPart? _shownPart;

  final _players = <String, Future<VideoPlayerController?>>{};
  Timer? _end;
  bool _seek = true;
  bool _moving = false;
  bool _disposed = false;

  /// The place in the shown part's own file.
  Duration get source {
    final part = _parts.list[_index];
    final now = _known + _since.elapsed * part.speed;
    return now < part.start ? part.start : (now > part.end ? part.end : now);
  }

  /// The place in the finished video.
  Duration get position {
    final part = _parts.list[_index];
    return _parts.startOf(_index) + (source - part.start) * (1 / part.speed);
  }

  /// Shows the first picture.
  Future<void> open() => show(_index, _parts.list[_index].start);

  /// Other pieces from now on. Stops and shows [source] of part [index].
  void change(VideoParts parts, int index, Duration source) {
    _parts = parts;
    _playing = false;
    unawaited(show(index, source));
  }

  Future<void> seek(Duration time) {
    final (:index, :source) = _parts.at(time);
    return show(index, source);
  }

  /// While the phone is still looking for the last picture, only the newest
  /// request is kept.
  Future<void> show(int index, Duration source) {
    _index = index;
    _known = source;
    _since
      ..stop()
      ..reset();
    _seek = true;
    _notify();
    return _move();
  }

  Future<void> play() async {
    if (_playing || !ready) return;
    _playing = true;
    final left = _parts.length - position;
    if (left < const Duration(milliseconds: 100)) {
      return show(0, _parts.list.first.start);
    }
    await _move();
  }

  Future<void> pause() async {
    if (!_playing) return;
    _playing = false;
    _known = source;
    _since
      ..stop()
      ..reset();
    await _move();
  }

  Future<void> toggle() => _playing ? pause() : play();

  /// Gives the phone its video decoders back. [open] starts again.
  Future<void> release() async {
    _known = source;
    _playing = false;
    _since
      ..stop()
      ..reset();
    _end?.cancel();
    _shown?.removeListener(_onPlayer);
    _shown = null;
    _seek = true;
    _notify();
    await _keepOnly(const {});
  }

  Future<VideoPlayerController?> _load(String path) =>
      _players[path] ??= () async {
        try {
          final player = tool.player(path);
          await player.initialize();
          return player;
        } catch (error) {
          debugPrint('Video preview failed: $error');
          return null;
        }
      }();

  Future<void> _move() async {
    _end?.cancel();
    if (_moving) return;
    _moving = true;
    try {
      while (!_disposed) {
        final part = _parts.list[_index];
        final player = await _load(part.path);
        if (_disposed) return;
        if (player == null) {
          _playing = false;
          break;
        }
        if (!identical(part, _parts.list[_index])) continue;
        if (_seek) {
          _seek = false;
          await player.setVolume(_parts.muted ? 0 : 1);
          if (player.value.playbackSpeed != part.speed) {
            await player.setPlaybackSpeed(part.speed);
          }
          await player.seekTo(_known);
          if (_seek || _disposed) continue;
        }
        if (!identical(player, _shown)) {
          _shown?.removeListener(_onPlayer);
          final before = _shown;
          _shown = player..addListener(_onPlayer);
          _shownPart = part;
          _notify();
          await before?.pause();
        }
        _shownPart = part;
        if (_playing != player.value.isPlaying) {
          await (_playing ? player.play() : player.pause());
        }
        if (!_seek) break;
      }
    } catch (error) {
      debugPrint('Video preview could not move: $error');
    } finally {
      _moving = false;
    }
    if (_disposed) return;
    _onPlayer();
    // The next file is opened early, so that it starts without a pause.
    final next = _parts.list[(_index + 1) % _parts.list.length].path;
    if (_shown != null) unawaited(_load(next));
    await _keepOnly({_parts.list[_index].path, next});
  }

  Future<void> _keepOnly(Set<String> paths) async {
    for (final path in _players.keys.toSet().difference(paths)) {
      final player = await _players.remove(path);
      if (identical(player, _shown)) continue;
      await player?.dispose();
    }
  }

  void _onPlayer() {
    final player = _shown;
    if (_moving || _disposed || player == null) return;
    final value = player.value;
    // The phone stopped it, for example for a call.
    if (_playing && !value.isPlaying && !value.isCompleted) _playing = false;
    if (value.isPlaying) {
      if (value.position != _known) {
        _known = value.position;
        _since.reset();
      }
      _since.start();
    } else {
      _since.stop();
    }
    _end?.cancel();
    if (_playing) {
      final part = _parts.list[_index];
      final left = (part.end - source) * (1 / part.speed);
      if (left <= Duration.zero || value.isCompleted) return _next();
      _end = Timer(left, _next);
    }
    _notify();
  }

  void _next() {
    if (_disposed || !_playing || _moving) return;
    final part = _parts.list[_index];
    final index = (_index + 1) % _parts.list.length;
    final next = _parts.list[index];
    if (index > 0 &&
        next.path == part.path &&
        next.start == part.end &&
        next.speed == part.speed) {
      // A split that changed nothing here: simply go on.
      _index = index;
      _shownPart = next;
      _known = source;
      _since.reset();
      _end = Timer(next.length, _next);
      return _notify();
    }
    unawaited(show(index, next.start));
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _end?.cancel();
    _shown?.removeListener(_onPlayer);
    _shown = null;
    unawaited(_keepOnly(const {}));
    super.dispose();
  }
}

/// The picture of a [VideoPartsPlayer]. A video of another shape than the
/// first is shown whole on black, as in the finished video.
class VideoPartsPicture extends StatelessWidget {
  const VideoPartsPicture({
    super.key,
    required this.player,
    required this.placeholder,
    this.pictureKey,
  });

  final VideoPartsPlayer player;
  final Widget placeholder;
  final Key? pictureKey;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: player,
    builder: (_, __) {
      final shown = player._shown;
      if (shown == null) return placeholder;
      final picture = VideoPlayer(shown, key: pictureKey ?? ObjectKey(shown));
      final own = player._shownPart!.info.size.aspectRatio;
      final whole = player.parts.size.aspectRatio;
      if ((own - whole).abs() / whole < 0.01) return picture;
      return ColoredBox(
        color: Colors.black,
        child: Center(child: AspectRatio(aspectRatio: own, child: picture)),
      );
    },
  );
}
