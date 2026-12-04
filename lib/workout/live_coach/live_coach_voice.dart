import 'dart:typed_data';
import 'package:http/http.dart' as http;
import '/backend/supabase/ai_service.dart';

/// Cloud voice synthesis and device fallback share one cancellable operation.
/// No synthesized audio is saved to disk or sent to Supabase Storage.
class LiveCoachVoice {
  LiveCoachVoice({
    required this.playAudio,
    required this.playOffline,
    required this.stopPlayback,
    AiService? ai,
    Future<Uint8List> Function(String, http.Client)? synthesize,
    http.Client Function()? createClient,
  })  : _synthesize = synthesize ??
            ((text, client) =>
                (ai ?? AiService()).openAiSpeech(text, httpClient: client)),
        _createClient = createClient ?? http.Client.new;

  final Future<bool> Function(Uint8List, String, bool) playAudio;
  final Future<bool> Function(String, bool) playOffline;
  final void Function() stopPlayback;
  final Future<Uint8List> Function(String, http.Client) _synthesize;
  final http.Client Function() _createClient;
  http.Client? _client;
  int _epoch = 0;
  bool _closed = false;
  bool _advice = false;

  Future<bool> speak(String text, {bool advice = true}) async {
    if (_closed || _client != null) return false;
    stopPlayback();
    final token = ++_epoch;
    final client = _createClient();
    _client = client;
    _advice = advice;
    try {
      final bytes =
          await _synthesize(text, client).timeout(const Duration(seconds: 5));
      if (_closed || token != _epoch) return false;
      if (await playAudio(bytes, text, advice)) return true;
    } catch (_) {
      // A voice failure cannot refund or repeat a successful movement analysis.
    } finally {
      client.close();
      if (identical(_client, client)) _client = null;
    }
    if (_closed || token != _epoch) return false;
    return playOffline(text, advice);
  }

  void cancel({bool adviceOnly = false}) {
    if (adviceOnly && !_advice) return;
    _epoch++;
    _client?.close();
    _client = null;
    stopPlayback();
  }

  void dispose() {
    cancel();
    _closed = true;
  }
}
