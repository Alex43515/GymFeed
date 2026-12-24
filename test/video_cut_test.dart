import 'package:flutter_test/flutter_test.dart';
import 'package:gym_feed/backend/media/video_cut.dart';
import 'package:gym_feed/custom_code/widgets/video_trim_screen.dart';

Duration s(num seconds) => Duration(milliseconds: (seconds * 1000).round());

void main() {
  test('a short video starts whole, a long one with its first minute', () {
    expect(VideoCut.whole(s(12)).length, s(12));
    final long = VideoCut.whole(s(95));
    expect((long.start, long.end), (s(0), s(60)));
  });

  test('ends never cross and at least one second stays', () {
    final cut = VideoCut.whole(s(12));
    expect(cut.withStart(s(40)).start, s(11));
    expect(cut.withEnd(s(-3)).end, s(1));
    expect(cut.withStart(s(-3)).start, s(0));
    expect(cut.withEnd(s(40)).end, s(12));
  });

  test('a part longer than a minute pulls its other end along', () {
    final cut = VideoCut.whole(s(95));
    final later = cut.withEnd(s(80));
    expect((later.start, later.end), (s(20), s(80)));
    final earlier = later.withStart(s(5));
    expect((earlier.start, earlier.end), (s(5), s(65)));
  });

  test('moving the part keeps its length and stays inside the video', () {
    final cut = VideoCut.whole(s(95)).withEnd(s(10));
    final moved = cut.movedTo(s(200));
    expect((moved.start, moved.end), (s(85), s(95)));
    expect(cut.movedTo(s(-4)).start, s(0));
  });

  test('a video shorter than a second stays whole', () {
    final cut = VideoCut.whole(s(0.4));
    expect(cut.withStart(s(0.3)).start, s(0));
    expect(cut.withEnd(s(0.1)).end, s(0.4));
  });

  test('a part next to others may only use the time that is left', () {
    final cut = VideoCut.whole(s(95), longest: s(20));
    expect(cut.length, s(20));
    expect(cut.withEnd(s(50)).start, s(30));
  });

  test('times read like a clock', () {
    expect(videoTime(s(0)), '0:00.0');
    expect(videoTime(s(7.44)), '0:07.4');
    expect(videoTime(s(59.97)), '1:00.0');
    expect(videoTime(s(83.2)), '1:23.2');
  });
}
