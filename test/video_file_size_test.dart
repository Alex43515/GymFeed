import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_feed/backend/media/video_file_size.dart';

List<int> _u32(int value) => [
      for (final shift in [24, 16, 8, 0]) (value >> shift) & 0xff,
    ];

List<int> _box(String type, List<int> content, {bool long = false}) => long
    ? [..._u32(1), ...type.codeUnits, ..._u32(0), ..._u32(16 + content.length), ...content]
    : [..._u32(8 + content.length), ...type.codeUnits, ...content];

const _one = 0x10000;
const _upright = [_one, 0, 0, 0, _one, 0, 0, 0, 0x40000000];
const _quarter = [0, _one, 0, 0xffff0000, 0, 0, 0, 0, 0x40000000];
const _threeQuarters = [0, 0xffff0000, 0, _one, 0, 0, 0, 0, 0x40000000];
const _half = [0xffff0000, 0, 0, 0, 0xffff0000, 0, 0, 0, 0x40000000];

List<int> _track(int width, int height, List<int> matrix, {int version = 0}) =>
    _box('trak', [
      ..._box('tkhd', [
        version, 0, 0, 7, //
        ...List.filled(version == 1 ? 32 : 20, 0),
        ...List.filled(16, 0),
        for (final value in matrix) ..._u32(value),
        ..._u32(width << 16),
        ..._u32(height << 16),
      ]),
    ]);

Uint8List _file(List<List<int>> tracks, {bool long = false}) =>
    Uint8List.fromList([
      ..._box('ftyp', 'isom'.codeUnits),
      ..._box('mdat', List.filled(40, 9), long: long),
      ..._box('moov', [
        ..._box('mvhd', List.filled(100, 0)),
        for (final track in tracks) ...track,
      ]),
    ]);

void main() {
  test('an upright video stored lying down is upright', () {
    expect(shownVideoSize(_file([_track(1280, 720, _quarter)])), (720, 1280));
    expect(
      shownVideoSize(_file([_track(1280, 720, _threeQuarters, version: 1)])),
      (720, 1280),
    );
  });

  test('other videos keep their shape', () {
    expect(shownVideoSize(_file([_track(720, 1280, _upright)])), (720, 1280));
    expect(shownVideoSize(_file([_track(1280, 720, _half)])), (1280, 720));
  });

  test('sound before the picture and a long box are skipped', () {
    final file = _file(
      [_track(0, 0, _upright), _track(1280, 720, _quarter)],
      long: true,
    );
    expect(shownVideoSize(file), (720, 1280));
  });

  test('a broken file has no shape', () {
    expect(shownVideoSize(Uint8List(0)), isNull);
    expect(shownVideoSize(Uint8List.fromList(List.filled(200, 7))), isNull);
    final whole = _file([_track(1280, 720, _quarter)]);
    for (var length = 0; length < whole.length; length += 5) {
      expect(shownVideoSize(whole.sublist(0, length)), isNull);
    }
  });

  test('the shape is found again by the address of the video', () {
    UploadedVideoSizes.remember('v1', _file([_track(1280, 720, _quarter)]));
    UploadedVideoSizes.remember('v2', Uint8List(3));
    expect(UploadedVideoSizes.of('v1'), (720, 1280));
    expect(UploadedVideoSizes.of('v2'), isNull);
    expect(UploadedVideoSizes.of(null), isNull);
  });
}
