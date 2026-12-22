import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_feed/backend/media/image_upload_preparation.dart';

/// 24x12 JPEG taken "sideways", with a place, a phone name and a comment.
final Uint8List photoWithPlace = base64.decode(
    '/9j/4AAQSkZJRgABAQAAAQABAAD/4QCsRXhpZgAATU0AKgAAAAgAAwEPAAIAAAAMAAAA'
    'MgESAAMAAAABAAYAAIglAAQAAAABAAAAPgAAAABTZWNyZXRQaG9uZQAABAABAAIAAAAC'
    'TgAAAAACAAUAAAADAAAAdAADAAIAAAACRQAAAAAEAAUAAAADAAAAjAAAAAAAAAAsAAAA'
    'AQAAADAAAAABAAAAHgAAAAEAAAAUAAAAAQAAABsAAAABAAAAKAAAAAH//gAOcHJpdmF0'
    'ZSBub3Rl/9sAQwANCQoLCggNCwoLDg4NDxMgFRMSEhMnHB4XIC4pMTAuKS0sMzpKPjM2'
    'RjcsLUBXQUZMTlJTUjI+WmFaUGBKUVJP/9sAQwEODg4TERMmFRUmTzUtNU9PT09PT09P'
    'T09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09P/8AAEQgADAAY'
    'AwEiAAIRAQMRAf/EAB8AAAEFAQEBAQEBAAAAAAAAAAABAgMEBQYHCAkKC//EALUQAAIB'
    'AwMCBAMFBQQEAAABfQECAwAEEQUSITFBBhNRYQcicRQygZGhCCNCscEVUtHwJDNicoIJ'
    'ChYXGBkaJSYnKCkqNDU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6'
    'g4SFhoeIiYqSk5SVlpeYmZqio6Slpqeoqaqys7S1tre4ubrCw8TFxsfIycrS09TV1tfY'
    '2drh4uPk5ebn6Onq8fLz9PX29/j5+v/EAB8BAAMBAQEBAQEBAQEAAAAAAAABAgMEBQYH'
    'CAkKC//EALURAAIBAgQEAwQHBQQEAAECdwABAgMRBAUhMQYSQVEHYXETIjKBCBRCkaGx'
    'wQkjM1LwFWJy0QoWJDThJfEXGBkaJicoKSo1Njc4OTpDREVGR0hJSlNUVVZXWFlaY2Rl'
    'ZmdoaWpzdHV2d3h5eoKDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLD'
    'xMXGx8jJytLT1NXW19jZ2uLj5OXm5+jp6vLz9PX29/j5+v/aAAwDAQACEQMRAD8AzqKK'
    'K8w+pCiiigD/2Q==');

bool contains(Uint8List bytes, String text) =>
    latin1.decode(bytes).contains(text);

void main() {
  test('a photo is reduced to 1440 px at quality 82', () async {
    final result = await prepareImageForUpload(photoWithPlace,
        compress: (bytes, {required maxWidth, required quality}) async {
      expect((maxWidth, quality), (1440, 82));
      return removeJpegPrivateData(bytes);
    });
    expect(result.isJpeg, isTrue);
    // The file is 24x12 but was taken sideways, so people see 12x24.
    expect((result.width, result.height), (12, 24));
  });

  test('the place, phone and comment are removed, the direction stays', () {
    expect(contains(photoWithPlace, 'SecretPhone'), isTrue);
    expect(contains(photoWithPlace, 'private note'), isTrue);
    final clean = removeJpegPrivateData(photoWithPlace);
    expect(contains(clean, 'SecretPhone'), isFalse);
    expect(contains(clean, 'private note'), isFalse);
    expect(clean.length, lessThan(photoWithPlace.length));
    // Orientation 6 in the new, minimal EXIF block.
    expect(clean.sublist(2, 6), [0xff, 0xe1, 0, 34]);
    expect(clean[31], 6);
    // Cleaning twice changes nothing more.
    expect(removeJpegPrivateData(clean), clean);
  });

  test('a phone that cannot compress still never sends the place', () async {
    for (final compress in <ImageCompressor>[
      (_, {required maxWidth, required quality}) async =>
          throw UnsupportedError('no plugin'),
      (_, {required maxWidth, required quality}) async => Uint8List(0),
    ]) {
      final result =
          await prepareImageForUpload(photoWithPlace, compress: compress);
      expect(result.isJpeg, isTrue);
      expect(contains(result.bytes, 'SecretPhone'), isFalse);
      expect((result.width, result.height), (12, 24));
    }
  });

  test('damaged and other files are not changed', () async {
    Future<Uint8List> never(Uint8List _,
            {required int maxWidth, required int quality}) async =>
        throw StateError('must not run');
    final gif = Uint8List.fromList('GIF89a..........'.codeUnits);
    expect((await prepareImageForUpload(gif, compress: never)).bytes, gif);
    final cut = photoWithPlace.sublist(0, 30);
    expect(removeJpegPrivateData(cut), cut);
    expect(jpegSize(cut), isNull);
    expect(jpegSize(gif), isNull);
    expect(removeJpegPrivateData(Uint8List(0)), isEmpty);
  });

  test('iPhone HEIC photos are recognised and converted', () async {
    final heic =
        Uint8List.fromList([0, 0, 0, 24, ...'ftypheic'.codeUnits, 0, 0, 0, 0]);
    expect(imageKindOf(heic), ImageKind.heic);
    final result = await prepareImageForUpload(heic,
        compress: (_, {required maxWidth, required quality}) async =>
            removeJpegPrivateData(photoWithPlace));
    expect(result.isJpeg, isTrue);
  });
}
