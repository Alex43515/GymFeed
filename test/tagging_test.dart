import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart' show DocumentReference;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_feed/app_state.dart';
import 'package:gym_feed/backend/supabase/repositories/post_media_repository.dart';
import 'package:gym_feed/backend/supabase/repositories/tag_repository.dart';
import 'package:gym_feed/components/stickers/sticker_answers.dart';
import 'package:gym_feed/components/stickers/sticker_layer.dart' show mediaRect;
import 'package:gym_feed/components/tagged_users/tagged_users_widget.dart';
import 'package:gym_feed/components/tags/hashtag_page.dart';
import 'package:gym_feed/components/tags/linked_text.dart';
import 'package:gym_feed/components/tags/mention_suggestions.dart';
import 'package:gym_feed/components/tags/photo_tags.dart';
import 'package:gym_feed/components/tags/tag_permission_sheet.dart';
import 'package:gym_feed/custom_code/widgets/post_media_controller.dart';
import 'package:gym_feed/pages/posts/tag_users/tag_users_widget.dart';
import 'package:provider/provider.dart';

final _pixel = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');

class _Server extends TagServer {

  List<Map<String, dynamic>> rows = const [];
  final saved = <List<Map<String, dynamic>>>[];
  final asked = <(String, bool)>[];
  final removed = <String>[];
  TagPermission chosen = TagPermission.everyone;
  bool broken = false;

  @override
  String? get user => 'me';
  @override
  Future<List<dynamic>> tags(List<String> posts) async =>
      broken ? throw StateError('off') : rows;
  @override
  Future<void> save(String post, List<Map<String, dynamic>> tags) async =>
      saved.add(tags);
  @override
  Future<void> removeMe(String post) async =>
      broken ? throw StateError('off') : removed.add(post);
  @override
  Future<List<dynamic>> people(String query, {required bool toTag}) async {
    asked.add((query, toTag));
    return [
      {'user_id': 'ana', 'username': 'ana_fit', 'display_name': 'Ana'},
      {'user_id': 'iva', 'username': 'iva', 'display_name': 'Iva'},
    ];
  }

  @override
  Future<TagPermission> permission() async => chosen;
  @override
  Future<void> setPermission(TagPermission value) async =>
      broken ? throw StateError('off') : chosen = value;
}

// ignore: subtype_of_sealed_class
class _Reference implements DocumentReference<Map<String, dynamic>> {
  _Reference(this.id);

  @override
  final String id;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Map<String, dynamic> _row(String id, [int position = 0, double? x, double? y]) =>
    {
      'user_id': id,
      'username': '${id}_name',
      'position': position,
      'x': x,
      'y': y,
    };

Widget _app(Widget child) => ChangeNotifierProvider<FFAppState>.value(
      value: FFAppState(),
      child: MaterialApp(home: Scaffold(body: child)),
    );

void main() {
  late _Server server;
  setUp(() {
    server = _Server();
    TagRepository.instance = TagRepository(server: server);
    FFAppState().taggedUsers = [];
  });

  PostMediaController controller(int photos) => PostMediaController(
        uploadPhoto: (_) async => const PostMediaItem(photoUrl: 'https://a/1'),
      )..addPhotos([
          for (var i = 0; i < photos; i++) Uint8List.fromList(_pixel),
        ]);

  group('places', () {
    test('move with their photo and go with it', () {
      final media = controller(3);
      media.placeTag('ana', media.drafts[2], 0.25, 0.75);
      media.move(2, 0);
      expect(media.tagRows(['ana', 'iva']), [
        {'user_id': 'ana', 'position': 0, 'x': 0.25, 'y': 0.75},
        {'user_id': 'iva'},
      ]);
      media.remove(media.drafts.first);
      expect(media.tagRows(['ana']), [
        {'user_id': 'ana'}
      ]);
    });

    test('come back with a draft, also after JSON', () {
      final media = controller(2);
      media.placeTag('ana', media.drafts[1], 1.4, 0);
      final rows = jsonDecode(jsonEncode(media.tagRows(['ana']))) as List;
      final other = controller(2)..restoreTags(rows.cast<Map>());
      expect(other.tagRows(['ana']), [
        {'user_id': 'ana', 'position': 1, 'x': 1.0, 'y': 0.0}
      ]);
    });
  });

  testWidgets('a name points at its place and opens the profile',
      (tester) async {
    server.rows = [_row('ana', 0, 0.5, 0.25), _row('iva', 1, 0.5, 0.5)];
    await TagRepository.instance.load('p');
    String? opened;
    final before = openStickerProfile;
    openStickerProfile = (_, name) async => opened = name;
    addTearDown(() => openStickerProfile = before);
    await tester.pumpWidget(_app(const Center(
      child: SizedBox(
        width: 300,
        height: 400,
        child: PhotoTags(postId: 'p', position: 0, ratio: 1),
      ),
    )));
    expect(find.text('ana_name'), findsOneWidget);
    expect(find.text('iva_name'), findsNothing);
    final box = tester.getRect(find.byType(PhotoTags));
    final media = mediaRect(box.size, 1, BoxFit.contain);
    final label = tester.getRect(find.text('ana_name'));
    expect(label.center.dx, closeTo(box.center.dx, 1));
    expect(label.top, greaterThan(box.top + media.top + 75));
    await tester.tap(find.text('ana_name'));
    expect(opened, 'ana_name');
  });

  testWidgets('a name at an edge stays inside the photo', (tester) async {
    server.rows = [_row('ana', 0, 1, 1), _row('iva', 0, 0, 0)];
    await TagRepository.instance.load('p');
    await tester.pumpWidget(_app(const Center(
      child: SizedBox(
        width: 200,
        height: 200,
        child: PhotoTags(postId: 'p', position: 0, ratio: 1),
      ),
    )));
    final box = tester.getRect(find.byType(PhotoTags));
    for (final name in ['ana_name', 'iva_name']) {
      final label = tester.getRect(find.text(name));
      expect(box.contains(label.topLeft), isTrue, reason: name);
      expect(box.contains(label.bottomRight), isTrue, reason: name);
    }
  });

  testWidgets('a tap on the photo asks who it is and puts the name there',
      (tester) async {
    final media = controller(1);
    addTearDown(media.dispose);
    await tester.pumpWidget(
        _app(TagUsersWidget(media: media, reference: _Reference.new)));
    // Until the photo is read and its shape is known.
    bool ready() {
      final photo = find.byKey(const Key('tag-photo')).evaluate();
      return photo.isNotEmpty &&
          (photo.single.widget as GestureDetector).onTapUp != null;
    }

    for (var i = 0; i < 40 && !ready(); i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }
    await tester.tap(find.byKey(const Key('tag-photo')));
    await tester.pumpAndSettle();
    expect(server.asked.last, ('', true));
    await tester.tap(find.byKey(const ValueKey('person-ana')));
    await tester.pumpAndSettle();
    final row = media.tagRows(['ana']).single;
    expect(row['x'], closeTo(0.5, 0.02));
    expect(row['y'], closeTo(0.5, 0.02));
    expect(FFAppState().taggedUsers.single.id, 'ana');
    expect(find.text('ana_fit'), findsNWidgets(2));

    await tester.ensureVisible(find.byKey(const ValueKey('untag-ana')));
    await tester.tap(find.byKey(const ValueKey('untag-ana')));
    await tester.pumpAndSettle();
    expect(FFAppState().taggedUsers, isEmpty);
    expect(find.text('ana_fit'), findsNothing);
  });

  group('text', () {
    testWidgets('has links only for real names and words', (tester) async {
      final opened = <String>[];
      final profile = openStickerProfile, hashtag = openHashtag;
      openStickerProfile = (_, name) async => opened.add('@$name');
      openHashtag = (_, tag) async => opened.add('#$tag');
      addTearDown(() {
        openStickerProfile = profile;
        openHashtag = hashtag;
      });
      const text = 'Hej @ana_fit, #Čučanj! mejl ja@iva.com @ab';
      late List<InlineSpan> spans;
      await tester.pumpWidget(_app(Builder(builder: (context) {
        spans = linkedSpans(context, text);
        return const LinkedText(text, style: TextStyle(fontSize: 14));
      })));
      expect(find.text(text), findsOneWidget);
      final links = [
        for (final span in spans.cast<TextSpan>())
          if (span.recognizer != null) span.text,
      ];
      expect(links, ['@ana_fit', '#Čučanj']);
      expect(spans.map((span) => span.toPlainText()).join(), text);
      await tester.tapOnText(find.textRange.ofSubstring('@ana_fit'));
      await tester.tapOnText(find.textRange.ofSubstring('#Čučanj'));
      expect(opened, ['@ana_fit', '#Čučanj']);
    });

    testWidgets('suggests people while a name is written', (tester) async {
      final text = TextEditingController();
      addTearDown(text.dispose);
      await tester.pumpWidget(_app(Column(children: [
        TextField(controller: text),
        MentionSuggestions(controller: text),
      ])));
      await tester.enterText(find.byType(TextField), 'Trening sa @an');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(server.asked, [('an', false)]);
      await tester.tap(find.byKey(const ValueKey('person-ana')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(text.text, 'Trening sa @ana_fit ');
      expect(find.byKey(const Key('mention-suggestions')), findsNothing);
      await tester.enterText(find.byType(TextField), 'ja@an');
      await tester.pump(const Duration(milliseconds: 300));
      expect(server.asked, hasLength(1));
    });
  });

  group('people of a post', () {
    Future<void> show(WidgetTester tester, String author) async {
      await tester.pumpWidget(
          _app(TaggedUsersWidget(postId: 'p', authorId: author)));
      await tester.pump();
      await tester.pump();
    }

    testWidgets('someone tagged can take the name off', (tester) async {
      server.rows = [_row('me'), _row('ana')];
      await show(tester, 'iva');
      expect(find.text('ana_name'), findsOneWidget);
      expect(find.byKey(const Key('remove-my-tag')), findsOneWidget);
      await TagRepository.instance.removeMe('p');
      await tester.pump();
      expect(server.removed, ['p']);
      expect(find.text('me_name'), findsNothing);
      expect(find.byKey(const Key('remove-my-tag')), findsNothing);
    });

    testWidgets('others cannot, and a failure can be tried again',
        (tester) async {
      server
        ..rows = [_row('ana')]
        ..broken = true;
      await show(tester, 'iva');
      expect(find.text('This could not be loaded. Try again.'), findsOneWidget);
      server.broken = false;
      await tester.tap(find.byType(TextButton));
      await tester.pump();
      await tester.pump();
      expect(find.text('ana_name'), findsOneWidget);
      expect(find.byKey(const Key('remove-my-tag')), findsNothing);
    });
  });

  testWidgets('who may tag me is saved, and goes back after a failure',
      (tester) async {
    await tester.pumpWidget(_app(Builder(
      builder: (context) => TextButton(
        onPressed: () => showTagPermission(context),
        child: const Text('open'),
      ),
    )));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tag-permission-following')));
    await tester.pumpAndSettle();
    expect(server.chosen, TagPermission.following);
    server.broken = true;
    await tester.tap(find.byKey(const ValueKey('tag-permission-nobody')));
    await tester.pumpAndSettle();
    expect(server.chosen, TagPermission.following);
    expect(find.text('This was not saved. Try again.'), findsOneWidget);
  });
}
