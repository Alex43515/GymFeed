import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_feed/backend/supabase/repositories/post_media_repository.dart';
import 'package:gym_feed/components/post_media_frame/post_carousel.dart';
import 'package:gym_feed/components/post_media_frame/post_media_frame.dart';
import 'package:gym_feed/backend/media/media_color.dart';
import 'package:gym_feed/custom_code/widgets/photos_filter_screen.dart';
import 'package:gym_feed/custom_code/widgets/post_media_controller.dart';
import 'package:gym_feed/custom_code/widgets/post_media_picker.dart';
import 'package:gym_feed/flutter_flow/uploaded_file.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show PostgrestException;

Uint8List _bytes(int value) => Uint8List.fromList([value]);

/// Uploads that end when the test says so.
class _Uploads {
  final photos = <int, Completer<PostMediaItem>>{};
  int started = 0;
  int videos = 0;

  late final media = PostMediaController(
    uploadPhoto: (bytes) {
      started++;
      return (photos[bytes.single] = Completer()).future;
    },
    uploadVideo: (_, __, onProgress) async {
      videos++;
      onProgress(0.5);
      return const PostMediaItem(videoUrl: 'https://x/v.m3u8');
    },
  );

  void done(int value) =>
      photos[value]!.complete(PostMediaItem(photoUrl: 'https://x/$value.jpg'));
  void fail(int value) => photos[value]!.completeError(StateError('offline'));
}

List<String> _urls(List<PostMediaItem>? items) => [
      for (final item in items ?? const <PostMediaItem>[])
        item.isVideo ? item.videoUrl : item.photoUrl,
    ];

class _Source extends PostMediaSource {
  @override
  bool get covers => true;

  @override
  Future<Uint8List?> cover(BuildContext context, Uint8List video) async =>
      _bytes(77);

  _Source(this.next);

  List<Uint8List> next;
  int? asked;
  int edits = 0;

  @override
  Future<List<Uint8List>> photos(int most) async {
    asked = most;
    return next;
  }

  @override
  Future<FFUploadedFile?> video(BuildContext context) async =>
      FFUploadedFile(name: 'a.mp4', bytes: _bytes(9));

  @override
  Future<Uint8List?> edit(BuildContext context, Uint8List photo) async {
    edits++;
    return _bytes(photo.single + 100);
  }

  final filtered = <(List<int>, MediaFilter)>[];
  MediaFilter look = MediaFilter.mono;

  @override
  Future<(PhotoLook, List<Uint8List>)?> filter(
    BuildContext context,
    List<Uint8List> photos,
    PhotoLook start,
  ) async {
    filtered.add(([for (final photo in photos) photo.single], start.filter));
    return (
      (filter: look, strength: 1.0),
      [
        for (final photo in photos)
          look == MediaFilter.original ? photo : _bytes(photo.single + 50),
      ],
    );
  }
}

Map<String, Object?> _row(String post, String photo) =>
    {'post_id': post, 'photo_url': photo, 'width': 1000, 'height': 1000};

void main() {
  group('making a post', () {
    test('waits for every upload and keeps the chosen order', () async {
      final uploads = _Uploads();
      final media = uploads.media..addPhotos([_bytes(1), _bytes(2)]);
      media
        ..addVideo(_bytes(3), 'a.mp4')
        ..move(2, 0);
      List<PostMediaItem>? result;
      final finished = media.finish().then((items) => result = items);
      uploads.done(2);
      await pumpEventQueue();
      expect(result, isNull);
      uploads.done(1);
      await finished;
      expect(_urls(result),
          ['https://x/v.m3u8', 'https://x/1.jpg', 'https://x/2.jpg']);
    });

    test('a failed upload is tried again when sharing', () async {
      final uploads = _Uploads();
      final media = uploads.media..addPhotos([_bytes(1)]);
      uploads.fail(1);
      await pumpEventQueue();
      expect(media.drafts.single.state, PostMediaState.failed);
      final again = media.finish();
      uploads.fail(1);
      expect(await again, isNull);
      final third = media.finish();
      uploads.done(1);
      expect(_urls(await third), ['https://x/1.jpg']);
    });

    test('an edited photo replaces the one that was still uploading', () async {
      final uploads = _Uploads();
      final media = uploads.media..addPhotos([_bytes(1)]);
      media.changePhoto(media.drafts.single, _bytes(2));
      uploads.done(2);
      await pumpEventQueue();
      uploads.done(1);
      expect(_urls(await media.finish()), ['https://x/2.jpg']);
    });

    test('ten at most, and removing makes room', () async {
      final uploads = _Uploads();
      final media = uploads.media
        ..addPhotos([for (var i = 0; i < 14; i++) _bytes(i)]);
      expect((media.drafts.length, media.room), (10, 0));
      media.addVideo(_bytes(1), 'a.mp4');
      expect(media.drafts, hasLength(10));
      media.remove(media.drafts.first);
      expect(media.room, 1);
    });

    testWidgets('a chosen cover goes along without sending the video again', (
      tester,
    ) async {
      final uploads = _Uploads();
      final media = uploads.media;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: PostMediaPicker(controller: media, source: _Source([])),
        ),
      ));
      await tester.tap(find.byKey(const Key('post-media-add-video')));
      await tester.pump();
      await tester.pump();
      expect(find.text('Cover'), findsOneWidget);
      final sent = media.drafts.single.item;
      await tester.tap(find.byKey(const Key('post-media-0')));
      await tester.pump();
      expect(media.uploading, isTrue);
      // A newer one wins over the one that is still being sent.
      media.changeCover(media.drafts.single, _bytes(78));
      uploads.done(77);
      await tester.pump();
      expect(media.uploading, isTrue);
      uploads.done(78);
      await tester.pump();
      final item = media.drafts.single.item!;
      expect(item.thumbnailUrl, 'https://x/78.jpg');
      expect((item.videoUrl, item.isVideo), (sent!.videoUrl, true));
      expect(uploads.videos, 1);
      tester.takeException();
    });

    testWidgets('one filter for all photos replaces the one before', (
      tester,
    ) async {
      final uploads = _Uploads();
      final source = _Source([]);
      final media = uploads.media;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: PostMediaPicker(controller: media, source: source),
            ),
          ),
        ),
      );
      media.addPhotos([_bytes(1)]);
      await tester.pump();
      expect(find.text('Filter for all photos'), findsNothing);
      media
        ..addVideo(_bytes(3), 'a.mp4')
        ..addPhotos([_bytes(2)]);
      await tester.pump();

      Future<List<int>> choose(MediaFilter look) async {
        source.look = look;
        await tester.tap(find.text('Filter for all photos'));
        await tester.pump();
        await tester.pump();
        return [for (final draft in media.photos) draft.photo!.single];
      }

      expect(await choose(MediaFilter.mono), [51, 52]);
      expect(uploads.photos.keys, containsAll([1, 2, 51, 52]));
      expect(uploads.videos, 1);
      // Again from the photos without a filter, not one on top of another.
      expect(await choose(MediaFilter.warm), [51, 52]);
      expect(source.filtered.last, isA<(List<int>, MediaFilter)>());
      expect(source.filtered.last.$1, [1, 2]);
      expect(source.filtered.last.$2, MediaFilter.mono);
      expect(await choose(MediaFilter.original), [1, 2]);

      // A photo edited afterwards keeps its filter as a part of it.
      await choose(MediaFilter.mono);
      media.changePhoto(media.photos.first, _bytes(9));
      await tester.pump();
      await choose(MediaFilter.warm);
      expect(source.filtered.last.$1, [9, 2]);
    });

    test('what a post already has counts as unchanged', () {
      final media = PostMediaController()
        ..start(const [PostMediaItem(photoUrl: 'a'), PostMediaItem(photoUrl: 'b')]);
      expect((media.changed, media.uploading), (false, false));
      media.move(0, 1);
      expect(media.changed, isTrue);
      media.start(const []);
      expect(media.drafts, hasLength(2));
    });

    testWidgets('one photo opens for editing, several are added at once', (
      tester,
    ) async {
      final uploads = _Uploads();
      final source = _Source([_bytes(1)]);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: PostMediaPicker(controller: uploads.media, source: source),
        ),
      ));
      await tester.tap(find.byKey(const Key('post-media-add-photos')));
      await tester.pump();
      await tester.pump();
      expect((source.asked, source.edits), (10, 1));
      expect(uploads.photos.keys, [101]);

      source.next = [_bytes(2), _bytes(3)];
      await tester.tap(find.byKey(const Key('post-media-add-photos')));
      await tester.pump();
      await tester.pump();
      expect((source.asked, source.edits), (9, 1));
      expect(find.byKey(const Key('post-media-2')), findsOneWidget);

      // Tapping one opens it for editing, and it is uploaded again.
      await tester.tap(find.byKey(const Key('post-media-1')));
      await tester.pump();
      await tester.pump();
      expect(source.edits, 2);
      expect(uploads.photos.keys, contains(102));

      await tester.tap(find.byKey(const Key('post-media-remove-0')));
      await tester.pump();
      expect(uploads.media.drafts, hasLength(2));
      tester.takeException();
    });
  });

  group('showing a post', () {
    setUp(MediaAspectRatioCache.clear);

    Widget post(String id, {VoidCallback? onTap}) => MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                PostCarousel(
                    postId: id, photoUrl: 'https://x/1.jpg', onTap: onTap),
              ],
            ),
          ),
        );

    testWidgets('one photo looks as before', (tester) async {
      PostMediaRepository.instance = PostMediaRepository(load: (_) async => []);
      await tester.pumpWidget(post('a'));
      await tester.pump();
      expect(find.byKey(const Key('post-carousel-dots')), findsNothing);
      expect(find.byType(PostMediaFrame), findsOneWidget);
    });

    testWidgets('several can be swiped and all have the same height', (
      tester,
    ) async {
      MediaAspectRatioCache.write('https://x/1.jpg', 4 / 5);
      PostMediaRepository.instance = PostMediaRepository(
        load: (_) async => [_row('a', 'https://x/2.jpg'), _row('a', 'https://x/3.jpg')],
      );
      await tester.pumpWidget(post('a'));
      await tester.pump();
      await tester.pump();
      expect(find.text('1/3'), findsOneWidget);
      final before = tester.getSize(find.byType(PageView));
      await tester.drag(find.byType(PageView), const Offset(-500, 0));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('2/3'), findsOneWidget);
      expect(tester.getSize(find.byType(PageView)), before);
      expect(
        tester.widget<PostMediaFrame>(find.byType(PostMediaFrame)).photoUrl,
        contains('2.jpg'),
      );
      tester.takeException();
    });

    testWidgets('a grid of posts asks once and marks only several', (
      tester,
    ) async {
      final asked = <List<String>>[];
      PostMediaRepository.instance = PostMediaRepository(load: (ids) async {
        asked.add(ids);
        return [_row('b', 'https://x/2.jpg')];
      });
      await tester.pumpWidget(const MaterialApp(
        home: Row(children: [
          SeveralMediaBadge(postId: 'a'),
          SeveralMediaBadge(postId: 'b'),
          SeveralMediaBadge(postId: 'c'),
        ]),
      ));
      await tester.pump();
      await tester.pump();
      expect(asked, [
        ['a', 'b', 'c']
      ]);
      expect(find.byKey(const Key('several-media-b')), findsOneWidget);
      expect(find.byKey(const Key('several-media-a')), findsNothing);
    });

    test('without the table the app asks once and goes on', () async {
      var asked = 0;
      final repository = PostMediaRepository(load: (_) async {
        asked++;
        throw const PostgrestException(message: 'no table', code: 'PGRST205');
      });
      await repository.prepare(['a']);
      await repository.prepare(['b']);
      expect(asked, 1);
      expect(repository.of('a'), isEmpty);
      expect(await repository.load('a'), isEmpty);
    });

    test('an editor hears about a failure instead of losing photos', () async {
      final repository =
          PostMediaRepository(load: (_) async => throw StateError('offline'));
      await repository.prepare(['a']);
      expect(repository.of('a'), isEmpty);
      await expectLater(repository.load('a'), throwsStateError);
    });
  });
}
