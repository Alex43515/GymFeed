import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_feed/backend/media/video_export.dart';
import 'package:pro_video_editor/pro_video_editor.dart';

void main() {
  test('keeps the shape, never enlarges, and uses even sides', () {
    expect(
      videoExportSize(const Size(2160, 3840), 1080),
      const Size(1080, 1920),
    );
    expect(videoExportSize(const Size(3840, 2160), 720), const Size(1280, 720));
    expect(videoExportSize(const Size(1080, 1920), 720), const Size(720, 1280));
    expect(videoExportSize(const Size(480, 854), 1080), const Size(480, 854));
    final odd = videoExportSize(const Size(607, 1079), 1080);
    expect(odd.width % 2, 0);
    expect(odd.height % 2, 0);
    expect(() => videoExportSize(Size.zero, 720), throwsArgumentError);
  });

  test('length counts cuts, speed and every part', () {
    final video = EditorVideo.file('/a.mp4');
    expect(
      exportedDuration(
        [
          VideoSegment(
            video: video,
            startTime: const Duration(seconds: 2),
            endTime: const Duration(seconds: 8),
            playbackSpeed: 2,
          ),
          VideoSegment(video: video),
        ],
        const [Duration(seconds: 12), Duration(seconds: 5)],
      ),
      const Duration(seconds: 8),
    );
  });

  test('a stalled render is tried once more, other errors are not', () async {
    var calls = 0;
    Future<int> failing(String message, {int times = 9}) =>
        withOneRenderRetry(() async {
          if (calls++ < times) {
            throw PlatformException(code: 'RENDER_ERROR', message: message);
          }
          return 7;
        });
    const stalled = 'Render export stalled after 20s with no progress';
    expect(await failing(stalled, times: 1), 7);
    expect(calls, 2);
    calls = 0;
    await expectLater(failing(stalled), throwsA(isA<PlatformException>()));
    expect(calls, 2);
    calls = 0;
    await expectLater(failing('no space'), throwsA(isA<PlatformException>()));
    expect(calls, 1);
  });

  test('original sound is always re-encoded, a chosen volume is kept', () {
    final video = EditorVideo.file('/a.mp4');
    final data = videoExport(
      canvas: const Size(1080, 1920),
      segments: [
        VideoSegment(video: video),
        VideoSegment(video: video, volume: 0.4),
      ],
    );
    // Exactly 1 would copy the sound, which hangs Android exports at the end.
    expect(data.videoSegments!.first.volume, allOf(lessThan(1), closeTo(1, 0.01)));
    expect(data.videoSegments!.last.volume, 0.4);
  });

  test('exports at the planned quality', () {
    final data = videoExport(
      segments: [VideoSegment(video: EditorVideo.file('/a.mp4'))],
      canvas: const Size(2160, 3840),
      quality: VideoExportQuality.high,
    );
    expect(data.qualityConfig!.bitrate, 8000000);
    expect(data.qualityConfig!.resolution, const Size(1080, 1920));
    expect(data.maxFrameRate, 30);
    expect(data.toneMapHdrToSdr, isTrue);
    expect(data.shouldOptimizeForNetworkUse, isTrue);
    expect(data.enableAudio, isTrue);
  });
}
