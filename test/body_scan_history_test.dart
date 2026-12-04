import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gym_feed/backend/supabase/repositories/coach_activity_repository.dart';
import 'package:gym_feed/backend/supabase/repositories/ai_coach_repository.dart';
import 'package:gym_feed/ai_workout/coach_tools/coach_tools_widget.dart';
import 'package:gym_feed/ai_workout/coach_tools/body_scan_history_widget.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  BodyScanEntry scan(int i) => BodyScanEntry(
          id: '$i',
          createdAt: DateTime(2026, 12, 4).subtract(Duration(days: i)),
          result: {
            'body_fat': 18.5,
            'weight_kg': 80,
            'lean_mass_kg': 65.2,
            'recommendation': 'Saved recommendation'
          });
  Future<SupabaseClient> client(
      Future<http.Response> Function(http.Request) send) async {
    final db = SupabaseClient('https://scan.test', 'fixture-public-key',
        httpClient: MockClient(send));
    addTearDown(db.dispose);
    await db.auth.recoverSession(jsonEncode({
      'access_token': 'fixture',
      'token_type': 'bearer',
      'user': {'id': 'owner'}
    }));
    return db;
  }

  test(
      'all saved scans are paged newest first, scoped to the owner and body tool',
      () async {
    var calls = 0;
    final db = await client((request) async {
      expect(request.url.queryParameters['user_id'], 'eq.owner');
      expect(request.url.queryParameters['tool'], 'eq.body_scan');
      expect(request.url.queryParameters['select'], 'id,created_at,result');
      expect(request.url.queryParameters['order'], contains('created_at.desc'));
      expect(request.url.queryParameters['order'], contains('id.desc'));
      final offset = int.parse(request.url.queryParameters['offset']!);
      calls++;
      return http.Response(
          jsonEncode(List.generate(
              offset == 0 ? 50 : 2,
              (i) => {
                    'id': '${offset + i}',
                    'created_at': scan(offset + i).createdAt.toIso8601String(),
                    'result': scan(i).result
                  })),
          200,
          request: request,
          headers: {'content-type': 'application/json'});
    });
    final rows = await CoachActivityRepository(client: db).allBodyScans();
    expect(rows, hasLength(52));
    expect(calls, 2);
    expect(rows.first.id, '0');
    expect(rows.last.id, '51');
  });
  test('report persistence is required while legacy profile updates can fail',
      () async {
    final requests = <String>[];
    final db = await client((request) async {
      requests.add(request.url.path);
      if (request.url.path.endsWith('coach_activity_log'))
        return http.Response('', 201, request: request);
      return http.Response(
          '{"message":"legacy unavailable","code":"42501"}', 403,
          request: request, headers: {'content-type': 'application/json'});
    });
    await CoachActivityRepository(client: db).recordBodyScan(scan(0).result);
    expect(requests.first, '/rest/v1/coach_activity_log');
  });
  test(
      'failed history insert propagates instead of displaying an unsaved success',
      () async {
    final db = await client((request) async => http.Response(
        '{"message":"unavailable","code":"42501"}', 403,
        request: request, headers: {'content-type': 'application/json'}));
    await expectLater(
        CoachActivityRepository(client: db).recordBodyScan(scan(0).result),
        throwsA(isA<PostgrestException>()));
  });
  test(
      'fresh latest and dated full reports follow stale conversation in Coach context',
      () {
    final context = AiCoachContext(
        profile: const {'body_fat': 30},
        starterPlan: const {},
        currentRoutines: const [],
        workoutSchedule: const {},
        recentWorkouts: const [],
        recentMeals: const [],
        latestProgress: const {'body_fat_percentage': 31},
        bodyScans: [scan(0).toCoachJson(), scan(10).toCoachJson()]);
    final messages = buildAiCoachMessages(
        context: context,
        recentHistory: [
          AiCoachMessage(
              id: 1,
              role: 'assistant',
              content: 'I cannot access your scans. Body fat is 30%.',
              createdAt: DateTime(2026))
        ],
        question: 'Pogledaj moj najnoviji body scan i uporedi sa starim.');
    expect(messages.first['content'], contains('history_newest_first'));
    final facts = messages[messages.length - 2]['content'] as String;
    expect(facts, contains('18.5'));
    expect(facts, contains('Saved recommendation'));
    expect(facts, contains('2026-12-04'));
    expect(context.bodyScanEvidence['count'], 2);
  });
  testWidgets(
      'history opens saved report without starting or charging a new scan',
      (tester) async {
    var uses = 0;
    await tester.pumpWidget(MaterialApp(
        home: CoachBodyScanWidget(
      historyLoader: (_, __) async => [scan(0)],
      useGate: () async {
        uses++;
        throw StateError('Must not generate');
      },
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expect(find.text('Body scan history'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('body-scan-0')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('body-scan-report')), findsOneWidget);
    expect(find.textContaining('Scanned'), findsOneWidget);
    expect(uses, 0);
  });
  testWidgets('history error can retry and older pages can be loaded',
      (tester) async {
    var calls = 0;
    await tester.pumpWidget(
        MaterialApp(home: BodyScanHistoryWidget(loader: (offset, limit) async {
      calls++;
      if (calls == 1) throw StateError('offline');
      return List.generate(offset == 0 ? 25 : 1, (i) => scan(offset + i));
    })));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Load more scans'), 400);
    await tester.tap(find.text('Load more scans'));
    await tester.pumpAndSettle();
    expect(calls, 3);
    expect(find.text('Load more scans'), findsNothing);
  });
}
