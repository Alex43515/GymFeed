import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '/backend/media/photo_sizes.dart';
import '/components/post_media_frame/post_media_frame.dart';

/// One photo or video of a post.
@immutable
class PostMediaItem {
  const PostMediaItem({
    this.photoUrl = '',
    this.videoUrl = '',
    this.thumbnailUrl = '',
    this.videoAssetId,
    this.width,
    this.height,
    this.blurhash,
  });

  PostMediaItem.fromRow(Map<dynamic, dynamic> row)
      : this(
          photoUrl: (row['photo_url'] ?? '') as String,
          videoUrl: (row['video_url'] ?? '') as String,
          thumbnailUrl: (row['video_thumbnail'] ?? '') as String,
          videoAssetId: row['video_asset_id'] as String?,
          width: (row['width'] as num?)?.toInt(),
          height: (row['height'] as num?)?.toInt(),
          blurhash: row['blurhash'] as String?,
        );

  final String photoUrl;
  final String videoUrl;
  final String thumbnailUrl;
  final String? videoAssetId;
  final int? width;
  final int? height;

  /// A tiny blurred preview.
  final String? blurhash;

  bool get isVideo => videoUrl.isNotEmpty;
  double? get ratio => mediaAspectRatio(width, height);

  /// The same video with another picture in front.
  PostMediaItem withCover(String url, {String? blurhash}) => PostMediaItem(
        videoUrl: videoUrl,
        thumbnailUrl: url,
        videoAssetId: videoAssetId,
        width: width,
        height: height,
        blurhash: blurhash,
      );

  Map<String, Object?> toRow() => {
        'photo_url': isVideo ? '' : photoUrl,
        'video_url': videoUrl,
        'video_thumbnail': thumbnailUrl,
        'video_asset_id': videoAssetId,
        'width': width,
        'height': height,
        'blurhash': blurhash,
      };
}

typedef PostMediaLoader = Future<List<dynamic>> Function(List<String> postIds);

/// The photos and videos of a post after its first one, which is stored on the
/// post itself. Most posts have none, so many posts are asked about at once
/// and every answer is remembered.
class PostMediaRepository extends ChangeNotifier {
  PostMediaRepository({PostMediaLoader? load})
      : _load = load ?? _loadFromServer;

  static PostMediaRepository instance = PostMediaRepository();

  /// Together with the first one.
  static const most = 10;
  static const _capacity = 1000;
  static const _atOnce = 100;

  final PostMediaLoader _load;
  final _known = <String, List<PostMediaItem>>{};
  final _asked = <String>{};
  final _waiting = <String>{};
  bool _unavailable = false;

  static Future<List<dynamic>> _loadFromServer(List<String> postIds) =>
      Supabase.instance.client
          .from('post_media')
          .select()
          .inFilter('post_id', postIds)
          .order('position');

  /// What is known now. Asks the server when nothing is, and tells listeners.
  List<PostMediaItem> of(String postId) {
    final known = _known[postId];
    if (known != null) return known;
    if (postId.isNotEmpty && !_unavailable && !_asked.contains(postId)) {
      if (_waiting.isEmpty) scheduleMicrotask(_askWaiting);
      _waiting.add(postId);
    }
    return const [];
  }

  Future<void> _askWaiting() async {
    final ids = _waiting.toList();
    _waiting.clear();
    await prepare(ids);
  }

  /// Loads the posts of a list before it is shown. Never fails: without an
  /// answer a post shows its first photo or video.
  Future<void> prepare(Iterable<String> postIds) async {
    if (_unavailable) return;
    final ids = {
      for (final id in postIds)
        if (id.isNotEmpty && !_known.containsKey(id) && _asked.add(id)) id,
    }.toList();
    for (var i = 0; i < ids.length; i += _atOnce) {
      await _ask(ids.skip(i).take(_atOnce).toList());
    }
  }

  Future<void> _ask(List<String> ids) async {
    try {
      final rows = await _load(ids).timeout(const Duration(seconds: 8));
      final found = {for (final id in ids) id: <PostMediaItem>[]};
      for (final row in rows.whereType<Map>()) {
        final item = PostMediaItem.fromRow(row);
        found[row['post_id']]?.add(item);
        PhotoPreviews.remember(
            item.isVideo ? item.thumbnailUrl : item.photoUrl, item.blurhash);
      }
      found.forEach(_remember);
      if (found.values.any((items) => items.isNotEmpty)) notifyListeners();
    } on PostgrestException catch (error) {
      // The table is not there yet: do not ask again for every post.
      if (const {'PGRST205', '42P01'}.contains(error.code)) _unavailable = true;
      debugPrint('Post media failed: ${error.message}');
    } catch (error) {
      debugPrint('Post media failed: $error');
    } finally {
      _asked.removeAll(ids);
    }
  }

  void _remember(String postId, List<PostMediaItem> items) {
    _known.remove(postId);
    _known[postId] = List.unmodifiable(items);
    if (_known.length > _capacity) _known.remove(_known.keys.first);
  }

  /// Waits for the answer, for a screen that is about to change it. Fails when
  /// there is none, so that nothing is thrown away by mistake.
  Future<List<PostMediaItem>> load(String postId) async {
    final known = _known[postId];
    if (known != null) return known;
    if (_unavailable) return const [];
    final List<dynamic> rows;
    try {
      rows = await _load([postId]).timeout(const Duration(seconds: 15));
    } on PostgrestException catch (error) {
      if (!const {'PGRST205', '42P01'}.contains(error.code)) rethrow;
      _unavailable = true;
      return const [];
    }
    _remember(postId, [
      for (final row in rows.whereType<Map>()) PostMediaItem.fromRow(row),
    ]);
    return _known[postId]!;
  }

  /// Stores everything after the first photo or video.
  Future<void> save(String postId, List<PostMediaItem> others) async {
    if (_unavailable && others.isEmpty) return;
    await Supabase.instance.client.rpc('set_post_media', params: {
      'p_post_id': postId,
      'p_items': [for (final item in others) item.toRow()],
    });
    _remember(postId, others);
    notifyListeners();
  }
}
