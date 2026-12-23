import 'dart:async';

import 'package:flutter/material.dart';

import '/backend/media/video_preparation.dart';
import '/flutter_flow/app_localization.dart';
import '/flutter_flow/flutter_flow_theme.dart';
import 'create_ui.dart' show kCreateOnAccent;
import 'media_edit_screen.dart' show MediaPlace;
import 'video_trim_screen.dart';
import '/flutter_flow/uploaded_file.dart';

/// Lets the person cut and edit the video at [path], and prepares it for upload while
/// showing progress. Returns null when they cancel or close the screen.
Future<FFUploadedFile?> prepareVideo(
  BuildContext context,
  String path, {
  VideoTool tool = const PhoneVideoTool(),
  MediaPlace place = MediaPlace.post,
}) async {
  final choice = await chooseVideoCut(
    context,
    path,
    tool: tool,
    place: place,
  );
  if (choice == null) return null;
  try {
    if (!context.mounted) return null;
    return await _showPreparation(context, choice, tool);
  } finally {
    for (final path in choice.parts.ownFiles) {
      unawaited(tool.remove(path));
    }
  }
}

Future<FFUploadedFile?> _showPreparation(
  BuildContext context,
  VideoChoice choice,
  VideoTool tool,
) {
  return showGeneralDialog<FFUploadedFile>(
    context: context,
    barrierDismissible: false,
    barrierLabel: context.uiText('Preparing video'),
    barrierColor: Colors.black.withValues(alpha: 0.82),
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (_, __, ___) => VideoPrepareScreen(
      preparation: VideoPreparation(
        choice.parts,
        edit: choice.edit,
        tool: tool,
      ),
    ),
    transitionBuilder: (_, animation, __, child) =>
        FadeTransition(opacity: animation, child: child),
  );
}

enum _Step { working, failed }

/// Same card as the upload progress screen, which opens right after it.
class VideoPrepareScreen extends StatefulWidget {
  const VideoPrepareScreen({super.key, required this.preparation});

  final VideoPreparation preparation;

  @override
  State<VideoPrepareScreen> createState() => _VideoPrepareScreenState();
}

class _VideoPrepareScreenState extends State<VideoPrepareScreen> {
  _Step _step = _Step.working;
  double _progress = 0;
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  @override
  void dispose() {
    unawaited(widget.preparation.cancel());
    super.dispose();
  }

  Future<void> _start() async {
    setState(() {
      _step = _Step.working;
      _progress = 0;
    });
    try {
      final bytes = await widget.preparation.run(
        onProgress: (value) {
          if (mounted) setState(() => _progress = value);
        },
      );
      if (bytes == null) return;
      _close(FFUploadedFile(name: 'gymfeed-video.mp4', bytes: bytes));
    } catch (error) {
      debugPrint('Video preparation failed: $error');
      if (mounted) setState(() => _step = _Step.failed);
    }
  }

  void _close([FFUploadedFile? video]) {
    if (_closed || !mounted) return;
    _closed = true;
    Navigator.of(context).pop(video);
  }

  @override
  Widget build(BuildContext context) {
    final theme = FlutterFlowTheme.of(context);
    final (title, text) = switch (_step) {
      _Step.working => (
          'Preparing video',
          'Keep the app open while we prepare it.'
        ),
      _Step.failed => (
          'The video could not be prepared',
          'Try again or choose another video.'
        ),
    };
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _close();
      },
      child: Material(
        type: MaterialType.transparency,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340),
              child: Container(
                padding: const EdgeInsets.fromLTRB(24, 26, 24, 22),
                decoration: BoxDecoration(
                  color: theme.secondaryBackground,
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 84,
                      height: 84,
                      decoration: BoxDecoration(
                        color: theme.primary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Icon(
                        switch (_step) {
                          _Step.working => Icons.videocam_rounded,
                          _Step.failed => Icons.error_outline_rounded,
                        },
                        color:
                            _step == _Step.failed ? theme.error : theme.primary,
                        size: 34,
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      context.uiText(title),
                      textAlign: TextAlign.center,
                      style: theme.titleMedium.override(
                        fontFamily: theme.titleMediumFamily,
                        color: theme.tertiary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      context.uiText(text),
                      textAlign: TextAlign.center,
                      style: theme.bodySmall.override(
                        fontFamily: theme.bodySmallFamily,
                        color: theme.secondaryText,
                      ),
                    ),
                    const SizedBox(height: 20),
                    ..._controls(theme),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _controls(FlutterFlowTheme theme) {
    final cancel = _button(
      theme,
      key: const Key('video-prepare-cancel'),
      label: 'Cancel',
      onPressed: _close,
    );
    if (_step == _Step.working) {
      return [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: LinearProgressIndicator(
            value: _progress == 0 ? null : _progress,
            minHeight: 8,
            backgroundColor: theme.tertiary.withValues(alpha: 0.10),
            valueColor: AlwaysStoppedAnimation<Color>(theme.primary),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          '${(_progress * 100).round()}%',
          style: theme.bodySmall.override(
            fontFamily: theme.bodySmallFamily,
            color: theme.secondaryText,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(width: double.infinity, child: cancel),
      ];
    }
    return [
      Row(
        children: [
          Expanded(child: cancel),
          const SizedBox(width: 12),
          Expanded(
            child: _button(
              theme,
              key: const Key('video-prepare-continue'),
              label: 'Retry',
              filled: true,
              onPressed: () => unawaited(_start()),
            ),
          ),
        ],
      ),
    ];
  }

  Widget _button(
    FlutterFlowTheme theme, {
    required Key key,
    required String label,
    required VoidCallback onPressed,
    bool filled = false,
  }) {
    return TextButton(
      key: key,
      onPressed: onPressed,
      style: TextButton.styleFrom(
        backgroundColor: filled ? theme.primary : null,
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: filled
              ? BorderSide.none
              : BorderSide(color: theme.tertiary.withValues(alpha: 0.18)),
        ),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          context.uiText(label),
          maxLines: 1,
          style: theme.bodyMedium.override(
            fontFamily: theme.bodyMediumFamily,
            color: filled ? kCreateOnAccent : theme.tertiary,
            fontWeight: filled ? FontWeight.w600 : FontWeight.normal,
          ),
        ),
      ),
    );
  }
}
