import 'package:flutter/material.dart';
import 'feed_watch_progress.dart';

/// Non-web placeholder. Callers only construct this widget when `kIsWeb`.
class WebHlsVideoPlayer extends StatelessWidget {
  const WebHlsVideoPlayer({
    super.key,
    required this.videoUrl,
    this.thumbnailUrl,
    this.autoPlay = false,
    this.looping = false,
    this.muted = false,
    this.showControls = true,
    this.fit = BoxFit.cover,
    this.onPlaybackSample,
  });

  final String videoUrl;
  final String? thumbnailUrl;
  final bool autoPlay;
  final bool looping;
  final bool muted;
  final bool showControls;
  final BoxFit fit;
  final FeedPlaybackSample? onPlaybackSample;

  @override
  Widget build(BuildContext context) => const ColoredBox(color: Colors.black);
}
