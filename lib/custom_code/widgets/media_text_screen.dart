import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:pro_image_editor/features/text_editor/widgets/rounded_background_text/rounded_background_text_field.dart';
import 'package:pro_image_editor/pro_image_editor.dart' show TextEditorConfigs;

import '/backend/media/media_text.dart';
import '/flutter_flow/app_localization.dart';
import '/flutter_flow/flutter_flow_theme.dart';
import 'create_ui.dart';
import 'editor_surroundings.dart';

/// Opens the keyboard over the picture. Returns null when it is closed
/// without saving; an empty text means the text should go.
///
/// [picture] is what "pick a color from the picture" shows.
Future<MediaText?> typeMediaText(
  BuildContext context, {
  MediaText start = const MediaText(),
  required double maxWidth,
  required Future<Uint8List?> Function() picture,
}) => Navigator.of(context, rootNavigator: true).push<MediaText>(
  PageRouteBuilder(
    opaque: false,
    transitionDuration: const Duration(milliseconds: 180),
    reverseTransitionDuration: const Duration(milliseconds: 140),
    pageBuilder: (_, __, ___) =>
        MediaTextScreen(start: start, maxWidth: maxWidth, picture: picture),
    transitionsBuilder: (_, animation, __, child) =>
        FadeTransition(opacity: animation, child: child),
  ),
);

class MediaTextScreen extends StatefulWidget {
  const MediaTextScreen({
    super.key,
    required this.start,
    required this.maxWidth,
    required this.picture,
  });

  final MediaText start;
  final double maxWidth;
  final Future<Uint8List?> Function() picture;

  @override
  State<MediaTextScreen> createState() => _MediaTextScreenState();
}

class _MediaTextScreenState extends State<MediaTextScreen> {
  late MediaText _text = widget.start;
  late final _controller = TextEditingController(text: widget.start.text);
  final _focus = FocusNode();
  bool _closing = false;
  bool _pickingColor = false;

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _change(MediaText next) => setState(() => _text = next);

  void _nextAlign() => _change(
    _text.copyWith(
      align: switch (_text.align) {
        TextAlign.center => TextAlign.left,
        TextAlign.left => TextAlign.right,
        _ => TextAlign.center,
      },
    ),
  );

  Future<void> _done() async {
    if (_closing) return;
    _closing = true;
    // The finished picture is drawn once, so the font has to be there. Without
    // internet the phone's own font is used instead.
    try {
      await GoogleFonts.pendingFonts([
        _text.font.style,
      ]).timeout(const Duration(seconds: 3));
    } catch (error) {
      debugPrint('Font is not available: $error');
    }
    if (mounted) {
      Navigator.of(context).pop(_text.copyWith(text: _controller.text));
    }
  }

  Future<void> _pickColor() async {
    if (_pickingColor) return;
    _pickingColor = true;
    _focus.unfocus();
    try {
      final picture = await widget.picture();
      if (picture == null || !mounted) return;
      final color = await Navigator.of(context).push<Color>(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => PictureColorScreen(picture: picture),
        ),
      );
      if (color != null && mounted) _change(_text.copyWith(color: color));
    } catch (error) {
      debugPrint('No color from the picture: $error');
    } finally {
      _pickingColor = false;
      if (mounted) _focus.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = FlutterFlowTheme.of(context);
    return Scaffold(
      backgroundColor: Colors.black.withValues(alpha: 0.72),
      body: Column(
        children: [
          // Solid, so that the screen below does not show through.
          ColoredBox(
            color: theme.primaryBackground,
            child: SafeArea(bottom: false, child: _top(theme)),
          ),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _done,
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: _field(),
                ),
              ),
            ),
          ),
          ColoredBox(
            color: theme.primaryBackground,
            child: SafeArea(
              top: false,
              minimum: const EdgeInsets.symmetric(vertical: 12),
              child: Column(
                children: [
                  _looks(),
                  const SizedBox(height: 10),
                  _fonts(theme),
                  const SizedBox(height: 12),
                  _colors(theme),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _top(FlutterFlowTheme theme) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
    child: Row(
      children: [
        IconButton(
          key: const Key('media-text-close'),
          tooltip: context.uiText('Close'),
          onPressed: () => Navigator.of(context).pop(),
          icon: Icon(Icons.close_rounded, color: theme.tertiary, size: 24),
        ),
        const Spacer(),
        IconButton(
          key: const Key('media-text-align'),
          tooltip: context.uiText('Text alignment'),
          onPressed: _nextAlign,
          icon: Icon(
            switch (_text.align) {
              TextAlign.left => Icons.format_align_left_rounded,
              TextAlign.right => Icons.format_align_right_rounded,
              _ => Icons.format_align_center_rounded,
            },
            color: theme.tertiary,
            size: 24,
          ),
        ),
        const Spacer(),
        TextButton(
          key: const Key('media-text-done'),
          onPressed: _done,
          child: Text(
            context.uiText('Done'),
            style: theme.bodyMedium.override(
              fontFamily: 'Poppins',
              color: theme.primary,
              fontSize: 15,
              letterSpacing: 0,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _field() {
    final style = _text.style.copyWith(fontSize: mediaTextSize);
    return EditorSurroundings(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: widget.maxWidth),
        // As wide as the text, or the background would not follow it.
        child: IntrinsicWidth(
          child: RoundedBackgroundTextField(
            key: const Key('media-text-field'),
            controller: _controller,
            focusNode: _focus,
            autofocus: true,
            configs: const TextEditorConfigs(style: mediaTextStyle),
            maxTextWidth: widget.maxWidth,
            style: style,
            backgroundColor: _controller.text.isEmpty
                ? Colors.transparent
                : _text.background,
            outlineWidth: _text.outlineWidth,
            outlineColor: _text.outlineColor,
            textAlign: _controller.text.isEmpty
                ? TextAlign.center
                : _text.align,
            cursorHeight: mediaTextSize,
            hint: context.uiText('Write something'),
            hintStyle: style.copyWith(
              color: Colors.white.withValues(alpha: 0.45),
              shadows: const [],
            ),
            onChanged: (_) => setState(() {}),
          ),
        ),
      ),
    );
  }

  Widget _row({
    required double height,
    required int count,
    required IndexedWidgetBuilder item,
  }) => SizedBox(
    height: height,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      itemCount: count,
      separatorBuilder: (_, __) => const SizedBox(width: 8),
      itemBuilder: item,
    ),
  );

  Widget _looks() => _row(
    height: 40,
    count: TextLook.values.length,
    item: (context, index) {
      final look = TextLook.values[index];
      return createChip(
        context,
        label: context.uiText(look.label),
        selected: look == _text.look,
        onTap: () => _change(_text.copyWith(look: look)),
      );
    },
  );

  Widget _fonts(FlutterFlowTheme theme) => _row(
    height: 44,
    count: MediaFont.values.length,
    item: (context, index) {
      final font = MediaFont.values[index];
      final selected = font == _text.font;
      return Semantics(
        button: true,
        selected: selected,
        child: InkWell(
          key: Key('media-font-${font.name}'),
          borderRadius: BorderRadius.circular(kCreateFieldRadius),
          onTap: () => _change(_text.copyWith(font: font)),
          child: Container(
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: kCreateSurface,
              borderRadius: BorderRadius.circular(kCreateFieldRadius),
              border: Border.all(
                color: selected ? theme.primary : kCreateStroke,
                width: selected ? 2 : 1,
              ),
            ),
            child: Text(
              context.uiText(font.label),
              style: font.style.copyWith(color: theme.tertiary, fontSize: 15),
            ),
          ),
        ),
      );
    },
  );

  Widget _colors(FlutterFlowTheme theme) => _row(
    height: 36,
    count: mediaTextColors.length + 1,
    item: (context, index) {
      if (index == 0) {
        return Semantics(
          button: true,
          label: context.uiText('Color from the picture'),
          child: GestureDetector(
            key: const Key('media-color-pick'),
            onTap: _pickColor,
            child: Container(
              width: 36,
              decoration: BoxDecoration(
                color: kCreateSurfaceAlt,
                shape: BoxShape.circle,
                border: Border.all(color: kCreateHint),
              ),
              child: Icon(
                Icons.colorize_rounded,
                color: theme.tertiary,
                size: 18,
              ),
            ),
          ),
        );
      }
      final color = mediaTextColors[index - 1];
      final selected = color == _text.color;
      return Semantics(
        button: true,
        selected: selected,
        label: context.uiText('Color {0}', [index]),
        child: GestureDetector(
          key: Key('media-color-$index'),
          onTap: () => _change(_text.copyWith(color: color)),
          child: Container(
            width: 36,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(
                color: selected ? theme.primary : kCreateHint,
                width: selected ? 3 : 1,
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// The picture, where touching a spot takes its color.
class PictureColorScreen extends StatefulWidget {
  const PictureColorScreen({super.key, required this.picture});

  final Uint8List picture;

  @override
  State<PictureColorScreen> createState() => _PictureColorScreenState();
}

class _PictureColorScreenState extends State<PictureColorScreen> {
  ui.Image? _image;
  ByteData? _pixels;
  Offset? _touch;
  Color? _color;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final codec = await ui.instantiateImageCodec(
        widget.picture,
        targetWidth: 720,
        allowUpscaling: false,
      );
      final image = (await codec.getNextFrame()).image;
      codec.dispose();
      final pixels = await image.toByteData();
      if (!mounted) return image.dispose();
      setState(() {
        _image = image;
        _pixels = pixels;
      });
    } catch (error) {
      debugPrint('Picture could not be read: $error');
      if (mounted) Navigator.of(context).pop();
    }
  }

  void _take(Offset point, Size shown) {
    final image = _image!;
    final x = (point.dx / shown.width * image.width).floor().clamp(
      0,
      image.width - 1,
    );
    final y = (point.dy / shown.height * image.height).floor().clamp(
      0,
      image.height - 1,
    );
    final at = (y * image.width + x) * 4;
    final pixels = _pixels!;
    setState(() {
      _touch = Offset(
        point.dx.clamp(0, shown.width),
        point.dy.clamp(0, shown.height),
      );
      _color = Color.fromARGB(
        255,
        pixels.getUint8(at),
        pixels.getUint8(at + 1),
        pixels.getUint8(at + 2),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = FlutterFlowTheme.of(context);
    final image = _image;
    return Scaffold(
      backgroundColor: theme.primaryBackground,
      appBar: AppBar(
        backgroundColor: theme.secondary,
        automaticallyImplyLeading: false,
        centerTitle: true,
        leading: IconButton(
          tooltip: context.uiText('Close'),
          onPressed: () => Navigator.of(context).pop(),
          icon: Icon(Icons.close_rounded, color: theme.tertiary, size: 24),
        ),
        title: Text(
          context.uiText('Color from the picture'),
          style: theme.titleMedium.override(
            fontFamily: 'Poppins',
            fontSize: 17,
            letterSpacing: 0,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Expanded(
                child: Center(
                  child: image == null
                      ? CircularProgressIndicator(color: theme.primary)
                      : AspectRatio(
                          aspectRatio: image.width / image.height,
                          child: LayoutBuilder(
                            builder: (context, box) => GestureDetector(
                              key: const Key('picture-color-area'),
                              onTapDown: (details) =>
                                  _take(details.localPosition, box.biggest),
                              onPanStart: (details) =>
                                  _take(details.localPosition, box.biggest),
                              onPanUpdate: (details) =>
                                  _take(details.localPosition, box.biggest),
                              child: _picture(image),
                            ),
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                context.uiText('Touch the picture to take a color.'),
                style: theme.bodySmall.override(
                  fontFamily: 'Poppins',
                  color: kCreateHint,
                  fontSize: 12.5,
                  letterSpacing: 0,
                ),
              ),
              const SizedBox(height: 14),
              Opacity(
                opacity: _color == null ? 0.4 : 1,
                child: IgnorePointer(
                  ignoring: _color == null,
                  child: createPrimaryButton(
                    context,
                    label: context.uiText('Use this color'),
                    onTap: () => Navigator.of(context).pop(_color),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _picture(ui.Image image) {
    const size = 56.0;
    final touch = _touch;
    return Stack(
      clipBehavior: Clip.none,
      fit: StackFit.expand,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: RawImage(image: image, fit: BoxFit.fill),
        ),
        if (touch != null)
          Positioned(
            left: touch.dx - size / 2,
            // Above the finger, or it would not be seen.
            top: max(-size / 2, touch.dy - size * 1.5),
            child: IgnorePointer(
              child: Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  color: _color,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 3),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
