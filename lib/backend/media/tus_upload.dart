import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:http/http.dart' as http;

class TusUploadException implements Exception {
  const TusUploadException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Sends a file in parts and continues where it stopped after a lost
/// connection, instead of starting again.
class TusUpload {
  TusUpload({
    http.Client? client,
    this.chunkSize = 2 * 1024 * 1024,
    this.maxRetries = 6,
    this.requestTimeout = const Duration(minutes: 2),
    Future<void> Function(Duration)? wait,
  })  : _client = client,
        _wait = wait ?? ((delay) => Future<void>.delayed(delay));

  final http.Client? _client;
  final int chunkSize;

  /// Attempts in a row without any progress before giving up.
  final int maxRetries;
  final Duration requestTimeout;
  final Future<void> Function(Duration) _wait;

  static bool _isTemporary(int status) =>
      status >= 500 ||
      status == 408 ||
      status == 409 ||
      status == 423 ||
      status == 429;

  static Duration _backoff(int attempt) =>
      Duration(seconds: math.min(30, 1 << (attempt - 1)));

  Future<void> send({
    required Uri endpoint,
    required Uint8List bytes,
    required Map<String, String> headers,
    Map<String, String> metadata = const {},
    Future<Map<String, String>> Function()? renewHeaders,
    Future<void> Function(double progress)? onProgress,
  }) async {
    final client = _client ?? http.Client();
    try {
      final target =
          await _create(client, endpoint, bytes.length, headers, metadata);
      await _sendParts(
          client, target, bytes, headers, renewHeaders, onProgress);
    } finally {
      if (_client == null) client.close();
    }
  }

  Future<Uri> _create(http.Client client, Uri endpoint, int length,
      Map<String, String> headers, Map<String, String> metadata) async {
    for (var attempt = 1;; attempt++) {
      http.Response? response;
      Object? failure;
      try {
        response = await client.post(endpoint, headers: {
          'Tus-Resumable': '1.0.0',
          'Upload-Length': '$length',
          'Upload-Metadata': metadata.entries
              .map((e) => '${e.key} ${base64.encode(utf8.encode(e.value))}')
              .join(','),
          ...headers,
        }).timeout(requestTimeout);
      } catch (error) {
        failure = error;
      }
      if (response?.statusCode == 201) {
        final location = response!.headers['location'] ?? '';
        if (location.isEmpty) {
          throw const TusUploadException('Upload address is missing.');
        }
        // Bunny often answers with a path only.
        return endpoint.resolve(location);
      }
      if (response != null && !_isTemporary(response.statusCode)) {
        throw TusUploadException(
            'Upload could not start (${response.statusCode}).');
      }
      if (attempt >= maxRetries) {
        throw TusUploadException(
            'Upload could not start (${response?.statusCode ?? failure}).');
      }
      await _wait(_backoff(attempt));
    }
  }

  Future<void> _sendParts(
    http.Client client,
    Uri target,
    Uint8List bytes,
    Map<String, String> firstHeaders,
    Future<Map<String, String>> Function()? renewHeaders,
    Future<void> Function(double progress)? onProgress,
  ) async {
    var headers = firstHeaders;
    var renewed = false;
    var offset = 0;
    var failures = 0;
    while (offset < bytes.length) {
      final end = math.min(offset + chunkSize, bytes.length);
      int? accepted;
      int? status;
      try {
        final response = await client
            .patch(target,
                headers: {
                  'Tus-Resumable': '1.0.0',
                  'Content-Type': 'application/offset+octet-stream',
                  'Upload-Offset': '$offset',
                  ...headers,
                },
                body: Uint8List.sublistView(bytes, offset, end))
            .timeout(requestTimeout);
        status = response.statusCode;
        if (status == 204) {
          accepted =
              int.tryParse(response.headers['upload-offset'] ?? '') ?? end;
        }
      } catch (_) {
        // Connection lost: ask the server below how much it already has.
      }
      if (accepted == null) {
        if (status == 401 && renewHeaders != null && !renewed) {
          // The one-hour permission ran out during a long upload.
          renewed = true;
          headers = await renewHeaders();
          continue;
        }
        if (status != null && !_isTemporary(status)) {
          throw TusUploadException('Upload was refused ($status).');
        }
        failures++;
        if (failures >= maxRetries) {
          throw const TusUploadException(
              'The connection was lost. Please try again.');
        }
        await _wait(_backoff(failures));
        accepted = await _serverOffset(client, target, headers);
        if (accepted == null) continue;
      }
      if (accepted < 0 || accepted > bytes.length) {
        throw const TusUploadException('The server reported a wrong size.');
      }
      if (accepted > offset) {
        failures = 0;
        renewed = false;
      }
      offset = accepted;
      await onProgress?.call(offset / bytes.length);
    }
  }

  Future<int?> _serverOffset(
      http.Client client, Uri target, Map<String, String> headers) async {
    try {
      final response = await client.head(target, headers: {
        'Tus-Resumable': '1.0.0',
        ...headers,
      }).timeout(requestTimeout);
      if (response.statusCode == 200 || response.statusCode == 204) {
        return int.tryParse(response.headers['upload-offset'] ?? '');
      }
      // 401: the next part asks for a new permission.
      if (response.statusCode != 401 && !_isTemporary(response.statusCode)) {
        throw TusUploadException(
            'Upload cannot continue (${response.statusCode}).');
      }
    } on TusUploadException {
      rethrow;
    } catch (_) {
      // Still offline.
    }
    return null;
  }
}
