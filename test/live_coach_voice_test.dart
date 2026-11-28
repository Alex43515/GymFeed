import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:gym_feed/backend/supabase/ai_service.dart';
import 'package:gym_feed/workout/live_coach/live_coach_voice.dart';

void main() {
  test('speech uses the authenticated proxy and preserves non-UTF8 MP3 bytes',
      () async {
    final client = SupabaseClient('https://voice.test', 'public-test-key');
    addTearDown(client.dispose);
    final token = '${base64Url.encode(utf8.encode('{"alg":"HS256"}'))}.'
        '${base64Url.encode(utf8.encode('{"exp":4102444800,"sub":"test-user"}'))}.test';
    await client.auth.recoverSession(jsonEncode({
      'access_token': token,
      'refresh_token': 'test-refresh',
      'token_type': 'bearer',
      'expires_in': 3600,
      'expires_at': 4102444800,
      'user': {
        'id': 'test-user',
        'app_metadata': {},
        'user_metadata': {},
        'aud': 'authenticated',
        'created_at': '2026-11-28T00:00:00Z'
      },
    }));
    final bytes = Uint8List.fromList([73, 68, 51, 255, 254, 0, 129]);
    final transport = MockClient((request) async {
      expect(request.url.path, '/functions/v1/ai-proxy/openai/v1/audio/speech');
      expect(request.headers['Authorization'], 'Bearer $token');
      final body = jsonDecode(request.body) as Map;
      expect(body['model'], 'gpt-4o-mini-tts');
      expect(body['voice'], 'cedar');
      expect(body['instructions'], contains('British Received Pronunciation'));
      expect(body['input'], 'Control the next rep.');
      expect(body.keys, isNot(contains('images')));
      return http.Response.bytes(bytes, 200,
          headers: {'content-type': 'audio/mpeg'});
    });
    addTearDown(transport.close);
    expect(
        await AiService(client: client)
            .openAiSpeech('Control the next rep.', httpClient: transport),
        bytes);
  });

  test('pause cancels pending speech without late playback or offline fallback',
      () async {
    final pending = Completer<Uint8List>();
    var cloud = 0, offline = 0, stops = 0;
    final voice = LiveCoachVoice(
      synthesize: (_, __) => pending.future,
      playAudio: (_, __, ___) async {
        cloud++;
        return true;
      },
      playOffline: (_, __) async {
        offline++;
        return true;
      },
      stopPlayback: () {
        stops++;
      },
    );
    final speaking = voice.speak('A short cue.');
    voice.cancel();
    pending.complete(Uint8List.fromList([1]));
    expect(await speaking, false);
    expect([cloud, offline, stops], [0, 0, 2]);
    voice.dispose();
  });

  test('cloud failure uses the same complete text once in the offline voice',
      () async {
    final spoken = <String>[];
    final voice = LiveCoachVoice(
      synthesize: (_, __) async => throw StateError('network'),
      playAudio: (_, __, ___) async => fail('No audio returned'),
      playOffline: (text, _) async {
        spoken.add(text);
        return true;
      },
      stopPlayback: () {},
    );
    expect(await voice.speak('Control the next rep. Gravity is quite capable.'),
        true);
    expect(spoken, ['Control the next rep. Gravity is quite capable.']);
    voice.dispose();
  });

  test('a slow speech provider falls back once without queued late speech', () {
    fakeAsync((clock) {
      final pending = Completer<Uint8List>();
      var cloud = 0, fallback = 0;
      final voice = LiveCoachVoice(
        synthesize: (_, __) => pending.future,
        playAudio: (_, __, ___) async {
          cloud++;
          return true;
        },
        playOffline: (_, __) async {
          fallback++;
          return true;
        },
        stopPlayback: () {},
      );
      unawaited(voice.speak('Control the next rep.'));
      clock.elapse(const Duration(seconds: 6));
      clock.flushMicrotasks();
      expect(fallback, 1);
      pending.complete(Uint8List.fromList([1]));
      clock.flushMicrotasks();
      expect(cloud, 0);
      voice.dispose();
    });
  });
}
