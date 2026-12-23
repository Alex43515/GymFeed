import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_feed/backend/media/video_cut.dart';
import 'package:gym_feed/backend/media/video_parts.dart';
import 'package:gym_feed/backend/media/video_parts_player.dart';
import 'package:gym_feed/backend/media/video_preparation.dart';
import 'package:pro_video_editor/pro_video_editor.dart' show VideoRenderData;
import 'package:video_player/video_player.dart';

Duration s(num seconds) => Duration(milliseconds: (seconds * 1000).round());

const _tall = Size(1080, 1920);

VideoPart _part(String path, num start, num end, {Size size = _tall}) =>
    VideoPart(
      path: path,
      info: VideoInfo(size: size, duration: s(30)),
      start: s(start),
      end: s(end),
    );

List<(String, Duration, Duration)> _list(VideoParts parts) => [
  for (final part in parts.list) (part.path, part.start, part.end),
];

/// A player without a picture that writes down what it is asked.
class _Player extends VideoPlayerController {
  _Player(this.path, this.log) : super.networkUrl(Uri.parse('http://x/$path'));

  final String path;
  final List<String> log;
  bool gone = false;

  @override
  Future<void> initialize() async => value = value.copyWith(
    isInitialized: true,
    duration: s(30),
    size: _tall,
  );

  @override
  Future<void> play() async {
    log.add('$path play');
    value = value.copyWith(isPlaying: true);
  }

  @override
  Future<void> pause() async {
    if (gone) return;
    log.add('$path pause');
    value = value.copyWith(isPlaying: false);
  }

  @override
  Future<void> seekTo(Duration position) async {
    log.add('$path ${position.inSeconds}');
    value = value.copyWith(position: position);
  }

  @override
  Future<void> setVolume(double volume) async =>
      value = value.copyWith(volume: volume);

  void reach(num seconds) => value = value.copyWith(position: s(seconds));

  @override
  // ignore: must_call_super
  Future<void> dispose() async => gone = true;
}

class _Tool implements VideoTool {
  final log = <String>[];
  final players = <String, _Player>{};

  @override
  VideoPlayerController player(String path) =>
      players[path] = _Player(path, log);

  @override
  Future<VideoInfo> read(String path) => throw UnimplementedError();
  @override
  Future<String?> pick() => throw UnimplementedError();
  @override
  Future<List<Uint8List>> frames(String path, List<Duration> times, Size size) =>
      throw UnimplementedError();
  @override
  Stream<double> progress(String id) => const Stream.empty();
  @override
  Future<Uint8List> render(VideoRenderData data) => throw UnimplementedError();
  @override
  Future<String> renderFile(VideoRenderData data) => throw UnimplementedError();
  @override
  Future<void> remove(String path) async {}
  @override
  Future<void> cancel(String id) async {}
}

void main() {
  group('parts', () {
    final parts = VideoParts([_part('a', 5, 15), _part('b', 0, 20)]);

    test('time runs through all parts', () {
      expect(parts.length, s(30));
      expect(parts.startOf(1), s(10));
      expect(parts.at(s(4)), (index: 0, source: s(9)));
      expect(parts.at(s(10)), (index: 1, source: s(0)));
      expect(parts.at(s(99)), (index: 1, source: s(20)));
    });

    test('splitting keeps everything, close to an end it does nothing', () {
      expect(_list(parts.split(0, s(8))), [
        ('a', s(5), s(8)),
        ('a', s(8), s(15)),
        ('b', s(0), s(20)),
      ]);
      expect(parts.canSplit(0, s(5.5)), isFalse);
      expect(identical(parts.split(0, s(14.5)), parts), isTrue);
    });

    test('the last part cannot be deleted', () {
      final one = parts.without(0);
      expect(_list(one), [('b', s(0), s(20))]);
      expect(identical(one.without(0), one), isTrue);
    });

    test('an added video gets the time that is left', () {
      const long = VideoInfo(size: _tall, duration: Duration(seconds: 50));
      final full = parts.withVideo(0, 'c', long);
      expect(_list(full)[1], ('c', s(0), s(30)));
      expect(full.canAdd, isFalse);
      expect(identical(full.withVideo(0, 'd', long), full), isTrue);
      // It can only grow when another one gets shorter.
      expect(full.cutOf(1).withEnd(s(40)).length, s(30));
    });

    test('moving and sound do not touch the rest', () {
      final next = parts.withMuted(true).moved(1, 0);
      expect(_list(next).map((part) => part.$1), ['b', 'a']);
      expect(next.muted, isTrue);
      expect(parts.muted, isFalse);
    });

    test('the first video sets the shape', () {
      expect(parts.size, _tall);
      final mixed = VideoParts([
        _part('a', 0, 5, size: const Size(2160, 3840)),
        _part('b', 0, 5, size: const Size(1920, 1080)),
      ]);
      expect(mixed.mixed, isTrue);
      expect(mixed.size, _tall);
    });
  });

  group('player', () {
    testWidgets('goes from one video to the next and starts again', (
      tester,
    ) async {
      final tool = _Tool();
      final player = VideoPartsPlayer(
        tool,
        VideoParts([_part('a', 5, 7), _part('b', 1, 3)]),
      );
      await player.open();
      await tester.pump();
      expect(player.ready, isTrue);
      expect(player.position, s(0));
      await player.play();
      expect(tool.log, ['a 5', 'a play']);

      tool.players['a']!.reach(7);
      await tester.pump();
      expect((player.index, tool.players['b']!.value.isPlaying), (1, true));
      expect(tool.players['a']!.value.isPlaying, isFalse);
      expect(player.position, greaterThanOrEqualTo(s(2)));

      tool.players['b']!.reach(3);
      await tester.pump();
      expect((player.index, player.playing), (0, true));
      player.dispose();
      await tester.pump();
      expect(tool.players.values.every((one) => one.gone), isTrue);
    });

    testWidgets('a split without a cut plays on without a jump', (
      tester,
    ) async {
      final tool = _Tool();
      final player = VideoPartsPlayer(
        tool,
        VideoParts([_part('a', 0, 4), _part('a', 4, 9)]),
      );
      await player.open();
      await player.play();
      tool.log.clear();
      tool.players['a']!.reach(4);
      await tester.pump();
      expect(player.index, 1);
      expect(tool.log, isEmpty);
      player.dispose();
      await tester.pump();
    });

    testWidgets('a deleted middle is skipped', (tester) async {
      final tool = _Tool();
      final player = VideoPartsPlayer(
        tool,
        VideoParts([_part('a', 0, 4), _part('a', 9, 12)]),
      );
      await player.open();
      await player.play();
      tool.players['a']!.reach(4);
      await tester.pump();
      expect(tool.log, contains('a 9'));
      expect(player.index, 1);
      player.dispose();
      await tester.pump();
    });

    testWidgets('released players can be opened again', (tester) async {
      final tool = _Tool();
      final player = VideoPartsPlayer(tool, VideoParts([_part('a', 0, 4)]));
      await player.open();
      final first = tool.players['a']!;
      await player.release();
      expect((first.gone, player.ready), (true, false));
      await player.open();
      expect(player.ready, isTrue);
      player.dispose();
      await tester.pump();
    });
  });
}
