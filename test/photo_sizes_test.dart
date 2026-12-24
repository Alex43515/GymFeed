import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_feed/backend/media/home_cache.dart';
import 'package:gym_feed/backend/media/image_upload_preparation.dart';
import 'package:gym_feed/backend/media/photo_sizes.dart';
import 'package:gym_feed/backend/supabase/repositories/post_media_repository.dart';
import 'package:gym_feed/backend/supabase/repositories/post_media_size_repository.dart';
import 'package:gym_feed/components/post_media_frame/post_media_frame.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

Uint8List jpeg(int width, int height) {
  final picture = img.Image(width: width, height: height);
  img.fill(picture, color: img.ColorRgb8(200, 60, 30));
  return img.encodeJpg(picture);
}

void main() {
  const base = 'https://x/images/me/abc';

  test('each place gets the smallest photo that is sharp there', () {
    const url = '${base}_w1440_1080_480.jpg';
    expect(photoFor(url, 300), '${base}_w480.jpg');
    expect(photoFor(url, 560), '${base}_w480.jpg');
    expect(photoFor(url, 700), '${base}_w1080.jpg');
    // An iPhone with 393 points and 3 pixels each.
    expect(photoFor(url, 1179), '${base}_w1080.jpg');
    expect(photoFor(url, 1440), url);
    expect(photoFor('$url?v=1', 300), '${base}_w480.jpg?v=1');
  });

  test('photos without smaller versions stay as they are', () {
    for (final url in [
      '',
      '$base.jpg',
      '${base}_w480.jpg',
      '${base}_w1440_1080_480.png',
      'https://firebasestorage.googleapis.com/a%2Fb.jpg?alt=media',
    ]) {
      expect(photoFor(url, 100), url);
    }
    expect(photoNameWithWidths('me/abc', [900, 480]), 'me/abc_w900_480.jpg');
    expect(photoFor('https://x/me/abc_w900_480.jpg', 800),
        'https://x/me/abc_w900_480.jpg');
  });

  group('smaller photos', () {
    PreparedImage photo(int width) => PreparedImage(jpeg(width, 40),
        isJpeg: true, width: width, height: 40);
    final asked = <int>[];
    Future<Uint8List> compress(Uint8List bytes,
        {required int maxWidth, required int quality}) async {
      asked.add(maxWidth);
      return jpeg(maxWidth, 20);
    }

    setUp(asked.clear);

    test('are never larger than the photo', () async {
      expect(
          (await smallerPhotos(photo(1440), kSmallerPhotoWidths,
                  compress: compress))
              .keys,
          [1080, 480]);
      expect(
          (await smallerPhotos(photo(900), kSmallerPhotoWidths,
                  compress: compress))
              .keys,
          [480]);
      expect(
          await smallerPhotos(photo(480), kSmallerPhotoWidths,
              compress: compress),
          isEmpty);
    });

    test('are all left out when one cannot be made', () async {
      expect(
          await smallerPhotos(photo(1440), kSmallerPhotoWidths,
              compress: (bytes, {required maxWidth, required quality}) async =>
                  maxWidth == 480 ? throw StateError('x') : jpeg(1080, 20)),
          isEmpty);
      // A phone that gives back another size than was asked for.
      expect(
          await smallerPhotos(photo(1440), kSmallerPhotoWidths,
              compress: (bytes, {required maxWidth, required quality}) async =>
                  bytes),
          isEmpty);
    });
  });

  test('a preview has the colour of the photo', () {
    final hash = blurhashOf(jpeg(60, 80))!;
    expect(hash.length, inInclusiveRange(6, 100));
    PhotoPreviews.remember('https://x/p.jpg', hash);
    final picture =
        img.decodePng(PhotoPreviews.pictureOf('https://x/p.jpg')!)!;
    final pixel = picture.getPixel(12, 12);
    expect(pixel.r, closeTo(200, 20));
    expect(pixel.b, closeTo(30, 20));
    expect(blurhashOf(Uint8List.fromList([1, 2, 3])), isNull);
    PhotoPreviews.remember('https://x/bad.jpg', 'not a preview');
    expect(PhotoPreviews.pictureOf('https://x/bad.jpg'), isNull);
    expect(PhotoPreviews.pictureOf('https://x/unknown.jpg'), isNull);
  });

  test('the server gives shape and preview together', () async {
    MediaAspectRatioCache.clear();
    final hash = blurhashOf(jpeg(60, 80));
    await PostMediaSizeRepository(
      load: (_) async => [
        {'post_id': 'a', 'width': 3, 'height': 4, 'blurhash': hash},
        // An older database without previews.
        {'post_id': 'b', 'width': 1, 'height': 1},
      ],
    ).prepare(
      {'a': 'https://x/a.m3u8', 'b': 'https://x/b.jpg'},
      stillUrls: {'a': 'https://x/a.jpg', 'b': 'https://x/b.jpg'},
    );
    expect(MediaAspectRatioCache.read('https://x/a.m3u8'), 0.75);
    expect(PhotoPreviews.hashOf('https://x/a.jpg'), hash);
    expect(PhotoPreviews.hashOf('https://x/b.jpg'), isNull);
  });

  test('a preview is stored with the photo and follows a new cover', () {
    const item = PostMediaItem(photoUrl: 'https://x/a.jpg', blurhash: 'LKO2?U');
    expect(PostMediaItem.fromRow(item.toRow()).blurhash, 'LKO2?U');
    const video = PostMediaItem(videoUrl: 'https://x/v.m3u8', blurhash: 'old');
    expect(video.withCover('https://x/c.jpg').blurhash, isNull);
    expect(
        video.withCover('https://x/c.jpg', blurhash: 'new').blurhash, 'new');
  });

  testWidgets('a post shows its preview while the photo is on its way', (
    tester,
  ) async {
    const url = 'https://x/slow_w1440_1080_480.jpg';
    PhotoPreviews.remember(url, blurhashOf(jpeg(60, 80)));
    MediaAspectRatioCache.write(url, 0.75);
    await tester.pumpWidget(const MaterialApp(
        home: Center(
            child: SizedBox(width: 160, child: PostMediaFrame(photoUrl: url)))));
    await tester.pump();
    expect(find.byType(PhotoPreview), findsOneWidget);
    tester.takeException();
  });

  group('Home from the last visit', () {
    const cache = HomeCache();
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('comes back for the same account only', () async {
      await cache.save('me', [
        {'post_id': 'a', 'caption': 'Čučanj'}
      ]);
      expect((await cache.read('me'))!.single['caption'], 'Čučanj');
      expect(await cache.read('other'), isNull);
    });

    test('is not shown when it is old, empty or broken', () async {
      expect(await cache.read('me'), isNull);
      await cache.save('me', []);
      expect(await cache.read('me'), isNull);
      final old =
          DateTime.now().subtract(const Duration(days: 3)).millisecondsSinceEpoch;
      for (final text in [
        '{"user":"me","at":$old,"rows":[{"post_id":"a"}]}',
        'broken'
      ]) {
        SharedPreferences.setMockInitialValues({'home_first_posts': text});
        expect(await cache.read('me'), isNull);
      }
    });
  });
}
