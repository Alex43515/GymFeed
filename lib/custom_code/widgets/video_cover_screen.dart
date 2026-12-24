import 'dart:async';

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

import '/backend/media/media_picture.dart';
import '/backend/media/video_cut.dart';
import '/backend/media/video_export.dart';
import '/backend/media/video_parts.dart';
import '/backend/media/video_parts_player.dart';
import '/backend/media/video_preparation.dart';
import '/flutter_flow/app_localization.dart';
import '/flutter_flow/flutter_flow_theme.dart';
import 'create_ui.dart';

/// Lets the person choose the picture that stands for a finished [video].
/// Returns it as a JPEG, or null when they close the screen.
Future<Uint8List?> chooseVideoCover(
  BuildContext context,
  Uint8List video, {
  VideoTool tool = const PhoneVideoTool(),
  PicturePicker pick = pickPicture,
}) => Navigator.of(context, rootNavigator: true).push<Uint8List>(
  MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => VideoCoverScreen(video: video, tool: tool, pick: pick),
  ),
);

/// [picture] as a JPEG in the shape of the video, cut around its middle.
Future<Uint8List> coverFromPicture(ui.Image picture, Size video) async {
  final from = Size(picture.width.toDouble(), picture.height.toDouble());
  final fit = applyBoxFit(BoxFit.cover, from, video);
  final to = videoExportSize(video, VideoExportQuality.high.shortSide);
  final width = to.width.round(), height = to.height.round();
  final area = Offset.zero & Size(width.toDouble(), height.toDouble());
  final recorder = ui.PictureRecorder();
  Canvas(recorder, area)
    // A picture can have see-through parts, a JPEG cannot.
    ..drawRect(area, Paint()..color = const Color(0xFF000000))
    ..drawImageRect(
      picture,
      Alignment.center.inscribe(fit.source, Offset.zero & from),
      area,
      Paint()..filterQuality = FilterQuality.high,
    );
  final drawing = recorder.endRecording();
  final drawn = await drawing.toImage(width, height);
  drawing.dispose();
  final data = await drawn.toByteData();
  drawn.dispose();
  return compute(_toJpeg, (data!.buffer, width, height));
}

Uint8List _toJpeg((ByteBuffer, int, int) pixels) => img.encodeJpg(
  img.Image.fromBytes(
    width: pixels.$2,
    height: pixels.$3,
    bytes: pixels.$1,
    numChannels: 4,
  ),
  quality: 92,
);

class VideoCoverScreen extends StatefulWidget {
  const VideoCoverScreen({
    super.key,
    required this.video,
    required this.tool,
    this.pick = pickPicture,
  });

  final PicturePicker pick;
  final Uint8List video;
  final VideoTool tool;

  @override
  State<VideoCoverScreen> createState() => _VideoCoverScreenState();
}

class _VideoCoverScreenState extends State<VideoCoverScreen> {
  static const _frameCount = 8;

  /// The very last moment often has no picture.
  static const _tail = Duration(milliseconds: 100);

  String? _path;
  VideoInfo? _info;
  VideoPartsPlayer? _player;
  List<Uint8List> _frames = const [];
  Duration _time = Duration.zero;
  bool _failed = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  @override
  void dispose() {
    _player?.dispose();
    final path = _path;
    if (path != null) unawaited(widget.tool.remove(path));
    super.dispose();
  }

  Future<void> _open() async {
    try {
      final path = await widget.tool.save(widget.video);
      if (!mounted) return unawaited(widget.tool.remove(path));
      _path = path;
      final info = await widget.tool.read(path);
      if (!mounted) return;
      if (info.duration <= _tail || info.size.isEmpty) {
        throw StateError('The video has no picture.');
      }
      final player = VideoPartsPlayer(
        widget.tool,
        VideoParts.single(path, info),
      );
      setState(() {
        _info = info;
        _player = player;
      });
      unawaited(player.open());
      final frames = await widget.tool.frames(path, [
        for (var i = 0; i < _frameCount; i++)
          info.duration * ((i + 0.5) / _frameCount),
      ], const Size(96, 128));
      if (mounted) setState(() => _frames = frames);
    } catch (error) {
      debugPrint('Cover could not be opened: $error');
      if (mounted && _info == null) setState(() => _failed = true);
    }
  }

  void _look(double part) {
    final last = _info!.duration - _tail;
    setState(() => _time = last * part.clamp(0.0, 1.0));
    unawaited(_player!.show(0, _time));
  }

  Future<void> _done() => _choose(() async {
    final size = videoExportSize(
      _info!.size,
      VideoExportQuality.high.shortSide,
    );
    final pictures = await widget.tool.frames(_path!, [_time], size);
    if (pictures.isEmpty || pictures.first.isEmpty) {
      throw StateError('No picture came back.');
    }
    return pictures.first;
  });

  Future<void> _fromGallery() => _choose(() async {
    final picture = await widget.pick();
    if (picture == null) return null;
    try {
      return await coverFromPicture(picture, _info!.size);
    } finally {
      picture.dispose();
    }
  });

  Future<void> _choose(Future<Uint8List?> Function() make) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final cover = await make();
      if (!mounted) return;
      if (cover != null) return Navigator.of(context).pop(cover);
      setState(() => _saving = false);
    } catch (error) {
      debugPrint('Cover could not be made: $error');
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              context.uiText('This picture could not be saved. Try another.'),
            ),
          ),
        );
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
          key: const Key('video-cover-close'),
          tooltip: context.uiText('Close'),
          onPressed: () => Navigator.of(context).pop(),
          icon: Icon(Icons.close_rounded, color: theme.tertiary, size: 24),
        ),
        title: Text(
          context.uiText('Cover'),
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
            ? Center(
                child: Text(
                  context.uiText('This video could not be opened'),
                  style: _small(theme),
                ),
              )
            : _info == null
            ? Center(child: CircularProgressIndicator(color: theme.primary))
            : _body(theme, _info!),
      ),
    );
  }

  TextStyle _small(FlutterFlowTheme theme) => theme.bodySmall.override(
    fontFamily: 'Poppins',
    color: kCreateHint,
    fontSize: 12.5,
    letterSpacing: 0.0,
    fontWeight: FontWeight.normal,
  );

  /// The small picture closest to the chosen moment.
  Uint8List? get _near => _frames.isEmpty
      ? null
      : _frames[(_time.inMicroseconds /
                _info!.duration.inMicroseconds *
                _frames.length)
            .floor()
            .clamp(0, _frames.length - 1)];

  Widget _body(FlutterFlowTheme theme, VideoInfo info) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Center(
            child: AspectRatio(
              aspectRatio: info.size.aspectRatio,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: ColoredBox(
                  color: kCreateSurface,
                  child: VideoPartsPicture(
                    player: _player!,
                    placeholder: _near == null
                        ? const SizedBox.expand()
                        : Image.memory(
                            _near!,
                            fit: BoxFit.cover,
                            gaplessPlayback: true,
                            errorBuilder: (_, __, ___) =>
                                const SizedBox.shrink(),
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        _strip(theme, info),
        const SizedBox(height: 10),
        Text(
          context.uiText('Choose the picture people see before the video.'),
          textAlign: TextAlign.center,
          style: _small(theme),
        ),
        const SizedBox(height: 8),
        TextButton.icon(
          key: const Key('video-cover-gallery'),
          onPressed: _saving ? null : _fromGallery,
          style: TextButton.styleFrom(
            foregroundColor: theme.tertiary,
            minimumSize: const Size.fromHeight(46),
          ),
          icon: const Icon(Icons.photo_library_outlined, size: 20),
          label: Text(context.uiText('Choose from gallery')),
        ),
        const SizedBox(height: 8),
        createPrimaryButton(
          context,
          label: context.uiText('Save'),
          onTap: _saving ? () {} : _done,
        ),
      ],
    ),
  );

  // Time runs left to right in every language.
  Widget _strip(FlutterFlowTheme theme, VideoInfo info) => Directionality(
    textDirection: TextDirection.ltr,
    child: SizedBox(
      height: 60,
      child: LayoutBuilder(
        builder: (context, box) {
          const marker = 40.0;
          final room = box.maxWidth - marker;
          final part =
              _time.inMicroseconds / (info.duration - _tail).inMicroseconds;
          void look(Offset at) => _look((at.dx - marker / 2) / room);
          return Semantics(
            slider: true,
            label: context.uiText('Cover'),
            value: '${(part * 100).round()}%',
            increasedValue: '${((part + 0.1).clamp(0, 1) * 100).round()}%',
            decreasedValue: '${((part - 0.1).clamp(0, 1) * 100).round()}%',
            onIncrease: () => _look(part + 0.1),
            onDecrease: () => _look(part - 0.1),
            child: GestureDetector(
              key: const Key('video-cover-strip'),
              behavior: HitTestBehavior.opaque,
              onTapDown: (details) => look(details.localPosition),
              onHorizontalDragUpdate: (details) => look(details.localPosition),
              child: Stack(
                children: [
                  Positioned.fill(
                    top: 3,
                    bottom: 3,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: ColoredBox(
                        color: kCreateSurface,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final frame in _frames)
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
                    left: room * part,
                    width: marker,
                    top: 0,
                    bottom: 0,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: theme.primary, width: 3),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );
}
