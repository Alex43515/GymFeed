import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:image_picker/image_picker.dart';
import 'package:pro_image_editor/pro_image_editor.dart';

import '/custom_code/actions/index.dart' as actions;

/// Lets the person choose a photo to put on top of another photo or a video.
typedef PicturePicker = Future<ui.Image?> Function();

/// Large enough to stay sharp when it covers the whole post.
const _longest = 1440;

Future<ui.Image?> pickPicture() async {
  final file = await ImagePicker().pickImage(source: ImageSource.gallery);
  if (file == null) return null;
  try {
    // As it is, because a picture without a background must stay that way.
    return await readPicture(await file.readAsBytes());
  } catch (_) {
    if (kIsWeb) rethrow;
    // Some phones save photos in a form that only the phone itself can read.
    final readable = (await actions.compressImage(file.path))?.bytes;
    if (readable == null || readable.isEmpty) rethrow;
    return readPicture(readable);
  }
}

Future<ui.Image> readPicture(Uint8List bytes) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  final codec = await ui.instantiateImageCodecWithSize(
    buffer,
    getTargetSize: (width, height) {
      final scale = min(1.0, _longest / max(width, height));
      return ui.TargetImageSize(
        width: max(1, (width * scale).round()),
        height: max(1, (height * scale).round()),
      );
    },
  );
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}

/// [picture] in the middle, at most half as wide and high as the photo or
/// video, which is [shown] big on the screen.
WidgetLayer pictureLayer(ui.Image picture, {required Size shown}) {
  final size = Size(picture.width * 1.0, picture.height * 1.0);
  final scale = min(
    shown.width * 0.5 / size.width,
    shown.height * 0.5 / size.height,
  );
  return WidgetLayer(
    width: size.width * scale,
    widget: ClipRRect(
      // Looks the same for a small and a large photo.
      borderRadius: BorderRadius.circular(size.shortestSide * 0.06),
      child: RawImage(
        image: picture,
        width: size.width,
        height: size.height,
        filterQuality: FilterQuality.medium,
      ),
    ),
  );
}

/// The same picture a little further down.
WidgetLayer copyPicture(WidgetLayer layer) => WidgetLayer(
  widget: layer.widget,
  width: layer.width,
  offset: layer.offset + const Offset(24, 24),
  scale: layer.scale,
  rotation: layer.rotation,
  flipX: layer.flipX,
  flipY: layer.flipY,
  startTime: layer.startTime,
  endTime: layer.endTime,
);
