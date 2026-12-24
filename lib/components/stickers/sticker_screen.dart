import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '/backend/supabase/repositories/sticker_repository.dart';
import '/components/post_media_frame/post_media_frame.dart'
    show mediaAspectRatio;
import '/custom_code/widgets/create_ui.dart';
import '/custom_code/widgets/media_edit_screen.dart' show MediaPlace;
import '/flutter_flow/app_localization.dart';
import '/flutter_flow/flutter_flow_theme.dart';
import 'sticker_choice.dart';
import 'sticker_layer.dart';

/// A photo, or a picture of a video, on which stickers are placed.
class StickerPicture {
  const StickerPicture({
    this.image,
    this.ratio,
    this.isVideo = false,
    this.canAddPhoto = false,
  });

  final ImageProvider? image;

  /// Until, or instead of, what [image] says.
  final double? ratio;
  final bool isVideo;

  /// A photo can lie on this one.
  final bool canAddPhoto;
}

/// Lets the person put stickers on the photos and videos of one post or
/// story. Returns all of them, and null when they go back.
Future<List<MediaSticker>?> placeStickers(
  BuildContext context, {
  required List<StickerPicture> pictures,
  List<MediaSticker> stickers = const [],
  MediaPlace place = MediaPlace.post,
  Future<StickerPicture?> Function(BuildContext context, int page)? addPhoto,
  StickerSource source = const StickerSource(),
}) => Navigator.of(context, rootNavigator: true).push<List<MediaSticker>>(
  MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => StickerScreen(
      pictures: pictures,
      stickers: stickers,
      place: place,
      addPhoto: addPhoto,
      source: source,
    ),
  ),
);

class StickerScreen extends StatefulWidget {
  const StickerScreen({
    super.key,
    required this.pictures,
    this.stickers = const [],
    this.place = MediaPlace.post,
    this.addPhoto,
    this.source = const StickerSource(),
  });

  final List<StickerPicture> pictures;
  final List<MediaSticker> stickers;
  final MediaPlace place;
  final Future<StickerPicture?> Function(BuildContext context, int page)?
  addPhoto;
  final StickerSource source;

  /// The server accepts no more.
  static const most = 20;

  @override
  State<StickerScreen> createState() => _StickerScreenState();
}

class _StickerScreenState extends State<StickerScreen> {
  late final _pictures = [...widget.pictures];
  late var _stickers = [
    for (final sticker in widget.stickers)
      if (sticker.position < _pictures.length) sticker,
  ];
  late final _ratios = [for (final picture in _pictures) picture.ratio];
  final _cards = <String, GlobalKey>{};
  ImageStream? _stream;
  ImageStreamListener? _listener;
  int _page = 0;
  String? _chosen;

  /// The sticker under the first finger.
  String? _touched;
  MediaSticker? _start;
  Offset _startFocal = Offset.zero;
  Offset _startCenter = Offset.zero;
  Size _stage = Size.zero;
  bool _changed = false;
  bool _choosing = false;

  bool get _story => widget.place == MediaPlace.story;
  BoxFit get _fit => _story ? BoxFit.cover : BoxFit.contain;
  EdgeInsets get _insets {
    if (!_story) {
      return _pictures[_page].isVideo ? kVideoStickerInsets : EdgeInsets.zero;
    }
    final covered = widget.place.covered;
    return EdgeInsets.fromLTRB(
      covered.left * _stage.width,
      covered.top * _stage.height,
      covered.right * _stage.width,
      covered.bottom * _stage.height,
    );
  }

  MediaSticker? _find(String? id) =>
      _stickers.where((sticker) => sticker.id == id).firstOrNull;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // They came here to add one.
      if (mounted && _stickers.isEmpty && !_story) unawaited(_add());
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _measure();
  }

  @override
  void dispose() {
    _stopMeasuring();
    super.dispose();
  }

  void _stopMeasuring() {
    if (_listener case final listener?) _stream?.removeListener(listener);
    _stream = null;
    _listener = null;
  }

  void _measure() {
    _stopMeasuring();
    final page = _page, image = _pictures[page].image;
    if (image == null) return;
    final stream = image.resolve(createLocalImageConfiguration(context));
    final listener = ImageStreamListener((info, _) {
      final ratio = mediaAspectRatio(info.image.width, info.image.height);
      info.dispose();
      if (mounted && _ratios[page] != ratio) {
        setState(() => _ratios[page] = ratio);
      }
    }, onError: (_, __) {});
    _stream = stream;
    _listener = listener;
    stream.addListener(listener);
  }

  void _replace(MediaSticker sticker) => setState(() {
    _changed = true;
    _stickers = [
      for (final old in _stickers) old.id == sticker.id ? sticker : old,
    ];
  });

  Future<void> _add() async {
    if (_choosing) return;
    if (_stickers.length >= StickerScreen.most) {
      return _say('You can add up to 20 stickers.');
    }
    _choosing = true;
    final page = _page;
    var photo = false;
    try {
      final sticker = await chooseSticker(
        context,
        source: widget.source,
        story: _story,
        onPhoto: widget.addPhoto != null && _pictures[page].canAddPhoto
            ? () => photo = true
            : null,
      );
      if (!mounted) return;
      if (photo) {
        final picture = await widget.addPhoto!(context, page);
        if (picture == null || !mounted) return;
        setState(() => _pictures[page] = picture);
        return _measure();
      }
      if (sticker == null) return;
      final here = _stickers.where((other) => other.position == page).length;
      final media = mediaRect(_stage, _ratios[page], _fit);
      setState(() {
        _changed = true;
        _stickers = [
          ..._stickers,
          sticker.copyWith(
            position: page,
            // Not exactly on top of the one before.
            y: (0.62 - here * 0.12).clamp(0.2, 0.8),
            // Readable, also on a wide photo that a story shows only a part of.
            width:
                (_stage.width *
                        switch (sticker.kind) {
                          // One row, that would look empty as large as a card.
                          StickerKind.location || StickerKind.mention => 0.58,
                          _ => 0.72,
                        } /
                        math.max(1, media.width))
                    .clamp(0.06, 0.96),
          ),
        ];
        _chosen = sticker.id;
      });
    } finally {
      _choosing = false;
    }
  }

  void _say(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(context.uiText(text))));

  Future<void> _edit(MediaSticker sticker) async {
    final repository = StickerRepository.instance;
    if (sticker.kind == StickerKind.poll) {
      if ((repository.resultOf(sticker.id)?.total ?? 0) > 0) {
        return _say('People have already voted, so the poll stays as it is.');
      }
    } else if ((repository.numbersOf(sticker.id)?.total ?? 0) > 0) {
      return _say('People have already answered, so this stays as it is.');
    }
    final edited = switch (sticker.kind) {
      StickerKind.poll => await writePoll(context, poll: sticker),
      StickerKind.countdown => await writeCountdown(context, sticker: sticker),
      _ => await writeQuestion(context, sticker.kind, sticker: sticker),
    };
    if (edited != null && mounted) _replace(edited);
  }

  Size _cardSize(MediaSticker sticker) {
    final box = _cards[sticker.id]?.currentContext?.findRenderObject();
    final card = box is RenderBox && box.hasSize
        ? box.size
        : const Size(260, 160);
    final width = sticker.width * mediaRect(_stage, _ratios[_page], _fit).width;
    return card * (width / card.width);
  }

  void _onScaleStart(ScaleStartDetails details) {
    final sticker = _find(_touched) ?? _find(_chosen);
    if (sticker == null || sticker.position != _page) return;
    setState(() => _chosen = sticker.id);
    _start = sticker;
    _startFocal = details.localFocalPoint;
    _startCenter = stickerCenter(
      sticker,
      _cardSize(sticker),
      mediaRect(_stage, _ratios[_page], _fit),
      _insets.deflateRect(Offset.zero & _stage),
    );
  }

  void _onScaleUpdate(ScaleUpdateDetails details) {
    final start = _start;
    if (start == null) return;
    final media = mediaRect(_stage, _ratios[_page], _fit);
    var rotation = details.pointerCount > 1
        ? start.rotation + details.rotation
        : start.rotation;
    rotation = math.atan2(math.sin(rotation), math.cos(rotation));
    // Straight is what most people want.
    if (rotation.abs() < 0.06) rotation = 0;
    final least = _stage.width * 0.35 / media.width;
    final largest = _stage.width * 0.94 / media.width;
    final sized = start.copyWith(
      width: (start.width * details.scale).clamp(
        math.min(least, largest),
        largest,
      ),
      rotation: rotation,
    );
    final center = _startCenter + details.localFocalPoint - _startFocal;
    final moved = sized.copyWith(
      x: ((center.dx - media.left) / media.width).clamp(0.0, 1.0),
      y: ((center.dy - media.top) / media.height).clamp(0.0, 1.0),
    );
    // Kept where it is shown, so that the way back starts at once.
    final shown = stickerCenter(
      moved,
      _cardSize(moved),
      media,
      _insets.deflateRect(Offset.zero & _stage),
    );
    _replace(
      moved.copyWith(
        x: ((shown.dx - media.left) / media.width).clamp(0.0, 1.0),
        y: ((shown.dy - media.top) / media.height).clamp(0.0, 1.0),
      ),
    );
  }

  Future<void> _close() async {
    if (!_changed && !_story) return Navigator.of(context).pop();
    final leave = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => StickerSheet(
        title: _story
            ? 'Leave without sharing your story?'
            : 'Leave without your changes?',
        child: Column(
          children: [
            createPrimaryButton(
              context,
              label: context.uiText('Keep editing'),
              onTap: () => Navigator.pop(context, false),
            ),
            const SizedBox(height: 8),
            TextButton(
              key: const Key('stickers-leave'),
              onPressed: () => Navigator.pop(context, true),
              child: Text(
                context.uiText('Leave'),
                style: stickerText(
                  context,
                  14.5,
                ).copyWith(color: FlutterFlowTheme.of(context).error),
              ),
            ),
          ],
        ),
      ),
    );
    if ((leave ?? false) && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = FlutterFlowTheme.of(context);
    final chosen = _find(_chosen);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) unawaited(_close());
      },
      child: Scaffold(
        backgroundColor: theme.primaryBackground,
        appBar: AppBar(
          backgroundColor: theme.secondary,
          automaticallyImplyLeading: false,
          centerTitle: true,
          leading: IconButton(
            key: const Key('stickers-close'),
            tooltip: context.uiText('Close'),
            onPressed: _close,
            icon: Icon(Icons.close_rounded, color: theme.tertiary, size: 24),
          ),
          title: Text(
            context.uiText(_story ? 'Your story' : 'Stickers'),
            style: stickerText(context, 17, weight: FontWeight.w600),
          ),
        ),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                  child: Center(child: _picture()),
                ),
              ),
              if (_pictures.length > 1) _strip(theme),
              SizedBox(
                height: 74,
                child: chosen == null || chosen.position != _page
                    ? Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          createToolButton(
                            context,
                            label: 'Add a sticker',
                            toolKey: 'add-sticker',
                            icon: Icons.add_reaction_outlined,
                            onTap: _add,
                          ),
                        ],
                      )
                    : _tools(chosen),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: KeyedSubtree(
                  key: const Key('stickers-done'),
                  child: createPrimaryButton(
                    context,
                    label: context.uiText(_story ? 'Share to story' : 'Done'),
                    onTap: () => Navigator.of(context).pop(_stickers),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tools(MediaSticker chosen) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      createToolButton(
        context,
        label: 'Add a sticker',
        toolKey: 'add-sticker',
        icon: Icons.add_reaction_outlined,
        onTap: _add,
      ),
      if (chosen.kind.asks)
        createToolButton(
          context,
          label: 'Edit',
          icon: Icons.edit_outlined,
          onTap: () => _edit(chosen),
        ),
      createToolButton(
        context,
        label: 'To front',
        icon: Icons.flip_to_front_rounded,
        onTap: _stickers.last.id == chosen.id
            ? null
            : () => setState(() {
                _changed = true;
                _stickers = [
                  for (final other in _stickers)
                    if (other.id != chosen.id) other,
                  chosen,
                ];
              }),
      ),
      createToolButton(
        context,
        label: 'Delete',
        icon: Icons.delete_outline_rounded,
        onTap: () => setState(() {
          _changed = true;
          _chosen = null;
          _stickers = [
            for (final other in _stickers)
              if (other.id != chosen.id) other,
          ];
        }),
      ),
    ],
  );

  Widget _picture() {
    final picture = _pictures[_page];
    final screen = MediaQuery.sizeOf(context);
    // A story fills the whole phone.
    final ratio = _story
        ? screen.width / screen.height
        : _ratios[_page] ?? 4 / 5;
    return AspectRatio(
      aspectRatio: ratio,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: LayoutBuilder(
          builder: (context, box) {
            _stage = box.biggest;
            return GestureDetector(
              key: const Key('sticker-stage'),
              behavior: HitTestBehavior.opaque,
              onTapUp: (_) => setState(() => _chosen = _touched),
              onScaleStart: _onScaleStart,
              onScaleUpdate: _onScaleUpdate,
              onScaleEnd: (_) => _start = null,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // Inside is asked first, so this forgets the last touch
                  // only where no sticker is.
                  Listener(
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: (_) {
                      if (_start == null) _touched = null;
                    },
                    child: ColoredBox(
                      color: const Color(0xFF151515),
                      child: picture.image == null
                          ? const Icon(
                              Icons.videocam_outlined,
                              color: kCreateHint,
                              size: 40,
                            )
                          : Image(
                              image: picture.image!,
                              fit: _fit,
                              gaplessPlayback: true,
                              errorBuilder: (_, __, ___) =>
                                  const SizedBox.shrink(),
                            ),
                    ),
                  ),
                  for (final sticker in _stickers)
                    if (sticker.position == _page) _placed(sticker),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _placed(MediaSticker sticker) => PlacedSticker(
    key: ValueKey(sticker.id),
    sticker: sticker,
    ratio: _ratios[_page],
    fit: _fit,
    insets: _insets,
    child: Listener(
      key: Key('placed-${sticker.id}'),
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) {
        if (_start == null) _touched = sticker.id;
      },
      child: DecoratedBox(
        key: _cards.putIfAbsent(sticker.id, GlobalKey.new),
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          border: sticker.id == _chosen
              ? Border.all(
                  color: FlutterFlowTheme.of(context).primary,
                  width: 2,
                )
              : null,
        ),
        child: IgnorePointer(child: StickerCard(sticker: sticker)),
      ),
    ),
  );

  Widget _strip(FlutterFlowTheme theme) => SizedBox(
    height: 64,
    child: Center(
      child: ListView.separated(
        shrinkWrap: true,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: _pictures.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) => GestureDetector(
          key: Key('sticker-page-$i'),
          onTap: () {
            HapticFeedback.selectionClick();
            setState(() {
              _page = i;
              _chosen = null;
              _touched = null;
            });
            _measure();
          },
          child: Container(
            width: 50,
            decoration: BoxDecoration(
              color: kCreateSurfaceAlt,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: i == _page ? theme.primary : kCreateStroke,
                width: 2,
              ),
              image: _pictures[i].image == null
                  ? null
                  : DecorationImage(
                      image: _pictures[i].image!,
                      fit: BoxFit.cover,
                      onError: (_, __) {},
                    ),
            ),
            child: _stickers.any((sticker) => sticker.position == i)
                ? Align(
                    alignment: Alignment.topRight,
                    child: Container(
                      width: 9,
                      height: 9,
                      margin: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: theme.primary,
                        shape: BoxShape.circle,
                      ),
                    ),
                  )
                : null,
          ),
        ),
      ),
    ),
  );
}
