import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';

typedef ImageCompressor = Future<Uint8List> Function(Uint8List bytes,
    {required int maxWidth, required int quality});

enum ImageKind { jpeg, png, heic, other }

class PreparedImage {
  const PreparedImage(this.bytes,
      {this.isJpeg = false, this.width, this.height});
  final Uint8List bytes;
  final bool isJpeg;
  final int? width;
  final int? height;
}

const int kUploadImageMaxWidth = 1440;
const int kUploadImageQuality = 82;
const int _smallPng = 1024 * 1024;

ImageKind imageKindOf(Uint8List b) {
  if (b.length < 12) return ImageKind.other;
  if (b[0] == 0xff && b[1] == 0xd8) return ImageKind.jpeg;
  if (b[0] == 0x89 && b[1] == 0x50) return ImageKind.png;
  if (String.fromCharCodes(b, 4, 8) == 'ftyp') {
    final brand = String.fromCharCodes(b, 8, 12);
    if (const {'heic', 'heix', 'hevc', 'heim', 'heis', 'mif1', 'msf1'}
        .contains(brand)) {
      return ImageKind.heic;
    }
  }
  return ImageKind.other;
}

Future<Uint8List> _compress(Uint8List bytes,
        {required int maxWidth, required int quality}) =>
    // The plugin scales by the smaller of both ratios; a height of 1 leaves the
    // width in charge. It turns the photo upright and drops its hidden data.
    FlutterImageCompress.compressWithList(
      bytes,
      minWidth: maxWidth,
      minHeight: 1,
      quality: quality,
      format: CompressFormat.jpeg,
      keepExif: false,
    );

/// Makes a photo ready for upload: at most 1440 wide, JPEG, without the place
/// and phone details that cameras hide in the file.
Future<PreparedImage> prepareImageForUpload(
  Uint8List bytes, {
  ImageCompressor compress = _compress,
}) async {
  final kind = imageKindOf(bytes);
  if (kind == ImageKind.other ||
      (kind == ImageKind.png && bytes.length <= _smallPng)) {
    return PreparedImage(bytes);
  }
  try {
    final result = await compress(bytes,
        maxWidth: kUploadImageMaxWidth, quality: kUploadImageQuality);
    if (imageKindOf(result) == ImageKind.jpeg) {
      return _jpeg(result);
    }
  } catch (error) {
    debugPrint('Image compression is unavailable: $error');
  }
  if (kind == ImageKind.jpeg) {
    return _jpeg(removeJpegPrivateData(bytes));
  }
  return PreparedImage(bytes);
}

/// The same photo in smaller widths. Empty when this device cannot make them.
Future<Map<int, Uint8List>> smallerPhotos(
  PreparedImage image,
  List<int> widths, {
  ImageCompressor compress = _compress,
}) async {
  final full = image.width;
  if (!image.isJpeg || full == null) return const {};
  final smaller = <int, Uint8List>{};
  try {
    for (final width in widths.where((width) => width < full)) {
      final bytes =
          await compress(image.bytes, maxWidth: width, quality: 78);
      if (jpegSize(bytes)?.$1 != width) return const {};
      smaller[width] = bytes;
    }
  } catch (error) {
    debugPrint('Smaller photos are unavailable: $error');
    return const {};
  }
  return smaller;
}

PreparedImage _jpeg(Uint8List bytes) {
  final size = jpegSize(bytes);
  return PreparedImage(bytes, isJpeg: true, width: size?.$1, height: size?.$2);
}

/// Width and height as people see the photo, read from the file itself so it
/// works the same on phones and on the web.
(int, int)? jpegSize(Uint8List b) {
  if (imageKindOf(b) != ImageKind.jpeg) return null;
  int? orientation;
  var i = 2;
  while (i + 9 <= b.length && b[i] == 0xff) {
    final marker = b[i + 1];
    if (marker == 0xff) {
      i++;
      continue;
    }
    if (marker == 0xda) return null;
    final length = b[i + 2] << 8 | b[i + 3];
    if (length < 2 || i + 2 + length > b.length) return null;
    if (marker == 0xe1) {
      orientation ??=
          _orientation(Uint8List.sublistView(b, i + 4, i + 2 + length));
    }
    final isFrame = marker >= 0xc0 &&
        marker <= 0xcf &&
        marker != 0xc4 &&
        marker != 0xc8 &&
        marker != 0xcc;
    if (isFrame) {
      final height = b[i + 5] << 8 | b[i + 6];
      final width = b[i + 7] << 8 | b[i + 8];
      if (width == 0 || height == 0) return null;
      final sideways = (orientation ?? 1) >= 5;
      return sideways ? (height, width) : (width, height);
    }
    i += 2 + length;
  }
  return null;
}

/// Removes EXIF, XMP and comments from a JPEG without touching the picture.
/// Only the "which way is up" value is kept, or the photo would turn sideways.
Uint8List removeJpegPrivateData(Uint8List bytes) {
  if (imageKindOf(bytes) != ImageKind.jpeg) return bytes;
  final kept = BytesBuilder(copy: false);
  int? orientation;
  var i = 2;
  while (i + 4 <= bytes.length && bytes[i] == 0xff) {
    final marker = bytes[i + 1];
    if (marker == 0xff) {
      i++;
      continue;
    }
    if (marker == 0xda) break;
    final end = i + 2 + (bytes[i + 2] << 8 | bytes[i + 3]);
    if (end > bytes.length || end < i + 4) return bytes;
    // APP1 = EXIF/XMP, APP13 = photo editor data, COM = comment.
    if (marker == 0xe1) {
      orientation ??= _orientation(Uint8List.sublistView(bytes, i + 4, end));
    } else if (marker != 0xed && marker != 0xfe) {
      kept.add(Uint8List.sublistView(bytes, i, end));
    }
    i = end;
  }
  final result = BytesBuilder(copy: false)..add(const [0xff, 0xd8]);
  if (orientation != null && orientation > 1 && orientation <= 8) {
    result.add([
      0xff, 0xe1, 0, 34, // segment
      0x45, 0x78, 0x69, 0x66, 0, 0, // Exif
      0x4d, 0x4d, 0, 42, 0, 0, 0, 8, // big endian, first list at 8
      0, 1, 0x01, 0x12, 0, 3, 0, 0, 0, 1, 0, orientation, 0, 0,
      0, 0, 0, 0,
    ]);
  }
  result
    ..add(kept.takeBytes())
    ..add(Uint8List.sublistView(bytes, i));
  return result.takeBytes();
}

int? _orientation(Uint8List app1) {
  if (app1.length < 14 || String.fromCharCodes(app1, 0, 4) != 'Exif') {
    return null;
  }
  try {
    final tiff = ByteData.sublistView(app1, 6);
    final endian = tiff.getUint8(0) == 0x49 ? Endian.little : Endian.big;
    final list = tiff.getUint32(4, endian);
    final count = tiff.getUint16(list, endian);
    for (var n = 0; n < count; n++) {
      final entry = list + 2 + n * 12;
      if (tiff.getUint16(entry, endian) == 0x0112) {
        return tiff.getUint16(entry + 8, endian);
      }
    }
  } on RangeError {
    return null;
  }
  return null;
}

/// Sizes of photos sent in this session, for the post that will use them.
class UploadedImageSizes {
  UploadedImageSizes._();
  static final Map<String, (int, int)> _sizes = {};

  static (int, int)? of(String? url) => _sizes[url];

  static void remember(String url, PreparedImage image) {
    final width = image.width, height = image.height;
    if (width == null || height == null) return;
    if (_sizes.length >= 50) _sizes.remove(_sizes.keys.first);
    _sizes[url] = (width, height);
  }
}
