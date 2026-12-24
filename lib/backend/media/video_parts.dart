import 'dart:ui';

import 'video_cut.dart';
import 'video_export.dart';

/// How one piece goes over into the next. None of them changes how long the
/// video is, so texts and voices stay where they were put.
enum PartFade {
  none('No transition', Color(0x00000000)),
  black('Through black', Color(0xFF000000)),
  white('Through white', Color(0xFFFFFFFF));

  const PartFade(this.label, this.color);

  final String label;
  final Color color;
}

/// A rhythm for a video made of several others.
class VideoTemplate {
  const VideoTemplate(this.name, this.clips, this.length, this.fade);

  final String name;

  /// How many videos it is made for.
  final int clips;

  /// How long each of them plays.
  final Duration length;
  final PartFade fade;

  static const all = [
    VideoTemplate('Quick cuts', 6, Duration(milliseconds: 1500), PartFade.none),
    VideoTemplate('Before and after', 2, Duration(seconds: 4), PartFade.white),
    VideoTemplate('Training day', 5, Duration(seconds: 3), PartFade.black),
  ];
}

/// One piece of the finished video: a stretch of one file on the phone.
class VideoPart {
  const VideoPart({
    required this.path,
    required this.info,
    required this.start,
    required this.end,
    this.speed = 1,
    this.origin,
    this.fade = PartFade.none,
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

  /// How it goes over into the piece after it.
  final PartFade fade;

  static const speeds = [0.5, 1.0, 1.5, 2.0, 3.0];

  /// How long it plays in the finished video.
  Duration get length => (end - start) * (1 / speed);

  VideoPart cutTo(Duration start, Duration end) => _with(start, end, speed);

  VideoPart withFade(PartFade fade) => _with(start, end, speed, fade);

  VideoPart _with(Duration start, Duration end, double speed,
          [PartFade? fade]) =>
      VideoPart(
        path: path,
        info: info,
        start: start,
        end: end,
        speed: speed,
        origin: origin,
        fade: fade ?? this.fade,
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

  static const longestFade = Duration(milliseconds: 500);

  /// Over what piece [index] goes into the next one.
  PartFade fadeAfter(int index) =>
      index + 1 < list.length ? list[index].fade : PartFade.none;

  /// Half of it lies in each of the two pieces.
  Duration fadeLength(int index) => [
        longestFade,
        list[index].length,
        list[index + 1].length,
      ].reduce((a, b) => a < b ? a : b);

  bool get fades =>
      [for (var i = 0; i < list.length; i++) fadeAfter(i)]
          .any((fade) => fade != PartFade.none);

  /// What lies over the picture at [time].
  Color fadeAt(Duration time) {
    for (var i = 0; i + 1 < list.length; i++) {
      final fade = fadeAfter(i);
      if (fade == PartFade.none) continue;
      final away = (time - startOf(i + 1)).abs();
      final half = fadeLength(i) * 0.5;
      if (away < half) {
        return fade.color.withValues(
            alpha: 1 - away.inMicroseconds / half.inMicroseconds);
      }
    }
    return const Color(0x00000000);
  }

  VideoParts withFade(int index, PartFade fade) => list[index].fade == fade
      ? this
      : _with([...list]..[index] = list[index].withFade(fade));

  /// The pieces in the rhythm of [template]. Shorter ones stay as they are.
  VideoParts withTemplate(VideoTemplate template) => _with([
        for (final part in list)
          part._with(
            part.start,
            part.length > template.length
                ? part.start + template.length * part.speed
                : part.end,
            part.speed,
            template.fade,
          ),
      ]);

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
        part.cutTo(part.start, source).withFade(PartFade.none),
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
      _with([...list]..[index] = part.withFade(list[index].fade));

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
