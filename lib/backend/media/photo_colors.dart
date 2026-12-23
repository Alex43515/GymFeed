import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

import 'image_upload_preparation.dart';
import 'media_color.dart';

/// [photo] with [colors], as wide as the upload keeps it.
Future<Uint8List> colorPhoto(Uint8List photo, ColorMatrix colors) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(photo);
  final codec = await ui.instantiateImageCodecWithSize(
    buffer,
    getTargetSize: (width, height) => ui.TargetImageSize(
      width: width > kUploadImageMaxWidth ? kUploadImageMaxWidth : width,
    ),
  );
  final source = (await codec.getNextFrame()).image;
  codec.dispose();
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawImage(
    source,
    ui.Offset.zero,
    ui.Paint()..colorFilter = ui.ColorFilter.matrix(colors),
  );
  final picture = recorder.endRecording();
  final result = await picture.toImage(source.width, source.height);
  final size = (result.width, result.height);
  source.dispose();
  picture.dispose();
  final pixels = await result.toByteData();
  result.dispose();
  return compute(_jpeg, (pixels!.buffer.asUint8List(), size.$1, size.$2));
}

Uint8List _jpeg((Uint8List, int, int) picture) => img.encodeJpg(
  img.Image.fromBytes(
    width: picture.$2,
    height: picture.$3,
    bytes: picture.$1.buffer,
    numChannels: 4,
  ),
  quality: 95,
);
