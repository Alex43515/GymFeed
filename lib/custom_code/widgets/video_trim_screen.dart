import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '/backend/media/video_cut.dart';
import '/backend/media/video_export.dart';
import '/backend/media/video_edit.dart';
import '/backend/media/video_parts.dart';
import '/backend/media/video_parts_player.dart';
import '/backend/media/video_preparation.dart';
import '/backend/media/voice_recorder.dart';
import '/components/stickers/sticker_layer.dart' show StickerSheet, stickerText;
import '/flutter_flow/app_localization.dart';
import '/flutter_flow/flutter_flow_theme.dart';
import 'create_ui.dart';
import 'media_edit_screen.dart';
import 'voice_track.dart';

typedef VideoChoice = ({VideoParts parts, VideoEdit edit});

/// Opens the video at [path] so the person can pick which parts to use, add
/// other videos to it, and then edit the picture.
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

  VideoParts? _parts;
  VideoPartsPlayer? _player;
  bool _failed = false;
  bool _adding = false;
  bool _editing = false;
  _Panel? _panel;

  VoiceRecorder? _recorder;

  /// Where the voice that is being recorded begins.
  Duration? _voiceStart;

  /// The video plays and the microphone records.
  bool _recording = false;
  Duration _voiceSkip = Duration.zero;

  VideoReversal? _turning;
  double _turned = 0;

  /// Files made here. The ones that are not chosen go away with the screen.
  final _made = <String>{};

  bool get _busy => _voiceStart != null || _turning != null;

  /// Small pictures of each whole file.
  final _frames = <String, List<Uint8List>>{};

  final _before = <VideoParts>[];
  final _after = <VideoParts>[];

  /// The grip and part that are being moved, so that one drag is one step.
  (_Grip, int)? _cutting;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  @override
  void dispose() {
    _player?.dispose();
    unawaited(_recorder?.dispose());
    unawaited(_turning?.cancel());
    for (final path in _made) {
      unawaited(widget.tool.remove(path));
    }
    super.dispose();
  }

  Future<VideoInfo> _read(String path) async {
    final info = await widget.tool.read(path);
    if (info.duration <= Duration.zero || info.size.isEmpty) {
      throw StateError('The video has no picture.');
    }
    return info;
  }

  Future<void> _open() async {
    try {
      final info = await _read(widget.path);
      if (!mounted) return;
      final parts = VideoParts.single(widget.path, info);
      final player = VideoPartsPlayer(widget.tool, parts);
      player.addListener(() {
        if (!mounted) return;
        setState(() {});
        // The video ended, or a call or another app stopped it.
        if (_recording && !player.playing) unawaited(_stopRecording());
      });
      setState(() {
        _parts = parts;
        _player = player;
      });
      unawaited(_loadFrames(widget.path, info));
      unawaited(player.open());
    } catch (error) {
      debugPrint('Video could not be opened: $error');
      if (mounted) setState(() => _failed = true);
    }
  }

  // Cutting still works when a phone cannot make the small pictures or show
  // the preview, so both are allowed to fail.
  Future<void> _loadFrames(String path, VideoInfo info) async {
    if (_frames.containsKey(path)) return;
    _frames[path] = const [];
    try {
      final frames = await widget.tool.frames(path, [
        for (var i = 0; i < _frameCount; i++)
          info.duration * ((i + 0.5) / _frameCount),
      ], const Size(96, 128));
      if (mounted) setState(() => _frames[path] = frames);
    } catch (error) {
      debugPrint('Video frames failed: $error');
    }
  }

  /// The small picture where [part] begins.
  Uint8List? _firstFrame(VideoPart part) {
    final frames = _frames[part.path] ?? const [];
    if (frames.isEmpty) return null;
    final place = part.start.inMicroseconds / part.info.duration.inMicroseconds;
    return frames[(place * frames.length).floor().clamp(0, frames.length - 1)];
  }

  void _change(VideoParts next, int index, Duration source) {
    final before = _parts!;
    if (identical(next, before)) return;
    _cutting = null;
    _before.add(before);
    _after.clear();
    _show(next, index, source);
  }

  void _show(VideoParts next, int index, Duration source) {
    setState(() => _parts = next);
    _player!.change(next, index, source);
  }

  void _cut(_Grip grip, VideoCut cut) {
    final index = _player!.index;
    final next = _parts!.withCut(index, cut);
    final shown = grip == _Grip.end ? cut.end : cut.start;
    if (_cutting == (grip, index)) return _show(next, index, shown);
    _change(next, index, shown);
    _cutting = (grip, index);
  }

  void _step(List<VideoParts> from, List<VideoParts> to) {
    to.add(_parts!);
    _cutting = null;
    final next = from.removeLast();
    final index = _player!.index.clamp(0, next.list.length - 1);
    _show(next, index, next.list[index].start);
  }

  void _split() {
    final (index, source) = (_player!.index, _player!.source);
    _change(_parts!.split(index, source), index + 1, source);
  }

  void _delete() {
    final index = _player!.index;
    final next = _parts!.without(index);
    final shown = index.clamp(0, next.list.length - 1);
    _change(next, shown, next.list[shown].start);
  }

  void _move(int from, int to) {
    final next = _parts!.moved(from, to);
    if (from == to) return;
    _change(next, to, next.list[to].start);
  }

  void _setSpeed(double speed) {
    final player = _player!;
    final index = player.index;
    if (speed == _parts!.list[index].speed) return;
    final next = _parts!.withSpeed(index, speed);
    if (identical(next, _parts)) {
      return _say('A post can have up to 60 seconds. Shorten a part first.');
    }
    final part = next.list[index];
    _change(next, index, player.source < part.end ? player.source : part.start);
  }

  Future<void> _record() async {
    if (_busy) return;
    final player = _player!;
    final length = _parts!.length;
    var start = player.position;
    if (length - start < VideoCut.shortest) start = Duration.zero;
    setState(() => _voiceStart = start);
    try {
      await player.pause();
      final recorder = _recorder ??= widget.tool.recorder();
      final allowed = await recorder.allowed();
      if (!mounted) return;
      if (!allowed) {
        setState(() => _voiceStart = null);
        return _say('Allow the microphone in your phone settings first.');
      }
      player.silent = true;
      await player.seek(start);
      await recorder.start();
      final early = Stopwatch()..start();
      await player.play();
      if (!mounted) return;
      if (!player.playing) throw StateError('The video did not start.');
      _voiceSkip = early.elapsed;
      setState(() => _recording = true);
    } catch (error) {
      debugPrint('Voice could not be recorded: $error');
      // Throws the unfinished recording away.
      unawaited(_recorder?.dispose());
      _recorder = null;
      if (!mounted) return;
      player.silent = false;
      setState(() => _voiceStart = null);
      _say('Your voice could not be recorded. Try again.');
    }
  }

  Future<void> _stopRecording() async {
    if (!_recording) return;
    _recording = false;
    final player = _player!;
    final start = _voiceStart!;
    final length = player.position - start;
    String? path;
    try {
      await player.pause();
      path = await _recorder!.stop();
    } catch (error) {
      debugPrint('Voice could not be saved: $error');
    }
    if (!mounted) {
      if (path != null) unawaited(widget.tool.remove(path));
      return;
    }
    player.silent = false;
    setState(() => _voiceStart = null);
    if (path != null) _made.add(path);
    final (:index, :source) = _parts!.at(start);
    if (path == null || length < VoiceOver.shortest) {
      _show(_parts!, index, source);
      return _say('Your voice could not be recorded. Try again.');
    }
    _change(
      _parts!.withVoice(
        VoiceOver(path: path, start: start, length: length, skip: _voiceSkip),
      ),
      index,
      source,
    );
  }

  /// The recorded voice at the moment that is shown.
  VoiceOver? get _voiceHere {
    final now = _player!.position;
    for (final voice in _parts!.heard) {
      if (now >= voice.start && now < voice.end) return voice;
    }
    return null;
  }

  void _deleteVoice(VoiceOver voice) {
    final player = _player!;
    _change(_parts!.withoutVoice(voice.path), player.index, player.source);
  }

  Future<void> _turn() async {
    if (_busy) return;
    final player = _player!;
    final index = player.index;
    final part = _parts!.list[index];
    if (part.origin != null) {
      final next = part.forwards;
      return _change(_parts!.withPart(index, next), index, next.start);
    }
    final turning = VideoReversal(part, widget.tool);
    setState(() {
      _turning = turning;
      _turned = 0;
    });
    VideoPart? made;
    var failed = false;
    try {
      // Phones can only open a few videos at once.
      await player.release();
      made = await turning.run(
        onProgress: (value) {
          if (mounted) setState(() => _turned = value);
        },
      );
    } catch (error) {
      debugPrint('Part could not be turned: $error');
      failed = true;
    }
    if (!mounted) {
      if (made != null) unawaited(widget.tool.remove(made.path));
      return;
    }
    setState(() => _turning = null);
    if (made == null) {
      unawaited(player.open());
      if (failed) _say('This part could not be turned. Try again.');
      return;
    }
    _made.add(made.path);
    _change(_parts!.withPart(index, made), index, made.start);
    unawaited(_loadFrames(made.path, made.info));
  }

  Future<void> _add() async {
    if (_adding) return;
    final player = _player!;
    unawaited(player.pause());
    if (!_parts!.canAdd) {
      return _say(
        _parts!.room < VideoCut.shortest
            ? 'A post can have up to 60 seconds. Shorten a part first.'
            : 'This video already has the most parts it can have.',
      );
    }
    _adding = true;
    try {
      final path = await widget.tool.pick();
      if (path == null || !mounted) return;
      final info = await _read(path);
      if (!mounted) return;
      final index = player.index;
      _change(_parts!.withVideo(index, path, info), index + 1, Duration.zero);
      unawaited(_loadFrames(path, info));
    } catch (error) {
      debugPrint('Video could not be added: $error');
      if (mounted) _say('This video could not be opened');
    } finally {
      _adding = false;
    }
  }

  Future<void> _useTemplate() async {
    if (_adding || _busy) return;
    final player = _player!;
    unawaited(player.pause());
    _adding = true;
    try {
      final template = await showModalBottomSheet<VideoTemplate>(
        context: context,
        backgroundColor: Colors.transparent,
        isScrollControlled: true,
        builder: (_) => const _Templates(),
      );
      if (template == null || !mounted) return;
      var next = _parts!.withTemplate(template);
      final missing = template.clips - next.list.length;
      if (missing > 0) {
        final paths = await widget.tool.pickSeveral(missing);
        if (!mounted || (paths.isEmpty && next.list.length < 2)) return;
        for (final path in paths) {
          if (!next.canAdd) break;
          final info = await _read(path);
          if (!mounted) return;
          next = next
              .withVideo(next.list.length - 1, path, info)
              .withTemplate(template);
          unawaited(_loadFrames(path, info));
        }
      }
      _change(next, 0, next.list.first.start);
    } catch (error) {
      debugPrint('Template could not be used: $error');
      if (mounted) _say('This video could not be opened');
    } finally {
      _adding = false;
    }
  }

  /// How the shown part goes over into the next, and the templates.
  Widget _rhythm(VideoParts parts, int index) => Center(
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          Padding(
            key: const Key('video-templates'),
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: createChip(
              context,
              label: context.uiText('Templates'),
              selected: false,
              onTap: _useTemplate,
            ),
          ),
          if (index + 1 < parts.list.length)
            for (final fade in PartFade.values)
              Padding(
                key: Key('video-fade-${fade.name}'),
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: createChip(
                  context,
                  label: context.uiText(fade.label),
                  selected: parts.fadeAfter(index) == fade,
                  onTap: () {
                    final player = _player!;
                    _change(
                      parts.withFade(index, fade),
                      index,
                      player.source,
                    );
                  },
                ),
              ),
        ],
      ),
    ),
  );

  void _say(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(context.uiText(text))));

  void _setSound(bool on) {
    final player = _player!;
    _change(_parts!.withMuted(!on), player.index, player.source);
  }

  Future<void> _done() async {
    if (_editing || _busy) return;
    _editing = true;
    try {
      final parts = _parts!;
      // The next screen plays the same files.
      await _player!.release();
      if (!mounted) return;
      final edit = await editVideo(
        context,
        parts: parts,
        tool: widget.tool,
        place: widget.place,
      );
      if (!mounted) return;
      if (edit == null) return unawaited(_player!.open());
      _made.removeAll(parts.ownFiles);
      Navigator.of(context).pop<VideoChoice>((parts: parts, edit: edit));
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
        actions: [
          if (_parts != null) ...[
            _stepButton(theme, 'Undo', Icons.undo_rounded, _before, _after),
            _stepButton(theme, 'Redo', Icons.redo_rounded, _after, _before),
          ],
        ],
      ),
      body: SafeArea(
        child: _failed
            ? _failure(theme)
            : _parts == null
            ? Center(child: CircularProgressIndicator(color: theme.primary))
            : _editor(theme, _parts!),
      ),
    );
  }

  Widget _stepButton(
    FlutterFlowTheme theme,
    String label,
    IconData icon,
    List<VideoParts> from,
    List<VideoParts> to,
  ) => IconButton(
    key: Key('video-trim-${label.toLowerCase()}'),
    tooltip: context.uiText(label),
    onPressed: from.isEmpty || _busy ? null : () => _step(from, to),
    icon: Icon(
      icon,
      size: 22,
      color: from.isEmpty
          ? theme.tertiary.withValues(alpha: 0.3)
          : theme.tertiary,
    ),
  );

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

  Widget _editor(FlutterFlowTheme theme, VideoParts parts) {
    final player = _player!;
    final index = player.index;
    final cut = parts.cutOf(index);
    final several = parts.list.length > 1;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: IgnorePointer(
              ignoring: _voiceStart != null,
              child: Center(child: _preview(theme, parts)),
            ),
          ),
          const SizedBox(height: 14),
          if (several) ...[
            _free(_partsRow(theme, parts)),
            const SizedBox(height: 10),
          ],
          Row(
            children: [
              Text(videoTime(cut.start), style: _small(theme)),
              Expanded(
                child: Text(
                  context.uiText('{0} seconds selected', [
                    (parts.length.inMilliseconds / 1000).toStringAsFixed(1),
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
          _free(
            VideoTrimStrip(
              // Each part has its own handles.
              key: ValueKey(index),
              cut: cut,
              frames: _frames[parts.list[index].path] ?? const [],
              position: player.source,
              onStart: (value) => _cut(_Grip.start, cut.withStart(value)),
              onEnd: (value) => _cut(_Grip.end, cut.withEnd(value)),
              onSeek: (value) {
                unawaited(player.pause());
                unawaited(player.show(index, value));
              },
            ),
          ),
          const SizedBox(height: 10),
          if (_panel == _Panel.speed)
            _free(_speeds(parts.list[index]))
          else if (_panel == _Panel.voice)
            _voicePanel(theme, parts)
          else
            Text(
              context.uiText(
                several
                    ? 'Tap a part to change it. Hold it to move it.'
                    : 'Drag the ends to choose what stays. Hold for small steps.',
              ),
              textAlign: TextAlign.center,
              style: _small(theme),
            ),
          if (_panel == null) ...[
            const SizedBox(height: 8),
            _free(_rhythm(parts, index)),
          ],
          if (cut.total > maxPostVideoDuration && !several && _panel == null)
            Text(
              context.uiText('A post can have up to 60 seconds.'),
              textAlign: TextAlign.center,
              style: _small(theme),
            ),
          const SizedBox(height: 8),
          _free(
            Row(
              children: [
                for (final tool in [
                  createToolButton(
                    context,
                    label: 'Split',
                    icon: Icons.content_cut_rounded,
                    onTap: parts.canSplit(index, player.source) ? _split : null,
                  ),
                  createToolButton(
                    context,
                    label: 'Delete part',
                    icon: Icons.delete_outline_rounded,
                    onTap: several ? _delete : null,
                  ),
                  createToolButton(
                    context,
                    label: 'Speed',
                    icon: Icons.speed_rounded,
                    onTap: () => _toggle(_Panel.speed),
                  ),
                  createToolButton(
                    context,
                    label: 'Voice',
                    icon: Icons.mic_none_rounded,
                    onTap: () => _toggle(_Panel.voice),
                  ),
                  createToolButton(
                    context,
                    label: 'Add video',
                    icon: Icons.add_rounded,
                    onTap: _add,
                  ),
                  createToolButton(
                    context,
                    label: parts.muted ? 'Sound off' : 'Sound',
                    toolKey: 'sound',
                    icon: parts.muted
                        ? Icons.volume_off_rounded
                        : Icons.volume_up_rounded,
                    onTap: () => _setSound(parts.muted),
                  ),
                ])
                  Expanded(child: tool),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _free(
            createPrimaryButton(
              context,
              label: context.uiText('Continue'),
              onTap: _done,
            ),
          ),
        ],
      ),
    );
  }

  Widget _partLabel(FlutterFlowTheme theme, Alignment place, String text) =>
      Align(
        alignment: place,
        child: Container(
          margin: const EdgeInsets.all(5),
          padding: const EdgeInsets.symmetric(horizontal: 4),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(5),
          ),
          child: Text(
            text,
            style: _small(theme, color: Colors.white).copyWith(fontSize: 10.5),
          ),
        ),
      );

  void _toggle(_Panel panel) =>
      setState(() => _panel = _panel == panel ? null : panel);

  /// Not usable while a voice is recorded or a part is turned.
  Widget _free(Widget child) => IgnorePointer(
    ignoring: _busy,
    child: AnimatedOpacity(
      duration: const Duration(milliseconds: 140),
      opacity: _busy ? 0.4 : 1,
      child: child,
    ),
  );

  Widget _voicePanel(FlutterFlowTheme theme, VideoParts parts) {
    final player = _player!;
    final start = _voiceStart;
    final here = _voiceHere;
    return Column(
      children: [
        IgnorePointer(
          ignoring: _busy,
          child: VoiceTrack(
            length: parts.length,
            voices: parts.heard,
            position: player.position,
            recordingFrom: _recording ? start : null,
            onSeek: (time) {
              unawaited(player.pause());
              unawaited(player.seek(time));
            },
          ),
        ),
        const SizedBox(height: 8),
        Text(
          context.uiText(
            start == null
                ? 'Move the line to where your voice should start.'
                : 'Speak now. The video plays without sound.',
          ),
          textAlign: TextAlign.center,
          style: _small(theme),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            KeyedSubtree(
              key: const Key('voice-record'),
              child: createChip(
                context,
                label: start == null
                    ? context.uiText('Record voice')
                    : '${context.uiText('Stop')}  ${videoTime(_recording ? player.position - start : Duration.zero)}',
                selected: true,
                onTap: start == null ? _record : _stopRecording,
              ),
            ),
            if (start == null && here != null) ...[
              const SizedBox(width: 8),
              KeyedSubtree(
                key: const Key('voice-delete'),
                child: createChip(
                  context,
                  label: context.uiText('Delete recording'),
                  selected: false,
                  onTap: () => _deleteVoice(here),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _speeds(VideoPart part) => Center(
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        children: [
          for (final speed in VideoPart.speeds)
            Padding(
              key: Key('video-speed-$speed'),
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: createChip(
                context,
                label: speedLabel(speed),
                selected: speed == part.speed,
                onTap: () => _setSpeed(speed),
              ),
            ),
          Padding(
            key: const Key('video-reverse'),
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: createChip(
              context,
              label: context.uiText('Backwards'),
              selected: part.origin != null,
              onTap: _turn,
            ),
          ),
        ],
      ),
    ),
  );

  Widget _partsRow(FlutterFlowTheme theme, VideoParts parts) => SizedBox(
    height: 56,
    // Time runs left to right in every language.
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: ReorderableListView.builder(
        key: const Key('video-parts'),
        scrollDirection: Axis.horizontal,
        buildDefaultDragHandles: false,
        itemCount: parts.list.length,
        proxyDecorator: (child, _, __) =>
            Material(type: MaterialType.transparency, child: child),
        onReorderStart: (_) => HapticFeedback.selectionClick(),
        onReorderItem: _move,
        itemBuilder: (context, i) {
          final part = parts.list[i];
          final selected = i == _player!.index;
          final frame = _firstFrame(part);
          return ReorderableDelayedDragStartListener(
            key: ValueKey(i),
            index: i,
            child: Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Semantics(
                button: true,
                selected: selected,
                label: context.uiText('Part {0}', ['${i + 1}']),
                child: GestureDetector(
                  key: Key('video-part-$i'),
                  onTap: () {
                    unawaited(_player!.pause());
                    unawaited(_player!.show(i, part.start));
                  },
                  child: Container(
                    width: 64,
                    height: 56,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: kCreateSurface,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    foregroundDecoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: selected ? theme.primary : kCreateStroke,
                        width: selected ? 2.5 : 1,
                      ),
                    ),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (frame != null)
                          Image.memory(
                            frame,
                            fit: BoxFit.cover,
                            gaplessPlayback: true,
                            errorBuilder: (_, __, ___) =>
                                const SizedBox.shrink(),
                          ),
                        if (part.speed != 1 || part.origin != null)
                          _partLabel(
                            theme,
                            Alignment.topLeft,
                            [
                              if (part.origin != null) '◀',
                              if (part.speed != 1) speedLabel(part.speed),
                            ].join(' '),
                          ),
                        if (parts.fadeAfter(i) != PartFade.none)
                          const Align(
                            alignment: Alignment.topRight,
                            child: Padding(
                              padding: EdgeInsets.all(5),
                              child: Icon(
                                Icons.gradient_rounded,
                                color: Colors.white,
                                size: 14,
                              ),
                            ),
                          ),
                        _partLabel(
                          theme,
                          Alignment.bottomRight,
                          '${(part.length.inMilliseconds / 1000).toStringAsFixed(1)} s',
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    ),
  );

  Widget _turningCard(FlutterFlowTheme theme) => ColoredBox(
    color: Colors.black.withValues(alpha: 0.6),
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(
            value: _turned == 0 ? null : _turned,
            color: theme.primary,
            backgroundColor: Colors.white24,
          ),
          const SizedBox(height: 14),
          Text(
            context.uiText('Turning this part'),
            style: _small(theme, color: Colors.white),
          ),
          TextButton(
            key: const Key('video-reverse-cancel'),
            onPressed: () => unawaited(_turning?.cancel()),
            child: Text(
              context.uiText('Cancel'),
              style: _small(
                theme,
                color: Colors.white,
              ).copyWith(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _preview(FlutterFlowTheme theme, VideoParts parts) {
    final player = _player!;
    final frame = _firstFrame(parts.list[player.index]);
    return AspectRatio(
      aspectRatio: parts.size.aspectRatio,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: ColoredBox(
          color: kCreateSurface,
          child: Semantics(
            button: true,
            label: context.uiText(player.playing ? 'Pause' : 'Play'),
            child: GestureDetector(
              key: const Key('video-trim-preview'),
              onTap: player.toggle,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  VideoPartsPicture(
                    player: player,
                    placeholder: frame == null
                        ? const SizedBox.expand()
                        : Image.memory(frame, fit: BoxFit.cover),
                  ),
                  if (_turning != null) _turningCard(theme),
                  if (player.ready && !player.playing)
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

class _Templates extends StatelessWidget {
  const _Templates();

  @override
  Widget build(BuildContext context) => StickerSheet(
    title: 'Templates',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          context.uiText(
            'Your videos get the same length and transitions. You choose the ones that are missing.',
          ),
          textAlign: TextAlign.center,
          style: stickerText(context, 12.5, muted: true),
        ),
        const SizedBox(height: 14),
        for (final template in VideoTemplate.all)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Material(
              color: kCreateSurface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(kCreateRadius),
                side: const BorderSide(color: kCreateStroke),
              ),
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                key: Key('template-${template.clips}'),
                onTap: () => Navigator.of(context).pop(template),
                title: Text(
                  context.uiText(template.name),
                  style: stickerText(context, 14.5, weight: FontWeight.w500),
                ),
                subtitle: Text(
                  context.uiText('{0} videos, {1} seconds each', [
                    template.clips,
                    speedLabel(
                      template.length.inMilliseconds / 1000,
                    ).replaceAll('x', ''),
                  ]),
                  style: stickerText(context, 12.5, muted: true),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// "1.5x"
String speedLabel(double speed) =>
    '${speed == speed.roundToDouble() ? speed.round() : speed}x';

/// "0:07.4"
String videoTime(Duration time) {
  final tenths = (time.inMilliseconds / 100).round();
  final seconds = (tenths % 600) / 10;
  return '${tenths ~/ 600}:${seconds.toStringAsFixed(1).padLeft(4, '0')}';
}

enum _Grip { start, end, whole }

enum _Panel { speed, voice }

/// The video as a row of small pictures with one handle on each end.
class VideoTrimStrip extends StatefulWidget {
  const VideoTrimStrip({
    super.key,
    required this.cut,
    required this.frames,
    required this.onStart,
    required this.onEnd,
    this.onMove,
    this.onSeek,
    this.position,
  });

  final VideoCut cut;
  final List<Uint8List> frames;
  final Duration? position;
  final ValueChanged<Duration> onStart;
  final ValueChanged<Duration> onEnd;

  /// Dragging between the handles moves the whole part, or, with [onSeek],
  /// only looks at another moment of it.
  final ValueChanged<Duration>? onMove;
  final ValueChanged<Duration>? onSeek;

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
    _Grip.whole => widget.onMove?.call(value),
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
    final onSeek = widget.onSeek;
    if (grip == _Grip.whole && onSeek != null) {
      void look(double x) {
        final time = cut.total * ((left - _handle + x) / width);
        onSeek(
          time < cut.start ? cut.start : (time > cut.end ? cut.end : time),
        );
      }

      return Positioned(
        left: left,
        width: size,
        top: 0,
        bottom: 0,
        child: GestureDetector(
          key: const Key('video-trim-look'),
          behavior: HitTestBehavior.opaque,
          onTapDown: (details) => look(details.localPosition.dx),
          onHorizontalDragUpdate: (details) => look(details.localPosition.dx),
        ),
      );
    }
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
