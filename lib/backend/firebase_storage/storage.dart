import 'package:flutter/foundation.dart';
import 'package:mime_type/mime_type.dart';
import 'package:uuid/uuid.dart';

import '/backend/media/image_upload_preparation.dart';
import '/backend/media/photo_sizes.dart';
import '/backend/supabase/supabase.dart';
import '/components/post_media_frame/post_media_frame.dart';

const _uuid = Uuid();

/// Uploads bytes to **Supabase Storage** and returns a public URL.
///
/// This replaces the former Firebase Storage implementation. The app now
/// authenticates with Supabase, so Firebase Storage rejected every write
/// (there is no signed-in Firebase user) — which is why photo uploads broke.
///
/// Storage RLS on the `images` bucket requires the object key to begin with the
/// caller's uid, so the FlutterFlow-generated [path]
/// (e.g. `users/<uid>/uploads/<ts>.jpg`) is used only to derive the file
/// extension; the real object key becomes `<uid>/<uuid>.<ext>`.
///
/// With [forPost] a photo is also stored smaller for lists and grids, and its
/// blurred preview is remembered in [PhotoPreviews].
Future<String?> uploadData(
  String path,
  Uint8List data, {
  bool forPost = false,
}) async {
  final uid = supabase.auth.currentUser?.id;
  if (uid == null) {
    debugPrint('uploadData: no authenticated Supabase user — cannot upload.');
    return null;
  }

  final image = await prepareImageForUpload(data);
  final ext = image.isJpeg ? 'jpg' : _extensionOf(path);
  final contentType =
      image.isJpeg ? 'image/jpeg' : mime(path) ?? _contentTypeForExt(ext);
  final name = '$uid/${_uuid.v4()}';
  var key = '$name.$ext';
  String? preview;

  try {
    if (forPost) {
      final smaller = await smallerPhotos(image, kSmallerPhotoWidths);
      if (smaller.isNotEmpty) {
        preview = blurhashOf(smaller.values.last);
        // First, because the name of the large one promises them.
        try {
          await Future.wait([
            for (final MapEntry(key: width, value: bytes) in smaller.entries)
              supabase.storage.from('images').uploadBinary(
                    '${name}_w$width.jpg',
                    bytes,
                    fileOptions: const FileOptions(
                        contentType: 'image/jpeg',
                        upsert: true,
                        cacheControl: '31536000'),
                  ),
          ]);
          key = photoNameWithWidths(name, [image.width!, ...smaller.keys]);
        } catch (error) {
          debugPrint('Smaller photos were not stored: $error');
        }
      }
    }
    await supabase.storage.from('images').uploadBinary(
          key,
          image.bytes,
          // Every upload gets a new name, so phones may keep it for a year.
          fileOptions: FileOptions(
              contentType: contentType, upsert: true, cacheControl: '31536000'),
        );
    final url = supabase.storage.from('images').getPublicUrl(key);
    UploadedImageSizes.remember(url, image);
    PhotoPreviews.remember(url, preview);
    final ratio = mediaAspectRatio(image.width, image.height);
    if (ratio != null) MediaAspectRatioCache.write(url, ratio);
    return url;
  } catch (e) {
    // Surface the real reason (missing bucket, RLS denial, size limit, …) so
    // failures are diagnosable instead of a silent "Upload failed".
    debugPrint(
        'uploadData: Supabase Storage upload to "images/$key" failed: $e');
    return null;
  }
}

String _extensionOf(String path) {
  final dot = path.lastIndexOf('.');
  final ext = dot == -1 ? '' : path.substring(dot + 1).toLowerCase();
  return ext.isEmpty ? 'jpg' : ext;
}

String _contentTypeForExt(String ext) {
  switch (ext) {
    case 'png':
      return 'image/png';
    case 'gif':
      return 'image/gif';
    case 'webp':
      return 'image/webp';
    case 'heic':
      return 'image/heic';
    case 'mp4':
      return 'video/mp4';
    case 'jpg':
    case 'jpeg':
    default:
      return 'image/jpeg';
  }
}
