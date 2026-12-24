import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '/backend/supabase/repositories/post_media_repository.dart';
import '/backend/supabase/repositories/sticker_repository.dart';
import '/backend/supabase/supabase.dart';

/// One photo or video of a draft, with everything needed to go on with it.
class PostMediaRecord {
  const PostMediaRecord({
    this.photo,
    this.plain,
    this.video,
    this.videoName,
    this.cover,
    this.sent,
    this.item,
    this.stickers = const [],
  });

  final Uint8List? photo;

  /// The photo without the filter that all photos share.
  final Uint8List? plain;
  final Uint8List? video;
  final String? videoName;
  final Uint8List? cover;

  /// The uploaded video before its chosen cover.
  final PostMediaItem? sent;

  /// Set once everything about it is uploaded.
  final PostMediaItem? item;
  final List<MediaSticker> stickers;

  bool get isVideo => video != null || (item?.isVideo ?? false);
}

/// A post that is not shared yet.
class PostDraft {
  PostDraft({
    String? id,
    required this.food,
    required this.fields,
    required this.media,
    this.sending = false,
    DateTime? savedAt,
  })  : id = id ?? const Uuid().v4(),
        savedAt = savedAt ?? DateTime.now();

  /// Becomes the id of the post, so that sharing twice makes one post.
  final String id;
  final bool food;

  /// The texts and choices, by the names used in [PostRepository.publish].
  final Map<String, dynamic> fields;
  final List<PostMediaRecord> media;

  /// Whether the person already tapped Share.
  final bool sending;
  final DateTime savedAt;

  String get title => ((fields['caption'] ?? '') as String).trim();
}

/// A draft in the list, without its photos and videos in memory.
class PostDraftSummary {
  const PostDraftSummary({
    required this.id,
    required this.food,
    required this.title,
    required this.savedAt,
    required this.count,
    required this.sending,
    this.picture,
    this.pictureUrl = '',
    this.isVideo = false,
  });

  final String id;
  final bool food;
  final String title;
  final DateTime savedAt;
  final int count;
  final bool sending;
  final Uint8List? picture;
  final String pictureUrl;
  final bool isVideo;
}

/// Where drafts are kept, separate so that tests can replace it.
abstract class DraftFiles {
  Future<List<String>> list(String folder);
  Future<Uint8List?> read(String path);
  Future<void> write(String path, Uint8List bytes);
  Future<void> delete(String path);
}

/// The app's own folder on the phone. Other apps cannot open it.
class PhoneDraftFiles implements DraftFiles {
  Future<String> _path(String path) async =>
      '${(await getApplicationSupportDirectory()).path}/post_drafts/$path';

  @override
  Future<List<String>> list(String folder) async {
    final directory = Directory(await _path(folder));
    if (!await directory.exists()) return const [];
    return [
      await for (final entry in directory.list())
        entry.path.replaceAll('\\', '/').split('/').last,
    ];
  }

  @override
  Future<Uint8List?> read(String path) async {
    final file = File(await _path(path));
    return await file.exists() ? file.readAsBytes() : null;
  }

  @override
  Future<void> write(String path, Uint8List bytes) async {
    final target = await _path(path);
    await Directory(target).parent.create(recursive: true);
    // An interruption never leaves half a file under the real name.
    final part = File('$target.part');
    await part.writeAsBytes(bytes, flush: true);
    await part.rename(target);
  }

  @override
  Future<void> delete(String path) async {
    final target = await _path(path);
    final type = await FileSystemEntity.type(target);
    if (type == FileSystemEntityType.notFound) return;
    await (type == FileSystemEntityType.directory
            ? Directory(target)
            : File(target))
        .delete(recursive: true);
  }
}

/// Keeps drafts on this phone, separately for every account.
class PostDraftStore {
  PostDraftStore({DraftFiles? files, String? Function()? owner, bool? available})
      : _files = files ?? PhoneDraftFiles(),
        _owner = owner ?? (() => supabase.auth.currentUser?.id),
        available = available ?? !kIsWeb;

  static PostDraftStore instance = PostDraftStore();

  static const _about = 'post.json';

  final DraftFiles _files;
  final String? Function() _owner;

  /// A browser has no place for large files.
  final bool available;

  String? get owner => _owner();

  /// Remembers which file holds which bytes, so that saving again after a
  /// word was changed does not write a whole video again.
  final _names = Expando<(String, String)>();
  Future<void> _last = Future.value();

  /// One at a time, in the order they were asked for.
  Future<T> _next<T>(Future<T> Function() action) {
    final result = _last.then((_) => action());
    _last = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  Future<void> save(PostDraft draft) {
    final owner = this.owner;
    if (!available || owner == null) return Future.value();
    return _next(() async {
      final folder = '$owner/${draft.id}';
      final used = <String>{_about};

      Future<String?> keep(Uint8List? bytes) async {
        if (bytes == null) return null;
        final known = _names[bytes];
        if (known != null && known.$1 == draft.id) {
          used.add(known.$2);
          return known.$2;
        }
        final name = '${const Uuid().v4()}.bin';
        await _files.write('$folder/$name', bytes);
        _names[bytes] = (draft.id, name);
        used.add(name);
        return name;
      }

      final media = <Map<String, Object?>>[];
      for (final one in draft.media) {
        media.add({
          'photo': await keep(one.photo),
          'plain': await keep(one.plain),
          'video': await keep(one.video),
          'video_name': one.videoName,
          'cover': await keep(one.cover),
          'sent': one.sent?.toRow(),
          'item': one.item?.toRow(),
          'stickers': [for (final sticker in one.stickers) sticker.toRow()],
        });
      }
      await _files.write(
        '$folder/$_about',
        utf8.encode(jsonEncode({
          'food': draft.food,
          'fields': draft.fields,
          'media': media,
          'sending': draft.sending,
          'saved_at': draft.savedAt.toUtc().toIso8601String(),
        })),
      );
      // Only after the new description is there.
      for (final name in await _files.list(folder)) {
        if (!used.contains(name)) await _files.delete('$folder/$name');
      }
    });
  }

  Future<Map<String, dynamic>?> _read(String owner, String id) async {
    try {
      final bytes = await _files.read('$owner/$id/$_about');
      return bytes == null
          ? null
          : jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    } catch (error) {
      debugPrint('A draft could not be read: $error');
      return null;
    }
  }

  /// Newest first.
  Future<List<PostDraftSummary>> list() async {
    final owner = this.owner;
    if (!available || owner == null) return const [];
    return _next(() async {
      final found = <PostDraftSummary>[];
      for (final id in await _files.list(owner)) {
        final about = await _read(owner, id);
        if (about == null) continue;
        final media = (about['media'] as List).cast<Map<String, dynamic>>();
        final first = media.firstOrNull;
        final item = _item(first?['item']);
        final name = (first?['photo'] ?? first?['cover']) as String?;
        found.add(PostDraftSummary(
          id: id,
          food: about['food'] == true,
          title: (((about['fields'] as Map)['caption'] ?? '') as String).trim(),
          savedAt: DateTime.parse(about['saved_at'] as String).toLocal(),
          count: media.length,
          sending: about['sending'] == true,
          picture:
              name == null ? null : await _files.read('$owner/$id/$name'),
          pictureUrl: item == null
              ? ''
              : (item.isVideo ? item.thumbnailUrl : item.photoUrl),
          isVideo: first?['video'] != null || (item?.isVideo ?? false),
        ));
      }
      return found..sort((a, b) => b.savedAt.compareTo(a.savedAt));
    });
  }

  static PostMediaItem? _item(Object? row) =>
      row is Map ? PostMediaItem.fromRow(row) : null;

  Future<PostDraft?> open(String id) async {
    final owner = this.owner;
    if (!available || owner == null) return null;
    return _next(() async {
      final about = await _read(owner, id);
      if (about == null) return null;

      Future<Uint8List?> file(Object? name) async {
        if (name is! String) return null;
        final bytes = await _files.read('$owner/$id/$name');
        if (bytes != null) _names[bytes] = (id, name);
        return bytes;
      }

      final media = <PostMediaRecord>[];
      for (final row in (about['media'] as List).cast<Map<String, dynamic>>()) {
        final record = PostMediaRecord(
          photo: await file(row['photo']),
          plain: await file(row['plain']),
          video: await file(row['video']),
          videoName: row['video_name'] as String?,
          cover: await file(row['cover']),
          sent: _item(row['sent']),
          item: _item(row['item']),
          stickers: [
            for (final sticker in row['stickers'] as List)
              if (MediaSticker.fromRow(sticker as Map) case final known?) known,
          ],
        );
        // Nothing is left of it that could be shown or sent.
        if (record.photo == null &&
            record.video == null &&
            record.item == null) {
          continue;
        }
        media.add(record);
      }
      return PostDraft(
        id: id,
        food: about['food'] == true,
        fields: Map<String, dynamic>.from(about['fields'] as Map),
        media: media,
        sending: about['sending'] == true,
        savedAt: DateTime.parse(about['saved_at'] as String).toLocal(),
      );
    });
  }

  Future<void> delete(String id) {
    final owner = this.owner;
    if (!available || owner == null) return Future.value();
    return _next(() => _files.delete('$owner/$id'));
  }
}
