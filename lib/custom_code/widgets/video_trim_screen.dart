import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pro_video_editor/pro_video_editor.dart' show ImageLayer;
import 'package:video_player/video_player.dart';

import '/backend/media/video_cut.dart';
import '/backend/media/video_export.dart';
import '/backend/media/video_preparation.dart';
import '/flutter_flow/app_localization.dart';
import '/flutter_flow/flutter_flow_theme.dart';
import 'create_ui.dart';
import 'media_edit_screen.dart';

typedef VideoChoice = ({VideoInfo info, VideoCut cut, List<ImageLayer> layers});

/// Opens the video at [path] so the person can pick which part to use and
/// then add texts to it.
/// Returns null when they close it.
Future<VideoChoice?> chooseVideoCut(
  BuildContext context,
  String path, {
  VideoTool tool = const PhoneVideoTool(),
  MediaPlace place = MediaPlace.post,
}) => Navigator.of(context, rootNavigator: true).push<VideoChoice>(
  MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => VideoTrimScreen(path: path, tool: tool, place: place),
  ),
);

class VideoTrimScreen extends StatefulWidget {
  const VideoTrimScreen({
    super.key,
    required this.path,
    required this.tool,
    this.place = MediaPlace.post,
  });

  final String path;
  final VideoTool tool;
  final MediaPlace place;

  @override
  State<VideoTrimScreen> createState() => _VideoTrimScreenState();
}

class _VideoTrimScreenState extends State<VideoTrimScreen> {
  static const _frameCount = 8;

  VideoInfo? _info;
  VideoCut? _cut;
  bool _failed = false;
  List<Uint8List> _frames = const [];
  VideoPlayerController? _player;
  bool _playerReady = false;
  Duration? _wantedPosition;
  bool _seeking = false;
  bool _editing = false;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  @override
  void dispose() {
    _player?.removeListener(_onPlayer);
    unawaited(_player?.dispose());
    super.dispose();
  }

  Future<void> _open() async {
    try {
      final info = await widget.tool.read(widget.path);
      if (info.duration <= Duration.zero || info.size.isEmpty) {
        throw StateError('The video has no picture.');
      }
      if (!mounted) return;
      setState(() {
        _info = info;
        _cut = VideoCut.whole(info.duration);
      });
      unawaited(_loadFrames(info));
      unawaited(_loadPlayer());
    } catch (error) {
      debugPrint('Video could not be opened: $error');
      if (mounted) setState(() => _failed = true);
    }
  }

  // Cutting still works when a phone cannot make the small pictures or show
  // the preview, so both are allowed to fail.
  Future<void> _loadFrames(VideoInfo info) async {
    try {
      final frames = await widget.tool.frames(widget.path, [
        for (var i = 0; i < _frameCount; i++)
          info.duration * ((i + 0.5) / _frameCount),
      ], const Size(96, 128));
      if (mounted) setState(() => _frames = frames);
    } catch (error) {
      debugPrint('Video frames failed: $error');
    }
  }

  Future<void> _loadPlayer() async {
    try {
      final player = widget.tool.player(widget.path);
      _player = player;
      await player.initialize();
      if (!mounted) return;
      player.addListener(_onPlayer);
      await player.setVolume(_cut!.muted ? 0 : 1);
      if (!mounted) return;
      setState(() => _playerReady = true);
    } catch (error) {
      debugPrint('Video preview failed: $error');
    }
  }

  void _onPlayer() {
    if (!mounted) return;
    final value = _player!.value;
    final cut = _cut!;
    if (value.isPlaying &&
        !_seeking &&
        (value.position >= cut.end || value.isCompleted)) {
      _show(cut.start);
    }
    setState(() {});
  }

  /// Shows one moment of the video. While the phone is still looking for the
  /// last one, only the newest request is kept.
  Future<void> _show(Duration position) async {
    if (!_playerReady) return;
    _wantedPosition = position;
    if (_seeking) return;
    _seeking = true;
    try {
      while (_wantedPosition != null && mounted) {
        final next = _wantedPosition!;
        _wantedPosition = null;
        await _player!.seekTo(next);
      }
    } catch (error) {
      debugPrint('Video preview could not move: $error');
    } finally {
      _seeking = false;
    }
  }

  void _change(VideoCut cut, Duration shown) {
    if (_player?.value.isPlaying ?? false) unawaited(_player!.pause());
    setState(() => _cut = cut);
    unawaited(_show(shown));
  }

  Future<void> _togglePlay() async {
    if (!_playerReady) return;
    final player = _player!;
    if (player.value.isPlaying) return player.pause();
    final cut = _cut!;
    final position = player.value.position;
    if (position < cut.start ||
        position >= cut.end - const Duration(milliseconds: 100)) {
      await _show(cut.start);
    }
    if (mounted) await player.play();
  }

  void _setSound(bool on) {
    setState(() => _cut = _cut!.withMuted(!on));
    if (_playerReady) unawaited(_player!.setVolume(on ? 1 : 0));
  }

  Future<void> _done() async {
    if (_editing) return;
    _editing = true;
    try {
      if (_player?.value.isPlaying ?? false) await _player!.pause();
      if (!mounted) return;
      final info = _info!;
      final cut = _cut!;
      final layers = await editVideo(
        context,
        widget.path,
        info: info,
        cut: cut,
        tool: widget.tool,
        place: widget.place,
      );
      if (layers == null || !mounted) return;
      Navigator.of(
        context,
      ).pop<VideoChoice>((info: info, cut: cut, layers: layers));
    } finally {
      _editing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = FlutterFlowTheme.of(context);
    return Scaffold(
      backgroundColor: theme.primaryBackground,
      appBar: AppBar(
        backgroundColor: theme.secondary,
        automaticallyImplyLeading: false,
        centerTitle: true,
        leading: IconButton(
          key: const Key('video-trim-close'),
          tooltip: context.uiText('Close'),
          onPressed: () => Navigator.of(context).pop(),
          icon: Icon(Icons.close_rounded, color: theme.tertiary, size: 24),
        ),
        title: Text(
          context.uiText('Trim video'),
          style: theme.titleMedium.override(
            fontFamily: 'Poppins',
            fontSize: 17.0,
            letterSpacing: 0.0,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      body: SafeArea(
        child: _failed
            ? _failure(theme)
            : _cut == null
            ? Center(child: CircularProgressIndicator(color: theme.primary))
            : _editor(theme, _cut!),
      ),
    );
  }

  Widget _failure(FlutterFlowTheme theme) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.error_outline_rounded, color: theme.error, size: 40),
          const SizedBox(height: 16),
          Text(
            context.uiText('This video could not be opened'),
            textAlign: TextAlign.center,
            style: theme.titleMedium.override(
              fontFamily: 'Poppins',
              color: theme.tertiary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            context.uiText('Choose another video.'),
            textAlign: TextAlign.center,
            style: _small(theme),
          ),
        ],
      ),
    ),
  );

  TextStyle _small(FlutterFlowTheme theme, {Color color = kCreateHint}) =>
      theme.bodySmall.override(
        fontFamily: 'Poppins',
        color: color,
        fontSize: 12.5,
        letterSpacing: 0.0,
        fontWeight: FontWeight.normal,
      );

  Widget _editor(FlutterFlowTheme theme, VideoCut cut) {
    final position = _player?.value.position ?? cut.start;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: Center(child: _preview(theme))),
          const SizedBox(height: 16),
          Row(
            children: [
              Text(videoTime(cut.start), style: _small(theme)),
              Expanded(
                child: Text(
                  context.uiText('{0} seconds selected', [
                    (cut.length.inMilliseconds / 1000).toStringAsFixed(1),
                  ]),
                  key: const Key('video-trim-length'),
                  textAlign: TextAlign.center,
                  style: _small(theme, color: theme.tertiary),
                ),
              ),
              Text(videoTime(cut.end), style: _small(theme)),
            ],
          ),
          const SizedBox(height: 8),
          VideoTrimStrip(
            cut: cut,
            frames: _frames,
            position: _playerReady ? position : null,
            onStart: (value) {
              final next = cut.withStart(value);
              _change(next, next.start);
            },
            onEnd: (value) {
              final next = cut.withEnd(value);
              _change(next, next.end);
            },
            onMove: (value) {
              final next = cut.movedTo(value);
              _change(next, next.start);
            },
          ),
          const SizedBox(height: 10),
          Text(
            context.uiText(
              'Drag the ends to choose what stays. Hold for small steps.',
            ),
            textAlign: TextAlign.center,
            style: _small(theme),
          ),
          if (cut.total > maxPostVideoDuration)
            Text(
              context.uiText('A post can have up to 60 seconds.'),
              textAlign: TextAlign.center,
              style: _small(theme),
            ),
          const SizedBox(height: 14),
          createCard(
            context,
            child: createToggleRow(
              context,
              label: context.uiText('Sound'),
              subtitle: context.uiText('Turn off to post without sound.'),
              value: !cut.muted,
              onChanged: _setSound,
            ),
          ),
          const SizedBox(height: 16),
          createPrimaryButton(
            context,
            label: context.uiText('Continue'),
            onTap: _done,
          ),
        ],
      ),
    );
  }

  Widget _preview(FlutterFlowTheme theme) {
    final playing = _player?.value.isPlaying ?? false;
    return AspectRatio(
      aspectRatio: _info!.size.aspectRatio,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: ColoredBox(
          color: kCreateSurface,
          child: Semantics(
            button: true,
            label: context.uiText(playing ? 'Pause' : 'Play'),
            child: GestureDetector(
              key: const Key('video-trim-preview'),
              onTap: _togglePlay,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (_playerReady)
                    VideoPlayer(_player!)
                  else if (_frames.isNotEmpty)
                    Image.memory(_frames.first, fit: BoxFit.cover),
                  if (_playerReady && !playing)
                    Center(
                      child: Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.45),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.play_arrow_rounded,
                          color: Colors.white,
                          size: 34,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "0:07.4"
String videoTime(Duration time) {
  final tenths = (time.inMilliseconds / 100).round();
  final seconds = (tenths % 600) / 10;
  return '${tenths ~/ 600}:${seconds.toStringAsFixed(1).padLeft(4, '0')}';
}

enum _Grip { start, end, whole }

/// The video as a row of small pictures with one handle on each end.
class VideoTrimStrip extends StatefulWidget {
  const VideoTrimStrip({
    super.key,
    required this.cut,
    required this.frames,
    required this.onStart,
    required this.onEnd,
    required this.onMove,
    this.position,
  });

  final VideoCut cut;
  final List<Uint8List> frames;
  final Duration? position;
  final ValueChanged<Duration> onStart;
  final ValueChanged<Duration> onEnd;
  final ValueChanged<Duration> onMove;

  @override
  State<VideoTrimStrip> createState() => _VideoTrimStripState();
}

class _VideoTrimStripState extends State<VideoTrimStrip> {
  static const _height = 60.0;
  static const _handle = 16.0;

  /// Fingers need more room than the handle itself takes.
  static const _touch = 44.0;
  static const _hold = Duration(milliseconds: 450);
  static const _fineStep = 0.15;

  _Grip? _grip;
  Timer? _holdTimer;
  bool _fine = false;

  /// When the finger last touched or moved, by the phone's own clock. A busy
  /// phone delivers moves late, and that must not count as holding still.
  Duration? _lastTouch;

  /// The hold was confirmed by that clock, so small steps stay on.
  bool _held = false;

  /// Where the finger wants the grip, before the limits are applied.
  double _micros = 0;

  @override
  void dispose() {
    _holdTimer?.cancel();
    super.dispose();
  }

  void _waitForHold() {
    _holdTimer?.cancel();
    if (_fine) return;
    _holdTimer = Timer(_hold, () {
      if (!mounted || _grip == null) return;
      HapticFeedback.selectionClick();
      setState(() => _fine = true);
    });
  }

  void _down(_Grip grip) {
    setState(() {
      _grip = grip;
      _fine = false;
      _held = false;
      _micros = (grip == _Grip.end ? widget.cut.end : widget.cut.start)
          .inMicroseconds
          .toDouble();
    });
    _waitForHold();
  }

  void _drag(DragUpdateDetails details, double width) {
    final grip = _grip;
    final pixels = details.delta.dx;
    if (grip == null || pixels == 0) return;
    final now = details.sourceTimeStamp;
    final last = _lastTouch;
    if (_fine && !_held && now != null && last != null) {
      _held = now - last >= _hold;
      if (!_held) setState(() => _fine = false);
    }
    _lastTouch = now;
    _waitForHold();
    final total = widget.cut.total.inMicroseconds;
    _micros = (_micros + pixels / width * total * (_fine ? _fineStep : 1))
        .clamp(0, total)
        .toDouble();
    _send(grip, Duration(microseconds: _micros.round()));
  }

  void _send(_Grip grip, Duration value) => switch (grip) {
    _Grip.start => widget.onStart(value),
    _Grip.end => widget.onEnd(value),
    _Grip.whole => widget.onMove(value),
  };

  void _up() {
    _holdTimer?.cancel();
    if (mounted) {
      setState(() {
        _grip = null;
        _fine = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = FlutterFlowTheme.of(context);
    final cut = widget.cut;
    // Time runs left to right in every language.
    return Directionality(
      textDirection: TextDirection.ltr,
      child: SizedBox(
        height: _height,
        child: LayoutBuilder(
          builder: (context, box) {
            // The handles sit outside the pictures, so that the chosen part is
            // always fully visible between them.
            final width = box.maxWidth - 2 * _handle;
            double x(Duration time) =>
                _handle +
                width * time.inMicroseconds / cut.total.inMicroseconds;
            final left = x(cut.start);
            final right = x(cut.end);
            // On a narrow part the two touch areas must not cover each other.
            final inner = ((right - left) / 3)
                .clamp(0.0, _touch - _handle)
                .toDouble();
            final shade = ColoredBox(
              color: Colors.black.withValues(alpha: 0.62),
            );
            final position = widget.position;
            return Stack(
              children: [
                Positioned(
                  left: _handle,
                  right: _handle,
                  top: 3,
                  bottom: 3,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: ColoredBox(
                      color: kCreateSurface,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final frame in widget.frames)
                            Expanded(
                              child: Image.memory(
                                frame,
                                fit: BoxFit.cover,
                                gaplessPlayback: true,
                                errorBuilder: (_, __, ___) =>
                                    const SizedBox.shrink(),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: _handle,
                  width: left - _handle,
                  top: 3,
                  bottom: 3,
                  child: shade,
                ),
                Positioned(
                  left: right,
                  right: _handle,
                  top: 3,
                  bottom: 3,
                  child: shade,
                ),
                Positioned(
                  left: left,
                  width: right - left,
                  top: 0,
                  bottom: 0,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.symmetric(
                          horizontal: BorderSide(
                            color: theme.primary,
                            width: 3,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (position != null &&
                    position >= cut.start &&
                    position <= cut.end)
                  Positioned(
                    left: x(position) - 1,
                    width: 2,
                    top: 3,
                    bottom: 3,
                    child: const IgnorePointer(
                      child: ColoredBox(color: Colors.white),
                    ),
                  ),
                _area(
                  _Grip.whole,
                  left,
                  right - left,
                  width,
                  const SizedBox.expand(),
                ),
                _area(
                  _Grip.start,
                  left - _handle,
                  _handle + inner,
                  width,
                  Align(
                    alignment: Alignment.centerLeft,
                    child: _handleBar(theme, start: true),
                  ),
                ),
                _area(
                  _Grip.end,
                  right - inner,
                  _handle + inner,
                  width,
                  Align(
                    alignment: Alignment.centerRight,
                    child: _handleBar(theme, start: false),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _handleBar(FlutterFlowTheme theme, {required bool start}) {
    const round = Radius.circular(10);
    final active = _fine && _grip == (start ? _Grip.start : _Grip.end);
    return Container(
      width: _handle,
      height: _height,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: active ? Colors.white : theme.primary,
        borderRadius: BorderRadius.horizontal(
          left: start ? round : Radius.zero,
          right: start ? Radius.zero : round,
        ),
      ),
      child: Container(
        width: 3,
        height: 20,
        decoration: BoxDecoration(
          color: kCreateOnAccent,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }

  Widget _area(
    _Grip grip,
    double left,
    double size,
    double width,
    Widget child,
  ) {
    final cut = widget.cut;
    Widget area = Listener(
      onPointerDown: (event) => _lastTouch = event.timeStamp,
      child: GestureDetector(
        key: Key('video-trim-${grip.name}'),
        behavior: HitTestBehavior.opaque,
        // The handle stays under the finger from the first pixel.
        dragStartBehavior: DragStartBehavior.down,
        onHorizontalDragDown: (_) => _down(grip),
        onHorizontalDragUpdate: (details) => _drag(details, width),
        onHorizontalDragEnd: (_) => _up(),
        onHorizontalDragCancel: _up,
        child: child,
      ),
    );
    if (grip != _Grip.whole) {
      final value = grip == _Grip.start ? cut.start : cut.end;
      const step = Duration(milliseconds: 500);
      Duration limited(Duration to) =>
          grip == _Grip.start ? cut.withStart(to).start : cut.withEnd(to).end;
      area = Semantics(
        slider: true,
        label: context.uiText(
          grip == _Grip.start ? 'Start of the video' : 'End of the video',
        ),
        value: videoTime(value),
        increasedValue: videoTime(limited(value + step)),
        decreasedValue: videoTime(limited(value - step)),
        onIncrease: () => _send(grip, value + step),
        onDecrease: () => _send(grip, value - step),
        child: area,
      );
    }
    return Positioned(left: left, width: size, top: 0, bottom: 0, child: area);
  }
}
