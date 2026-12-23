import 'dart:ui';

import 'video_cut.dart';
import 'video_export.dart';

/// One piece of the finished video: a stretch of one file on the phone.
class VideoPart {
  const VideoPart({
    required this.path,
    required this.info,
    required this.start,
    required this.end,
    this.speed = 1,
    this.origin,
  });

  final String path;
  final VideoInfo info;
  final Duration start;
  final Duration end;

  /// 2 plays twice as fast.
  final double speed;

  /// What this piece showed before it was turned to play backwards. Its [path]
  /// is then a file that GymFeed made.
  final VideoPart? origin;

  static const speeds = [0.5, 1.0, 1.5, 2.0, 3.0];

  /// How long it plays in the finished video.
  Duration get length => (end - start) * (1 / speed);

  VideoPart cutTo(Duration start, Duration end) => _with(start, end, speed);

  VideoPart _with(Duration start, Duration end, double speed) =>
      VideoPart(
        path: path,
        info: info,
        start: start,
        end: end,
        speed: speed,
        origin: origin,
      );

  /// The same moments playing forwards again.
  VideoPart get forwards {
    final before = origin!;
    final from = before.end - end;
    return before._with(
      from < before.start ? before.start : from,
      before.end - start,
      speed,
    );
  }
}

/// A recorded voice over the finished video.
class VoiceOver {
  const VoiceOver({
    required this.path,
    required this.start,
    required this.length,
    this.skip = Duration.zero,
  });

  final String path;

  /// Where it begins in the finished video.
  final Duration start;
  final Duration length;

  /// What was recorded before the video began to play.
  final Duration skip;

  Duration get end => start + length;

  static const shortest = Duration(milliseconds: 300);

  VoiceOver _until(Duration time) => time >= end
      ? this
      : VoiceOver(path: path, start: start, length: time - start, skip: skip);
}

/// The pieces of the finished video in the order they play. Never changed in
/// place, so that every step can be undone.
class VideoParts {
  const VideoParts(this.list, {this.muted = false, this.voices = const []});

  VideoParts.single(String path, VideoInfo info)
      : this([_whole(path, info, maxPostVideoDuration)]);

  final List<VideoPart> list;
  final bool muted;

  /// In the order they play, never two at once.
  final List<VoiceOver> voices;

  /// The voices that fit in the video as long as it is now.
  List<VoiceOver> get heard => [
        for (final voice in voices)
          if (length - voice.start >= VoiceOver.shortest) voice._until(length),
      ];

  /// How loud the videos are, so that a voice can be understood.
  double get volume => muted ? 0 : (heard.isEmpty ? 1 : volumeUnderVoice);
  static const volumeUnderVoice = 0.3;

  /// Files that GymFeed made for this video.
  Set<String> get ownFiles => {
        for (final part in list)
          if (part.origin != null) part.path,
        for (final voice in voices) voice.path,
      };

  static const most = 20;

  static VideoPart _whole(String path, VideoInfo info, Duration longest) {
    final cut = VideoCut.whole(info.duration, longest: longest);
    return VideoPart(path: path, info: info, start: cut.start, end: cut.end);
  }

  Duration get length =>
      list.fold(Duration.zero, (sum, part) => sum + part.length);
  Duration get room => maxPostVideoDuration - length;

  /// Videos of another size than the first one.
  bool get mixed => list.any((part) => part.info.size != list.first.info.size);

  /// Different files whose pictures are stored equally large. Upright videos
  /// are often stored sideways, so the direction does not count.
  bool get alike {
    final paths = <Size, String>{};
    for (final part in list) {
      final size = part.info.size;
      final stored = Size(size.longestSide, size.shortestSide);
      if (paths.putIfAbsent(stored, () => part.path) != part.path) return true;
    }
    return false;
  }

  /// The first video decides the shape; others are shown whole inside it. All
  /// changes are measured in these pixels.
  Size get size => mixed
      ? videoExportSize(
          list.first.info.size,
          VideoExportQuality.high.shortSide,
        )
      : list.first.info.size;

  /// Where part [index] begins in the finished video.
  Duration startOf(int index) => list
      .take(index)
      .fold(Duration.zero, (sum, part) => sum + part.length);

  /// The part that plays at [time] and the moment in its own file.
  ({int index, Duration source}) at(Duration time) {
    var left = time < Duration.zero ? Duration.zero : time;
    for (var i = 0; i < list.length; i++) {
      if (left < list[i].length) {
        return (index: i, source: list[i].start + left * list[i].speed);
      }
      left -= list[i].length;
    }
    return (index: list.length - 1, source: list.last.end);
  }

  /// What part [index] may be cut to while the others keep their length.
  VideoCut cutOf(int index) {
    final part = list[index];
    return VideoCut(
      total: part.info.duration,
      start: part.start,
      end: part.end,
      longest: (room + part.length) * part.speed,
    );
  }

  VideoParts withCut(int index, VideoCut cut) =>
      _with([...list]..[index] = list[index].cutTo(cut.start, cut.end));

  /// The same piece faster or slower. When it would get too long, its end is
  /// cut off. Unchanged when even the shortest piece would not fit.
  VideoParts withSpeed(int index, double speed) {
    final part = list[index];
    if (speed == part.speed) return this;
    final longest = (room + part.length) * speed;
    final taken = part.end - part.start;
    if (longest < VideoCut.shortest && longest < taken) return this;
    final end = taken > longest ? part.start + longest : part.end;
    return _with([...list]..[index] = part._with(part.start, end, speed));
  }

  /// Both pieces must stay long enough to be handled with a finger.
  bool canSplit(int index, Duration source) {
    if (list.length >= most) return false;
    final part = list[index];
    return source - part.start >= VideoCut.shortest &&
        part.end - source >= VideoCut.shortest;
  }

  /// Cuts part [index] in two at the moment [source] of its own file.
  VideoParts split(int index, Duration source) {
    if (!canSplit(index, source)) return this;
    final part = list[index];
    return _with([...list]
      ..replaceRange(index, index + 1, [
        part.cutTo(part.start, source),
        part.cutTo(source, part.end),
      ]));
  }

  VideoParts without(int index) =>
      list.length < 2 ? this : _with([...list]..removeAt(index));

  VideoParts moved(int from, int to) {
    final next = [...list];
    next.insert(to, next.removeAt(from));
    return _with(next);
  }

  bool get canAdd => list.length < most && room >= VideoCut.shortest;

  /// Adds as much of another video as still fits, after part [index].
  VideoParts withVideo(int index, String path, VideoInfo info) => canAdd
      ? _with([...list]..insert(index + 1, _whole(path, info, room)))
      : this;

  VideoParts withPart(int index, VideoPart part) =>
      _with([...list]..[index] = part);

  VideoParts withMuted(bool value) =>
      VideoParts(list, muted: value, voices: voices);

  /// A new voice replaces older ones from where it begins.
  VideoParts withVoice(VoiceOver voice) => _withVoices([
        for (final old in voices)
          if (old.end <= voice.start || old.start >= voice.end)
            old
          else if (voice.start - old.start >= VoiceOver.shortest)
            old._until(voice.start),
        voice,
      ]..sort((a, b) => a.start.compareTo(b.start)));

  VideoParts withoutVoice(String path) =>
      _withVoices([...voices.where((voice) => voice.path != path)]);

  VideoParts _withVoices(List<VoiceOver> next) =>
      VideoParts(list, muted: muted, voices: List.unmodifiable(next));

  VideoParts _with(List<VideoPart> next) =>
      VideoParts(List.unmodifiable(next), muted: muted, voices: voices);
}
