import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:pro_image_editor/pro_image_editor.dart';

/// What a finger draws on a photo or video.
enum DrawingTool {
  pen('Pen', PaintMode.freeStyle),
  arrow('Arrow', PaintMode.arrow),
  circle('Circle', PaintMode.circle);

  const DrawingTool(this.label, this.mode);

  final String label;
  final PaintMode mode;
}

/// The editor draws strokes with this, so the finished file looks the same as
/// the line under the finger.
final Map<PaintMode, CustomPathBuilderFactory> drawingBuilders = {
  for (final tool in DrawingTool.values) tool.mode: DrawingPath.new,
};

class DrawingPath extends PathBuilderBase {
  DrawingPath({
    required super.item,
    required super.scale,
    required super.paintEditorConfigs,
  }) {
    painter
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
  }

  /// A thin line would be hard to touch.
  static const _touch = 14.0;

  @override
  Path build() {
    final points = [for (final point in offsets) ?point].map((p) => p * scale);
    path.reset();
    if (points.isEmpty) return path;
    final first = points.first, last = points.last;
    switch (item.mode) {
      case PaintMode.circle:
        path.addOval(Rect.fromPoints(first, last));
      case PaintMode.arrow:
        final line = last - first;
        final head = min(
          painter.strokeWidth * 2 + 12 * scale,
          line.distance * 0.6,
        );
        path
          ..moveTo(first.dx, first.dy)
          ..lineTo(last.dx, last.dy);
        for (final side in const [-1, 1]) {
          final end =
              last +
              Offset.fromDirection(line.direction + side * 0.8 * pi, head);
          path
            ..moveTo(last.dx, last.dy)
            ..lineTo(end.dx, end.dy);
        }
      default:
        path.moveTo(first.dx, first.dy);
        var before = first;
        // Curves through the middle of every two points, without corners.
        for (final point in points.skip(1)) {
          final middle = (before + point) / 2;
          path.quadraticBezierTo(before.dx, before.dy, middle.dx, middle.dy);
          before = point;
        }
        path.lineTo(last.dx, last.dy);
    }
    return path;
  }

  @override
  bool hitTest(Offset position) {
    build();
    final reach = max(painter.strokeWidth / 2, _touch);
    if (!path.getBounds().inflate(reach).contains(position)) return false;
    for (final metric in path.computeMetrics()) {
      for (var at = 0.0; at <= metric.length; at += 4) {
        final point = metric.getTangentForOffset(at)?.position;
        if (point != null && (point - position).distance <= reach) return true;
      }
    }
    return false;
  }
}

/// One line, arrow or circle, in the coordinates of the screen it is drawn on.
PaintedModel drawingStroke(
  DrawingTool tool,
  List<Offset> points, {
  required Color color,
  required double width,
}) => PaintedModel(
  mode: tool.mode,
  // One touch is a dot; a line needs two points.
  offsets: points.length < 2
      ? [points.first, points.first + const Offset(0.1, 0.1)]
      : points,
  erasedOffsets: [],
  color: color,
  strokeWidth: width,
  opacity: 1,
);

Rect _bounds(PaintedModel stroke) => DrawingPath(
  item: stroke,
  scale: 1,
  paintEditorConfigs: const PaintEditorConfigs(),
).build().getBounds().inflate(stroke.strokeWidth / 2 + 4);

/// All [strokes] as one thing that can be moved, made bigger and deleted.
/// [middle] is the middle of the picture they were drawn on.
PaintLayer? drawingLayer(List<PaintedModel> strokes, Offset middle) {
  if (strokes.isEmpty) return null;
  final area = strokes.map(_bounds).reduce((a, b) => a.expandToInclude(b));
  return PaintLayer(
    items: [
      for (final stroke in strokes)
        stroke.copy()
          ..offsets = [
            for (final point in stroke.offsets)
              if (point != null) point - area.topLeft,
          ],
    ],
    rawSize: area.size,
    opacity: 1,
    offset: area.center - middle,
  );
}

/// The same drawing a little to the side.
PaintLayer copyDrawing(PaintLayer layer) =>
    PaintLayer(
        items: [for (final item in layer.items) item.copy()],
        rawSize: layer.rawSize,
        opacity: layer.opacity,
        offset: layer.offset + const Offset(24, 24),
        scale: layer.scale,
        rotation: layer.rotation,
      )
      ..startTime = layer.startTime
      ..endTime = layer.endTime;

/// Lies over the picture while someone draws.
class DrawingBoard extends StatefulWidget {
  const DrawingBoard({
    super.key,
    required this.picture,
    required this.strokes,
    required this.tool,
    required this.color,
    required this.width,
    required this.onStroke,
  });

  /// The size of the picture, which is in the middle.
  final Size picture;
  final List<PaintedModel> strokes;
  final DrawingTool tool;
  final Color color;
  final double width;
  final ValueChanged<PaintedModel> onStroke;

  @override
  State<DrawingBoard> createState() => _DrawingBoardState();
}

class _DrawingBoardState extends State<DrawingBoard> {
  int? _finger;
  List<Offset> _points = const [];

  PaintedModel get _stroke => drawingStroke(
    widget.tool,
    _points,
    color: widget.color,
    width: widget.width,
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final area = Rect.fromCenter(
        center: box.biggest.center(Offset.zero),
        width: widget.picture.width,
        height: widget.picture.height,
      );
      Offset inside(Offset point) => Offset(
        point.dx.clamp(area.left, area.right),
        point.dy.clamp(area.top, area.bottom),
      );
      return Listener(
        key: const Key('media-drawing-board'),
        behavior: HitTestBehavior.opaque,
        onPointerDown: (event) {
          // A second finger or the palm draws nothing.
          if (_finger != null || !area.contains(event.localPosition)) return;
          _finger = event.pointer;
          setState(() => _points = [event.localPosition]);
        },
        onPointerMove: (event) {
          if (event.pointer != _finger) return;
          final point = inside(event.localPosition);
          if ((point - _points.last).distance < 2) return;
          setState(
            () => _points = widget.tool == DrawingTool.pen
                ? [..._points, point]
                : [_points.first, point],
          );
        },
        onPointerUp: (event) {
          if (event.pointer != _finger) return;
          _finger = null;
          final stroke = _stroke;
          final wide = _points.length > 1;
          setState(() => _points = const []);
          // An arrow or circle without a size is a touch by mistake.
          if (wide || widget.tool == DrawingTool.pen) widget.onStroke(stroke);
        },
        onPointerCancel: (event) {
          if (event.pointer != _finger) return;
          _finger = null;
          setState(() => _points = const []);
        },
        child: CustomPaint(
          size: Size.infinite,
          painter: _DrawingPainter([
            ...widget.strokes,
            if (_points.isNotEmpty) _stroke,
          ]),
        ),
      );
    },
  );
}

class _DrawingPainter extends CustomPainter {
  _DrawingPainter(this.strokes);

  final List<PaintedModel> strokes;

  @override
  void paint(Canvas canvas, Size size) {
    for (final stroke in strokes) {
      DrawingPath(
        item: stroke,
        scale: 1,
        paintEditorConfigs: const PaintEditorConfigs(),
      ).draw(canvas: canvas, size: size);
    }
  }

  @override
  bool shouldRepaint(_DrawingPainter old) => true;
}
