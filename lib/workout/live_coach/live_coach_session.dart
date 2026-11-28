import 'dart:async';

import 'package:flutter/foundation.dart';
import '/ai_workout/premium/ai_usage_gate.dart';

class PoseSample {
  PoseSample(
      {required this.time,
      required this.timestampMs,
      required this.points,
      required this.people,
      this.jpeg});
  final DateTime time;
  final int timestampMs;
  final List<List<double>> points;
  final int people;
  final Uint8List? jpeg;

  factory PoseSample.fromEvent(Map<dynamic, dynamic> event, DateTime time) =>
      PoseSample(
        time: time,
        timestampMs: (event['timestampMs'] as num).toInt(),
        people: (event['people'] as num?)?.toInt() ?? 0,
        points: (event['landmarks'] as List? ?? [])
            .map((p) => (p as List).map((v) => (v as num).toDouble()).toList())
            .toList(),
        jpeg: event['jpeg'] as Uint8List?,
      );

  bool get usable {
    if (people != 1 ||
        points.length != 33 ||
        points.any((p) => p.length != 4 || p.any((v) => !v.isFinite)))
      return false;
    // Require both shoulders, hips, knees and ankles. Never infer an unseen body.
    return [11, 12, 23, 24, 25, 26, 27, 28].every((i) =>
        points[i][3] >= .6 &&
        points[i][0] >= .02 &&
        points[i][0] <= .98 &&
        points[i][1] >= .02 &&
        points[i][1] <= .98);
  }

  Map<String, dynamic> toJson() => {
        't_ms': timestampMs,
        'landmarks_xyz_visibility': points
            .map((p) =>
                p.map((v) => double.parse(v.toStringAsFixed(3))).toList())
            .toList()
      };
}

class LiveCoachAdvice {
  const LiveCoachAdvice({required this.cue, required this.confidence});
  final String cue;
  final double confidence;

  factory LiveCoachAdvice.fromJson(Map<String, dynamic> json) {
    final text = (json['cue'] as String? ?? '').trim();
    final confidence = (json['confidence'] as num?)?.toDouble() ?? 0;
    if (text.length > 160 ||
        text.split(RegExp(r'\s+')).length > 18 ||
        !confidence.isFinite ||
        confidence < 0 ||
        confidence > 1) {
      throw const FormatException('Invalid coaching response');
    }
    return LiveCoachAdvice(cue: text, confidence: confidence);
  }
}

typedef LiveCoachAnalyze = Future<LiveCoachAdvice> Function(
    List<PoseSample> samples, String lastCue);

/// One request at a time, bounded in-memory samples, and generation checks after
/// every await prevent late advice after pause, camera switch, or backgrounding.
class LiveCoachSession extends ChangeNotifier {
  LiveCoachSession(
      {required this.analyze,
      required this.claim,
      required this.refund,
      required this.speak,
      DateTime Function()? now})
      : _now = now ?? DateTime.now;
  final LiveCoachAnalyze analyze;
  final Future<AiUseDecision> Function() claim;
  final Future<void> Function() refund;
  final Future<bool> Function(String) speak;
  final DateTime Function() _now;
  final List<PoseSample> _samples = [];
  bool running = false;
  bool busy = false;
  bool voice = true;
  bool _closed = false;
  int _generation = 0;
  int checks = 0;
  String status = 'Position your phone so your whole body is visible.';
  String cue = '';
  String _lastSpoken = '';
  DateTime? _lastSpokenAt;
  DateTime? _lastAttempt;
  DateTime? _started;
  Timer? _timer;

  void start({bool automaticTicks = true}) {
    if (_closed || running) return;
    running = true;
    _generation++;
    _samples.clear();
    _started = _now();
    _lastAttempt = _now();
    cue = '';
    status = 'Keep your whole body in view. Gathering movement…';
    if (automaticTicks)
      _timer =
          Timer.periodic(const Duration(seconds: 1), (_) => unawaited(tick()));
    notifyListeners();
  }

  void pause([String message = 'Paused. Camera and voice are off.']) {
    if (_closed) return;
    running = false;
    _generation++;
    _timer?.cancel();
    _timer = null;
    _samples.clear();
    cue = '';
    status = message;
    notifyListeners();
  }

  void add(PoseSample sample) {
    if (!running || _closed) return;
    if (!sample.usable) {
      _generation++;
      _samples.clear();
      cue = '';
      status = sample.people > 1
          ? 'Keep only yourself in view.'
          : 'Move back until your whole body is visible.';
      notifyListeners();
      return;
    }
    if (_samples.isNotEmpty && sample.timestampMs <= _samples.last.timestampMs)
      return;
    _samples.add(sample);
    _samples.removeWhere(
        (s) => sample.time.difference(s.time) > const Duration(seconds: 8));
    if (_samples.length > 40) _samples.removeAt(0);
    if (!busy && _samples.length > 1) status = 'Tracking your movement';
    notifyListeners();
  }

  bool _valid(int token) => !_closed && running && token == _generation;
  bool get _visibleNow =>
      _samples.isNotEmpty &&
      _now().difference(_samples.last.time) <
          const Duration(milliseconds: 1500);

  Future<void> tick() async {
    if (!running || _closed) return;
    if (_now().difference(_started!) >= const Duration(minutes: 5)) {
      pause('Five-minute session finished. Resume when ready.');
      return;
    }
    if (!_visibleNow) {
      cue = '';
      if (_samples.isNotEmpty) status = 'Waiting for a clear, full-body view.';
      notifyListeners();
      return;
    }
    if (busy ||
        _samples.length < 16 ||
        _samples.last.time.difference(_samples.first.time) <
            const Duration(seconds: 4) ||
        _now().difference(_lastAttempt!) < const Duration(seconds: 10)) return;
    final samples = List<PoseSample>.of(_samples);
    if (samples.where((s) => s.jpeg != null).length < 2) return;
    final token = _generation;
    busy = true;
    _lastAttempt = _now();
    status = 'Checking this movement…';
    notifyListeners();
    AiUseDecision? decision;
    Timer? watchdog;
    try {
      decision = await claim();
      if (!_valid(token) || !_visibleNow) {
        if (decision.counted) await refund();
        return;
      }
      // Continuous inference fails closed if the server cannot count usage.
      if (!decision.allowed || !decision.counted) {
        pause(decision.result == AiUseResult.dailyLimit
            ? "Today's AI limit is reached. It resets tomorrow."
            : 'Live Coach needs Premium access and a working usage connection.');
        return;
      }
      watchdog = Timer(const Duration(seconds: 12), () {
        if (_valid(token)) pause('AI is taking too long. Resume to try again.');
      });
      final advice = await analyze(samples, _lastSpoken);
      if (!_valid(token) ||
          !_visibleNow ||
          _now().difference(samples.last.time) > const Duration(seconds: 12))
        return;
      checks++;
      if (advice.confidence < .8 || advice.cue.isEmpty) {
        status = 'Tracking. No clear correction from this sample.';
        cue = '';
        notifyListeners();
        return;
      }
      if (advice.cue.toLowerCase() == _lastSpoken.toLowerCase() &&
          _lastSpokenAt != null &&
          _now().difference(_lastSpokenAt!) < const Duration(seconds: 35)) {
        status = 'Tracking your movement';
        notifyListeners();
        return;
      }
      cue = advice.cue;
      status = 'One thing to focus on';
      _lastSpoken = cue;
      _lastSpokenAt = _now();
      notifyListeners();
      if (voice && _valid(token)) await speak(cue);
    } catch (_) {
      if (decision?.counted == true) await refund();
      if (_valid(token))
        pause('AI check failed. Resume to try again; this check was refunded.');
    } finally {
      watchdog?.cancel();
      busy = false;
      if (!_closed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _closed = true;
    running = false;
    _generation++;
    _timer?.cancel();
    _samples.clear();
    super.dispose();
  }
}
