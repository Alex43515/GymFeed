import 'dart:math';

import 'package:flutter/painting.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:pro_image_editor/pro_image_editor.dart';
import 'package:pro_video_editor/pro_video_editor.dart' as video;

/// The fonts people can choose. All of them have č ć š ž đ.
enum MediaFont {
  modern('Modern', 'Poppins', FontWeight.w600),
  strong('Strong', 'Anton', FontWeight.w400),
  classic('Classic', 'Playfair Display', FontWeight.w700),
  handwritten('Handwritten', 'Caveat', FontWeight.w700),
  typewriter('Typewriter', 'Space Mono', FontWeight.w700),
  round('Round', 'Baloo 2', FontWeight.w700);

  const MediaFont(this.label, this.family, this.weight);

  final String label;
  final String family;
  final FontWeight weight;

  TextStyle get style =>
      GoogleFonts.getFont(family, fontWeight: weight, height: 1.25);
}

enum TextLook {
  plain('Plain'),
  solid('Background'),
  soft('Soft background'),
  outline('Outline'),
  shadow('Shadow');

  const TextLook(this.label);
  final String label;
}

enum TextMotion {
  none('No animation'),
  fade('Fade'),
  slide('Slide'),
  pop('Pop'),
  typing('Typing');

  const TextMotion(this.label);
  final String label;

  static const _in = Duration(milliseconds: 400);

  List<LayerAnimation> animations(String text) => switch (this) {
    none => const [],
    fade => const [
      LayerAnimation(
        type: LayerAnimationType.fade,
        phase: AnimationPhase.animateInOut,
        duration: _in,
      ),
    ],
    slide => const [
      LayerAnimation(
        type: LayerAnimationType.slide,
        phase: AnimationPhase.animateInOut,
        duration: _in,
        curve: AnimationCurve.easeOutCubic,
        slideDirection: SlideDirection.left,
      ),
    ],
    pop => const [
      LayerAnimation(
        type: LayerAnimationType.scale,
        phase: AnimationPhase.animateInOut,
        duration: _in,
        curve: AnimationCurve.easeOutCubic,
        scaleFrom: 0,
      ),
    ],
    typing => [
      LayerAnimation(
        type: LayerAnimationType.typewriter,
        phase: AnimationPhase.animateIn,
        duration: Duration(milliseconds: (text.length * 60).clamp(300, 2000)),
      ),
    ],
  };

  static TextMotion of(Layer layer) =>
      switch (layer.animations.firstOrNull?.type) {
        LayerAnimationType.fade => fade,
        LayerAnimationType.slide => slide,
        LayerAnimationType.scale => pop,
        LayerAnimationType.typewriter => typing,
        _ => none,
      };
}

const mediaTextSize = 32.0;

/// Used while typing and for the finished text, so both look the same. Even
/// spacing keeps the letters in the middle of their background.
const mediaTextStyle = TextEditorStyle(
  leadingDistribution: TextLeadingDistribution.even,
);

const mediaTextColors = [
  Color(0xFFFFFFFF),
  Color(0xFF0A0A0A),
  Color(0xFF1FE276),
  Color(0xFFFF3B30),
  Color(0xFFFF9500),
  Color(0xFFFFD60A),
  Color(0xFF0A84FF),
  Color(0xFFAF52DE),
  Color(0xFFFF5C9A),
  Color(0xFFE8D5B7),
];

/// Black or white, whichever can be read on [color].
Color readableOn(Color color) => color.computeLuminance() > 0.3
    ? const Color(0xFF0A0A0A)
    : const Color(0xFFFFFFFF);

/// How one text looks, as chosen on the typing screen.
class MediaText {
  const MediaText({
    this.text = '',
    this.font = MediaFont.modern,
    this.color = const Color(0xFFFFFFFF),
    this.look = TextLook.plain,
    this.align = TextAlign.center,
  });

  factory MediaText.of(TextLayer layer) {
    final family = layer.textStyle?.fontFamily;
    final look = layer.outlineWidth > 0
        ? TextLook.outline
        : layer.textStyle?.shadows?.isNotEmpty ?? false
        ? TextLook.shadow
        : layer.background.a == 0
        ? TextLook.plain
        : layer.background.a < 1
        ? TextLook.soft
        : TextLook.solid;
    return MediaText(
      text: layer.text,
      font: MediaFont.values.firstWhere(
        (font) => font.style.fontFamily == family,
        orElse: () => MediaFont.modern,
      ),
      color: look == TextLook.solid ? layer.background : layer.color,
      look: look,
      align: layer.align,
    );
  }

  final String text;
  final MediaFont font;
  final Color color;
  final TextLook look;
  final TextAlign align;

  MediaText copyWith({
    String? text,
    MediaFont? font,
    Color? color,
    TextLook? look,
    TextAlign? align,
  }) => MediaText(
    text: text ?? this.text,
    font: font ?? this.font,
    color: color ?? this.color,
    look: look ?? this.look,
    align: align ?? this.align,
  );

  Color get textColor => look == TextLook.solid ? readableOn(color) : color;

  Color get background => switch (look) {
    TextLook.solid => color,
    TextLook.soft => readableOn(color).withValues(alpha: 0.55),
    _ => const Color(0x00000000),
  };

  double get outlineWidth => look == TextLook.outline ? 5 : 0;
  Color get outlineColor => readableOn(color);

  TextStyle get style => font.style.copyWith(
    color: textColor,
    shadows: look == TextLook.shadow
        ? const [
            Shadow(
              color: Color(0xB3000000),
              blurRadius: 8,
              offset: Offset(0, 3),
            ),
          ]
        : const [],
  );

  /// Puts this look on [layer], or on a new layer at most [maxWidth] wide.
  /// Place, time and animation of an existing layer stay.
  TextLayer toLayer({TextLayer? layer, required double maxWidth}) {
    final result =
        layer ??
        TextLayer(text: text, maxTextWidth: maxWidth, wrapAtLayerBounds: false);
    return result
      ..text = text.trim()
      ..textStyle = style
      ..color = textColor
      ..background = background
      ..outlineWidth = outlineWidth
      ..outlineColor = outlineColor
      ..align = align
      // How long typing takes depends on the text.
      ..animations = TextMotion.of(result).animations(text.trim());
  }
}

/// The same texts as layers for the finished video.
///
/// [shown] is how big the picture was on the editing screen and [canvas] the
/// size of the video itself. Times count from the start of the chosen part,
/// which is [length] long.
List<video.ImageLayer> textsForVideo(
  List<ExportedLayer> texts, {
  required Size shown,
  required Size canvas,
  required Duration length,
}) {
  final zoom = canvas.width / shown.width;
  final result = <video.ImageLayer>[];
  for (final text in texts) {
    final layer = text.layer;
    final size = text.logicalSize * zoom;
    final center = canvas.center(layer.offset * zoom);
    final start = _inside(layer.startTime, length);
    final end = _inside(layer.endTime, length);
    for (final frame in text.frames) {
      final from = _inside(frame.startTime, length);
      final to = _inside(frame.endTime, length);
      if ((from ?? Duration.zero) >= (to ?? length)) continue;
      result.add(
        video.ImageLayer(
          image: video.EditorLayerImage.memory(frame.bytes),
          startTime: from,
          endTime: to,
          offset: center - size.center(Offset.zero),
          size: size,
          animationStartTime: start,
          animationEndTime: end,
          animations: [
            for (final animation in layer.animations)
              // Typing is already in the frames.
              if (!animation.isTextReveal) _forVideo(animation),
          ],
        ),
      );
    }
  }
  return result;
}

/// Null at the very start and end, which means "no limit" there.
Duration? _inside(Duration? time, Duration length) =>
    time == null || time <= Duration.zero || time >= length ? null : time;

video.LayerAnimation _forVideo(LayerAnimation value) => video.LayerAnimation(
  type: video.LayerAnimationType.values.byName(value.type.name),
  phase: video.AnimationPhase.values.byName(value.phase.name),
  duration: value.duration,
  curve: video.AnimationCurve.values.byName(value.curve.name),
  slideDirection: value.slideDirection == null
      ? null
      : video.SlideDirection.values.byName(value.slideDirection!.name),
  scaleFrom: value.scaleFrom,
);

/// The moment closest to [time] at which [layer] is fully there, so a text
/// does not disappear from the screen while it is being edited.
Duration settledTime(Layer layer, Duration time, Duration length) {
  final start = layer.startTime ?? Duration.zero;
  final end = layer.endTime ?? length;
  final animation = layer.animations.firstOrNull;
  final margin = animation?.duration ?? Duration.zero;
  final middle = start + (end - start) * 0.5;
  final low = _earlier(start + margin, middle);
  final out = animation?.phase == AnimationPhase.animateInOut
      ? margin
      : Duration.zero;
  // The end itself no longer shows the text.
  final high = _later(end - out - const Duration(milliseconds: 40), middle);
  return time < low ? low : (time > high ? high : time);
}

Duration _earlier(Duration a, Duration b) =>
    Duration(microseconds: min(a.inMicroseconds, b.inMicroseconds));
Duration _later(Duration a, Duration b) =>
    Duration(microseconds: max(a.inMicroseconds, b.inMicroseconds));
