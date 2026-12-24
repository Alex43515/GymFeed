import 'dart:typed_data';

/// The width and height at which an MP4 or MOV file is shown, or null when
/// the file does not say.
///
/// Phones often store an upright video lying down, with a note to turn it.
/// Bunny reports the stored size without that note, so an upright video would
/// get a wide frame.
(int, int)? shownVideoSize(Uint8List file) {
  try {
    final data = ByteData.sublistView(file);
    for (final movie in _boxes(data, 0, data.lengthInBytes, 'moov')) {
      for (final track in _boxes(data, movie.$1, movie.$2, 'trak')) {
        for (final header in _boxes(data, track.$1, track.$2, 'tkhd')) {
          final size = _size(data, header.$1);
          // A sound track has no size.
          if (size != null) return size;
        }
      }
    }
  } on RangeError {
    // Cut off or not a video file.
  }
  return null;
}

(int, int)? _size(ByteData data, int start) {
  // Version 1 has longer times in front.
  final matrix = start + (data.getUint8(start) == 1 ? 52 : 40);
  final width = data.getUint32(matrix + 36) >> 16;
  final height = data.getUint32(matrix + 40) >> 16;
  if (width == 0 || height == 0) return null;
  final turned = data.getInt32(matrix) == 0 && data.getInt32(matrix + 4) != 0;
  return turned ? (height, width) : (width, height);
}

/// Where the contents of each box called [type] start and end.
Iterable<(int, int)> _boxes(
  ByteData data,
  int start,
  int end,
  String type,
) sync* {
  var at = start;
  while (at + 8 <= end) {
    var length = data.getUint32(at);
    var header = 8;
    if (length == 1) {
      // Two halves: a browser cannot read 64 bits at once.
      length = data.getUint32(at + 8) * 0x100000000 + data.getUint32(at + 12);
      header = 16;
    } else if (length == 0) {
      length = end - at;
    }
    if (length < header || at + length > end) return;
    final name = String.fromCharCodes([
      for (var i = 4; i < 8; i++) data.getUint8(at + i),
    ]);
    if (name == type) yield (at + header, at + length);
    at += length;
  }
}

/// Remembers the shape of videos sent from this phone, for saving their post.
class UploadedVideoSizes {
  UploadedVideoSizes._();
  static final Map<String, (int, int)> _sizes = {};

  static (int, int)? of(String? url) => _sizes[url];

  static void remember(String url, Uint8List file) {
    final size = shownVideoSize(file);
    if (size == null) return;
    if (_sizes.length >= 50) _sizes.remove(_sizes.keys.first);
    _sizes[url] = size;
  }
}
