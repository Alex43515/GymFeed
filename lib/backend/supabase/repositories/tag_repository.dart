import 'dart:async';

import 'package:flutter/foundation.dart';

import '/backend/supabase/supabase.dart';

/// Someone who can be tagged or named.
class Person {
  const Person({
    required this.id,
    required this.username,
    this.name = '',
    this.photo = '',
  });

  factory Person.fromRow(Map row) => Person(
        id: '${row['user_id']}',
        username: '${row['username'] ?? ''}'.trim(),
        name: '${row['display_name'] ?? ''}'.trim(),
        photo: '${row['photo_url'] ?? ''}',
      );

  final String id;
  final String username;
  final String name;
  final String photo;
}

/// Where on a photo someone is, as parts of its width and height.
class TagSpot {
  const TagSpot(this.position, this.x, this.y);

  static TagSpot? fromRow(Map row) => switch ((row['x'], row['y'])) {
        (final num x, final num y) => TagSpot(
            (row['position'] as num?)?.toInt() ?? 0,
            x.toDouble(),
            y.toDouble(),
          ),
        _ => null,
      };

  final int position;
  final double x;
  final double y;
}

class PostTag {
  const PostTag(this.person, this.spot);
  final Person person;
  final TagSpot? spot;
}

/// One line for the server. Without a place the person is only in the list.
Map<String, dynamic> tagRow(String userId, TagSpot? spot) => {
      'user_id': userId,
      if (spot != null) 'position': spot.position,
      if (spot != null) 'x': spot.x,
      if (spot != null) 'y': spot.y,
    };

enum TagPermission { everyone, following, nobody }

/// The server's part, separate so that tests can replace it.
class TagServer {
  const TagServer();

  String? get user => supabase.auth.currentUser?.id;

  Future<List<dynamic>> tags(List<String> posts) async =>
      await supabase.rpc('post_tag_people', params: {'p_post_ids': posts})
          as List;

  Future<void> save(String post, List<Map<String, dynamic>> tags) => supabase
      .rpc('set_post_tags', params: {'p_post_id': post, 'p_tags': tags});

  Future<void> removeMe(String post) => supabase
      .from('post_tags')
      .delete()
      .eq('post_id', post)
      .eq('user_id', user!);

  Future<List<dynamic>> people(String query, {required bool toTag}) async =>
      await supabase.rpc('find_people',
          params: {'p_query': query, 'p_to_tag': toTag}) as List;

  Future<TagPermission> permission() async {
    final row = await supabase
        .from('profiles')
        .select('tag_permission')
        .eq('id', user!)
        .single();
    return TagPermission.values.asNameMap()[row['tag_permission']] ??
        TagPermission.everyone;
  }

  Future<void> setPermission(TagPermission value) => supabase
      .from('profiles')
      .update({'tag_permission': value.name})
      .eq('id', user!)
      .select('id')
      .single();

  Future<List<dynamic>> withHashtag(String tag, DateTime? before) async =>
      await supabase.rpc('posts_by_hashtag', params: {
        'p_tag': tag,
        'p_before': before?.toUtc().toIso8601String(),
      }) as List;
}

/// Who is on a post, and who may be put on one.
class TagRepository extends ChangeNotifier {
  TagRepository({this.server = const TagServer()});

  static TagRepository instance = TagRepository();

  final TagServer server;
  final _known = <String, List<PostTag>>{};
  String? _user;

  void _checkUser() {
    if (server.user == _user) return;
    _user = server.user;
    _known.clear();
  }

  /// What is known now; [load] asks.
  List<PostTag>? of(String post) {
    _checkUser();
    return _known[post];
  }

  Future<List<PostTag>> load(String post) async {
    _checkUser();
    final user = _user;
    final rows =
        await server.tags([post]).timeout(const Duration(seconds: 8));
    final found = [
      for (final row in rows.whereType<Map>())
        PostTag(Person.fromRow(row), TagSpot.fromRow(row)),
    ];
    if (user == _user) {
      if (_known.length > 300) _known.remove(_known.keys.first);
      _known[post] = found;
      notifyListeners();
    }
    return found;
  }

  Future<void> save(String post, List<Map<String, dynamic>> tags) async {
    await server.save(post, tags);
    _known.remove(post);
    notifyListeners();
  }

  /// Takes the person's own name off someone's post.
  Future<void> removeMe(String post) async {
    await server.removeMe(post);
    _known[post] = [
      for (final tag in _known[post] ?? const <PostTag>[])
        if (tag.person.id != server.user) tag,
    ];
    notifyListeners();
  }

  Future<List<Person>> people(String query, {bool toTag = false}) async {
    final rows = await server
        .people(query.trim(), toTag: toTag)
        .timeout(const Duration(seconds: 8));
    return [for (final row in rows.whereType<Map>()) Person.fromRow(row)];
  }
}
