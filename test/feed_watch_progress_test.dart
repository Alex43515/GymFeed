import 'package:flutter_test/flutter_test.dart';
import 'package:gym_feed/custom_code/widgets/feed_watch_progress.dart';

void main() {
  test('counts actual playback without pauses, buffering, or seeks', () {
    final watch = FeedWatchProgress();
    void sample(int position, int time, {bool playing = true}) => watch.observe(
          Duration(milliseconds: position),
          const Duration(seconds: 10),
          playing,
          time,
        );

    sample(0, 0);
    sample(500, 500);
    sample(500, 4000); // Stalled playback.
    sample(510, 4100);
    sample(600, 4200, playing: false);
    sample(4000, 4600);
    sample(4500, 5100);
    sample(8000, 5600); // Jump in playback position.
    sample(8500, 6100);
    watch.finish((watched, duration, skipped) {
      expect(watched, 1500);
      expect(duration, 10000);
      expect(skipped, isFalse);
    }, leftVideo: false);
  });

  test('quick scroll after playing is a skip, while unplayed media is ignored',
      () {
    final watch = FeedWatchProgress();
    final skips = <bool>[];
    void report(int watched, int duration, bool skipped) => skips.add(skipped);
    watch.finish(report, leftVideo: true);
    expect(skips, isEmpty);

    watch.observe(Duration.zero, const Duration(seconds: 8), true, 0);
    watch.observe(const Duration(milliseconds: 600), const Duration(seconds: 8),
        true, 600);
    watch.finish(report, leftVideo: true);
    watch.finish(report, leftVideo: true);
    expect(skips, [true]);
  });

  test('completion waits for most of the clip to actually play', () {
    final watch = FeedWatchProgress();
    const duration = Duration(seconds: 5);
    for (var position = 0; position <= 4000; position += 500) {
      watch.observe(Duration(milliseconds: position), duration, true, position);
    }
    expect(watch.mostlyWatched, isFalse);
    watch.observe(const Duration(milliseconds: 4500), duration, true, 4500);
    expect(watch.mostlyWatched, isTrue);
  });
}
