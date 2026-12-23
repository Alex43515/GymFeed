import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '/components/stickers/sticker_cards.dart' show PollResult;

enum StickerKind { poll, workout, meal, record }

/// Something people can touch on a photo or video. Its place and width are
/// parts of the photo's own size, so it sits on the same spot on every phone.
@immutable
class MediaSticker {
  MediaSticker({
    String? id,
    required this.kind,
    required this.data,
    this.position = 0,
    this.x = 0.5,
    this.y = 0.6,
    this.width = 0.7,
    this.rotation = 0,
  }) : id = id ?? const Uuid().v4();

  final String id;
  final StickerKind kind;

  /// A copy of what it shows. Nothing else of a workout or meal is shared.
  final Map<String, dynamic> data;

  /// Which photo or video of the post, 0 is the first.
  final int position;
  final double x;
  final double y;
  final double width;
  final double rotation;

  /// Null for a kind that this version of the app does not know yet.
  static MediaSticker? fromRow(Map<dynamic, dynamic> row) {
    final kind = StickerKind.values.asNameMap()[row['kind']];
    final data = row['data'];
    if (kind == null || data is! Map) return null;
    double number(String name, double other) =>
        (row[name] as num?)?.toDouble() ?? other;
    return MediaSticker(
      id: row['id'] as String,
      kind: kind,
      data: Map<String, dynamic>.from(data),
      position: (row['position'] as num?)?.toInt() ?? 0,
      x: number('x', 0.5),
      y: number('y', 0.6),
      width: number('width', 0.7),
      rotation: number('rotation', 0),
    );
  }

  Map<String, Object?> toRow() => {
    'id': id,
    'kind': kind.name,
    'position': position,
    'x': x,
    'y': y,
    'width': width,
    'rotation': rotation,
    'data': data,
  };

  MediaSticker copyWith({
    int? position,
    double? x,
    double? y,
    double? width,
    double? rotation,
    Map<String, dynamic>? data,
  }) => MediaSticker(
    id: id,
    kind: kind,
    data: data ?? this.data,
    position: position ?? this.position,
    x: x ?? this.x,
    y: y ?? this.y,
    width: width ?? this.width,
    rotation: rotation ?? this.rotation,
  );

  /// The same on another story: a poll starts there without votes.
  MediaSticker copy() => MediaSticker(
    kind: kind,
    data: data,
    x: x,
    y: y,
    width: width,
    rotation: rotation,
  );
}

/// The server's side, separate so that tests can replace it.
class StickerServer {
  const StickerServer();

  SupabaseClient get _db => Supabase.instance.client;

  String? get user {
    try {
      return _db.auth.currentUser?.id;
    } catch (_) {
      return null;
    }
  }

  /// Column is `post_id` or `story_id`.
  Future<List<dynamic>> load(String column, List<String> ids) =>
      _db.from('media_stickers').select().inFilter(column, ids).order('z');

  Future<void> save({
    String? postId,
    String? storyId,
    required List<Map<String, Object?>> items,
  }) => _db.rpc(
    'set_media_stickers',
    params: {'p_post_id': postId, 'p_story_id': storyId, 'p_items': items},
  );

  Future<List<dynamic>> results(List<String> ids) async =>
      await _db.rpc('poll_results', params: {'p_sticker_ids': ids}) as List;

  Future<List<dynamic>> vote(String id, int answer) async =>
      await _db.rpc(
            'vote_in_poll',
            params: {'p_sticker_id': id, 'p_answer': answer},
          )
          as List;
}

/// The stickers of posts and stories. Many are asked about at once and every
/// answer is remembered; poll numbers are asked again after a minute.
class StickerRepository extends ChangeNotifier {
  StickerRepository({
    this.server = const StickerServer(),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  static StickerRepository instance = StickerRepository();

  static const _capacity = 1000;
  static const _atOnce = 100;
  static const _fresh = Duration(minutes: 1);
  static const _missing = {'PGRST205', '42P01'};

  final StickerServer server;
  final DateTime Function() _now;
  final _known = <String, List<MediaSticker>>{};
  final _asked = <String>{};
  final _waiting = <String>{};
  final _results = <String, PollResult>{};
  final _resultAt = <String, DateTime>{};
  final _waitingResults = <String>{};
  String? _user;
  bool _unavailable = false;

  static String _post(String id) => 'post_id:$id';
  static String _story(String id) => 'story_id:$id';

  /// Votes belong to one account: another one on this phone starts anew.
  void _checkUser() {
    final user = server.user;
    if (user == _user) return;
    _user = user;
    _known.clear();
    _results.clear();
    _resultAt.clear();
  }

  /// What is known now. Asks the server when nothing is, and tells listeners.
  List<MediaSticker> ofPost(String id) =>
      id.isEmpty ? const [] : _of(_post(id));
  List<MediaSticker> ofStory(String id) =>
      id.isEmpty ? const [] : _of(_story(id));

  List<MediaSticker> _of(String key) {
    _checkUser();
    final known = _known[key];
    if (known != null) return known;
    if (!_unavailable && _user != null && !_asked.contains(key)) {
      if (_waiting.isEmpty) {
        scheduleMicrotask(() {
          final keys = _waiting.toList();
          _waiting.clear();
          unawaited(_prepare(keys));
        });
      }
      _waiting.add(key);
    }
    return const [];
  }

  /// Loads the stickers of a list before it is shown. Never fails: without an
  /// answer the photo is shown alone.
  Future<void> preparePosts(Iterable<String> ids) {
    _checkUser();
    return _prepare(ids.where((id) => id.isNotEmpty).map(_post));
  }

  Future<void> _prepare(Iterable<String> keys) async {
    if (_unavailable || _user == null) return;
    final wanted = [
      for (final key in keys)
        if (!_known.containsKey(key) && _asked.add(key)) key,
    ];
    for (final column in const ['post_id', 'story_id']) {
      final ids = [
        for (final key in wanted)
          if (key.startsWith(column)) key.substring(column.length + 1),
      ];
      for (var i = 0; i < ids.length; i += _atOnce) {
        await _ask(column, ids.skip(i).take(_atOnce).toList());
      }
    }
  }

  Future<void> _ask(String column, List<String> ids) async {
    final user = _user;
    try {
      final rows = await server
          .load(column, ids)
          .timeout(const Duration(seconds: 8));
      if (user != _user) return;
      final found = _group(column, ids, rows);
      final polls = [
        for (final sticker in found.values.expand((items) => items))
          if (sticker.kind == StickerKind.poll) sticker.id,
      ];
      // Before the stickers show, so that an answered poll does not jump.
      await _askResults(polls);
      if (user != _user) return;
      found.forEach(_remember);
      if (found.values.any((items) => items.isNotEmpty)) notifyListeners();
    } on PostgrestException catch (error) {
      // The table is not there yet: do not ask again for every post.
      if (_missing.contains(error.code)) _unavailable = true;
      debugPrint('Stickers failed: ${error.message}');
    } catch (error) {
      debugPrint('Stickers failed: $error');
    } finally {
      _asked.removeAll(ids.map((id) => '$column:$id'));
    }
  }

  Map<String, List<MediaSticker>> _group(
    String column,
    List<String> ids,
    List<dynamic> rows,
  ) {
    final found = {for (final id in ids) '$column:$id': <MediaSticker>[]};
    for (final row in rows.whereType<Map>()) {
      final sticker = MediaSticker.fromRow(row);
      if (sticker != null) found['$column:${row[column]}']?.add(sticker);
    }
    return found;
  }

  void _remember(String key, List<MediaSticker> stickers) {
    _known.remove(key);
    _known[key] = List.unmodifiable(stickers);
    if (_known.length > _capacity) _known.remove(_known.keys.first);
  }

  /// Waits for the answer, for a screen that is about to change it. Fails when
  /// there is none, so that nothing is thrown away by mistake.
  Future<List<MediaSticker>> loadPost(String id) => _load('post_id', id);
  Future<List<MediaSticker>> loadStory(String id) => _load('story_id', id);

  Future<List<MediaSticker>> _load(String column, String id) async {
    _checkUser();
    final known = _known['$column:$id'];
    if (known != null) return known;
    if (_unavailable) return const [];
    try {
      final rows = await server
          .load(column, [id])
          .timeout(const Duration(seconds: 15));
      return _group(column, [id], rows).values.single;
    } on PostgrestException catch (error) {
      if (!_missing.contains(error.code)) rethrow;
      _unavailable = true;
      return const [];
    }
  }

  Future<void> savePost(String id, List<MediaSticker> stickers) =>
      _save(_post(id), stickers, postId: id);
  Future<void> saveStory(String id, List<MediaSticker> stickers) =>
      _save(_story(id), stickers, storyId: id);

  Future<void> _save(
    String key,
    List<MediaSticker> stickers, {
    String? postId,
    String? storyId,
  }) async {
    if (_unavailable && stickers.isEmpty) return;
    await server.save(
      postId: postId,
      storyId: storyId,
      items: [for (final sticker in stickers) sticker.toRow()],
    );
    _checkUser();
    // An author sees the numbers at once.
    for (final sticker in stickers) {
      if (sticker.kind == StickerKind.poll) {
        _results.putIfAbsent(sticker.id, () => const PollResult());
      }
    }
    _remember(key, stickers);
    notifyListeners();
  }

  /// The numbers of a poll, or null while this person may not see them.
  PollResult? resultOf(String id) {
    _checkUser();
    final at = _resultAt[id];
    if ((at == null || _now().difference(at) > _fresh) && _user != null) {
      if (_waitingResults.isEmpty) {
        scheduleMicrotask(() async {
          final ids = _waitingResults.toList();
          _waitingResults.clear();
          if (await _askResults(ids)) notifyListeners();
        });
      }
      _waitingResults.add(id);
    }
    return _results[id];
  }

  /// Whether anything is different now.
  Future<bool> _askResults(List<String> ids) async {
    if (ids.isEmpty) return false;
    final user = _user, now = _now();
    for (final id in ids) {
      _resultAt[id] = now;
    }
    var changed = false;
    try {
      for (var i = 0; i < ids.length; i += _atOnce) {
        final rows = await server
            .results(ids.skip(i).take(_atOnce).toList())
            .timeout(const Duration(seconds: 8));
        if (user != _user) return false;
        for (final row in rows.whereType<Map>()) {
          final id = row['sticker_id'] as String, before = _results[id];
          final after = _result(row);
          // A vote given meanwhile is newer than this answer.
          if (_resultAt[id] != now) continue;
          _results[id] = after;
          changed |=
              before == null ||
              before.mine != after.mine ||
              !listEquals(before.votes, after.votes);
        }
      }
    } catch (error) {
      debugPrint('Poll results failed: $error');
    }
    return changed;
  }

  static PollResult _result(Map<dynamic, dynamic> row) => PollResult(
    votes: [for (final count in row['votes'] as List) (count as num).toInt()],
    mine: (row['mine'] as num?)?.toInt(),
  );

  Future<void> vote(String id, int answer) async {
    final rows = await server
        .vote(id, answer)
        .timeout(const Duration(seconds: 15));
    final row = rows.whereType<Map>().firstOrNull;
    if (row == null) throw StateError('The vote was not counted.');
    _results[id] = _result(row);
    // One millisecond apart from any question that is still on its way.
    _resultAt[id] = _now().add(const Duration(milliseconds: 1));
    notifyListeners();
  }
}
