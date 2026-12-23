import 'dart:ui';

import 'package:pro_video_editor/pro_video_editor.dart' hide ColorFilter;

import 'media_color.dart';

/// Everything the person changed in a video besides its length.
class VideoEdit {
  const VideoEdit({this.layers = const [], this.shape, this.colors});

  /// Texts, placed on the cropped picture. Their times count from the start
  /// of the chosen part.
  final List<ImageLayer> layers;
  final VideoShape? shape;
  final ColorMatrix? colors;
}

/// The part of the picture that stays, and how it is turned.
class VideoShape {
  VideoShape({
    required Size video,
    required Rect crop,
    int turns = 0,
    this.mirrored = false,
    this.upsideDown = false,
  }) : turns = turns % 4,
       crop = _inside(crop, video);

  /// In pixels of the video before it is turned.
  final Rect crop;

  /// Quarter turns clockwise.
  final int turns;

  /// After turning.
  final bool mirrored;
  final bool upsideDown;

  /// The size of the finished picture.
  Size get size => turns.isOdd ? crop.size.flipped : crop.size;

  ExportTransform get export => ExportTransform(
    x: crop.left.toInt(),
    y: crop.top.toInt(),
    width: crop.width.toInt(),
    height: crop.height.toInt(),
    // The tool counts the other way round.
    rotateTurns: (4 - turns) % 4,
    flipX: mirrored,
    flipY: upsideDown,
  );

  /// Whole, even numbers that never reach outside the video.
  static Rect _inside(Rect crop, Size video) {
    double even(double value) => (value / 2).floor() * 2;
    final width = even(crop.width.roundToDouble().clamp(2, video.width));
    final height = even(crop.height.roundToDouble().clamp(2, video.height));
    return Rect.fromLTWH(
      crop.left.roundToDouble().clamp(0, video.width - width),
      crop.top.roundToDouble().clamp(0, video.height - height),
      width,
      height,
    );
  }
}
