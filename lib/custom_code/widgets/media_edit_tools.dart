// The crop tool keeps its angle and shape in fields meant for itself, and
// offers no other way to read them.
// ignore_for_file: invalid_use_of_protected_member

import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:pro_image_editor/features/crop_rotate_editor/enums/tilt_mode_enum.dart';
import 'package:pro_image_editor/pro_image_editor.dart'
    show CropRotateEditorState;

import '/backend/media/media_color.dart';
import '/backend/media/media_drawing.dart';
import '/backend/media/media_text.dart' show mediaTextColors;
import '/flutter_flow/app_localization.dart';
import '/flutter_flow/flutter_flow_theme.dart';
import 'create_ui.dart';

TextStyle _style(
  BuildContext context, {
  double size = 11.5,
  Color? color,
  FontWeight weight = FontWeight.normal,
}) {
  final theme = FlutterFlowTheme.of(context);
  return theme.bodySmall.override(
    fontFamily: 'Poppins',
    color: color ?? theme.tertiary,
    fontSize: size,
    letterSpacing: 0,
    fontWeight: weight,
  );
}

/// A slider with its value next to it. Tapping the value goes back to the
/// start.
class _ValueSlider extends StatelessWidget {
  const _ValueSlider({
    super.key,
    required this.value,
    required this.text,
    required this.onChanged,
    this.onEnd,
    this.onReset,
    this.min = 0,
    this.max = 1,
  });

  final double value;
  final double min;
  final double max;
  final String text;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onEnd;
  final VoidCallback? onReset;

  @override
  Widget build(BuildContext context) {
    final theme = FlutterFlowTheme.of(context);
    return SizedBox(
      height: 40,
      child: Row(
        children: [
          const SizedBox(width: 8),
          Expanded(
            child: SliderTheme(
              data: SliderThemeData(
                trackHeight: 3,
                // A slider with its start in the middle has nothing to fill.
                activeTrackColor: min < 0 ? kCreateStroke : theme.primary,
                inactiveTrackColor: kCreateStroke,
                disabledActiveTrackColor: kCreateStroke,
                disabledInactiveTrackColor: kCreateStroke,
                thumbColor: min < 0 && value != 0
                    ? theme.primary
                    : Colors.white,
                disabledThumbColor: kCreateHint,
                overlayColor: theme.primary.withValues(alpha: 0.16),
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 9),
              ),
              child: Slider(
                value: value.clamp(min, max),
                min: min,
                max: max,
                onChanged: onChanged,
                onChangeEnd: onEnd,
              ),
            ),
          ),
          InkWell(
            borderRadius: BorderRadius.circular(kCreateFieldRadius),
            onTap: onReset,
            child: Container(
              width: 48,
              height: 40,
              alignment: Alignment.center,
              child: Text(text, style: _style(context, size: 13)),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
    );
  }
}

class _IconButton extends StatelessWidget {
  const _IconButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onTap,
    this.selected = false,
    this.changed = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final bool selected;

  /// Marks an adjustment that is not at its start.
  final bool changed;

  @override
  Widget build(BuildContext context) {
    final theme = FlutterFlowTheme.of(context);
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        borderRadius: BorderRadius.circular(kCreateRadius),
        onTap: onTap,
        child: SizedBox(
          width: 78,
          height: 66,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: selected ? theme.primary : kCreateSurface,
                  borderRadius: BorderRadius.circular(kCreateFieldRadius),
                  border: Border.all(
                    color: selected || changed ? theme.primary : kCreateStroke,
                  ),
                ),
                child: Icon(
                  icon,
                  color: selected ? kCreateOnAccent : theme.tertiary,
                  size: 20,
                ),
              ),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  context.uiText(label),
                  maxLines: 1,
                  style: _style(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Shapes the feed and stories show well. Zero is the picture's own shape and
/// -1 any shape.
const mediaShapes = {
  'Original': 0.0,
  'Any shape': -1.0,
  '1:1': 1.0,
  '4:5': 4 / 5,
  '9:16': 9 / 16,
  '16:9': 16 / 9,
};

class MediaCropTools extends StatelessWidget {
  const MediaCropTools({
    super.key,
    required this.crop,
    required this.canStraighten,
    required this.onChanged,
  });

  final CropRotateEditorState? crop;
  final bool canStraighten;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final crop = this.crop;
    final angle = crop?.tiltRotateAngle ?? 0;
    void act(void Function(CropRotateEditorState crop) change) {
      if (crop == null) return;
      change(crop);
      onChanged();
    }

    void turn(double value, {bool last = false}) => act(
      (crop) => crop.tilt(TiltMode.rotate, value, updateStateHistory: last),
    );

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (canStraighten)
          _ValueSlider(
            key: const Key('media-crop-straighten'),
            value: angle * 180 / pi,
            min: -30,
            max: 30,
            text: '${(angle * 180 / pi).round()}°',
            onChanged: (value) =>
                turn(value.abs() < 0.7 ? 0 : value * pi / 180),
            onEnd: (_) => turn(crop?.tiltRotateAngle ?? 0, last: true),
            onReset: () => turn(0, last: true),
          ),
        const SizedBox(height: 4),
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              for (final MapEntry(key: name, value: shape)
                  in mediaShapes.entries)
                Padding(
                  key: Key('media-shape-$name'),
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: createChip(
                    context,
                    label: context.uiText(name),
                    selected: ((crop?.aspectRatio ?? -1) - shape).abs() < 0.001,
                    onTap: () => act((crop) => crop.updateAspectRatio(shape)),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _IconButton(
              key: const Key('media-crop-rotate'),
              label: 'Rotate',
              icon: Icons.rotate_90_degrees_ccw_rounded,
              onTap: () => act((crop) => crop.rotate()),
            ),
            _IconButton(
              key: const Key('media-crop-mirror'),
              label: 'Mirror',
              icon: Icons.flip_rounded,
              onTap: () => act((crop) => crop.flip()),
            ),
            _IconButton(
              key: const Key('media-crop-reset'),
              label: 'Reset',
              icon: Icons.restart_alt_rounded,
              onTap: () => act((crop) => crop.reset()),
            ),
          ],
        ),
      ],
    );
  }
}

class MediaFilterTools extends StatelessWidget {
  const MediaFilterTools({
    super.key,
    required this.picture,
    required this.filter,
    required this.strength,
    required this.onFilter,
    required this.onStrength,
  });

  final Uint8List? picture;
  final MediaFilter filter;
  final double strength;
  final ValueChanged<MediaFilter> onFilter;
  final ValueChanged<double> onStrength;

  @override
  Widget build(BuildContext context) {
    final theme = FlutterFlowTheme.of(context);
    final none = filter == MediaFilter.original;
    return Column(
      children: [
        _ValueSlider(
          key: const Key('media-filter-strength'),
          value: none ? 0 : strength,
          text: none ? '' : '${(strength * 100).round()}%',
          onChanged: none ? null : onStrength,
          onReset: none ? null : () => onStrength(1),
        ),
        const SizedBox(height: 2),
        SizedBox(
          height: 90,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemCount: MediaFilter.values.length,
            itemBuilder: (context, index) {
              final item = MediaFilter.values[index];
              final selected = item == filter;
              return Semantics(
                button: true,
                selected: selected,
                child: InkWell(
                  key: Key('media-filter-${item.name}'),
                  borderRadius: BorderRadius.circular(kCreateFieldRadius),
                  onTap: () => onFilter(item),
                  child: SizedBox(
                    width: 74,
                    child: Column(
                      children: [
                        Container(
                          width: 64,
                          height: 64,
                          padding: const EdgeInsets.all(2),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(
                              kCreateFieldRadius,
                            ),
                            border: Border.all(
                              width: 2,
                              color: selected
                                  ? theme.primary
                                  : Colors.transparent,
                            ),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: ColorFiltered(
                              colorFilter: ColorFilter.matrix(item.colors),
                              child: picture == null
                                  ? const ColoredBox(color: Color(0xFF9A7B66))
                                  : Image.memory(
                                      picture!,
                                      cacheWidth: 180,
                                      fit: BoxFit.cover,
                                      gaplessPlayback: true,
                                    ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            context.uiText(item.label),
                            style: _style(
                              context,
                              color: selected ? theme.primary : null,
                              weight: selected
                                  ? FontWeight.w600
                                  : FontWeight.normal,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const _CompareHint(),
      ],
    );
  }
}

class MediaAdjustTools extends StatefulWidget {
  const MediaAdjustTools({
    super.key,
    required this.values,
    required this.onChanged,
    this.colorsOnly = false,
  });

  final bool colorsOnly;
  final Map<MediaAdjustment, double> values;
  final ValueChanged<Map<MediaAdjustment, double>> onChanged;

  @override
  State<MediaAdjustTools> createState() => _MediaAdjustToolsState();
}

class _MediaAdjustToolsState extends State<MediaAdjustTools> {
  var _open = MediaAdjustment.brightness;

  static const _icons = {
    MediaAdjustment.brightness: Icons.light_mode_outlined,
    MediaAdjustment.contrast: Icons.contrast_rounded,
    MediaAdjustment.saturation: Icons.water_drop_outlined,
    MediaAdjustment.warmth: Icons.thermostat_rounded,
    MediaAdjustment.tint: Icons.palette_outlined,
    MediaAdjustment.highlights: Icons.wb_sunny_outlined,
    MediaAdjustment.shadows: Icons.dark_mode_outlined,
    MediaAdjustment.fade: Icons.blur_on_rounded,
    MediaAdjustment.sharpness: Icons.details_rounded,
    MediaAdjustment.vignette: Icons.vignette_outlined,
  };

  void _set(double value) => widget.onChanged({
    ...widget.values,
    // Easy to find the middle again.
    _open: value.abs() < 0.03 ? 0 : value,
  });

  @override
  Widget build(BuildContext context) {
    final value = widget.values[_open] ?? 0;
    return Column(
      children: [
        _ValueSlider(
          key: const Key('media-adjust-value'),
          value: value,
          min: _open.lowest,
          max: 1,
          text: '${(value * 100).round()}',
          onChanged: _set,
          onReset: () => _set(0),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 66,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            children: [
              for (final item in MediaAdjustment.values)
                if (item.colorsOnly || !widget.colorsOnly)
                _IconButton(
                  key: Key('media-adjust-${item.name}'),
                  label: item.label,
                  icon: _icons[item]!,
                  selected: item == _open,
                  changed: (widget.values[item] ?? 0) != 0,
                  onTap: () => setState(() => _open = item),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        const _CompareHint(),
      ],
    );
  }
}

/// The colors for texts and drawings.
class MediaColorRow extends StatelessWidget {
  const MediaColorRow({
    super.key,
    required this.color,
    required this.onColor,
    this.onPick,
  });

  final Color color;
  final ValueChanged<Color> onColor;

  /// Takes a color from the picture.
  final VoidCallback? onPick;

  @override
  Widget build(BuildContext context) {
    final theme = FlutterFlowTheme.of(context);
    Widget circle({
      Color? fill,
      Color? edge,
      double width = 1,
      Widget? child,
    }) => Container(
      width: 36,
      decoration: BoxDecoration(
        color: fill ?? kCreateSurfaceAlt,
        shape: BoxShape.circle,
        border: Border.all(color: edge ?? kCreateHint, width: width),
      ),
      child: child,
    );
    final items = [
      if (onPick != null)
        Semantics(
          button: true,
          label: context.uiText('Color from the picture'),
          child: GestureDetector(
            key: const Key('media-color-pick'),
            onTap: onPick,
            child: circle(
              child: Icon(
                Icons.colorize_rounded,
                color: theme.tertiary,
                size: 18,
              ),
            ),
          ),
        ),
      for (final (i, item) in mediaTextColors.indexed)
        Semantics(
          button: true,
          selected: item == color,
          label: context.uiText('Color {0}', [i + 1]),
          child: GestureDetector(
            key: Key('media-color-${i + 1}'),
            onTap: () => onColor(item),
            child: circle(
              fill: item,
              // Green around green could not be seen.
              edge: item != color
                  ? null
                  : item == mediaTextColors[2]
                  ? Colors.white
                  : theme.primary,
              width: item == color ? 3 : 1,
            ),
          ),
        ),
    ];
    return SizedBox(
      height: 36,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, index) => items[index],
      ),
    );
  }
}

class MediaDrawTools extends StatelessWidget {
  const MediaDrawTools({
    super.key,
    required this.tool,
    required this.color,
    required this.width,
    required this.onTool,
    required this.onColor,
    required this.onWidth,
    required this.onUndo,
  });

  static const thinnest = 3.0;
  static const usual = 6.0;
  static const thickest = 24.0;

  final DrawingTool tool;
  final Color color;
  final double width;
  final ValueChanged<DrawingTool> onTool;
  final ValueChanged<Color> onColor;
  final ValueChanged<double> onWidth;

  /// Takes back the last line. Null when there is none.
  final VoidCallback? onUndo;

  @override
  Widget build(BuildContext context) {
    final theme = FlutterFlowTheme.of(context);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              for (final item in DrawingTool.values)
                Padding(
                  key: Key('media-draw-${item.name}'),
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: createChip(
                    context,
                    label: context.uiText(item.label),
                    selected: item == tool,
                    onTap: () => onTool(item),
                  ),
                ),
              const Spacer(),
              IconButton(
                key: const Key('media-draw-undo'),
                tooltip: context.uiText('Undo'),
                onPressed: onUndo,
                icon: Icon(
                  Icons.undo_rounded,
                  size: 22,
                  color: theme.tertiary.withValues(
                    alpha: onUndo == null ? 0.3 : 1,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        _ValueSlider(
          key: const Key('media-draw-width'),
          value: width,
          min: thinnest,
          max: thickest,
          text: '${width.round()}',
          onChanged: onWidth,
          onReset: () => onWidth(usual),
        ),
        const SizedBox(height: 8),
        MediaColorRow(color: color, onColor: onColor),
      ],
    );
  }
}

class _CompareHint extends StatelessWidget {
  const _CompareHint();

  @override
  Widget build(BuildContext context) => Text(
    context.uiText('Hold the picture to compare.'),
    style: _style(context, color: kCreateHint),
  );
}
