import 'dart:math' as math;

import 'package:blurhash_dart/blurhash_dart.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

/// Photos of posts are stored in up to three widths, so that a small tile does
/// not download a large file. The name of the largest one lists all of them:
/// `<name>_w1440_1080_480.jpg` stands next to `<name>_w1080.jpg` and
/// `<name>_w480.jpg`. Older photos have no list and are used as they are.
const kSmallerPhotoWidths = [1080, 480];

final _listed = RegExp(r'^(.*)_w(\d+(?:_\d+)+)\.jpg$');

String photoNameWithWidths(String name, List<int> widths) =>
    '${name}_w${widths.join('_')}.jpg';

/// The smallest stored version that still looks sharp at [pixels].
String photoFor(String url, int pixels) {
  final query = url.indexOf('?');
  final path = query < 0 ? url : url.substring(0, query);
  final match = _listed.firstMatch(path);
  if (match == null) return url;
  final widths = match[2]!.split('_').map(int.parse).toList();
  // A difference of a few percent cannot be seen.
  final enough = widths.skip(1).where((width) => width >= pixels * 0.85);
  if (enough.isEmpty) return url;
  return '${match[1]}_w${enough.reduce(math.min)}.jpg'
      '${query < 0 ? '' : url.substring(query)}';
}

/// The tiny text that stands for a blurred version of [jpeg].
String? blurhashOf(Uint8List jpeg) {
  try {
    final picture = img.decodeJpg(jpeg);
    if (picture == null) return null;
    final small = img.copyResize(picture,
        width: 32, interpolation: img.Interpolation.average);
    final tall = small.height >= small.width;
    return BlurHash.encode(small, numCompX: tall ? 3 : 4, numCompY: tall ? 4 : 3)
        .hash;
  } catch (error) {
    debugPrint('No preview for this photo: $error');
    return null;
  }
}

/// Blurred previews by the address of the photo they stand for.
class PhotoPreviews {
  PhotoPreviews._();

  static const _most = 500;
  static final _hashes = <String, String>{};
  static final _pictures = <String, Uint8List>{};

  static String? hashOf(String? url) => _hashes[url];

  static void remember(String url, String? hash) {
    if (url.isEmpty || hash == null || hash.isEmpty) return;
    _hashes.remove(url);
    _hashes[url] = hash;
    if (_hashes.length > _most) _pictures.remove(_hashes.remove(_hashes.keys.first));
  }

  static Uint8List? pictureOf(String? url) {
    final hash = _hashes[url];
    if (hash == null) return null;
    try {
      return _pictures[hash] ??=
          img.encodePng(BlurHash.decode(hash).toImage(24, 24));
    } catch (_) {
      _hashes.remove(url);
      return null;
    }
  }
}

/// Shows the blurred preview of [url], or nothing when there is none.
class PhotoPreview extends StatelessWidget {
  const PhotoPreview({super.key, required this.url, this.fit = BoxFit.cover});
  final String url;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final picture = PhotoPreviews.pictureOf(url);
    if (picture == null) return const SizedBox.expand();
    return SizedBox.expand(
      child: Image.memory(
        picture,
        // It has the photo's colours, not its shape.
        fit: BoxFit.fill,
        filterQuality: FilterQuality.high,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
      ),
    );
  }
}
