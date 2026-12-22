import 'dart:ui';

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
