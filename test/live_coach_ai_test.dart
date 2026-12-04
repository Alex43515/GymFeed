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
                      '{"status":"correction","reason":"visible_pattern","cue":"Keep the next rep controlled.","roast":"","confidence":0.9}'
                }
              }
            ]
          }),
          200,
          headers: {'content-type': 'application/json'},
          request: request);
    }));
    addTearDown(client.dispose);
    var roast = true;
    final ai = LiveCoachAi('Squat',
        ai: AiService(client: client), roastEnabled: () => roast);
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
    expect(content.where((p) => p['type'] == 'image_url').length, 3);
    expect(content[1]['image_url']['url'], 'data:image/jpeg;base64,AQ==');
    expect(content[2]['image_url']['url'], 'data:image/jpeg;base64,Ag==');
    expect(content[3]['image_url']['url'], 'data:image/jpeg;base64,Aw==');
    expect(content[1]['image_url']['detail'], 'high');
    final movement = jsonDecode(content[0]['text'] as String) as Map;
    expect(movement['exercise'], 'Squat');
    expect(movement['previous_cue'], 'Previous cue');
    expect(movement['british_roast'], true);
    expect(movement['sequence'].length, 3);
    expect(movement['image_timestamps_ms'], [0, 1000, 2000]);
    expect(requests.first['response_format']['json_schema']['strict'], true);
    expect(
        requests.first['response_format']['json_schema']['schema']['required'],
        contains('status'));
    expect(
        requests.first['response_format']['json_schema']['schema']['required'],
        contains('reason'));
    coach = 'gpt-5.4-mini';
    roast = false;
    await ai.analyze(samples, '');
    expect(requests.last['model'], coach);
    final nextContent =
        (requests.last['messages'] as List)[1]['content'] as List;
    expect(jsonDecode(nextContent.first['text'])['british_roast'], false);
    dedicated = 'gpt-6-luna';
    await ai.analyze(samples, '');
    expect(requests.last['model'], dedicated);
  });

  test('keeps a squat bottom between matching standing endpoints', () {
    final samples = List.generate(9, (i) {
      final points = List.generate(33, (_) => [.5, .5, 0.0, .95]);
      points[11][1] = .2;
      points[12][1] = .2;
      points[25][1] = .7;
      points[26][1] = .7;
      points[27][1] = .9;
      points[28][1] = .9;
      if (i == 4) {
        points[23][1] = .7;
        points[24][1] = .7;
        points[25][0] = .7;
        points[26][0] = .7;
      }
      return PoseSample(
          time: DateTime(2026, 11, 28).add(Duration(seconds: i)),
          timestampMs: i * 1000,
          points: points,
          people: 1,
          jpeg: Uint8List.fromList([i]));
    });
    final selected = LiveCoachAi.selectImages(samples.reversed.toList());
    expect(selected.length, 4);
    expect(selected.first.timestampMs, 0);
    expect(selected.last.timestampMs, 8000);
    expect(selected.map((s) => s.timestampMs), contains(4000));
    expect(selected.map((s) => s.timestampMs).toSet().length, 4);
  });

  test('excludes obscured images even if their posture is very different', () {
    final good = PoseSample(
        time: DateTime(2026, 11, 28),
        timestampMs: 1000,
        points: List.generate(33, (_) => [.5, .5, 0.0, .95]),
        people: 1,
        jpeg: Uint8List.fromList([1]));
    final obscured = PoseSample(
        time: good.time,
        timestampMs: 2000,
        points: List.generate(33, (_) => [.9, .9, 0.0, .1]),
        people: 1,
        jpeg: Uint8List.fromList([2]));
    expect(LiveCoachAi.selectImages([obscured, good, good]), [good]);
  });
}
