import 'dart:async';

import 'package:flutter/foundation.dart';

import '/backend/firebase_storage/storage.dart';
import '/backend/media/image_upload_preparation.dart';
import '/backend/media/photo_sizes.dart';
import '/backend/media/post_draft.dart';
import '/backend/media/video_file_size.dart';
import '/backend/supabase/repositories/post_media_repository.dart';
import '/backend/supabase/repositories/sticker_repository.dart';
import '/backend/supabase/repositories/tag_repository.dart';
import '/custom_code/actions/upload_video_to_bunny.dart';

enum PostMediaState { uploading, ready, failed }

/// One photo or video while the post is being made.
class PostMediaDraft {
  PostMediaDraft._(this.id, {this.photo, this.video, this.videoName, this.item})
      : state =
            item == null ? PostMediaState.uploading : PostMediaState.ready;

  final int id;

  /// Only for what was added on this phone.
  Uint8List? photo;

  /// The photo before the filter that all photos share, so that another
  /// filter replaces it.
  Uint8List? _plain;
  final Uint8List? video;
  final String? videoName;

  /// The picture the person chose for the video.
  Uint8List? cover;

  /// The video once it is sent, so that another cover does not send it again.
  PostMediaItem? _sent;

  /// Where it is once it is uploaded.
  PostMediaItem? item;
  PostMediaState state;

  /// They stay on this photo or video when it is moved.
  List<MediaSticker> stickers = const [];
  double progress = 0;

  bool get isVideo => video != null || (item?.isVideo ?? false);

  /// Counts the uploads, so that an older one cannot overwrite a newer one.
  int _turn = 0;
}

typedef PhotoUploader = Future<PostMediaItem> Function(Uint8List bytes);
typedef VideoUploader = Future<PostMediaItem> Function(
  Uint8List bytes,
  String name,
  void Function(double progress) onProgress,
);

/// The photos and videos of a post that is being made or changed. Each one is
/// uploaded as soon as it is added, while the person writes the rest.
class PostMediaController extends ChangeNotifier {
  PostMediaController({
    PhotoUploader? uploadPhoto,
    VideoUploader? uploadVideo,
    List<PostMediaItem> start = const [],
  })  : _uploadPhoto = uploadPhoto ?? _toStorage,
        _uploadVideo = uploadVideo ?? _toBunny {
    _set(start);
  }

  static const most = PostMediaRepository.most;

  final PhotoUploader _uploadPhoto;
  final VideoUploader _uploadVideo;
  final _drafts = <PostMediaDraft>[];
  int _nextId = 0;
  bool _changed = false;
  bool _disposed = false;

  List<PostMediaDraft> get drafts => List.unmodifiable(_drafts);
  int get room => most - _drafts.length;
  bool get isEmpty => _drafts.isEmpty;

  /// Whether the person changed anything.
  bool get changed => _changed;
  bool get uploading =>
      _drafts.any((draft) => draft.state == PostMediaState.uploading);

  static Future<PostMediaItem> _toStorage(Uint8List bytes) async {
    final url = await uploadData('photo.jpg', bytes, forPost: true);
    if (url == null || url.isEmpty) {
      throw StateError('The photo could not be uploaded.');
    }
    final size = UploadedImageSizes.of(url);
    return PostMediaItem(
      photoUrl: url,
      width: size?.$1,
      height: size?.$2,
      blurhash: PhotoPreviews.hashOf(url),
    );
  }

  static Future<PostMediaItem> _toBunny(
    Uint8List bytes,
    String name,
    void Function(double progress) onProgress,
  ) async {
    final ticket = await uploadVideoToBunny(
      bytes,
      'GymFeed video',
      fileName: name,
      onProgress: (value) async => onProgress(value),
    );
    final size = UploadedVideoSizes.of(ticket.playlistUrl);
    return PostMediaItem(
      width: size?.$1,
      height: size?.$2,
      videoUrl: ticket.playlistUrl,
      thumbnailUrl: ticket.thumbnailUrl,
      videoAssetId: ticket.assetId,
    );
  }

  void _set(List<PostMediaItem> items) {
    _drafts
      ..clear()
      ..addAll([
        for (final item in items) PostMediaDraft._(_nextId++, item: item),
      ]);
  }

  /// What the post has now, before the person changes anything.
  void start(
    List<PostMediaItem> items, {
    List<MediaSticker> stickers = const [],
  }) {
    if (_changed) return;
    _set(items);
    _place(stickers);
    _hadStickers = stickers.isNotEmpty;
    _notify();
  }

  /// Everything needed to go on with this later.
  List<PostMediaRecord> get records => [
        for (final draft in _drafts)
          PostMediaRecord(
            photo: draft.photo,
            plain: draft._plain,
            video: draft.video,
            videoName: draft.videoName,
            cover: draft.cover,
            sent: draft._sent,
            item: draft.item,
            stickers: draft.stickers,
          ),
      ];

  /// Goes on with a draft. What was already uploaded is not sent again.
  void restore(List<PostMediaRecord> records) {
    _changed = true;
    _drafts.clear();
    for (final record in records.take(most)) {
      final draft = PostMediaDraft._(
        _nextId++,
        photo: record.photo,
        video: record.video,
        videoName: record.videoName,
        item: record.item,
      )
        .._plain = record.plain
        ..cover = record.cover
        .._sent = record.sent
        ..stickers = record.stickers;
      _drafts.add(draft);
      if (record.item == null) unawaited(_upload(draft));
    }
    _notify();
  }

  /// How much of everything is uploaded, from 0 to 1.
  double get progress => _drafts.isEmpty
      ? 0
      : _drafts.fold<double>(
              0,
              (sum, draft) =>
                  sum +
                  (draft.state == PostMediaState.ready ? 1 : draft.progress)) /
          _drafts.length;

  bool _stickersChanged = false;
  bool _hadStickers = false;

  void _place(List<MediaSticker> stickers) {
    for (final (i, draft) in _drafts.indexed) {
      draft.stickers = [
        for (final sticker in stickers)
          if (sticker.position == i) sticker,
      ];
    }
  }

  /// Everything people can touch, with the place of its photo or video now.
  List<MediaSticker> get stickers => [
        for (final (i, draft) in _drafts.indexed)
          for (final sticker in draft.stickers) sticker.copyWith(position: i),
      ];

  /// Whether the stored stickers are no longer right.
  bool get stickersChanged =>
      _stickersChanged ||
      (_changed && (_hadStickers || stickers.isNotEmpty));

  void changeStickers(List<MediaSticker> stickers) {
    _stickersChanged = true;
    _place(stickers);
    _notify();
  }

  /// Where people are: the photo and the place on it. It moves with the photo.
  final _tags = <String, (int, double, double)>{};

  void placeTag(String userId, PostMediaDraft draft, double x, double y) {
    _tags[userId] = (draft.id, x.clamp(0.0, 1.0), y.clamp(0.0, 1.0));
    _notify();
  }

  void removeTag(String userId) {
    if (_tags.remove(userId) != null) _notify();
  }

  Map<String, TagSpot> tagsOn(PostMediaDraft draft) => {
        for (final MapEntry(:key, :value) in _tags.entries)
          if (value.$1 == draft.id)
            key: TagSpot(_drafts.indexOf(draft), value.$2, value.$3),
      };

  /// All of [people] for the server, with a place where one was chosen.
  List<Map<String, dynamic>> tagRows(Iterable<String> people) {
    final spots = {for (final draft in _drafts) ...tagsOn(draft)};
    return [for (final id in people) tagRow(id, spots[id])];
  }

  void restoreTags(Iterable<Map> rows) {
    for (final row in rows) {
      final spot = TagSpot.fromRow(row);
      if (spot == null || spot.position >= _drafts.length) continue;
      _tags['${row['user_id']}'] = (_drafts[spot.position].id, spot.x, spot.y);
    }
    _notify();
  }

  void addPhotos(Iterable<Uint8List> photos) => _add([
        for (final photo in photos.take(room))
          PostMediaDraft._(_nextId++, photo: photo),
      ]);

  void addVideo(Uint8List bytes, String name) {
    if (room < 1) return;
    _add([PostMediaDraft._(_nextId++, video: bytes, videoName: name)]);
  }

  void _add(List<PostMediaDraft> drafts) {
    if (drafts.isEmpty) return;
    _changed = true;
    _drafts.addAll(drafts);
    for (final draft in drafts) {
      unawaited(_upload(draft));
    }
    _notify();
  }

  /// The photo after it was edited again.
  void changePhoto(PostMediaDraft draft, Uint8List photo) {
    if (!_drafts.contains(draft)) return;
    _changed = true;
    draft
      ..photo = photo
      // The shared filter is now a part of the picture.
      .._plain = null;
    unawaited(_upload(draft));
    _notify();
  }

  /// Photos added on this phone. Older ones are only on the server.
  List<PostMediaDraft> get photos => [
        for (final draft in _drafts)
          if (draft.photo != null) draft,
      ];

  /// [draft] without the shared filter.
  Uint8List plainPhoto(PostMediaDraft draft) => draft._plain ?? draft.photo!;

  /// Whether any photo still has the shared filter.
  bool get sharesFilter => _drafts.any((draft) => draft._plain != null);

  /// Gives [photos] their pictures with the shared filter.
  void filterPhotos(List<PostMediaDraft> photos, List<Uint8List> pictures) {
    for (final (i, draft) in photos.indexed) {
      if (!_drafts.contains(draft)) continue;
      final plain = plainPhoto(draft), picture = pictures[i];
      draft._plain = identical(plain, picture) ? null : plain;
      if (identical(draft.photo, picture)) continue;
      _changed = true;
      draft.photo = picture;
      unawaited(_upload(draft));
    }
    _notify();
  }

  void changeCover(PostMediaDraft draft, Uint8List cover) {
    if (!_drafts.contains(draft) || draft.video == null) return;
    _changed = true;
    draft.cover = cover;
    // A video that is still on its way takes the cover along.
    if (draft.state != PostMediaState.uploading) unawaited(_upload(draft));
    _notify();
  }

  void remove(PostMediaDraft draft) {
    if (!_drafts.remove(draft)) return;
    _changed = true;
    _notify();
  }

  void move(int from, int to) {
    if (from == to) return;
    _changed = true;
    _drafts.insert(to, _drafts.removeAt(from));
    _notify();
  }

  void retry(PostMediaDraft draft) {
    if (draft.state != PostMediaState.failed) return;
    unawaited(_upload(draft));
    _notify();
  }

  Future<void> _upload(PostMediaDraft draft) async {
    final turn = ++draft._turn;
    draft
      ..state = PostMediaState.uploading
      ..progress = 0
      ..item = null;
    try {
      final photo = draft.photo;
      final item = photo != null
          ? await _uploadPhoto(photo)
          : await _sendVideo(draft, turn);
      if (turn != draft._turn) return;
      draft
        ..item = item
        ..state = PostMediaState.ready;
    } catch (error) {
      debugPrint('Post media upload failed: $error');
      if (turn != draft._turn) return;
      draft.state = PostMediaState.failed;
    }
    _notify();
  }

  Future<PostMediaItem> _sendVideo(PostMediaDraft draft, int turn) async {
    final sent = draft._sent ??=
        await _uploadVideo(draft.video!, draft.videoName!, (value) {
      if (turn != draft._turn) return;
      draft.progress = value.clamp(0.0, 1.0);
      _notify();
    });
    while (true) {
      final cover = draft.cover;
      if (cover == null) return sent;
      final picture = await _uploadPhoto(cover);
      // Another one may have been chosen meanwhile.
      if (identical(cover, draft.cover)) {
        return sent.withCover(picture.photoUrl, blurhash: picture.blurhash);
      }
    }
  }

  /// Waits for the uploads. Null when one of them failed, or when everything
  /// was removed meanwhile.
  Future<List<PostMediaItem>?> finish() async {
    // Another try for what failed, without asking.
    for (final draft in [..._drafts]) {
      retry(draft);
    }
    while (uploading && !_disposed) {
      final next = Completer<void>();
      void listener() {
        if (!next.isCompleted) next.complete();
      }

      addListener(listener);
      _waiting = next;
      await next.future;
      if (!_disposed) removeListener(listener);
    }
    if (_disposed || _drafts.isEmpty) return null;
    if (_drafts.any((draft) => draft.item == null)) return null;
    return [for (final draft in _drafts) draft.item!];
  }

  Completer<void>? _waiting;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    final waiting = _waiting;
    if (waiting != null && !waiting.isCompleted) waiting.complete();
    super.dispose();
  }
}
