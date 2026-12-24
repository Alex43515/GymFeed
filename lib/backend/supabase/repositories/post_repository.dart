import 'package:flutter/foundation.dart';

import '/backend/media/image_upload_preparation.dart';
import '/backend/media/photo_sizes.dart';
import '/backend/media/post_draft.dart';
import '/backend/media/video_file_size.dart';
import '/backend/supabase/supabase.dart';
import '/backend/supabase/database/feed_item.dart';
import '/backend/supabase/repositories/post_media_repository.dart';
import '/backend/supabase/repositories/sticker_repository.dart';
import '/backend/supabase/repositories/profile_repository.dart';

/// Feed, reels, and post writes. The read path uses the keyset-paginated
/// `feed_page()` RPC — one round-trip, no N+1 — replacing the old reels screen
/// that streamed the entire collection.
class PostRepository {
  SupabaseClient get _db => supabase;
  String? get _uid => _db.auth.currentUser?.id;

  /// Home feed / reels page. Pass the `createdAt` of the last item you have as
  /// `before` to fetch the next page (keyset pagination).
  Future<List<FeedItem>> feedPage({DateTime? before, int limit = 10}) async {
    final rows = await _db.rpc('feed_page', params: {
      'p_before': before?.toIso8601String(),
      'p_limit': limit,
    });
    return (rows as List)
        .map((r) => FeedItem(r as Map<String, dynamic>))
        .toList();
  }

  Future<void> likePost(String postId) async {
    final uid = _requireUid();
    await _db.from('post_likes').upsert(
      {'post_id': postId, 'user_id': uid},
      onConflict: 'post_id,user_id',
      ignoreDuplicates: true,
    );
  }

  Future<void> unlikePost(String postId) async {
    final uid = _requireUid();
    await _db
        .from('post_likes')
        .delete()
        .eq('post_id', postId)
        .eq('user_id', uid);
  }

  /// Soft delete (schema keeps posts with a `deleted` flag).
  Future<void> deletePost(String postId) async {
    final uid = _requireUid();
    final updated = await _db
        .from('posts')
        .update({'deleted': true})
        .eq('id', postId)
        .eq('user_id', uid)
        .select('id')
        .maybeSingle();
    if (updated == null) {
      throw StateError('Post was not found or is not owned by this user.');
    }
  }

  /// Enable or disable interactions on an owned post.
  ///
  /// The explicit owner filter mirrors RLS and the selected row makes a denied
  /// or stale write observable to the UI instead of silently looking successful.
  Future<void> updateInteractionPermissions(
    String postId, {
    bool? allowComments,
    bool? allowLikes,
  }) async {
    final uid = _requireUid();
    final fields = <String, dynamic>{
      if (allowComments != null) 'allow_comments': allowComments,
      if (allowLikes != null) 'allow_likes': allowLikes,
    };
    if (fields.isEmpty) return;

    final updated = await _db
        .from('posts')
        .update(fields)
        .eq('id', postId)
        .eq('user_id', uid)
        .select('id')
        .maybeSingle();
    if (updated == null) {
      throw StateError('Post was not found or is not owned by this user.');
    }
  }

  /// Create a post. Media is stored as direct URLs (Supabase Storage for photos,
  /// Bunny HLS for video) in `legacy_photo_url`/`legacy_video_url`; `feed_page`
  /// coalesces to these when no `media_assets` id is linked. NOT NULL text
  /// columns fall back to their DB defaults.
  ///
  /// [otherMedia] are the photos and videos after the first one.
  ///
  /// With an [id] it can be called again after a lost answer or a failure and
  /// still makes one post.
  Future<String> createPost({
    String? id,
    List<PostMediaItem> otherMedia = const [],
    List<MediaSticker> stickers = const [],
    String caption = '',
    String? photoUrl,
    String? videoUrl,
    String? videoThumbnail,
    String? videoAssetId,
    bool foodPost = false,
    String? location,
    bool allowComments = true,
    bool allowLikes = true,
    // Food-post fields
    String? foodTitle,
    String? foodDescription,
    String? recipe,
    String? nutritionFacts,
    String? cookingTime,
    String? mealType,
    int? calories,
    int? protein,
    String? fats,
    String? carbs,
    // Call-to-action
    bool callToActionEnabled = false,
    String? callToActionText,
    String? callToActionLink,
    String? labels,
    List<String> taggedUserIds = const [],
    (int, int)? mediaSize,
    String? blurhash,
  }) async {
    final uid = _requireUid();
    var again = false;
    final values = {
          if (id != null) 'id': id,
          'user_id': uid,
          'caption': caption,
          'food_post': foodPost,
          'allow_comments': allowComments,
          'allow_likes': allowLikes,
          if (photoUrl != null && photoUrl.isNotEmpty)
            'legacy_photo_url': photoUrl,
          if (videoUrl != null && videoUrl.isNotEmpty)
            'legacy_video_url': videoUrl,
          if (videoAssetId != null && videoAssetId.isNotEmpty)
            'video_asset_id': videoAssetId,
          if (videoThumbnail != null && videoThumbnail.isNotEmpty)
            'video_thumbnail': videoThumbnail,
          if (location != null && location.isNotEmpty) 'location': location,
          if (foodTitle != null) 'food_title': foodTitle,
          if (foodDescription != null) 'food_description': foodDescription,
          if (recipe != null) 'recipe': recipe,
          if (nutritionFacts != null) 'nutrition_facts': nutritionFacts,
          if (cookingTime != null) 'cooking_time': cookingTime,
          if (mealType != null) 'meal_type': mealType,
          if (calories != null) 'calories': calories,
          if (protein != null) 'protein': protein,
          if (fats != null) 'fats': fats,
          if (carbs != null) 'carbs': carbs,
          if (callToActionEnabled) 'call_to_action_enabled': true,
          if (callToActionText != null) 'call_to_action_text': callToActionText,
          if (callToActionLink != null) 'call_to_action_link': callToActionLink,
          if (labels != null) 'labels': labels,
    };
    Map<String, dynamic> row;
    try {
      row = await _db.from('posts').insert(values).select('id').single();
    } on PostgrestException catch (error) {
      if (id == null || error.code != '23505') rethrow;
      // An earlier try got this far.
      row = await _db
          .from('posts')
          .select('id')
          .eq('id', id)
          .eq('user_id', uid)
          .single();
      again = true;
    }
    final postId = row['id'] as String;
    if (otherMedia.isNotEmpty || stickers.isNotEmpty) {
      try {
        if (otherMedia.isNotEmpty) {
          await PostMediaRepository.instance.save(postId, otherMedia);
        }
        if (stickers.isNotEmpty) {
          await StickerRepository.instance.savePost(postId, stickers);
        }
      } catch (_) {
        // Never leave a post up with only a part of it.
        await deletePost(postId);
        rethrow;
      }
    }
    if (again) {
      await _db
          .from('posts')
          .update({'deleted': false})
          .eq('id', postId)
          .eq('user_id', uid);
    }
    await _replaceTags(postId, taggedUserIds);
    await _saveMediaSize(
      postId,
      photoUrl: photoUrl,
      videoUrl: videoUrl,
      thumbnailUrl: videoThumbnail,
      known: mediaSize,
      blurhash: blurhash,
    );
    return postId;
  }

  /// Shares a draft with its uploaded photos and videos.
  Future<void> publish(PostDraft draft, List<PostMediaItem> items) {
    final fields = draft.fields;
    final first = items.first;
    String? text(String name) => fields[name] as String?;
    return createPost(
      id: draft.id,
      caption: text('caption') ?? '',
      photoUrl: first.isVideo ? null : first.photoUrl,
      videoUrl: first.videoUrl,
      videoThumbnail: first.thumbnailUrl,
      videoAssetId: first.videoAssetId,
      otherMedia: items.skip(1).toList(),
      stickers: [
        for (final (i, media) in draft.media.indexed)
          for (final sticker in media.stickers) sticker.copyWith(position: i),
      ],
      // From the draft itself: after a restart nothing else remembers it.
      mediaSize: switch ((first.width, first.height)) {
        (final int width, final int height) => (width, height),
        _ => null,
      },
      blurhash: first.blurhash,
      foodPost: draft.food,
      allowComments: fields['allow_comments'] != false,
      allowLikes: fields['allow_likes'] != false,
      location: text('location'),
      callToActionEnabled: fields['call_to_action_enabled'] == true,
      callToActionText: text('call_to_action_text'),
      callToActionLink: text('call_to_action_link'),
      labels: text('labels'),
      foodTitle: text('food_title'),
      foodDescription: text('recipe'),
      recipe: text('recipe'),
      nutritionFacts: text('nutrition_facts'),
      cookingTime: text('cooking_time'),
      mealType: text('meal_type'),
      calories: int.tryParse(text('calories') ?? ''),
      protein: int.tryParse(text('protein') ?? ''),
      carbs: text('carbs'),
      fats: text('fats'),
      taggedUserIds: [
        for (final id in (fields['tagged'] as List?) ?? const []) id as String,
      ],
    );
  }

  /// Edit an owned post. Food metadata lives on the same `posts` row, so the
  /// editor can update regular and food posts without a legacy split path.
  Future<void> updatePost(
    String postId, {
    String? caption,
    String? location,
    String? foodTitle,
    String? foodDescription,
    String? recipe,
    String? nutritionFacts,
    String? cookingTime,
    String? mealType,
    int? calories,
    int? protein,
    String? fats,
    String? carbs,
    bool replaceMedia = false,
    List<PostMediaItem>? otherMedia,
    List<MediaSticker>? stickers,
    String? photoUrl,
    String? videoUrl,
    String? videoThumbnail,
    String? videoAssetId,
    bool? callToActionEnabled,
    String? callToActionText,
    String? callToActionLink,
    List<String>? taggedUserIds,
  }) async {
    final uid = _requireUid();
    final updated = await _db
        .from('posts')
        .update({
          if (caption != null) 'caption': caption,
          if (location != null) 'location': location,
          if (foodTitle != null) 'food_title': foodTitle,
          if (foodDescription != null) 'food_description': foodDescription,
          if (recipe != null) 'recipe': recipe,
          if (nutritionFacts != null) 'nutrition_facts': nutritionFacts,
          if (cookingTime != null) 'cooking_time': cookingTime,
          if (mealType != null) 'meal_type': mealType,
          if (calories != null) 'calories': calories,
          if (protein != null) 'protein': protein,
          if (fats != null) 'fats': fats,
          if (carbs != null) 'carbs': carbs,
          // These columns are never null in the database.
          if (replaceMedia) 'legacy_photo_url': photoUrl ?? '',
          if (replaceMedia) 'legacy_video_url': videoUrl ?? '',
          if (replaceMedia) 'video_thumbnail': videoThumbnail ?? '',
          if (replaceMedia) 'video_asset_id': videoAssetId,
          if (callToActionEnabled != null)
            'call_to_action_enabled': callToActionEnabled,
          if (callToActionText != null) 'call_to_action_text': callToActionText,
          if (callToActionLink != null) 'call_to_action_link': callToActionLink,
        })
        .eq('id', postId)
        .eq('user_id', uid)
        .select('id')
        .maybeSingle();
    if (updated == null) {
      throw StateError('Post was not found or is not owned by this user.');
    }
    if (otherMedia != null) {
      await PostMediaRepository.instance.save(postId, otherMedia);
    }
    if (stickers != null) {
      await StickerRepository.instance.savePost(postId, stickers);
    }
    if (taggedUserIds != null) await _replaceTags(postId, taggedUserIds);
    if (replaceMedia) {
      await _saveMediaSize(
        postId,
        photoUrl: photoUrl,
        videoUrl: videoUrl,
        thumbnailUrl: videoThumbnail,
      );
    }
  }

  /// Stores the photo's or video's shape so other phones reserve the right space. A post
  /// is complete without it, so a failure here is not an error for the user.
  Future<void> _saveMediaSize(
    String postId, {
    String? photoUrl,
    String? videoUrl,
    String? thumbnailUrl,
    (int, int)? known,
    String? blurhash,
  }) async {
    final isPhoto = videoUrl == null || videoUrl.isEmpty;
    final size = known ??
        (isPhoto
            ? UploadedImageSizes.of(photoUrl)
            : UploadedVideoSizes.of(videoUrl));
    final preview =
        blurhash ?? PhotoPreviews.hashOf(isPhoto ? photoUrl : thumbnailUrl);
    if (size == null && preview == null) return;
    try {
      await _db
          .from('posts')
          .update({
            if (size != null) 'media_width': size.$1,
            if (size != null) 'media_height': size.$2,
            if (preview != null) 'media_blurhash': preview,
          })
          .eq('id', postId)
          .eq('user_id', _requireUid());
    } catch (error) {
      debugPrint('Media size was not saved: $error');
    }
  }

  Future<void> _replaceTags(String postId, Iterable<String> userIds) async {
    await _db.from('post_tags').delete().eq('post_id', postId);
    final uid = _uid;
    final normalized = userIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty && id != uid)
        .toSet();
    if (normalized.isEmpty) return;
    await _db.from('post_tags').insert([
      for (final userId in normalized) {'post_id': postId, 'user_id': userId},
    ]);
  }

  /// Posts authored by a given user (their profile grid), newest first.
  Future<List<Map<String, dynamic>>> byUser(String userId,
      {int limit = 30, DateTime? before}) async {
    if (!await ProfileRepository().canViewAccount(userId)) return const [];
    var q =
        _db.from('posts').select().eq('user_id', userId).eq('deleted', false);
    if (before != null)
      q = q.lt('created_at', before.toUtc().toIso8601String());
    final rows = await q.order('created_at', ascending: false).limit(limit);
    return (rows as List).cast<Map<String, dynamic>>();
  }

  /// Visible, undeleted posts selected from an author's profile.
  Future<List<Map<String, dynamic>>> postsByAuthorAndIds(
      String userId, List<String> ids) async {
    if (ids.isEmpty || !await ProfileRepository().canViewAccount(userId)) {
      return const [];
    }
    return await _db
        .from('posts')
        .select()
        .eq('user_id', userId)
        .eq('deleted', false)
        .inFilter('id', ids);
  }

  /// A single post row by id (for the post detail screen).
  Future<Map<String, dynamic>?> getById(String postId) async {
    final row = await _db.from('posts').select().eq('id', postId).maybeSingle();
    if (row == null) return null;
    final authorId = (row['user_id'] ?? '').toString();
    if (!await ProfileRepository().canViewAccount(authorId)) return null;
    return row;
  }

  /// Whether the current user has liked a post.
  Future<bool> isLiked(String postId) async {
    final uid = _uid;
    if (uid == null) return false;
    final row = await _db
        .from('post_likes')
        .select('post_id')
        .eq('post_id', postId)
        .eq('user_id', uid)
        .maybeSingle();
    return row != null;
  }

  String _requireUid() {
    final uid = _uid;
    if (uid == null)
      throw StateError('No authenticated user for a post write.');
    return uid;
  }
}
