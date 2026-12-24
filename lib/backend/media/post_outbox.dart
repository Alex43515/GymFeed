import 'dart:async';

import 'package:flutter/foundation.dart';

import '/backend/supabase/repositories/post_media_repository.dart';
import '/backend/supabase/repositories/post_repository.dart';
import '/custom_code/widgets/post_media_controller.dart';
import 'post_draft.dart';

/// A post on its way after the person tapped Share.
class OutgoingPost {
  OutgoingPost._(this.owner, this.draft, this.media);

  final String owner;
  final PostDraft draft;
  final PostMediaController media;
  bool failed = false;

  double get progress => media.progress;
}

typedef PostPublisher = Future<void> Function(
    PostDraft draft, List<PostMediaItem> items);

/// Shares posts while the person goes on using the app. A post that was not
/// finished when the app closed goes on when Home opens again.
class PostOutbox extends ChangeNotifier {
  PostOutbox({
    PostDraftStore? store,
    PostPublisher? publish,
    PostMediaController Function()? media,
  })  : _givenStore = store,
        _publish = publish ?? PostRepository().publish,
        _media = media ?? PostMediaController.new;

  static PostOutbox instance = PostOutbox();

  final PostDraftStore? _givenStore;
  final PostPublisher _publish;
  final PostMediaController Function() _media;
  final _posts = <OutgoingPost>[];
  bool _resuming = false;

  PostDraftStore get _store => _givenStore ?? PostDraftStore.instance;

  /// What this account is sharing now.
  List<OutgoingPost> get posts => [
        for (final post in _posts)
          if (post.owner == _store.owner) post,
      ];

  /// Goes up with every post that is now visible to others.
  int get published => _published;
  int _published = 0;

  /// Takes over [media]; the screen must no longer close it.
  void send(PostDraft draft, PostMediaController media) {
    final owner = _store.owner;
    if (owner == null) throw StateError('Sign in first.');
    if (_posts.any((post) => post.draft.id == draft.id)) return;
    final post = OutgoingPost._(owner, draft, media);
    _posts.add(post);
    media.addListener(notifyListeners);
    unawaited(_run(post));
    notifyListeners();
  }

  /// Goes on with what an earlier visit to the app did not finish.
  Future<void> resume() async {
    if (_resuming) return;
    _resuming = true;
    try {
      for (final known in await _store.list()) {
        if (!known.sending || _posts.any((p) => p.draft.id == known.id)) {
          continue;
        }
        final draft = await _store.open(known.id);
        if (draft == null || draft.media.isEmpty) continue;
        send(draft, _media()..restore(draft.media));
      }
    } catch (error) {
      debugPrint('Unfinished posts could not be opened: $error');
    } finally {
      _resuming = false;
    }
  }

  void retry(OutgoingPost post) {
    if (!post.failed) return;
    post.failed = false;
    unawaited(_run(post));
    notifyListeners();
  }

  void retryAll() => posts.forEach(retry);

  /// Stops a failed post and keeps it as a draft.
  Future<void> keepAsDraft(OutgoingPost post) async {
    if (!post.failed) return;
    await _store.save(_current(post, sending: false));
    _remove(post);
  }

  PostDraft _current(OutgoingPost post, {required bool sending}) => PostDraft(
        id: post.draft.id,
        food: post.draft.food,
        fields: post.draft.fields,
        media: post.media.records,
        sending: sending,
      );

  Future<void> _save(OutgoingPost post) async {
    if (_store.owner != post.owner) return;
    try {
      await _store.save(_current(post, sending: true));
    } catch (error) {
      // A full phone is no reason not to share it.
      debugPrint('The post could not be kept on this phone: $error');
    }
  }

  Future<void> _run(OutgoingPost post) async {
    try {
      await _save(post);
      final items = await post.media.finish();
      if (items == null) throw StateError('Not everything was uploaded.');
      // Uploaded parts are not sent again after a restart.
      await _save(post);
      // Never under another account.
      if (_store.owner != post.owner) throw StateError('Signed out.');
      await _publish(post.draft, items);
    } catch (error) {
      debugPrint('Post was not shared: $error');
      post.failed = true;
      notifyListeners();
      return;
    }
    try {
      if (_store.owner == post.owner) await _store.delete(post.draft.id);
    } catch (error) {
      debugPrint('A shared draft was not removed: $error');
    }
    _published++;
    _remove(post);
  }

  void _remove(OutgoingPost post) {
    _posts.remove(post);
    post.media
      ..removeListener(notifyListeners)
      ..dispose();
    notifyListeners();
  }
}
