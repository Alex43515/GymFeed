import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:video_player/video_player.dart';

import 'video_parts.dart';
import 'video_preparation.dart';

/// Plays [VideoParts] one after the other, as they will be in the finished
/// video. Everything but the picture keeps working when the phone cannot play
/// a file.
class VideoPartsPlayer extends ChangeNotifier {
  VideoPartsPlayer(this.tool, this._parts) : _voices = _parts.heard;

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

  /// Without any sound and only once, while a voice is being recorded.
  bool silent = false;

  List<VoiceOver> _voices;
  VoiceOver? _voice;
  String? _voicePath;
  Future<VideoPlayerController?>? _voicePlayer;
  Timer? _voiceTimer;
  bool _voiceMoving = false;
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
    _voices = parts.heard;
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
    _setVoice(null);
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
    _setVoice(null);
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
    _setVoice(null);
    _notify();
    await _keepOnly(const {});
    await _closeVoice();
  }

  /// Plays the voice that belongs to this moment, and looks again when it
  /// ends or the next one begins.
  void _followVoice() {
    _voiceTimer?.cancel();
    if (_disposed || _voices.isEmpty) return;
    if (!_playing || silent || !_since.isRunning) return _setVoice(null);
    final now = position;
    for (final voice in _voices) {
      if (now >= voice.end) continue;
      final begun = now >= voice.start;
      _setVoice(begun ? voice : null);
      if (!begun) unawaited(_loadVoice(voice.path));
      _voiceTimer = Timer(
        (begun ? voice.end : voice.start) - now,
        _followVoice,
      );
      return;
    }
    _setVoice(null);
  }

  void _setVoice(VoiceOver? voice) {
    if (voice == null) _voiceTimer?.cancel();
    if (identical(voice, _voice)) return;
    _voice = voice;
    unawaited(_moveVoice());
  }

  Future<void> _moveVoice() async {
    if (_voiceMoving) return;
    _voiceMoving = true;
    try {
      while (!_disposed) {
        final voice = _voice;
        if (voice == null) {
          await (await _voicePlayer)?.pause();
        } else {
          final player = await _loadVoice(voice.path);
          if (!identical(voice, _voice)) continue;
          await player?.seekTo(voice.skip + position - voice.start);
          if (!identical(voice, _voice)) continue;
          await player?.play();
        }
        if (identical(voice, _voice)) break;
      }
    } catch (error) {
      debugPrint('Voice preview failed: $error');
    } finally {
      _voiceMoving = false;
    }
  }

  Future<VideoPlayerController?> _loadVoice(String path) {
    if (_voicePath == path) return _voicePlayer!;
    unawaited(_closeVoice());
    _voicePath = path;
    return _voicePlayer = _start(() => tool.voice(path));
  }

  Future<void> _closeVoice() async {
    final player = _voicePlayer;
    _voicePlayer = null;
    _voicePath = null;
    await (await player)?.dispose();
  }

  Future<VideoPlayerController?> _load(String path) =>
      _players[path] ??= _start(() => tool.player(path));

  static Future<VideoPlayerController?> _start(
    VideoPlayerController Function() open,
  ) async {
    try {
      final player = open();
      await player.initialize();
      return player;
    } catch (error) {
      debugPrint('Video preview failed: $error');
      return null;
    }
  }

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
          await player.setVolume(silent ? 0 : _parts.volume);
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
    _followVoice();
    _notify();
  }

  void _next() {
    if (_disposed || !_playing || _moving) return;
    final part = _parts.list[_index];
    final index = (_index + 1) % _parts.list.length;
    if (index == 0 && silent) {
      unawaited(pause());
      return _notify();
    }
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
    _voiceTimer?.cancel();
    unawaited(_keepOnly(const {}));
    unawaited(_closeVoice());
    super.dispose();
  }
}

/// The colour between two pieces. Asks for the time on every frame, because the
/// phone's player tells it only a few times a second.
class _Fade extends StatefulWidget {
  const _Fade({required this.player});

  final VideoPartsPlayer player;

  @override
  State<_Fade> createState() => _FadeState();
}

class _FadeState extends State<_Fade> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker((_) => _look());
  late var _color = _now;

  Color get _now => widget.player.parts.fadeAt(widget.player.position);

  void _look() {
    if (_now != _color) setState(() => _color = _now);
  }

  void _follow() {
    if (widget.player.playing == _ticker.isActive) return;
    widget.player.playing ? _ticker.start() : _ticker.stop();
  }

  @override
  void initState() {
    super.initState();
    _follow();
  }

  @override
  void didUpdateWidget(_Fade old) {
    super.didUpdateWidget(old);
    _follow();
    _color = _now;
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ColoredBox(color: _color);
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
      final video = VideoPlayer(shown, key: pictureKey ?? ObjectKey(shown));
      final picture = player.parts.fades
          ? Stack(
              fit: StackFit.expand,
              children: [video, _Fade(player: player)],
            )
          : video;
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
