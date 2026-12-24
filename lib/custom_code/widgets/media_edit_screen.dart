import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:pro_image_editor/pro_image_editor.dart'
    hide LayerAnimation, AnimationPhase;

import '/backend/media/image_upload_preparation.dart' show kUploadImageMaxWidth;
import '/backend/media/media_color.dart';
import '/backend/media/media_drawing.dart';
import '/backend/media/media_picture.dart';
import '/backend/media/media_text.dart';
import '/backend/media/photo_details.dart';
import '/backend/media/video_cut.dart';
import '/backend/media/video_edit.dart';
import '/backend/media/video_parts.dart';
import '/backend/media/video_parts_player.dart';
import '/backend/media/video_preparation.dart';
import '/flutter_flow/app_localization.dart';
import '/flutter_flow/flutter_flow_theme.dart';
import 'create_ui.dart';
import 'editor_surroundings.dart';
import 'media_edit_tools.dart';
import 'media_text_screen.dart';
import 'video_trim_screen.dart';

/// Where the photo or video will be shown. The app's own buttons cover a part
/// of it there, which is marked while a text is being moved.
enum MediaPlace {
  post(EdgeInsets.all(0.04)),
  story(EdgeInsets.fromLTRB(0.04, 0.14, 0.04, 0.16));

  const MediaPlace(this.covered);

  /// As parts of the width and height.
  final EdgeInsets covered;
}

/// Lets the person crop a photo, change its colors and add texts. Returns the finished photo, the same
/// bytes when nothing was changed, and null when they close the screen.
Future<Uint8List?> editPhoto(
  BuildContext context,
  Uint8List bytes, {
  MediaPlace place = MediaPlace.post,
  PicturePicker pick = pickPicture,
  bool addPicture = false,
}) async {
  // A picture this phone cannot draw can still be uploaded as before.
  try {
    final codec = await ui.instantiateImageCodec(bytes, targetWidth: 32);
    (await codec.getNextFrame()).image.dispose();
    codec.dispose();
  } catch (error) {
    debugPrint('Photo cannot be edited: $error');
    return bytes;
  }
  if (!context.mounted) return null;
  return Navigator.of(context, rootNavigator: true).push<Uint8List>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => MediaEditScreen.photo(
        photo: bytes,
        place: place,
        pick: pick,
        addPicture: addPicture,
      ),
    ),
  );
}

/// The same for the chosen parts of a video. Returns what to change in it, and
/// null when they go back.
Future<VideoEdit?> editVideo(
  BuildContext context, {
  required VideoParts parts,
  required VideoTool tool,
  MediaPlace place = MediaPlace.post,
  PicturePicker pick = pickPicture,
}) => Navigator.of(context, rootNavigator: true).push<VideoEdit>(
  MaterialPageRoute(
    builder: (_) => MediaEditScreen.video(
      parts: parts,
      tool: tool,
      place: place,
      pick: pick,
    ),
  ),
);

/// The tool that is open instead of the usual buttons.
enum _Tool {
  none(''),
  crop('Crop'),
  filters('Filters'),
  adjust('Adjust'),
  draw('Draw');

  const _Tool(this.label);

  final String label;
}

class MediaEditScreen extends StatefulWidget {
  const MediaEditScreen.photo({
    super.key,
    required Uint8List this.photo,
    this.place = MediaPlace.post,
    this.pick = pickPicture,
    this.addPicture = false,
  }) : parts = null,
       tool = null;

  const MediaEditScreen.video({
    super.key,
    required VideoParts this.parts,
    required VideoTool this.tool,
    this.place = MediaPlace.post,
    this.pick = pickPicture,
  }) : photo = null,
       addPicture = false;

  /// Asks for a photo to lay on this one as soon as it opens.
  final bool addPicture;

  final Uint8List? photo;
  final VideoParts? parts;
  final VideoTool? tool;
  final MediaPlace place;
  final PicturePicker pick;

  @override
  State<MediaEditScreen> createState() => MediaEditScreenState();
}

class MediaEditScreenState extends State<MediaEditScreen>
    with SingleTickerProviderStateMixin {
  static const _frameCount = 8;

  final _editorKey = GlobalKey<ProImageEditorState>();
  final _boardKey = GlobalKey();
  ProImageEditorState? get _editor => _editorKey.currentState;

  bool _finishing = false;
  Object? _result;

  /// Kept until the end, because undo can bring them back.
  final _pictures = <ui.Image>[];
  bool _picking = false;

  // Video only.
  VideoPartsPlayer? _player;
  ProVideoController? _video;
  List<Uint8List> _frames = const [];
  late final Ticker _ticker = createTicker((_) => _showTime());

  final _position = ValueNotifier(Duration.zero);

  _Tool _tool = _Tool.none;

  /// The crop tool shows the same video. A browser can show it in one place
  /// only, so afterwards it has to be put back here.
  final _cropsClosed = ValueNotifier(0);

  // What the open color tool shows. Only Done puts it in the undo history.
  MediaFilter _filter = MediaFilter.original;
  double _strength = 1;
  Map<MediaAdjustment, double> _adjusted = const {};
  bool _comparing = false;

  // What the open drawing tool shows.
  List<PaintedModel> _strokes = const [];
  DrawingTool _pen = DrawingTool.pen;
  Color _ink = mediaTextColors[2];
  double _thickness = MediaDrawTools.usual;

  /// The text whose time is being changed, so that one drag is one undo step.
  String? _timedText;

  bool get _isVideo => widget.photo == null;
  VideoParts get _parts => widget.parts!;
  late final Duration _length = _parts.length;
  bool get _playing => _player?.playing ?? false;

  @override
  void initState() {
    super.initState();
    // Starts loading the fonts, so they are ready when a text is typed.
    for (final font in MediaFont.values) {
      font.style;
    }
    if (widget.addPicture) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => unawaited(_addPicture()),
      );
    }
    if (!_isVideo) return;
    final player = _player = VideoPartsPlayer(widget.tool!, _parts);
    _video = ProVideoController(
      videoPlayer: _videoPicture(player),
      initialResolution: _parts.size,
      videoDuration: _length,
      fileSize: 0,
    );
    player.addListener(_onPlayer);
    unawaited(_loadFrames());
    unawaited(player.open());
  }

  @override
  void dispose() {
    _ticker.dispose();
    _player?.dispose();
    _video?.dispose();
    _cropsClosed.dispose();
    _position.dispose();
    for (final picture in _pictures) {
      picture.dispose();
    }
    super.dispose();
  }

  /// The pictures at [times] of the finished video.
  Future<List<Uint8List>> _framesAt(List<Duration> times, Size size) async {
    // One question for each file is much faster than one for each picture.
    final wanted = <String, List<(int, Duration)>>{};
    for (final (i, time) in times.indexed) {
      final (:index, :source) = _parts.at(time);
      (wanted[_parts.list[index].path] ??= []).add((i, source));
    }
    final found = <int, Uint8List>{};
    for (final MapEntry(key: path, value: places) in wanted.entries) {
      final frames = await widget.tool!.frames(path, [
        for (final (_, source) in places) source,
      ], size);
      for (final (k, frame) in frames.take(places.length).indexed) {
        found[places[k].$1] = frame;
      }
    }
    return [for (final i in found.keys.toList()..sort()) found[i]!];
  }

  Future<void> _loadFrames() async {
    try {
      final frames = await _framesAt([
        for (var i = 0; i < _frameCount; i++)
          _length * ((i + 0.5) / _frameCount),
      ], const Size(96, 128));
      if (mounted) setState(() => _frames = frames);
    } catch (error) {
      debugPrint('Video frames failed: $error');
    }
  }

  void _onPlayer() {
    if (!mounted) return;
    if (_playing != _ticker.isActive) {
      _playing ? _ticker.start() : _ticker.stop();
    }
    _showTime();
    setState(() {});
  }

  /// The player reports its place only a few times a second. In between we
  /// count ourselves, or the animations would jump.
  void _showTime() {
    final now = _player!.position;
    _position.value = now;
    _video!.setPlayTime(_playing ? now : _stillTime(now));
  }

  /// While paused, texts are shown as they look after their animation.
  Duration _stillTime(Duration now) {
    final editor = _editor;
    if (editor == null) return now;
    final selected = editor.selectedLayer;
    if (selected != null) return settledTime(selected, now, _length);
    for (final layer in editor.activeLayers) {
      final start = layer.startTime ?? Duration.zero;
      final end = layer.endTime ?? _length;
      if (now >= start && now < end) return settledTime(layer, now, _length);
    }
    return now;
  }

  Future<void> _seek(Duration time) => _player!.seek(time);

  Future<void> _togglePlay() => _player!.toggle();

  Future<void> _pause() async => _player?.pause();

  // ---- Texts ----

  Size get _shown {
    final size = _editor?.sizesManager.decodedImageSize;
    return size == null || size.isEmpty ? const Size(320, 320) : size;
  }

  double get _textWidth => _shown.width * 0.86;

  Future<Uint8List?> _pictureNow() async {
    if (!_isVideo) return widget.photo;
    final size = _parts.size;
    final scale = (720 / size.longestSide).clamp(0.0, 1.0);
    final frames = await _framesAt([_position.value], size * scale);
    return frames.firstOrNull;
  }

  Future<TextLayer?> _newText() async {
    await _pause();
    if (!mounted) return null;
    final text = await typeMediaText(
      context,
      maxWidth: _textWidth,
      picture: _pictureNow,
    );
    if (text == null || text.text.trim().isEmpty) return null;
    return text.toLayer(maxWidth: _textWidth);
  }

  Future<TextLayer?> _changeText(TextLayer copy) async {
    await _pause();
    if (!mounted) return null;
    // Hidden while its new version is typed over it.
    final original = _editor?.activeLayers
        .where((layer) => layer.id == copy.id)
        .firstOrNull;
    final opacity = original?.opacity ?? 1;
    original?.opacity = 0;
    _redraw();
    final text = await typeMediaText(
      context,
      start: MediaText.of(copy),
      maxWidth: _textWidth,
      picture: _pictureNow,
    );
    original?.opacity = opacity;
    _redraw();
    return text?.toLayer(layer: copy, maxWidth: _textWidth);
  }

  Future<void> _addPicture() async {
    if (_picking) return;
    _picking = true;
    try {
      await _pause();
      final picture = await widget.pick();
      if (picture == null) return;
      final editor = _editor;
      if (!mounted || editor == null || _finishing) return picture.dispose();
      _pictures.add(picture);
      editor.addLayer(pictureLayer(picture, shown: _shown));
      _editorChanged();
    } catch (error) {
      debugPrint('Picture was not added: $error');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.uiText('This could not be added. Try again.')),
        ),
      );
    } finally {
      _picking = false;
    }
  }

  void _redraw() {
    final editor = _editor;
    // ignore: invalid_use_of_protected_member
    if (editor != null && editor.mounted) editor.setState(() {});
  }

  void _editorChanged() {
    // Also called while the editor is being built.
    scheduleMicrotask(() {
      if (!mounted) return;
      final selected = _editor?.selectedLayer?.id;
      if (selected != _timedText) _timedText = null;
      setState(() {});
      if (_isVideo && !_playing) _showTime();
    });
  }

  void _setTime(Layer layer, VideoCut time, Duration shown) {
    final editor = _editor!;
    final index = editor.activeLayers.indexWhere((l) => l.id == layer.id);
    if (index < 0) return;
    unawaited(_pause());
    editor.setLayerTimeline(
      index: index,
      startTime: time.start,
      endTime: time.end,
      skipUpdateHistory: _timedText == layer.id,
    );
    _timedText = layer.id;
    setState(() {});
    unawaited(_seek(shown));
  }

  Future<void> _setMotion(TextLayer layer, TextMotion motion) async {
    final editor = _editor!;
    final index = editor.activeLayers.indexWhere((l) => l.id == layer.id);
    if (index < 0) return;
    editor.setLayerTimeline(
      index: index,
      animations: motion.animations(layer.text),
    );
    setState(() {});
    // Show right away what it looks like.
    await _seek(layer.startTime ?? Duration.zero);
    if (mounted) await _player!.play();
  }

  // ---- Crop and colors ----

  CropRotateEditorState? get _crop => _editor?.cropRotateEditor.currentState;

  void _open(_Tool tool) {
    final editor = _editor;
    if (editor == null || _finishing || _tool != _Tool.none) return;
    editor.clearLayerSelection();
    final now = editor.stateManager;
    final filter = now.activeFilters.firstOrNull;
    setState(() {
      _tool = tool;
      _strokes = const [];
      _filter = MediaFilter.named(filter?.name);
      _strength = (filter?.meta['strength'] as num?)?.toDouble() ?? 1;
      _adjusted = {
        for (final item in now.activeTuneAdjustments)
          MediaAdjustment.values.byName(item.id): item.value,
      };
    });
    if (tool == _Tool.crop) editor.openCropRotateEditor();
    if (tool == _Tool.draw) unawaited(_pause());
  }

  List<FilterState> get _filterStates => [
    if (_filter != MediaFilter.original)
      FilterState(
        name: _filter.name,
        matrices: [fadeColors(_filter.colors, _strength)],
        meta: {'strength': _strength},
      ),
  ];

  List<TuneAdjustmentMatrix> get _adjustmentStates => [
    for (final MapEntry(:key, :value) in _adjusted.entries)
      if (value != 0)
        TuneAdjustmentMatrix(
          id: key.name,
          value: value,
          matrix: key.colors(value),
        ),
  ];

  /// Sharpness and dark edges, as they lie in the undo history.
  static (double, double) _detailsOf(List<TuneAdjustmentMatrix> items) {
    double of(MediaAdjustment one) =>
        items.where((item) => item.id == one.name).firstOrNull?.value ?? 0;
    return (of(MediaAdjustment.sharpness), of(MediaAdjustment.vignette));
  }

  (double, double) _drawnDetails = (0, 0);
  Future<void>? _drawing;

  /// Draws them into the photo that the editor shows. Slider moves that come
  /// meanwhile are skipped, except for the last one.
  Future<void> _showDetails() => _drawing ??= () async {
    // Without this it can end before it is remembered, and is then never
    // forgotten.
    await Future<void>.value();
    try {
      while (mounted && !_isVideo) {
        final editor = _editor;
        if (editor == null) return;
        final wanted = _detailsOf(editor.stateManager.activeTuneAdjustments);
        if (wanted == _drawnDetails) return;
        final photo = wanted == (0, 0)
            ? widget.photo!
            : await photoWithDetails(
                widget.photo!,
                sharpness: wanted.$1,
                vignette: wanted.$2,
              );
        if (!mounted || !editor.mounted) return;
        await editor.updateBackgroundImage(
          EditorImage(byteArray: photo),
          updateHistory: false,
        );
        _drawnDetails = wanted;
        _redraw();
      }
    } finally {
      _drawing = null;
    }
  }();

  void _updateDetails() => unawaited(
    _showDetails().catchError(
      (Object error) => debugPrint('Details were not drawn: $error'),
    ),
  );

  /// Shows the colors as they are set now.
  void _showColors() {
    _editor?.stateManager
      ?..activeFilters = _comparing ? [] : _filterStates
      ..activeTuneAdjustments = _comparing ? [] : _adjustmentStates;
    _redraw();
    _updateDetails();
    setState(() {});
  }

  void _compare(bool on) {
    if (_comparing == on) return;
    _comparing = on;
    _showColors();
  }

  void _cancelTool() {
    if (_tool == _Tool.crop) {
      _crop?.close();
      return;
    }
    _comparing = false;
    // Back to what the undo history says.
    _editor?.stateManager.updateActiveItems();
    _redraw();
    _updateDetails();
    setState(() => _tool = _Tool.none);
  }

  void _finishTool() {
    if (_tool == _Tool.crop) {
      final crop = _crop;
      if (crop == null) return;
      unawaited(crop.canUndo ? crop.done() : Future.sync(crop.close));
      return;
    }
    final editor = _editor!;
    if (_tool == _Tool.draw) {
      final board = _boardKey.currentContext!.size!;
      final drawing = drawingLayer(_strokes, board.center(Offset.zero));
      if (drawing != null) editor.addLayer(drawing);
      setState(() => _tool = _Tool.none);
      _editorChanged();
      return;
    }
    _comparing = false;
    editor.stateManager.updateActiveItems();
    final before = _colorsOf(editor);
    final detailsBefore = _detailsOf(
      editor.stateManager.activeTuneAdjustments,
    );
    final filters = _filterStates;
    final adjustments = _adjustmentStates;
    final after = combinedColors([
      for (final filter in filters) ...filter.matrices,
      for (final item in adjustments) item.matrix,
    ]);
    if (!listEquals(before, after) ||
        detailsBefore != _detailsOf(adjustments)) {
      editor.addHistory(filters: filters, tuneAdjustments: adjustments);
    }
    _redraw();
    _updateDetails();
    setState(() => _tool = _Tool.none);
  }

  ColorMatrix? _colorsOf(ProImageEditorState editor) => combinedColors([
    for (final filter in editor.stateManager.activeFilters) ...filter.matrices,
    for (final item in editor.stateManager.activeTuneAdjustments) item.matrix,
  ]);

  void _toolClosed(SubEditor tool) {
    if (tool != SubEditor.cropRotate || !mounted) return;
    _cropsClosed.value++;
    setState(() => _tool = _Tool.none);
  }

  bool get _changed {
    final editor = _editor;
    return editor != null &&
        (editor.activeLayers.isNotEmpty ||
            editor.stateManager.transformConfigs.isNotEmpty ||
            _colorsOf(editor) != null ||
            _detailsOf(editor.stateManager.activeTuneAdjustments) != (0, 0));
  }

  // ---- Leaving ----

  Future<void> _continue() async {
    final editor = _editor;
    if (editor == null || _finishing) return;
    if (!_changed) {
      return _leave(_isVideo ? const VideoEdit() : widget.photo);
    }
    setState(() => _finishing = true);
    await _pause();
    try {
      await _showDetails();
    } catch (error) {
      debugPrint('Details were not drawn: $error');
      return _notSaved();
    }
    if (mounted) editor.doneEditing();
  }

  Future<void> _onFinished(CompleteParameters done) async {
    if (!_isVideo) {
      _result = done.image;
      return;
    }
    final size = _parts.size;
    final shape = done.isTransformed
        ? VideoShape(
            video: size,
            crop: Rect.fromLTWH(
              done.cropX!.toDouble(),
              done.cropY!.toDouble(),
              done.cropWidth!.toDouble(),
              done.cropHeight!.toDouble(),
            ),
            turns: done.rotateTurns,
            mirrored: done.flipX,
            upsideDown: done.flipY,
          )
        : null;
    final layers = textsForVideo(
      done.capturedLayers,
      shown: _shown,
      canvas: shape?.size ?? size,
      length: _length,
    );
    // Without its texts the video must not go on.
    if (layers.isEmpty && done.layers.isNotEmpty) return;
    _result = VideoEdit(
      layers: layers,
      shape: shape,
      colors: _colorsOf(_editor!),
    );
  }

  void _onEditorClosed(EditorMode mode) {
    // The crop tool leaves closing its page to whoever listens here.
    if (mode == EditorMode.cropRotate) {
      final crop = _crop;
      if (crop != null) Navigator.of(crop.context).pop();
      return;
    }
    if (mode != EditorMode.main) return;
    final result = _result;
    final empty = result == null || (result is Uint8List && result.isEmpty);
    if (!empty) return _leave(result);
    _notSaved();
  }

  /// Never sends the photo or video without the changes that were made.
  void _notSaved() {
    if (!mounted) return;
    setState(() => _finishing = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(context.uiText('Your changes could not be saved.')),
      ),
    );
  }

  void _leave([Object? result]) {
    if (!mounted) return;
    if (_isVideo) {
      Navigator.of(context).pop(result as VideoEdit?);
    } else {
      Navigator.of(context).pop(result as Uint8List?);
    }
  }

  Future<void> _close() async {
    if (_finishing) return;
    if (_tool != _Tool.none) return _cancelTool();
    if (!_changed) return _leave();
    await _pause();
    if (!mounted) return;
    final leave = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: const Color(0xFF141414),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: _leaveSheet,
    );
    if (leave ?? false) _leave();
  }

  Widget _leaveSheet(BuildContext context) {
    final theme = FlutterFlowTheme.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: kCreateHint,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 20),
            Text(
              context.uiText('Leave without your changes?'),
              textAlign: TextAlign.center,
              style: _style(theme, size: 17, weight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              context.uiText('Everything you changed here will be lost.'),
              textAlign: TextAlign.center,
              style: _style(theme, color: kCreateHint),
            ),
            const SizedBox(height: 20),
            createPrimaryButton(
              context,
              label: context.uiText('Keep editing'),
              onTap: () => Navigator.of(context).pop(false),
            ),
            const SizedBox(height: 6),
            TextButton(
              key: const Key('media-edit-leave'),
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(
                context.uiText('Leave'),
                style: _style(theme, size: 14.5, color: theme.error),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---- Look ----

  TextStyle _style(
    FlutterFlowTheme theme, {
    double size = 12.5,
    Color? color,
    FontWeight weight = FontWeight.normal,
  }) => theme.bodySmall.override(
    fontFamily: 'Poppins',
    color: color ?? theme.tertiary,
    fontSize: size,
    letterSpacing: 0,
    fontWeight: weight,
  );

  @override
  Widget build(BuildContext context) {
    final theme = FlutterFlowTheme.of(context);
    final editor = _editor;
    final selected = editor?.selectedLayer;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) unawaited(_close());
      },
      child: Scaffold(
        backgroundColor: theme.primaryBackground,
        resizeToAvoidBottomInset: false,
        appBar: AppBar(
          backgroundColor: theme.secondary,
          automaticallyImplyLeading: false,
          centerTitle: true,
          leading: IconButton(
            key: const Key('media-edit-close'),
            tooltip: context.uiText(
              _tool != _Tool.none
                  ? 'Cancel'
                  : _isVideo
                  ? 'Back'
                  : 'Close',
            ),
            onPressed: _close,
            icon: Icon(
              _isVideo && _tool == _Tool.none
                  ? Icons.arrow_back_rounded
                  : Icons.close_rounded,
              color: theme.tertiary,
              size: 24,
            ),
          ),
          title: Text(
            context.uiText(
              _tool != _Tool.none
                  ? _tool.label
                  : _isVideo
                  ? 'Edit video'
                  : 'Edit photo',
            ),
            style: theme.titleMedium.override(
              fontFamily: 'Poppins',
              fontSize: 17,
              letterSpacing: 0,
              fontWeight: FontWeight.w600,
            ),
          ),
          actions: [
            if (_tool != _Tool.none)
              TextButton(
                key: const Key('media-edit-tool-done'),
                onPressed: _finishTool,
                child: Text(
                  context.uiText('Done'),
                  style: _style(
                    theme,
                    size: 15,
                    color: theme.primary,
                    weight: FontWeight.w600,
                  ),
                ),
              )
            else ...[
              _step(
                theme,
                'Undo',
                Icons.undo_rounded,
                (editor?.canUndo ?? false) ? editor!.undoAction : null,
              ),
              _step(
                theme,
                'Redo',
                Icons.redo_rounded,
                (editor?.canRedo ?? false) ? editor!.redoAction : null,
              ),
            ],
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Stack(
                    children: [
                      Positioned.fill(child: _held(_canvas())),
                      if (_tool == _Tool.draw)
                        Positioned.fill(
                          key: _boardKey,
                          child: DrawingBoard(
                            picture: _shown,
                            strokes: _strokes,
                            tool: _pen,
                            color: _ink,
                            width: _thickness,
                            onStroke: (stroke) => setState(
                              () => _strokes = [..._strokes, stroke],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              // Always the same height, or the picture would jump.
              if (_tool != _Tool.none)
                SizedBox(
                  height: (_isVideo ? 214 : 84) + 78,
                  child: _openTool(theme),
                )
              else ...[
                SizedBox(
                  height: _isVideo ? 214 : 84,
                  child:
                      selected is TextLayer ||
                          selected is PaintLayer ||
                          selected is WidgetLayer
                      ? _layerTools(theme, selected!)
                      : _tools(theme),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: createPrimaryButton(
                    context,
                    label: context.uiText('Continue'),
                    loading: _finishing,
                    onTap: _finishing ? null : _continue,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// While colors are changed, holding the picture shows it without them.
  Widget _held(Widget canvas) {
    final colors = _tool == _Tool.filters || _tool == _Tool.adjust;
    return Listener(
      key: const Key('media-edit-picture'),
      behavior: colors ? HitTestBehavior.opaque : HitTestBehavior.deferToChild,
      onPointerDown: (_) {
        if (colors) _compare(true);
      },
      onPointerUp: (_) => _compare(false),
      onPointerCancel: (_) => _compare(false),
      child: IgnorePointer(ignoring: _finishing || colors, child: canvas),
    );
  }

  Widget _openTool(FlutterFlowTheme theme) => Column(
    children: [
      Expanded(
        child: switch (_tool) {
          _Tool.crop => MediaCropTools(
            crop: _crop,
            // The phone's video tool cannot turn by less than a quarter.
            canStraighten: !_isVideo,
            onChanged: _editorChanged,
          ),
          _Tool.filters => MediaFilterTools(
            picture: _isVideo ? _frames.firstOrNull : widget.photo,
            filter: _filter,
            strength: _strength,
            onFilter: (value) {
              _filter = value;
              _strength = 1;
              _showColors();
            },
            onStrength: (value) {
              _strength = value;
              _showColors();
            },
          ),
          _Tool.draw => MediaDrawTools(
            tool: _pen,
            color: _ink,
            width: _thickness,
            onTool: (value) => setState(() => _pen = value),
            onColor: (value) => setState(() => _ink = value),
            onWidth: (value) => setState(() => _thickness = value),
            onUndo: _strokes.isEmpty
                ? null
                : () => setState(
                    () => _strokes = _strokes.sublist(0, _strokes.length - 1),
                  ),
          ),
          _ => MediaAdjustTools(
            colorsOnly: _isVideo,
            values: _adjusted,
            onChanged: (values) {
              _adjusted = values;
              _showColors();
            },
          ),
        },
      ),
      if (_isVideo)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: _timeRow(theme, _plainStrip()),
        ),
    ],
  );

  Widget _step(
    FlutterFlowTheme theme,
    String label,
    IconData icon,
    VoidCallback? onTap,
  ) => IconButton(
    key: Key('media-edit-${label.toLowerCase()}'),
    tooltip: context.uiText(label),
    onPressed: onTap == null
        ? null
        : () {
            onTap();
            _editorChanged();
          },
    icon: Icon(
      icon,
      size: 22,
      color: onTap == null
          ? theme.tertiary.withValues(alpha: 0.3)
          : theme.tertiary,
    ),
  );

  late final _callbacks = ProImageEditorCallbacks(
    onCompleteWithParameters: _onFinished,
    onCloseEditor: _onEditorClosed,
    videoEditorCallbacks: VideoEditorCallbacks(),
    cropRotateEditorCallbacks: CropRotateEditorCallbacks(
      onAfterViewInit: _editorChanged,
      onUpdateUI: _editorChanged,
    ),
    mainEditorCallbacks: MainEditorCallbacks(
      onCreateTextLayer: _newText,
      onEditTextLayer: _changeText,
      onUpdateUI: _editorChanged,
      onImageDecoded: _editorChanged,
      onEndCloseSubEditor: _toolClosed,
      onSelectedLayerChanged: (_) => _editorChanged(),
      onStateHistoryChange: (_, __) {
        _editorChanged();
        if (_tool == _Tool.none) _updateDetails();
      },
    ),
  );

  late final _green = FlutterFlowTheme.of(context).primary;

  late final _configs = ProImageEditorConfigs(
    mainEditor: MainEditorConfigs(
      tools: const [SubEditorMode.text, SubEditorMode.cropRotate],
      captureImageOnDone: !_isVideo,
      captureLayersOnDone: _isVideo,
      enableZoom: false,
      style: MainEditorStyle(
        background: FlutterFlowTheme.of(context).primaryBackground,
      ),
      widgets: MainEditorWidgets(
        appBar: (_, __) => null,
        bottomBar: (_, __, ___) => null,
        // Our own screen asks before leaving.
        closeWarningDialog: (_) async => false,
        removeLayerArea: _trash,
        bodyItems: (editor, stream) => [
          ReactiveWidget(
            stream: stream,
            builder: (_) => _CoveredArea(
              shown: editor.isLayerBeingTransformed,
              picture: _shown,
              covered: widget.place.covered,
            ),
          ),
        ],
      ),
    ),
    textEditor: const TextEditorConfigs(
      style: mediaTextStyle,
      initFontSize: mediaTextSize,
      minScale: 0.3,
      maxScale: 8,
    ),
    paintEditor: PaintEditorConfigs(
      enableEdit: false,
      customPathBuilders: drawingBuilders,
    ),
    cropRotateEditor: CropRotateEditorConfigs(
      enableKeepAspectRatioOnRotate: true,
      style: CropRotateEditorStyle(
        background: FlutterFlowTheme.of(context).primaryBackground,
        cropCornerColor: _green,
        cropCornerLength: 26,
        cropCornerThickness: 4,
        helperLineColor: Colors.white70,
      ),
      widgets: CropRotateEditorWidgets(
        appBar: (_, __) => null,
        bottomBar: (_, __) => null,
      ),
    ),
    layerInteraction: LayerInteractionConfigs(
      selectable: LayerInteractionSelectable.enabled,
      enableLongPressMultiSelection: false,
      enableKeyboardMultiSelection: false,
      enableLayerDragSelection: false,
      widgets: LayerInteractionWidgets(
        editButton: (_, __, ___) => null,
        removeButton: (_, __, ___) => null,
        rotateScaleButton: (_, __, ___, ____) => null,
        children: const [],
      ),
      style: LayerInteractionStyle(
        borderColor: _green,
        strokeWidth: 1.5,
        overlayPadding: const EdgeInsets.all(10),
      ),
    ),
    helperLines: HelperLineConfigs(
      style: HelperLineStyle(
        horizontalColor: _green,
        verticalColor: _green,
        rotateColor: _green,
        layerAlignColor: _green,
      ),
    ),
    imageGeneration: ImageGenerationConfigs(
      jpegQuality: 95,
      // The video is shown small here; its texts need as many pixels as they
      // get in the finished video to stay sharp.
      layerCapturePixelRatio: _isVideo
          ? (_, __, ratio) => max(ratio, 1080 / _shown.shortestSide)
          : null,
      // The upload makes it this wide anyway.
      maxOutputSize: const Size(kUploadImageMaxWidth * 1.0, 2560),
    ),
    dialogConfigs: DialogConfigs(
      // Our Continue button shows that it is working.
      widgets: DialogWidgets(loadingDialog: (_, __) => const SizedBox.shrink()),
    ),
    videoEditor: const VideoEditorConfigs(
      showControls: false,
      enableTrimBar: false,
    ),
  );

  Widget _canvas() => MediaQuery.removePadding(
    context: context,
    removeTop: true,
    removeBottom: true,
    child: EditorSurroundings(
      // The crop tool opens as a page. Here it stays inside the picture, so
      // our own buttons remain around it.
      child: Navigator(
        onGenerateRoute: (_) => PageRouteBuilder<void>(
          pageBuilder: (_, __, ___) => _isVideo
              ? ProImageEditor.video(
                  _video!,
                  key: _editorKey,
                  callbacks: _callbacks,
                  configs: _configs,
                )
              : ProImageEditor.memory(
                  widget.photo!,
                  key: _editorKey,
                  callbacks: _callbacks,
                  configs: _configs,
                ),
        ),
      ),
    ),
  );

  Widget _videoPicture(VideoPartsPlayer player) => ValueListenableBuilder(
    valueListenable: _cropsClosed,
    builder: (_, closed, __) => VideoPartsPicture(
      key: ValueKey(closed),
      player: player,
      placeholder: const ColoredBox(
        color: kCreateSurface,
        child: SizedBox.expand(),
      ),
    ),
  );

  Widget _trash(
    GlobalKey key,
    ProImageEditorState editor,
    Stream<void> stream,
    bool moving,
  ) => Positioned(
    left: 0,
    right: 0,
    bottom: 16,
    child: Center(
      child: StreamBuilder(
        stream: stream,
        builder: (context, _) {
          final over = editor.layerInteractionManager.hoverRemoveBtn;
          return AnimatedOpacity(
            opacity: moving ? 1 : 0,
            duration: const Duration(milliseconds: 160),
            child: AnimatedScale(
              scale: over ? 1.2 : 1,
              duration: const Duration(milliseconds: 120),
              child: Container(
                key: key,
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: over
                      ? FlutterFlowTheme.of(this.context).error
                      : Colors.black.withValues(alpha: 0.55),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.delete_outline_rounded,
                  color: Colors.white,
                  size: 26,
                ),
              ),
            ),
          );
        },
      ),
    ),
  );

  /// Nothing chosen.
  Widget _tools(FlutterFlowTheme theme) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _button(
              theme,
              'Text',
              Icons.title_rounded,
              () => _editor?.openTextEditor(),
            ),
            _button(
              theme,
              'Photo',
              Icons.add_photo_alternate_outlined,
              () => unawaited(_addPicture()),
            ),
            _button(
              theme,
              'Crop',
              Icons.crop_rotate_rounded,
              () => _open(_Tool.crop),
            ),
            _button(
              theme,
              'Draw',
              Icons.draw_outlined,
              () => _open(_Tool.draw),
            ),
            _button(
              theme,
              'Filters',
              Icons.auto_awesome_outlined,
              () => _open(_Tool.filters),
            ),
            _button(
              theme,
              'Adjust',
              Icons.tune_rounded,
              () => _open(_Tool.adjust),
            ),
          ],
        ),
        if (_isVideo) ...[
          const SizedBox(height: 14),
          _timeRow(theme, _plainStrip()),
          const SizedBox(height: 12),
          Text(
            context.uiText('Tap anything you added to choose when it shows.'),
            textAlign: TextAlign.center,
            style: _style(theme, color: kCreateHint),
          ),
        ],
      ],
    ),
  );

  /// One text, photo or drawing chosen.
  Widget _layerTools(FlutterFlowTheme theme, Layer layer) {
    final editor = _editor!;
    final time = VideoCut(
      total: _isVideo ? _length : const Duration(seconds: 1),
      start: layer.startTime ?? Duration.zero,
      end: layer.endTime ?? (_isVideo ? _length : const Duration(seconds: 1)),
    );
    final motion = layer is TextLayer ? TextMotion.of(layer) : null;
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (layer is TextLayer)
              _button(
                theme,
                'Edit',
                Icons.edit_outlined,
                () => editor.editTextLayer(layer),
              ),
            _button(theme, 'Copy', Icons.copy_rounded, () => _copy(layer)),
            if (editor.activeLayers.length > 1)
              _button(theme, 'To front', Icons.flip_to_front_rounded, () {
                editor.moveLayerToFront(layer);
                _editorChanged();
              }),
            _button(theme, 'Delete', Icons.delete_outline_rounded, () {
              editor
                ..clearLayerSelection()
                ..removeLayer(layer);
              _editorChanged();
            }),
          ],
        ),
        if (_isVideo) ...[
          const SizedBox(height: 4),
          Text(
            context.uiText('Shows from {0} to {1}', [
              videoTime(time.start),
              videoTime(time.end),
            ]),
            key: const Key('media-text-time'),
            style: _style(theme),
          ),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _timeRow(
              theme,
              ValueListenableBuilder(
                valueListenable: _position,
                builder: (_, position, __) => VideoTrimStrip(
                  cut: time,
                  frames: _frames,
                  position: position,
                  onStart: (value) {
                    final next = time.withStart(value);
                    _setTime(layer, next, next.start);
                  },
                  onEnd: (value) {
                    final next = time.withEnd(value);
                    _setTime(layer, next, next.end);
                  },
                  onMove: (value) {
                    final next = time.movedTo(value);
                    _setTime(layer, next, next.start);
                  },
                ),
              ),
            ),
          ),
          if (layer is TextLayer) ...[
            const SizedBox(height: 8),
            SizedBox(
              height: 40,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: TextMotion.values.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final value = TextMotion.values[index];
                  return createChip(
                    context,
                    label: context.uiText(value.label),
                    selected: value == motion,
                    onTap: () => unawaited(_setMotion(layer, value)),
                  );
                },
              ),
            ),
          ],
        ],
      ],
    );
  }

  void _copy(Layer layer) {
    final editor = _editor!;
    if (layer is PaintLayer) {
      editor
        ..clearLayerSelection()
        ..addLayer(copyDrawing(layer));
      return _editorChanged();
    }
    if (layer is WidgetLayer) {
      editor
        ..clearLayerSelection()
        ..addLayer(copyPicture(layer));
      return _editorChanged();
    }
    if (layer is! TextLayer) return;
    final copy = MediaText.of(layer).toLayer(maxWidth: _textWidth)
      ..maxTextWidth = layer.maxTextWidth
      ..offset = layer.offset + const Offset(24, 24)
      ..scale = layer.scale
      ..rotation = layer.rotation
      ..startTime = layer.startTime
      ..endTime = layer.endTime
      ..animations = [...layer.animations];
    editor
      ..clearLayerSelection()
      ..addLayer(copy);
    _editorChanged();
  }

  Widget _button(
    FlutterFlowTheme theme,
    String label,
    IconData icon,
    VoidCallback onTap,
  ) => Flexible(
    child: createToolButton(
      context,
      label: label,
      icon: icon,
      onTap: _finishing ? null : onTap,
    ),
  );

  Widget _timeRow(FlutterFlowTheme theme, Widget strip) => Row(
    children: [
      Semantics(
        button: true,
        label: context.uiText(_playing ? 'Pause' : 'Play'),
        child: InkWell(
          key: const Key('media-edit-play'),
          customBorder: const CircleBorder(),
          onTap: _togglePlay,
          child: Container(
            width: 44,
            height: 44,
            decoration: const BoxDecoration(
              color: kCreateSurfaceAlt,
              shape: BoxShape.circle,
            ),
            child: Icon(
              _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
              color: theme.tertiary,
              size: 26,
            ),
          ),
        ),
      ),
      const SizedBox(width: 10),
      Expanded(child: strip),
    ],
  );

  /// The video as small pictures. Touching it moves to that moment.
  Widget _plainStrip() => SizedBox(
    height: 60,
    child: LayoutBuilder(
      builder: (context, box) {
        void go(double x) {
          unawaited(_pause());
          unawaited(_seek(_length * (x / box.maxWidth).clamp(0.0, 1.0)));
        }

        return GestureDetector(
          key: const Key('media-edit-strip'),
          onTapDown: (details) => go(details.localPosition.dx),
          onHorizontalDragUpdate: (details) => go(details.localPosition.dx),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(
                  color: kCreateSurface,
                  child: Row(
                    // Time runs left to right in every language.
                    textDirection: TextDirection.ltr,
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
                ValueListenableBuilder(
                  valueListenable: _position,
                  builder: (_, position, __) => CustomPaint(
                    painter: _PlayLine(
                      position.inMicroseconds / _length.inMicroseconds,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

class _PlayLine extends CustomPainter {
  const _PlayLine(this.part);

  final double part;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawRect(
    Rect.fromLTWH(part * (size.width - 2), 0, 2, size.height),
    Paint()..color = Colors.white,
  );

  @override
  bool shouldRepaint(_PlayLine old) => old.part != part;
}

/// Shades the edges that the app's own buttons will cover.
class _CoveredArea extends StatelessWidget {
  const _CoveredArea({
    required this.shown,
    required this.picture,
    required this.covered,
  });

  final bool shown;
  final Size picture;
  final EdgeInsets covered;

  @override
  Widget build(BuildContext context) => Positioned.fill(
    child: IgnorePointer(
      child: AnimatedOpacity(
        opacity: shown ? 1 : 0,
        duration: const Duration(milliseconds: 160),
        child: Center(
          child: SizedBox.fromSize(
            size: picture,
            child: DecoratedBox(
              key: const Key('media-covered-area'),
              decoration: BoxDecoration(
                border: Border(
                  left: _side(covered.left * picture.width),
                  right: _side(covered.right * picture.width),
                  top: _side(covered.top * picture.height),
                  bottom: _side(covered.bottom * picture.height),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  BorderSide _side(double width) =>
      BorderSide(color: Colors.black.withValues(alpha: 0.35), width: width);
}
