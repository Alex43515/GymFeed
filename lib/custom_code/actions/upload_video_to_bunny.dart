// Automatic FlutterFlow imports
import '/backend/backend.dart';
import '/backend/schema/structs/index.dart';
import '/flutter_flow/flutter_flow_theme.dart';
import '/flutter_flow/flutter_flow_util.dart';
import 'index.dart'; // Imports other custom actions
import '/flutter_flow/custom_functions.dart'; // Imports custom functions
import 'package:flutter/material.dart';
// Begin custom action code
// DO NOT REMOVE OR MODIFY THE CODE ABOVE!

import 'dart:typed_data';
import '/backend/media/tus_upload.dart';
import '/backend/media/video_file_size.dart';
import '/backend/supabase/repositories/media_repository.dart';
import '/backend/supabase/supabase.dart';

/// Uploads a (compressed) video's [bytes] straight to Bunny Stream using the
/// TUS resumable protocol, gated through the [MediaRepository] ticket system.
///
/// Returns the [UploadTicket] so the caller has the `assetId` (media_assets
/// row), the HLS `playlistUrl`, and the `thumbnailUrl`. Encoding continues
/// server-side; the media-webhook flips the asset to `ready` when done.
///
/// [onProgress] receives a value in [0.0 … 1.0] during the transfer.
Future<UploadTicket> uploadVideoToBunny(
  Uint8List bytes,
  String title, {
  String fileName = 'gymfeed-video.mp4',
  Future<void> Function(double progress)? onProgress,
}) async {
  // ── 1. Presigned upload ticket from the backend ─────────────────────────
  final ticket = await MediaRepository().requestVideoUpload(title: title);

  // ── 2. Mark the asset as uploading ──────────────────────────────────────
  await supabase
      .from('media_assets')
      .update({'status': 'uploading'}).eq('id', ticket.assetId);

  final extension = fileName.split('.').last.toLowerCase();
  final contentType = switch (extension) {
    'mov' => 'video/quicktime',
    'webm' => 'video/webm',
    'm4v' => 'video/x-m4v',
    _ => 'video/mp4',
  };

  // ── 3. Send the bytes; a lost connection continues where it stopped ─────
  await TusUpload().send(
    endpoint: Uri.parse(ticket.tusEndpoint),
    bytes: bytes,
    headers: ticket.tusHeaders,
    renewHeaders: () async =>
        (await MediaRepository().renewVideoUpload(ticket.assetId)).tusHeaders,
    metadata: {
      'filename': fileName,
      'filetype': contentType,
      'title': title.isEmpty ? 'gymfeed-video' : title,
    },
    onProgress: onProgress,
  );

  UploadedVideoSizes.remember(ticket.playlistUrl, bytes);
  return ticket;
}
