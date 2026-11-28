import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_feed/ai_workout/premium/ai_usage_gate.dart';
import 'package:gym_feed/workout/live_coach/live_coach_session.dart';

void main() {
  late DateTime now;
  late LiveCoachSession session;
  late int calls;
  late int refunds;
  late List<String> spoken;
  late Future<LiveCoachAdvice> Function(List<PoseSample>, String) analyze;
  late Future<AiUseDecision> Function() claim;

  PoseSample sample({int people = 1, bool clipped = false, int? timestamp}) =>
      PoseSample(
        time: now,
        timestampMs: timestamp ?? now.millisecondsSinceEpoch,
        people: people,
        points: List.generate(33, (_) => [clipped ? 1.1 : .5, .5, 0.0, .95]),
        jpeg: Uint8List.fromList([1, 2]),
      );

  void gather() {
    for (var i = 0; i < 32; i++) {
      now = now.add(const Duration(milliseconds: 250));
      session.add(sample());
    }
    now = now.add(const Duration(seconds: 2));
    session.add(sample());
  }

  setUp(() {
    now = DateTime(2026, 11, 28);
    calls = 0;
    refunds = 0;
    spoken = [];
    analyze = (_, __) async {
      calls++;
      return const LiveCoachAdvice(
          cue: 'Keep your movement controlled on the next rep.',
          confidence: .9);
    };
    claim = () async => const AiUseDecision(AiUseResult.premium, counted: true);
    session = LiveCoachSession(
        now: () => now,
        analyze: (samples, previous) => analyze(samples, previous),
        claim: () => claim(),
        refund: () async {
          refunds++;
        },
        speak: (text) async {
          spoken.add(text);
          return true;
        });
    session.start(automaticTicks: false);
  });
  tearDown(() => session.dispose());

  test('no request or daily use without a clear time sequence and images',
      () async {
    var claims = 0;
    claim = () async {
      claims++;
      return const AiUseDecision(AiUseResult.premium, counted: true);
    };
    now = now.add(const Duration(seconds: 11));
    session.add(sample());
    await session.tick();
    expect(claims, 0);
    expect(calls, 0);
  });

  test('sends temporal samples and speaks one short, confident cue', () async {
    analyze = (samples, previous) async {
      calls++;
      expect(samples.length, greaterThanOrEqualTo(16));
      expect(samples.last.timestampMs, greaterThan(samples.first.timestampMs));
      expect(previous, calls == 1 ? isEmpty : 'Move slowly on your next rep.');
      return const LiveCoachAdvice(
          cue: 'Move slowly on your next rep.', confidence: .9);
    };
    gather();
    await session.tick();
    expect(calls, 1);
    expect(session.checks, 1);
    expect(spoken, ['Move slowly on your next rep.']);
    gather();
    await session.tick();
    expect(spoken.length, 1); // Identical cues are suppressed for 35 seconds.
    expect(calls, 2);
    expect(refunds, 0);
  });

  test('rejects clipped, low-confidence or multi-person samples', () async {
    gather();
    session.add(sample(people: 2));
    await session.tick();
    expect(calls, 0);
    expect(session.status, contains('yourself'));
    session.add(sample(clipped: true));
    await session.tick();
    expect(calls, 0);
  });

  test('denied limit pauses without any paid inference', () async {
    claim = () async => const AiUseDecision(AiUseResult.dailyLimit);
    gather();
    await session.tick();
    expect(calls, 0);
    expect(session.running, false);
    expect(session.status, contains('limit'));
  });

  test('continuous mode fails closed when the server did not count the use',
      () async {
    claim = () async => const AiUseDecision(AiUseResult.premium);
    gather();
    await session.tick();
    expect(calls, 0);
    expect(session.running, false);
  });

  test('pause during usage claim refunds it without sending images', () async {
    final pending = Completer<AiUseDecision>();
    claim = () => pending.future;
    gather();
    final check = session.tick();
    session.pause();
    pending.complete(const AiUseDecision(AiUseResult.premium, counted: true));
    await check;
    expect(calls, 0);
    expect(refunds, 1);
    expect(spoken, isEmpty);
  });

  test(
      'pause and resume cannot let an old response speak or start parallel requests',
      () async {
    final pending = Completer<LiveCoachAdvice>();
    analyze = (_, __) {
      calls++;
      return pending.future;
    };
    gather();
    final check = session.tick();
    await Future<void>.delayed(Duration.zero);
    expect(calls, 1);
    session.pause();
    session.start(automaticTicks: false);
    gather();
    await session.tick();
    expect(calls, 1);
    pending.complete(const LiveCoachAdvice(cue: 'Old cue', confidence: .99));
    await check;
    expect(spoken, isEmpty);
    expect(session.cue, isEmpty);
  });

  test(
      'losing a person invalidates an in-flight response even after tracking recovers',
      () async {
    final pending = Completer<LiveCoachAdvice>();
    analyze = (_, __) => pending.future;
    gather();
    final check = session.tick();
    await Future<void>.delayed(Duration.zero);
    session.add(sample(people: 0));
    now = now.add(const Duration(milliseconds: 250));
    session.add(sample());
    pending.complete(const LiveCoachAdvice(cue: 'Stale cue', confidence: .95));
    await check;
    expect(spoken, isEmpty);
    expect(session.cue, isEmpty);
  });

  test('network errors refund usage and pause instead of retrying repeatedly',
      () async {
    analyze = (_, __) async => throw Exception('network');
    gather();
    await session.tick();
    expect(refunds, 1);
    expect(session.running, false);
    await session.tick();
    expect(refunds, 1);
  });

  test('no correction is spoken when confidence is insufficient', () async {
    analyze = (_, __) async =>
        const LiveCoachAdvice(cue: 'Uncertain', confidence: .5);
    gather();
    await session.tick();
    expect(spoken, isEmpty);
    expect(session.checks, 1);
  });

  test('muting still displays cues without speaking', () async {
    session.voice = false;
    gather();
    await session.tick();
    expect(spoken, isEmpty);
    expect(session.cue, isNotEmpty);
  });

  test('five minute cap stops requests and clears images', () async {
    gather();
    now = now.add(const Duration(minutes: 5));
    await session.tick();
    expect(session.running, false);
    expect(calls, 0);
    expect(session.status, contains('Five-minute'));
  });

  test('malformed AI cues and non-finite landmark values are rejected', () {
    expect(() => LiveCoachAdvice.fromJson({'cue': 'x' * 170, 'confidence': .9}),
        throwsFormatException);
    expect(
        () =>
            LiveCoachAdvice.fromJson({'cue': 'Cue', 'confidence': double.nan}),
        throwsFormatException);
    final bad = sample();
    bad.points[0][0] = double.nan;
    expect(bad.usable, false);
  });
}
