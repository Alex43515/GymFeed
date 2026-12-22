import 'package:flutter/material.dart';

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
  bool _savingLike = false;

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
  Future<void> setLike(String postId, bool like) async {
    if (_savingLike || like == liked) return;
    final previousCount = likeCount;
    setState(() {
      _savingLike = true;
      liked = like;
      likeCount = (likeCount + (like ? 1 : -1)).clamp(0, 1 << 31);
    });
    try {
      if (like) {
        await PostRepository().likePost(postId);
      } else {
        await PostRepository().unlikePost(postId);
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          liked = !like;
          likeCount = previousCount;
        });
      }
      rethrow;
    } finally {
      _savingLike = false;
    }
  }

  /// Double tap on the photo.
  Future<void> toggleLike() async {
    if (_savingLike || !likesAllowed) return;
    try {
      await setLike(likePost.reference.id, !liked);
      await loadCounts(likePost.reference.id);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
            content:
                Text(context.uiText('Could not update this like. Try again.'))),
      );
    }
  }

  Future<({int likes, int comments})?> loadCounts(String postId) async {
    final row = await PostRepository().getById(postId);
    if (!mounted || row == null || likePost.reference.id != postId) return null;
    setState(() {
      likeCount = (row['like_count'] as num?)?.toInt() ?? likeCount;
      commentCount = (row['comment_count'] as num?)?.toInt() ?? commentCount;
    });
    return (likes: likeCount, comments: commentCount);
  }

  /// Whether the signed-in person already likes it, and the current numbers.
  Future<void> syncLikeState() async {
    final postId = likePost.reference.id;
    if (postId.isEmpty) return;
    try {
      final results = await Future.wait<dynamic>([
        PostRepository().isLiked(postId),
        loadCounts(postId),
      ]);
      if (!mounted || _savingLike || likePost.reference.id != postId) return;
      setState(() => liked = results[0] == true);
    } catch (_) {
      // The card stays visible when a refresh cannot be completed.
    }
  }
}
