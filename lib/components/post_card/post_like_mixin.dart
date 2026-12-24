import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '/backend/backend.dart';
import '/backend/supabase/repositories/post_repository.dart';
import '/components/home_post_engagement/home_post_engagement_widget.dart';
import '/flutter_flow/app_localization.dart';

/// One like state for a post card, so a double tap on the photo and the like
/// button below it always agree.
mixin PostLikeMixin<T extends StatefulWidget> on State<T> {
  PostsRecord get likePost;
  bool get likesAllowed;
  bool get commentsAllowed;

  bool liked = false;
  int likeCount = 0;
  int commentCount = 0;

  /// Goes up on every double tap; [LikeBurst] plays each time.
  final likeBursts = ValueNotifier<int>(0);

  /// What the server has, while a change is being saved.
  bool _savedLike = false;
  Future<void>? _savingLike;

  /// Changes with every like, so an older answer cannot undo a newer tap.
  int _likeVersion = 0;

  /// Test seam; the app saves with [PostRepository].
  @protected
  Future<void> saveLike(String postId, bool like) => like
      ? PostRepository().likePost(postId)
      : PostRepository().unlikePost(postId);

  @override
  void dispose() {
    likeBursts.dispose();
    super.dispose();
  }

  void readLikeState() {
    final data = HomePostEngagementData.fromPost(likePost);
    liked = data.likedByCurrentUser;
    likeCount = data.likeCount;
    commentCount = data.commentCount;
  }

  HomePostEngagementData get engagement => HomePostEngagementData(
    postId: likePost.reference.id,
    likeCount: likeCount,
    commentCount: commentCount,
    likedByCurrentUser: liked,
    allowLikes: likesAllowed,
    allowComments: commentsAllowed,
    sourcePost: likePost,
  );

  /// Shows the new state at once and puts the old one back if saving fails.
  /// A tap during saving is kept and saved right after.
  Future<void> setLike(String postId, bool like) {
    if (like == liked) return _savingLike ?? Future<void>.value();
    if (_savingLike == null) _savedLike = liked;
    _likeVersion++;
    setState(() {
      liked = like;
      likeCount = (likeCount + (like ? 1 : -1)).clamp(0, 1 << 31);
    });
    return _savingLike ??= _saveLikes(postId);
  }

  Future<void> _saveLikes(String postId) async {
    try {
      while (mounted &&
          likePost.reference.id == postId &&
          _savedLike != liked) {
        final target = liked;
        await saveLike(postId, target);
        _savedLike = target;
      }
    } catch (_) {
      if (mounted && likePost.reference.id == postId && liked != _savedLike) {
        setState(() {
          liked = _savedLike;
          likeCount = (likeCount + (liked ? 1 : -1)).clamp(0, 1 << 31);
        });
      }
      rethrow;
    } finally {
      _savingLike = null;
    }
  }

  /// Double tap on a photo or video. It only ever likes; the button below
  /// takes a like away.
  Future<void> doubleTapLike() async {
    if (!likesAllowed) return;
    likeBursts.value++;
    HapticFeedback.lightImpact();
    if (liked) return;
    try {
      await setLike(likePost.reference.id, true);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            context.uiText('Could not update this like. Try again.'),
          ),
        ),
      );
    }
  }

  Future<({int likes, int comments})?> loadCounts(String postId) async {
    final version = _likeVersion;
    final row = await PostRepository().getById(postId);
    if (!mounted || row == null || likePost.reference.id != postId) return null;
    setState(() {
      if (version == _likeVersion && _savingLike == null) {
        likeCount = (row['like_count'] as num?)?.toInt() ?? likeCount;
      }
      commentCount = (row['comment_count'] as num?)?.toInt() ?? commentCount;
    });
    return (likes: likeCount, comments: commentCount);
  }

  /// Whether the signed-in person already likes it, and the current numbers.
  Future<void> syncLikeState() async {
    final postId = likePost.reference.id;
    if (postId.isEmpty) return;
    final version = _likeVersion;
    try {
      final results = await Future.wait<dynamic>([
        PostRepository().isLiked(postId),
        loadCounts(postId),
      ]);
      if (!mounted ||
          version != _likeVersion ||
          likePost.reference.id != postId) {
        return;
      }
      setState(() => liked = results[0] == true);
    } catch (_) {
      // The card stays visible when a refresh cannot be completed.
    }
  }
}
