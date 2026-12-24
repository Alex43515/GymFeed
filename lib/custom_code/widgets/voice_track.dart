import 'package:flutter/material.dart';

import '/backend/media/video_parts.dart';
import '/flutter_flow/app_localization.dart';
import '/flutter_flow/flutter_flow_theme.dart';
import 'create_ui.dart';

/// The whole finished video as one line, with a block wherever there is a
/// recorded voice. Touching it looks at that moment.
class VoiceTrack extends StatelessWidget {
  const VoiceTrack({
    super.key,
    required this.length,
    required this.voices,
    required this.position,
    required this.onSeek,
    this.recordingFrom,
  });

  final Duration length;
  final List<VoiceOver> voices;
  final Duration position;
  final ValueChanged<Duration> onSeek;

  /// Where the voice that is being recorded began.
  final Duration? recordingFrom;

  @override
  Widget build(BuildContext context) {
    final theme = FlutterFlowTheme.of(context);
    // Time runs left to right in every language.
    return Directionality(
      textDirection: TextDirection.ltr,
      child: LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth;
          double at(Duration time) =>
              (time.inMicroseconds / length.inMicroseconds).clamp(0.0, 1.0) *
              width;
          void look(Offset place) =>
              onSeek(length * (place.dx / width).clamp(0.0, 1.0));
          Widget block(Duration start, Duration end, Color color) => Positioned(
            left: at(start),
            width: at(end) - at(start),
            top: 0,
            bottom: 0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(6),
              ),
            ),
          );
          final recording = recordingFrom;
          return Semantics(
            label: context.uiText('Voice'),
            child: GestureDetector(
              key: const Key('voice-track'),
              behavior: HitTestBehavior.opaque,
              onTapDown: (details) => look(details.localPosition),
              onHorizontalDragUpdate: (details) => look(details.localPosition),
              child: Container(
                height: 34,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: kCreateSurface,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Stack(
                  children: [
                    for (final voice in voices)
                      block(
                        voice.start,
                        voice.end,
                        theme.primary.withValues(alpha: 0.45),
                      ),
                    if (recording != null)
                      block(recording, position, theme.error),
                    Positioned(
                      left: (at(position) - 1).clamp(0.0, width - 2),
                      width: 2,
                      top: 0,
                      bottom: 0,
                      child: ColoredBox(color: theme.tertiary),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
