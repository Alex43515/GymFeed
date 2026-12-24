import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

/// Draws [photo] sharper and with darker edges, both from 0 to 1.
///
/// Sharpening lays the difference between the photo and a soft copy of it over
/// the photo, which makes edges clearer and leaves even areas alone.
ui.Picture drawPhotoDetails(
  ui.Image photo, {
  double sharpness = 0,
  double vignette = 0,
}) {
  final size = Size(photo.width.toDouble(), photo.height.toDouble());
  final area = Offset.zero & size;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder, area)..drawImage(photo, Offset.zero, Paint());
  if (sharpness > 0) {
    canvas
      ..saveLayer(
        area,
        Paint()
          ..blendMode = BlendMode.overlay
          ..color = Color.fromRGBO(0, 0, 0, sharpness.clamp(0, 1)),
      )
      // The soft copy, turned to its opposite.
      ..saveLayer(
        area,
        Paint()
          ..colorFilter = const ColorFilter.matrix([
            -1, 0, 0, 0, 255, //
            0, -1, 0, 0, 255, //
            0, 0, -1, 0, 255, //
            0, 0, 0, 0, 255,
          ]),
      )
      ..drawImage(
        photo,
        Offset.zero,
        Paint()
          ..imageFilter = ui.ImageFilter.blur(
            sigmaX: size.longestSide / 700,
            sigmaY: size.longestSide / 700,
            tileMode: TileMode.clamp,
          ),
      )
      ..restore()
      // Together they are grey wherever both are the same.
      ..drawImage(
        photo,
        Offset.zero,
        Paint()..color = const Color.fromRGBO(0, 0, 0, 0.5),
      )
      ..restore();
  }
  if (vignette > 0) {
    final dark = Color.fromRGBO(0, 0, 0, 0.75 * vignette.clamp(0, 1));
    canvas
      ..save()
      ..scale(size.width, size.height)
      ..drawRect(
        const Rect.fromLTWH(0, 0, 1, 1),
        Paint()
          ..shader = ui.Gradient.radial(
            const Offset(0.5, 0.5),
            0.72,
            [const Color(0x00000000), const Color(0x00000000), dark],
            const [0, 0.45, 1],
          ),
      )
      ..restore();
  }
  return recorder.endRecording();
}


/// The same as a file that the editor can show.
Future<Uint8List> photoWithDetails(
  Uint8List bytes, {
  required double sharpness,
  required double vignette,
}) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final photo = (await codec.getNextFrame()).image;
  codec.dispose();
  final picture =
      drawPhotoDetails(photo, sharpness: sharpness, vignette: vignette);
  try {
    final done = await picture.toImage(photo.width, photo.height);
    try {
      final data = await done.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw StateError('The photo could not be saved.');
      return data.buffer.asUint8List();
    } finally {
      done.dispose();
    }
  } finally {
    picture.dispose();
    photo.dispose();
  }
}
