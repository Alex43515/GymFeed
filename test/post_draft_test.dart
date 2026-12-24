import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_feed/backend/media/post_draft.dart';
import 'package:gym_feed/backend/media/post_outbox.dart';
import 'package:gym_feed/backend/supabase/repositories/post_media_repository.dart';
import 'package:gym_feed/backend/supabase/repositories/sticker_repository.dart';
import 'package:gym_feed/components/post_outbox_bar/post_outbox_bar.dart';
import 'package:gym_feed/custom_code/widgets/post_drafting.dart';
import 'package:gym_feed/custom_code/widgets/post_media_controller.dart';

class _Files implements DraftFiles {
  final files = <String, Uint8List>{};
  int written = 0;
  bool full = false;

  @override
  Future<List<String>> list(String folder) async => {
        for (final path in files.keys)
          if (path.startsWith('$folder/'))
            path.substring(folder.length + 1).split('/').first,
      }.toList();
  @override
  Future<Uint8List?> read(String path) async {
    final bytes = files[path];
    return bytes == null ? null : Uint8List.fromList(bytes);
  }

  @override
  Future<void> write(String path, Uint8List bytes) async {
    if (full) throw StateError('No space left');
    written += bytes.length;
    files[path] = bytes;
  }

  @override
  Future<void> delete(String path) async =>
      files.removeWhere((key, _) => key == path || key.startsWith('$path/'));
}

void main() {
  late _Files files;
  late PostDraftStore store;
  String? me;
  var uploads = 0;
  var online = true;
  late List<(PostDraft, List<PostMediaItem>)> shared;

  PostMediaController controller() => PostMediaController(
        uploadPhoto: (bytes) async {
          uploads++;
          if (!online) throw StateError('offline');
          return PostMediaItem(photoUrl: 'https://x/${bytes.first}.jpg');
        },
        uploadVideo: (bytes, name, progress) async {
          uploads++;
          if (!online) throw StateError('offline');
          progress(1);
          return const PostMediaItem(
              videoUrl: 'https://x/v.m3u8', videoAssetId: 'asset');
        },
      );

  PostOutbox outbox({PostPublisher? publish}) => PostOutbox(
        store: store,
        media: controller,
        publish: publish ?? (draft, items) async => shared.add((draft, items)),
      );

  setUp(() {
    files = _Files();
    me = 'me';
    store = PostDraftStore(files: files, owner: () => me, available: true);
    uploads = 0;
    online = true;
    shared = [];
  });

  PostDraft draft(List<PostMediaRecord> media,
          {String? id, bool sending = false}) =>
      PostDraft(
        id: id,
        food: false,
        fields: const {
          'caption': 'Leg day 💪 čučanj',
          'tagged': ['a']
        },
        media: media,
        sending: sending,
      );

  group('drafts', () {
    test('come back with everything in them', () async {
      final sticker = MediaSticker(
          kind: StickerKind.location, data: const {'name': 'Gym'}, x: 0.2);
      final one = draft([
        PostMediaRecord(
          photo: Uint8List.fromList([1, 2]),
          plain: Uint8List.fromList([3]),
          item: const PostMediaItem(
              photoUrl: 'https://x/1.jpg', width: 3, height: 4),
          stickers: [sticker],
        ),
        PostMediaRecord(
          video: Uint8List.fromList([4]),
          videoName: 'a.mov',
          cover: Uint8List.fromList([5]),
          sent: const PostMediaItem(videoUrl: 'https://x/v.m3u8'),
        ),
      ]);
      await store.save(one);

      final listed = (await store.list()).single;
      expect(listed.title, 'Leg day 💪 čučanj');
      expect((listed.count, listed.isVideo, listed.sending), (2, false, false));
      expect(listed.picture, [1, 2]);

      final back = (await store.open(one.id))!;
      expect(back.fields['tagged'], ['a']);
      expect(back.media.first.photo, [1, 2]);
      expect(back.media.first.plain, [3]);
      expect(back.media.first.item!.width, 3);
      expect(back.media.first.stickers.single.x, 0.2);
      expect(back.media.last.video, [4]);
      expect(back.media.last.videoName, 'a.mov');
      expect(back.media.last.cover, [5]);
      expect(back.media.last.sent!.videoUrl, 'https://x/v.m3u8');
      expect(back.media.last.item, isNull);
    });

    test('a changed word does not write the video again', () async {
      final video = Uint8List(100000);
      final one = draft([PostMediaRecord(video: video, videoName: 'a.mp4')]);
      await store.save(one);
      final before = files.written;
      await store.save(one);
      expect(files.written - before, lessThan(5000));

      final opened = (await store.open(one.id))!;
      final again = files.written;
      await store.save(opened);
      expect(files.written - again, lessThan(5000));
    });

    test('a removed photo leaves no file behind', () async {
      final one = draft([
        PostMediaRecord(photo: Uint8List.fromList([1])),
        PostMediaRecord(photo: Uint8List.fromList([2])),
      ]);
      await store.save(one);
      expect(files.files, hasLength(3));
      await store.save(draft([one.media.first], id: one.id));
      expect(files.files, hasLength(2));
      await store.delete(one.id);
      expect(files.files, isEmpty);
    });

    test('another account sees nothing, a broken one is skipped', () async {
      await store.save(draft([
        PostMediaRecord(photo: Uint8List.fromList([1])),
      ]));
      files.files['me/broken/post.json'] = Uint8List.fromList([1, 2, 3]);
      expect(await store.list(), hasLength(1));
      me = 'other';
      expect(await store.list(), isEmpty);
      me = null;
      expect(await store.list(), isEmpty);
    });

    test('what was uploaded is not uploaded again', () async {
      final media = controller()
        ..restore([
          PostMediaRecord(
            photo: Uint8List.fromList([1]),
            item: const PostMediaItem(photoUrl: 'https://x/1.jpg'),
          ),
          PostMediaRecord(
            video: Uint8List.fromList([4]),
            videoName: 'a.mp4',
            cover: Uint8List.fromList([5]),
            sent: const PostMediaItem(videoUrl: 'https://x/v.m3u8'),
          ),
        ]);
      final items = await media.finish();
      expect(uploads, 1, reason: 'only the cover');
      expect(items!.last.thumbnailUrl, 'https://x/5.jpg');
      expect(items.last.videoUrl, 'https://x/v.m3u8');
    });
  });

  group('sharing in the background', () {
    PostMediaController photo() =>
        controller()..addPhotos([Uint8List.fromList([7])]);

    test('shares once and removes the draft', () async {
      final box = outbox();
      final media = photo();
      final one = draft(media.records, sending: true);
      box
        ..send(one, media)
        ..send(one, media);
      await pumpEventQueue();
      expect(shared.single.$1.id, one.id);
      expect(shared.single.$2.single.photoUrl, 'https://x/7.jpg');
      expect(box.published, 1);
      expect(box.posts, isEmpty);
      expect(files.files, isEmpty);
    });

    test('goes on after the app was closed, with the same id', () async {
      online = false;
      final media = photo();
      final one = draft(media.records, sending: true);
      final before = outbox()..send(one, media);
      await pumpEventQueue();
      expect(before.posts.single.failed, isTrue);
      expect((await store.list()).single.sending, isTrue);

      online = true;
      final after = outbox();
      await after.resume();
      await after.resume();
      await pumpEventQueue();
      expect(shared.single.$1.id, one.id);
      expect(await store.list(), isEmpty);
    });

    test('a failure can be tried again or kept as a draft', () async {
      var fail = true;
      final box = outbox(publish: (draft, items) async {
        if (fail) throw StateError('server');
        shared.add((draft, items));
      });
      final media = photo();
      box.send(draft(media.records, sending: true), media);
      await pumpEventQueue();
      expect(box.posts.single.failed, isTrue);
      fail = false;
      box.retryAll();
      await pumpEventQueue();
      expect(shared, hasLength(1));
      expect(uploads, 1, reason: 'the photo was already there');

      fail = true;
      final second = photo();
      box.send(draft(second.records, sending: true), second);
      await pumpEventQueue();
      await box.keepAsDraft(box.posts.single);
      expect(box.posts, isEmpty);
      expect((await store.list()).single.sending, isFalse);
    });

    test('never shares under another account', () async {
      final wait = Completer<PostMediaItem>();
      final media = PostMediaController(uploadPhoto: (_) => wait.future)
        ..addPhotos([Uint8List.fromList([7])]);
      final box = outbox()..send(draft(media.records, sending: true), media);
      await pumpEventQueue();
      me = 'other';
      wait.complete(const PostMediaItem(photoUrl: 'https://x/7.jpg'));
      await pumpEventQueue();
      expect(shared, isEmpty);
      expect(box.posts, isEmpty);
      me = 'me';
      expect(box.posts.single.failed, isTrue);
      expect(await store.list(), hasLength(1));
    });

    test('a full phone does not stop it', () async {
      files.full = true;
      final media = photo();
      outbox().send(draft(media.records, sending: true), media);
      await pumpEventQueue();
      expect(shared, hasLength(1));
    });
  });

  group('on the screen', () {
    /// The store waits on real time.
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pump();
      }
    }

    Widget app(Widget child) => MaterialApp(
        theme: ThemeData.dark(), home: Scaffold(body: Center(child: child)));

    testWidgets('Home shows a failed post and shares it on request', (
      tester,
    ) async {
      online = false;
      final box = outbox();
      final media = controller()..addPhotos([Uint8List.fromList([7])]);
      var refreshed = 0;
      await tester.pumpWidget(app(
          PostOutboxBar(outbox: box, onPublished: () => refreshed++)));
      box.send(draft(media.records, sending: true), media);
      await tester.pump();
      expect(find.text('Sharing your post…'), findsOneWidget);
      await settle(tester);
      await tester.pump();
      expect(find.text('Your post was not shared.'), findsOneWidget);
      online = true;
      await tester.tap(find.byKey(const Key('outbox-retry')));
      await settle(tester);
      await tester.pump();
      expect((shared.length, refreshed), (1, 1));
      expect(find.text('Your post is shared.'), findsOneWidget);
      expect(find.byKey(const Key('outbox-retry')), findsNothing);
      await tester.pumpAndSettle(const Duration(seconds: 5));
    });

    testWidgets('drafts open with a tap and are deleted with two', (
      tester,
    ) async {
      PostDraftSummary summary(String id) => PostDraftSummary(
          id: id,
          food: false,
          title: id == 'a' ? 'Back day' : '',
          savedAt: DateTime(2026, 12, 24, 13, 5),
          count: 1,
          sending: false);
      final opened = <String>[], deleted = <String>[];
      await tester.pumpWidget(app(PostDraftsRow(
        drafts: [summary('a'), summary('b')],
        onOpen: (draft) => opened.add(draft.id),
        onDelete: (draft) async => deleted.add(draft.id),
      )));
      await tester.tap(find.text('Drafts'));
      await tester.pumpAndSettle();
      expect(find.text('Without text'), findsOneWidget);
      await tester.tap(find.byKey(const Key('draft-delete-b')));
      await tester.pumpAndSettle();
      expect(deleted, isEmpty);
      await tester.tap(find.byKey(const Key('draft-delete-sure-b')));
      await tester.pumpAndSettle();
      expect(deleted, ['b']);
      await tester.tap(find.text('Back day'));
      await tester.pumpAndSettle();
      expect(opened, ['a']);
    });

    testWidgets('leaving asks first, and a draft can be opened again', (
      tester,
    ) async {
      final old = PostDraftStore.instance;
      // Made here, so that it runs on the clock of this test.
      store = PostDraftStore(files: files, owner: () => me, available: true);
      PostDraftStore.instance = store;
      addTearDown(() => PostDraftStore.instance = old);
      await tester.pumpWidget(app(const _Screen()));
      await tester.enterText(find.byType(TextField), 'Chest day');
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      expect(await store.list(), hasLength(1), reason: 'saved by itself');

      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('draft-keep-editing')));
      await tester.pumpAndSettle();
      expect(find.text('left'), findsNothing);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save draft'));
      await tester.pumpAndSettle();
      expect(find.text('left'), findsOneWidget);
      expect((await store.list()).single.title, 'Chest day');

      await tester.pumpWidget(app(_Screen(key: UniqueKey())));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('post-drafts')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chest day'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, 'Chest day'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('draft-discard')));
      await tester.pumpAndSettle();
      expect(await store.list(), isEmpty);
      await tester.pump(const Duration(seconds: 3));
    });
  });
}

class _Screen extends StatefulWidget {
  const _Screen({super.key});
  @override
  State<_Screen> createState() => _ScreenState();
}

class _ScreenState extends State<_Screen> with PostDrafting<_Screen> {
  final _text = TextEditingController();
  bool _left = false;

  @override
  bool get draftIsFood => false;
  @override
  Map<String, TextEditingController> get draftTexts => {'caption': _text};
  @override
  Map<String, dynamic> readDraftChoices() => {};
  @override
  void showDraftChoices(Map<String, dynamic> fields) {}
  @override
  void closeDrafting() => setState(() => _left = true);

  @override
  void initState() {
    super.initState();
    startDrafting();
  }

  @override
  void dispose() {
    stopDrafting();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _left
      ? const Text('left')
      : Column(mainAxisSize: MainAxisSize.min, children: [
          if (drafts.isNotEmpty && !hasDraftContent)
            PostDraftsRow(
                drafts: drafts, onOpen: openDraft, onDelete: deleteDraft),
          TextField(controller: _text),
          TextButton(onPressed: leaveDrafting, child: const Text('Close')),
        ]);
}
