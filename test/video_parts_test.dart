import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_feed/backend/media/video_cut.dart';
import 'package:gym_feed/backend/media/video_parts.dart';
import 'package:gym_feed/backend/media/video_parts_player.dart';
import 'package:gym_feed/backend/media/video_preparation.dart';
import 'package:gym_feed/backend/media/voice_recorder.dart';
import 'package:pro_video_editor/pro_video_editor.dart' show VideoRenderData;
import 'package:video_player/video_player.dart';

Duration s(num seconds) => Duration(milliseconds: (seconds * 1000).round());

const _tall = Size(1080, 1920);

VideoPart _part(
  String path,
  num start,
  num end, {
  Size size = _tall,
  double speed = 1,
}) => VideoPart(
      speed: speed,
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

  @override
  Future<void> setPlaybackSpeed(double speed) async {
    log.add('$path ${(speed * 100).round()}%');
    value = value.copyWith(playbackSpeed: speed);
  }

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
  Future<List<String>> pickSeveral(int most) => throw UnimplementedError();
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
  VideoPlayerController voice(String path) => player(path);
  @override
  VoiceRecorder recorder() => throw UnimplementedError();
  @override
  Future<String> save(Uint8List video) async => '/cover.mp4';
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

    test('speed changes how long a part plays', () {
      final fast = parts.withSpeed(0, 2);
      expect(fast.length, s(25));
      expect(fast.startOf(1), s(5));
      expect(fast.at(s(2)), (index: 0, source: s(9)));
      expect(fast.split(0, s(9)).list.map((part) => part.speed), [2, 2, 1]);
      // 35 seconds are free and 5 are used: 80 seconds of the file fit.
      expect(fast.cutOf(0).longest, s(80));
    });

    test('a slower part never makes the video longer than a minute', () {
      final full = VideoParts([_part('a', 0, 30), _part('b', 0, 25)]);
      final slow = full.withSpeed(0, 0.5);
      expect(slow.length, s(60));
      expect(_list(slow).first, ('a', s(0), s(17.5)));
      final crowded = VideoParts([
        _part('a', 0, 1, speed: 3),
        _part('b', 0, 30),
        _part('b', 0, 29.6),
      ]);
      expect(identical(crowded.withSpeed(0, 0.5), crowded), isTrue);
    });

    test('a part turned backwards can be turned again', () {
      const info = VideoInfo(size: _tall, duration: Duration(seconds: 10));
      final back = VideoPart(
        path: 'back',
        info: info,
        start: Duration.zero,
        end: s(10),
        origin: parts.list.first,
      );
      // The first 3 seconds of it are the last 3 of the original.
      final again = back.cutTo(s(0), s(3)).forwards;
      expect((again.path, again.start, again.end), ('a', s(12), s(15)));
      expect(again.origin, isNull);
      expect(parts.withPart(0, back).ownFiles, {'back'});
      expect(parts.withPart(0, back).split(0, s(4)).ownFiles, {'back'});
    });

    VoiceOver voice(String path, num start, num length) =>
        VoiceOver(path: path, start: s(start), length: s(length));
    List<(String, Duration, Duration)> heard(VideoParts parts) =>
        [for (final v in parts.heard) (v.path, v.start, v.end)];

    test('a new voice replaces what it covers', () {
      final two = parts.withVoice(voice('x', 10, 5)).withVoice(voice('y', 2, 4));
      expect(heard(two), [('y', s(2), s(6)), ('x', s(10), s(15))]);
      final three = two.withVoice(voice('z', 5, 8));
      expect(heard(three), [('y', s(2), s(5)), ('z', s(5), s(13))]);
      expect(heard(three.withoutVoice('y')), [('z', s(5), s(13))]);
      expect(three.volume, VideoParts.volumeUnderVoice);
      expect(three.withMuted(true).volume, 0);
      expect(three.withMuted(true).voices, hasLength(2));
    });

    test('a shorter video cuts the voice and a longer one brings it back', () {
      final long = parts.withVoice(voice('x', 8, 5));
      final short = long.without(1);
      expect(heard(short), [('x', s(8), s(10))]);
      expect(heard(short.withVideo(0, 'b', parts.list[1].info)),
          [('x', s(8), s(13))]);
      expect(heard(long.withVoice(voice('y', 20, 5)).without(1)), hasLength(1));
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

    testWidgets('a fast part plays fast and the next one does not', (
      tester,
    ) async {
      final tool = _Tool();
      final player = VideoPartsPlayer(
        tool,
        VideoParts([_part('a', 0, 4, speed: 2), _part('a', 4, 9)]),
      );
      await player.open();
      await player.play();
      expect(tool.log, ['a 200%', 'a 0', 'a play']);
      tool.players['a']!.reach(3);
      expect(player.position.inMilliseconds, closeTo(1500, 200));
      tool.players['a']!.reach(4);
      await tester.pump();
      expect(player.index, 1);
      expect(tool.log, contains('a 100%'));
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

    testWidgets('a voice plays at its moment over a quieter video', (
      tester,
    ) async {
      final tool = _Tool();
      final player = VideoPartsPlayer(
        tool,
        VideoParts([_part('a', 0, 9)], voices: [
          VoiceOver(path: 'v', start: s(4), length: s(2), skip: s(1)),
        ]),
      );
      await player.open();
      expect(tool.players['a']!.value.volume, VideoParts.volumeUnderVoice);
      await player.play();
      await tester.pump();
      expect(tool.log, isNot(contains('v play')));
      tool.players['a']!.reach(5);
      await tester.pump();
      expect(tool.log, containsAllInOrder(['v 2', 'v play']));
      await player.pause();
      await tester.pump();
      expect(tool.players['v']!.value.isPlaying, isFalse);
      await player.play();
      await tester.pump();
      expect(tool.players['v']!.value.isPlaying, isTrue);
      tool.players['a']!.reach(7);
      await tester.pump();
      expect(tool.players['v']!.value.isPlaying, isFalse);
      player.dispose();
      await tester.pump();
      expect(tool.players['v']!.gone, isTrue);
    });

    testWidgets('plays once and without sound while recording', (tester) async {
      final tool = _Tool();
      final player = VideoPartsPlayer(
        tool,
        VideoParts([
          _part('a', 0, 4)
        ], voices: [
          VoiceOver(path: 'v', start: s(0), length: s(4)),
        ]),
      )..silent = true;
      await player.open();
      await player.play();
      await tester.pump();
      expect(tool.players['a']!.value.volume, 0);
      expect(tool.players.containsKey('v'), isFalse);
      tool.players['a']!.reach(4);
      await tester.pump();
      expect((player.playing, player.position), (false, s(4)));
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

  group('transitions and templates', () {
    final parts = VideoParts([
      _part('a', 0, 4).withFade(PartFade.black),
      _part('b', 0, 4).withFade(PartFade.white),
    ]);

    test('are dark in the middle and keep the length', () {
      expect(parts.length, s(8));
      expect(parts.fadeAt(s(4)), const Color(0xFF000000));
      expect(parts.fadeAt(s(3.875)).a, closeTo(0.5, 0.01));
      expect(parts.fadeAt(s(3.7)).a, 0);
      // Nothing comes after the last one.
      expect(parts.fadeAfter(1), PartFade.none);
      expect(parts.fadeAt(s(8)).a, 0);
      expect(parts.without(1).fades, isFalse);
    });

    test('stay at the end of their piece', () {
      final split = parts.split(0, s(2));
      expect([for (var i = 0; i < 3; i++) split.fadeAfter(i)],
          [PartFade.none, PartFade.black, PartFade.none]);
      expect(parts.withSpeed(0, 2).fadeAfter(0), PartFade.black);
      expect(parts.withPart(0, _part('c', 0, 3)).fadeAfter(0), PartFade.black);
      expect(identical(parts.withFade(0, PartFade.black), parts), isTrue);
    });

    test('a template shortens and never lengthens', () {
      const template =
          VideoTemplate('t', 3, Duration(seconds: 3), PartFade.white);
      final made = VideoParts([
        _part('a', 5, 15, speed: 2),
        _part('b', 0, 2),
        _part('c', 0, 9),
      ]).withTemplate(template);
      expect([for (final part in made.list) part.length], [s(3), s(2), s(3)]);
      expect(made.list.first.end, s(11));
      expect(made.fadeAfter(0), PartFade.white);
      expect(made.length, s(8));
    });
  });
}
