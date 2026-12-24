import '/flutter_flow/flutter_flow_util.dart';
import '/flutter_flow/upload_data.dart';
import 'package:flutter/foundation.dart';

typedef MessageVideoCompressor = Future<FFUploadedFile?> Function(
    String filePath);

/// Compresses a selected chat video before it can enter the upload pipeline.
///
/// Keeping this as a mandatory, testable boundary prevents a future messaging
/// UI change from accidentally uploading the original gallery file. Null means
/// that the person cancelled.
Future<FFUploadedFile?> compressSelectedMessageVideo(
  SelectedFile selected, {
  required MessageVideoCompressor compressor,
}) async {
  if (kIsWeb) {
    if (selected.bytes.isEmpty) {
      throw StateError('The selected browser video is empty.');
    }
    return FFUploadedFile(
      name: selected.storagePath.split('/').last,
      bytes: selected.bytes,
    );
  }
  final path = selected.filePath;
  if (path == null || path.trim().isEmpty) {
    throw StateError('Video compression requires a local video file.');
  }
  final result = await compressor(path);
  if (result == null) return null;
  if (result.bytes?.isEmpty ?? true) {
    throw StateError('Video compression did not produce a playable file.');
  }
  return result;
}
