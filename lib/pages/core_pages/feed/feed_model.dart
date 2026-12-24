import '/components/post_media_frame/post_media_frame.dart';
import '/backend/media/home_cache.dart';
import '/backend/media/photo_sizes.dart';
import '/backend/supabase/repositories/post_media_repository.dart';
import '/backend/supabase/repositories/sticker_repository.dart';
import '/backend/supabase/repositories/post_media_size_repository.dart';
import '/backend/backend.dart';
import '/backend/supabase/supabase.dart';
import '/components/nav_bar/nav_bar_widget.dart';
import '/flutter_flow/flutter_flow_util.dart';
import '/index.dart';
import 'dart:async';
import 'feed_widget.dart' show FeedWidget;
import 'package:flutter/material.dart';
import 'package:infinite_scroll_pagination/infinite_scroll_pagination.dart';

class FeedModel extends FlutterFlowModel<FeedWidget> {
  ///  State fields for stateful widgets in this page.

  // Backed by the Supabase feed_page() RPC (relevance-ranked, follow-aware,
  // OFFSET-paginated).
  //
  // The controller is STATIC so the already-loaded feed survives navigating
  // away from Home and back (the bottom nav uses goNamed, which rebuilds the
  // page). Without this, every return to Home refetched page 1 and rebuilt the
  // whole list — the 1–2s "lag then everything loads". Now returning is
  // instant; pull-to-refresh gets fresh content.
  static PagingController<int?, PostsRecord>? _sharedController;
  static String? _controllerUserId;
  static final Set<int> _inFlightOffsets = <int>{};

  PagingController<int?, PostsRecord>? get postFeedPagingController =>
      _sharedController;

  Completer<UsersRecord>? documentRequestCompleter;
  // Model for NavBar component.
  late NavBarModel navBarModel;

  static const int _pageSize = 10;

  @override
  void initState(BuildContext context) {
    navBarModel = createModel(context, () => NavBarModel());
  }

  @override
  void dispose() {
    // Deliberately NOT disposing _sharedController — it lives for the session so
    // returning to Home is instant. Only the per-page NavBar model is disposed.
    navBarModel.dispose();
  }

  /// Additional helper methods.
  ///
  /// The [query] argument is accepted for call-site compatibility with the
  /// generated widget but ignored — the feed now comes from Supabase.
  PagingController<int?, PostsRecord> setPostFeedController(
    Query query, {
    DocumentReference<Object?>? parent,
  }) {
    return _ensurePostFeedController();
  }

  /// Starts loading Home's first page while the branded splash is visible.
  /// Attaching the list later reuses the same controller and data.
  static Future<void> warmUp() async {
    final controller = _ensurePostFeedController();
    if (controller.itemList != null || controller.error != null) return;
    if (await _showKept(controller)) {
      // The splash need not wait for these.
      unawaited(_loadPage(controller, 0));
      return;
    }
    await _loadPage(controller, 0);
  }

  /// Shows what Home had the last time, until the server answers.
  static Future<bool> _showKept(
      PagingController<int?, PostsRecord> controller) async {
    final userId = _controllerUserId;
    if (userId == null) return false;
    final rows = await const HomeCache().read(userId);
    if (rows == null || controller != _sharedController) return false;
    if (controller.itemList != null) return false;
    try {
      final posts = rows.map(PostsRecord.fromFeedRow).toList();
      for (final (i, post) in posts.indexed) {
        final media =
            post.postVideo.isNotEmpty ? post.postVideo : post.postPhoto;
        if (rows[i]['kept_ratio'] case final num ratio) {
          MediaAspectRatioCache.write(media, ratio.toDouble());
        }
        PhotoPreviews.remember(
            _stillOf(post), rows[i]['kept_preview'] as String?);
      }
      controller.value =
          PagingState(itemList: posts, nextPageKey: null, error: null);
      return true;
    } catch (error) {
      debugPrint('The kept Home could not be shown: $error');
      return false;
    }
  }

  static String _stillOf(PostsRecord post) =>
      post.postVideo.isNotEmpty ? post.videoThumbnail : post.postPhoto;

  static Future<void> _keep(
      List<Map<String, dynamic>> rows, List<PostsRecord> posts) async {
    final userId = _controllerUserId;
    if (userId == null) return;
    await const HomeCache().save(userId, [
      for (final (i, post) in posts.indexed.take(8))
        {
          ...rows[i],
          'kept_ratio': MediaAspectRatioCache.read(
              post.postVideo.isNotEmpty ? post.postVideo : post.postPhoto),
          'kept_preview': PhotoPreviews.hashOf(_stillOf(post)),
        },
    ]);
  }

  static PagingController<int?, PostsRecord> _ensurePostFeedController() {
    final userId = supabase.auth.currentUser?.id;
    if (_sharedController == null || _controllerUserId != userId) {
      _sharedController?.dispose();
      _inFlightOffsets.clear();
      _controllerUserId = userId;
      _sharedController = _createPostFeedController();
    }
    return _sharedController!;
  }

  static PagingController<int?, PostsRecord> _createPostFeedController() {
    final controller = PagingController<int?, PostsRecord>(firstPageKey: 0);
    return controller
      ..addPageRequestListener((pageKey) => _loadPage(controller, pageKey));
  }

  /// Other photos and shapes of the posts. One short wait for all of them
  /// together: on a slow connection the posts come first, and a late answer is
  /// still used when it arrives.
  @visibleForTesting
  static Future<void> waitForExtras(List<Future<void>> extras) =>
      Future.wait(extras)
          .timeout(const Duration(milliseconds: 300), onTimeout: () => const []);

  static Future<void> _loadPage(
    PagingController<int?, PostsRecord> controller,
    int? pageKey,
  ) async {
    final offset = pageKey ?? 0;
    if (!_inFlightOffsets.add(offset)) return;
    try {
      final answer = await supabase.rpc('feed_page', params: {
        'p_offset': offset,
        'p_limit': _pageSize,
      });
      final rows = (answer as List).cast<Map<String, dynamic>>();
      final items = rows.map(PostsRecord.fromFeedRow).toList();
      await waitForExtras([
        PostMediaRepository.instance
            .prepare(items.map((post) => post.reference.id)),
        StickerRepository.instance
            .preparePosts(items.map((post) => post.reference.id)),
        PostMediaSizeRepository.instance.prepare({
          for (final post in items)
            post.reference.id:
                post.postVideo.isNotEmpty ? post.postVideo : post.postPhoto,
        }, stillUrls: {
          for (final post in items) post.reference.id: _stillOf(post),
        }),
      ]);
      if (offset == 0) {
        // Replaces what was kept from the last visit.
        controller.value = PagingState(
          itemList: items,
          nextPageKey: items.length < _pageSize ? null : items.length,
          error: null,
        );
        unawaited(_keep(rows, items));
      } else if (items.length < _pageSize) {
        controller.appendLastPage(items);
      } else {
        controller.appendPage(items, offset + items.length);
      }
    } catch (e) {
      controller.error = e;
    } finally {
      _inFlightOffsets.remove(offset);
    }
  }

  Future waitForDocumentRequestCompleted({
    double minWait = 0,
    double maxWait = double.infinity,
  }) async {
    final stopwatch = Stopwatch()..start();
    while (true) {
      await Future.delayed(Duration(milliseconds: 50));
      final timeElapsed = stopwatch.elapsedMilliseconds;
      final requestComplete = documentRequestCompleter?.isCompleted ?? false;
      if (timeElapsed > maxWait || (requestComplete && timeElapsed > minWait)) {
        break;
      }
    }
  }
}
