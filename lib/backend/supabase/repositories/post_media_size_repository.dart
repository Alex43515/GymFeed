import 'package:supabase_flutter/supabase_flutter.dart';

import '/backend/media/photo_sizes.dart';
import '/components/post_media_frame/post_media_frame.dart';

typedef PostMediaSizeLoader = Future<List<dynamic>> Function(
    List<String> postIds);

/// Loads stored photo and video shapes before a list is shown, so posts keep
/// their height while the media downloads.
///
/// This is only a hint. When it is slow or missing, [PostMediaFrame] measures
/// the media itself, so a failure must never block the feed.
class PostMediaSizeRepository {
  PostMediaSizeRepository({PostMediaSizeLoader? load})
      : _load = load ?? _loadFromServer;

  static final PostMediaSizeRepository instance = PostMediaSizeRepository();

  static const _timeout = Duration(milliseconds: 700);
  final PostMediaSizeLoader _load;
  bool _unavailable = false;

  static Future<List<dynamic>> _loadFromServer(List<String> postIds) async =>
      await Supabase.instance.client
          .rpc('post_media_sizes', params: {'p_post_ids': postIds}) as List;

  /// [mediaUrls] maps a post id to the photo or video it shows, [stillUrls] to
  /// its photo or the cover of its video.
  Future<void> prepare(
    Map<String, String> mediaUrls, {
    Map<String, String> stillUrls = const {},
  }) async {
    if (_unavailable) return;
    final urls = {
      for (final MapEntry(key: id, value: url) in mediaUrls.entries)
        if (url.isNotEmpty && MediaAspectRatioCache.read(url) == null) id: url,
    };
    if (urls.isEmpty) return;
    try {
      final rows = await _load(urls.keys.toList()).timeout(_timeout);
      for (final row in rows.whereType<Map>()) {
        final url = urls[row['post_id']];
        final ratio =
            mediaAspectRatio(row['width'] as num?, row['height'] as num?);
        if (url != null && ratio != null) {
          MediaAspectRatioCache.write(url, ratio);
        }
        PhotoPreviews.remember(
          stillUrls[row['post_id']] ?? url ?? '',
          row['blurhash'] as String?,
        );
      }
    } on PostgrestException catch (error) {
      // The function is not deployed yet: do not ask again for every page.
      if (error.code == 'PGRST202') _unavailable = true;
    } catch (_) {
      // Slow or offline: the frame measures the media instead.
    }
  }
}
