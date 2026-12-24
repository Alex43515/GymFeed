// Automatic FlutterFlow imports
import '/backend/backend.dart';
import '/backend/schema/structs/index.dart';
import '/flutter_flow/flutter_flow_theme.dart';
import '/flutter_flow/flutter_flow_util.dart';
import 'index.dart';
import '/flutter_flow/custom_functions.dart';
import 'package:flutter/material.dart';
// Begin custom action code
// DO NOT REMOVE OR MODIFY THE CODE ABOVE!

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import '/custom_code/widgets/video_prepare_screen.dart';

/// Picks a video and returns bytes that can be sent to the shared Bunny
/// upload pipeline.
///
/// On a phone the video is made smaller first, with progress and a cancel
/// button; null means nothing was picked or it was cancelled. A browser reads
/// the selected bytes directly, as it has no local file to work on.
Future<FFUploadedFile?> pickAndPrepareVideo(BuildContext context) async {
  final picked = await ImagePicker().pickVideo(source: ImageSource.gallery);
  if (picked == null) return null;

  if (!kIsWeb) {
    if (!context.mounted) return null;
    return prepareVideo(context, picked.path);
  }

  final bytes = await picked.readAsBytes();
  if (bytes.isEmpty) {
    throw StateError('The selected video is empty.');
  }

  return FFUploadedFile(
    name: picked.name.isEmpty ? 'gymfeed-video.mp4' : picked.name,
    bytes: bytes,
  );
}
