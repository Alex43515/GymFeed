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
    if (!singlePerson) return false;
    // Require both shoulders, hips, knees and ankles. Never infer an unseen body.
    return [11, 12, 23, 24, 25, 26, 27, 28].every((i) =>
        points[i][3] >= .6 &&
        points[i][0] >= .02 &&
        points[i][0] <= .98 &&
        points[i][1] >= .02 &&
        points[i][1] <= .98);
  }

  String get framingFeedback {
    if (people > 1) return 'Keep only yourself in view.';
    if (!singlePerson)
      return 'Body tracking lost. Keep your whole body in view.';
    for (final entry in {
      'shoulders': [11, 12],
      'hips': [23, 24],
      'knees': [25, 26],
      'ankles': [27, 28],
    }.entries) {
      if (entry.value.any((i) => points[i][3] < .6)) {
        return 'Tracking cannot locate both ${entry.key} reliably. Try a slight camera angle change.';
      }
      if (entry.value.any((i) =>
          points[i][0] < .02 ||
          points[i][0] > .98 ||
          points[i][1] < .02 ||
          points[i][1] > .98)) {
        return 'Your ${entry.key} are near the frame edge. Move the camera back.';
      }
    }
    return 'Gathering movement.';
  }

  bool get singlePerson =>
      people == 1 &&
      points.length == 33 &&
      !points.any((p) => p.length != 4 || p.any((v) => !v.isFinite));

  Map<String, dynamic> toJson() => {
        't_ms': timestampMs,
        'landmarks_xyz_visibility': points
            .map((p) =>
                p.map((v) => double.parse(v.toStringAsFixed(3))).toList())
            .toList()
      };
}

class LiveCoachAdvice {
  const LiveCoachAdvice(
      {required this.cue,
      required this.confidence,
      this.result = 'correction',
      this.reason = 'visible_pattern',
      this.roast = ''});
  final String cue;
  final double confidence;
  final String result;
  final String reason;
  final String roast;

  String spokenFeedback({required bool roastEnabled}) => roastEnabled &&
          result == 'correction' &&
          confidence >= .8 &&
          cue.isNotEmpty &&
          roast.isNotEmpty
      ? '$feedback $roast'
      : feedback;

  static const reasons = [
    'visible_pattern',
    'no_specific_correction',
    'low_confidence',
    'movement_not_clear',
    'body_cropped',
    'joints_obscured',
    'image_blurry',
    'camera_angle',
    'different_exercise',
  ];

  String get feedback {
    if (result == 'exercise_mismatch' && confidence >= .8) {
      return 'This may be a different exercise. Check your selected exercise.';
    }
    if (result == 'adjust_view') {
      return switch (reason) {
        'body_cropped' =>
          'Part of your body is outside the image. Move the camera back.',
        'joints_obscured' =>
          'Some joints are obscured. Try a slight camera angle change.',
        'image_blurry' =>
          'The camera image is blurry. Check the lens and lighting.',
        _ => 'This camera angle hides the movement. Try a slight angle change.',
      };
    }
    if (result == 'correction' && confidence >= .8 && cue.isNotEmpty)
      return cue;
    if (reason == 'movement_not_clear') {
      return 'I need a complete repetition to assess the movement.';
    }
    if (reason == 'low_confidence' ||
        result == 'correction' ||
        result == 'exercise_mismatch') {
      return "I couldn't assess that repetition confidently. I'll check the next one.";
    }
    return 'No specific correction from this check.';
  }

  factory LiveCoachAdvice.fromJson(Map<String, dynamic> json) {
    final text = (json['cue'] as String? ?? '').trim();
    final confidence = (json['confidence'] as num?)?.toDouble() ?? 0;
    final result = json['status'] as String? ?? 'correction';
    final reason = json['reason'] as String?;
    final roast = (json['roast'] as String? ?? '').trim();
    const validReasons = {
      'correction': ['visible_pattern'],
      'no_clear_correction': [
        'no_specific_correction',
        'low_confidence',
        'movement_not_clear'
      ],
      'adjust_view': [
        'body_cropped',
        'joints_obscured',
        'image_blurry',
        'camera_angle'
      ],
      'exercise_mismatch': ['different_exercise'],
    };
    if (text.length > 160 ||
        text.split(RegExp(r'\s+')).length > 18 ||
        !confidence.isFinite ||
        confidence < 0 ||
        confidence > 1 ||
        !(validReasons[result]?.contains(reason) ?? false) ||
        (result != 'correction' && text.isNotEmpty) ||
        roast.length > 80 ||
        roast.split(RegExp(r'\s+')).length > 10 ||
        (roast.isNotEmpty && (result != 'correction' || confidence < .8))) {
      throw const FormatException('Invalid coaching response');
    }
    return LiveCoachAdvice(
        cue: text,
        confidence: confidence,
        result: result,
        reason: reason!,
        roast: roast);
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
      this.speakSetup,
      this.stopAdvice,
      DateTime Function()? now})
      : _now = now ?? DateTime.now;
  final LiveCoachAnalyze analyze;
  final Future<AiUseDecision> Function() claim;
  final Future<void> Function() refund;
  final Future<bool> Function(String) speak;
  final Future<bool> Function(String)? speakSetup;
  final void Function()? stopAdvice;
  final DateTime Function() _now;
  final List<PoseSample> _samples = [];
  bool running = false;
  bool busy = false;
  bool voice = true;
  bool roastEnabled = true;
  bool _closed = false;
  int _generation = 0;
  int checks = 0;
  int requests = 0;
  String status = 'Position your phone so your whole body is visible.';
  String cue = '';
  String lastCheckSummary = '';
  String _lastSpoken = '';
  DateTime? _lastSpokenAt;
  DateTime? _lastAttempt;
  DateTime? _started;
  DateTime? _poorViewSince;
  DateTime? _lastSetupAt;
  DateTime? _feedbackUntil;
  bool _visibilityBlocked = false;
  String _lastCorrection = '';
  String _framingMessage = 'Move back and keep your whole body in view.';
  Timer? _timer;

  void start({bool automaticTicks = true}) {
    if (_closed || running) return;
    running = true;
    _generation++;
    _samples.clear();
    _poorViewSince = null;
    _visibilityBlocked = false;
    _started = _now();
    _lastAttempt = _now();
    _lastSetupAt = _now();
    _lastSpokenAt = null;
    cue = '';
    lastCheckSummary = '';
    _framingMessage = 'Move back and keep your whole body in view.';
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
    stopAdvice?.call();
    cue = '';
    status = message;
    notifyListeners();
  }

  void add(PoseSample sample) {
    if (!running || _closed) return;
    if (!sample.usable) {
      _poorViewSince ??= sample.time;
      // A brief occluded joint must not erase seconds of otherwise clear
      // movement or cancel a response. No person/multiple people still cancel
      // immediately; persistent poor visibility also invalidates old advice.
      if (!sample.singlePerson ||
          sample.time.difference(_poorViewSince!) >=
              const Duration(milliseconds: 1500)) {
        if (!_visibilityBlocked) {
          _generation++;
          stopAdvice?.call();
        }
        _visibilityBlocked = true;
        _samples.clear();
        cue = '';
      }
      status = sample.framingFeedback;
      _framingMessage = status;
      notifyListeners();
      return;
    }
    _poorViewSince = null;
    _visibilityBlocked = false;
    _framingMessage =
        'Gathering a longer movement sequence. Keep your whole body in view.';
    if (_samples.isNotEmpty && sample.timestampMs <= _samples.last.timestampMs)
      return;
    _samples.add(sample);
    _samples.removeWhere(
        (s) => sample.time.difference(s.time) > const Duration(seconds: 8));
    if (_samples.length > 40) _samples.removeAt(0);
    if (_feedbackUntil != null && _now().isAfter(_feedbackUntil!)) cue = '';
    if (!busy) {
      status = gatheringProgress < 1
          ? 'Gathering clear movement: ${(gatheringProgress * 100).round()}%'
          : 'Tracking · next AI check in ${nextCheckSeconds}s';
    }
    notifyListeners();
  }

  bool _valid(int token) => !_closed && running && token == _generation;
  bool get _visibleNow =>
      !_visibilityBlocked &&
      _samples.isNotEmpty &&
      _now().difference(_samples.last.time) <
          const Duration(milliseconds: 1500);

  double get gatheringProgress {
    if (_samples.length < 2) return 0;
    final count = _samples.length / 16;
    final duration =
        _samples.last.time.difference(_samples.first.time).inMilliseconds /
            4000;
    return (count < duration ? count : duration).clamp(0.0, 1.0).toDouble();
  }

  int get nextCheckSeconds => _lastAttempt == null
      ? 10
      : (10 - _now().difference(_lastAttempt!).inSeconds).clamp(0, 10);

  Future<void> _framingFeedback() async {
    if (!voice ||
        speakSetup == null ||
        _lastSetupAt == null ||
        _now().difference(_lastSetupAt!) < const Duration(seconds: 20)) return;
    _lastSetupAt = _now();
    try {
      await speakSetup!(_framingMessage);
    } catch (_) {}
  }

  void setVoiceEnabled(bool value) {
    voice = value;
    if (value) _lastSpokenAt = null;
    notifyListeners();
  }

  void setRoastEnabled(bool value) {
    roastEnabled = value;
    if (!value) {
      stopAdvice?.call();
      cue = '';
      lastCheckSummary = '';
    }
    notifyListeners();
  }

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
      await _framingFeedback();
      return;
    }
    if (busy ||
        _samples.length < 16 ||
        _samples.last.time.difference(_samples.first.time) <
            const Duration(seconds: 4) ||
        _now().difference(_lastAttempt!) < const Duration(seconds: 10)) {
      if (!busy && gatheringProgress < 1) await _framingFeedback();
      return;
    }
    final samples = List<PoseSample>.of(_samples);
    if (samples.where((s) => s.jpeg != null).length < 2) return;
    final token = _generation;
    busy = true;
    _lastAttempt = _now();
    status = 'Checking Premium access and daily limit…';
    notifyListeners();
    AiUseDecision? decision;
    Timer? watchdog;
    try {
      watchdog = Timer(const Duration(seconds: 12), () {
        if (!_closed && running && busy)
          pause(
              'Access check is taking too long. Check your connection and try again.');
      });
      decision = await claim();
      watchdog.cancel();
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
        if (!_closed && running && busy)
          pause('AI is taking too long. Resume to try again.');
      });
      requests++;
      status = 'AI is checking this movement…';
      notifyListeners();
      final advice = await analyze(samples, _lastCorrection);
      watchdog.cancel(); // Voice synthesis has its own timeout, not the AI one.
      checks++;
      if (!_valid(token) ||
          !_visibleNow ||
          _now().difference(samples.last.time) > const Duration(seconds: 12))
        return;
      final feedback = advice.spokenFeedback(roastEnabled: roastEnabled);
      lastCheckSummary = 'Last AI check: $feedback';
      if (feedback.toLowerCase() == _lastSpoken.toLowerCase() &&
          _lastSpokenAt != null &&
          _now().difference(_lastSpokenAt!) < const Duration(seconds: 35)) {
        status = 'Tracking your movement';
        notifyListeners();
        return;
      }
      cue = feedback;
      _feedbackUntil = _now().add(const Duration(seconds: 8));
      if (advice.result == 'correction' &&
          advice.confidence >= .8 &&
          advice.cue.isNotEmpty) {
        _lastCorrection = advice.cue;
      }
      status = advice.result == 'correction' &&
              advice.confidence >= .8 &&
              advice.cue.isNotEmpty
          ? 'AI correction'
          : 'AI check finished';
      _lastSpoken = cue;
      _lastSpokenAt = _now();
      notifyListeners();
      if (voice && _valid(token)) {
        // An audio problem must not refund a successful AI request or pause the camera.
        try {
          await speak(cue);
        } catch (_) {
          if (_valid(token)) {
            status = 'AI reply ready. Voice is unavailable.';
            notifyListeners();
          }
        }
      }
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
