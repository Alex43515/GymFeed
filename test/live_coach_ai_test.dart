import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:gym_feed/backend/supabase/ai_service.dart';
import 'package:gym_feed/workout/live_coach/live_coach_ai.dart';
import 'package:gym_feed/workout/live_coach/live_coach_session.dart';

void main() {
  test(
      'uses temporal images with live database assignment and inherits Coach before migration',
      () async {
    String? dedicated;
    var coach = 'gpt-6-luna';
    final requests = <Map<String, dynamic>>[];
    final client = SupabaseClient('https://gymfeed.test', 'test-key',
        httpClient: MockClient((request) async {
      if (request.url.path == '/rest/v1/ai_model_settings') {
        final model = request.url.queryParameters['feature'] == 'eq.live_coach'
            ? dedicated
            : coach;
        return http.Response(
            jsonEncode([
              if (model != null) {'model': model}
            ]),
            200,
            headers: {'content-type': 'application/json'},
            request: request);
      }
      expect(request.url.path,
          '/functions/v1/ai-proxy/openai/v1/chat/completions');
      requests.add(jsonDecode(request.body) as Map<String, dynamic>);
      return http.Response(
          jsonEncode({
            'choices': [
              {
                'message': {
                  'content':
                      '{"status":"correction","cue":"Keep the next rep controlled.","confidence":0.9}'
                }
              }
            ]
          }),
          200,
          headers: {'content-type': 'application/json'},
          request: request);
    }));
    addTearDown(client.dispose);
    final ai = LiveCoachAi('Squat', ai: AiService(client: client));
    final samples = List.generate(
        3,
        (i) => PoseSample(
            time: DateTime(2026, 11, 28).add(Duration(seconds: i)),
            timestampMs: i * 1000,
            points: List.generate(33, (_) => [.5, .5, 0.0, .95]),
            people: 1,
            jpeg: Uint8List.fromList([i + 1])));
    final result = await ai.analyze(samples, 'Previous cue');
    expect(result.cue, 'Keep the next rep controlled.');
    expect(requests.first['model'], 'gpt-6-luna');
    expect(requests.first['store'], false);
    final content = (requests.first['messages'] as List)[1]['content'] as List;
    expect(content.where((p) => p['type'] == 'image_url').length, 2);
    expect(content[1]['image_url']['url'], 'data:image/jpeg;base64,AQ==');
    expect(content[2]['image_url']['url'], 'data:image/jpeg;base64,Aw==');
    final movement = jsonDecode(content[0]['text'] as String) as Map;
    expect(movement['exercise'], 'Squat');
    expect(movement['previous_cue'], 'Previous cue');
    expect(movement['sequence'].length, 3);
    expect(movement['image_timestamps_ms'], [0, 2000]);
    expect(requests.first['response_format']['json_schema']['strict'], true);
    expect(
        requests.first['response_format']['json_schema']['schema']['required'],
        contains('status'));
    coach = 'gpt-5.4-mini';
    await ai.analyze(samples, '');
    expect(requests.last['model'], coach);
    dedicated = 'gpt-6-luna';
    await ai.analyze(samples, '');
    expect(requests.last['model'], dedicated);
  });
}
