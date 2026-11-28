import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '/ai_workout/premium/ai_usage_gate.dart';
import 'live_coach_ai.dart';
import 'live_coach_session.dart';

bool get liveCoachSupported =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

class LiveCoachWidget extends StatefulWidget {
  const LiveCoachWidget({super.key, required this.exercise});
  final String exercise;
  @override
  State<LiveCoachWidget> createState() => _LiveCoachWidgetState();
}

class _LiveCoachWidgetState extends State<LiveCoachWidget>
    with WidgetsBindingObserver {
  MethodChannel? _native;
  StreamSubscription<dynamic>? _events;
  late final LiveCoachSession _session;
  bool _consented = false;
  bool _starting = false;
  bool _ready = false;
  bool _backgrounded = false;
  String? _cameraError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final gate = AiUsageGate();
    _session = LiveCoachSession(
      analyze: LiveCoachAi(widget.exercise).analyze,
      claim: gate.claimUse,
      refund: gate.refundUse,
      speak: (text) async {
        final result =
            await _native?.invokeMethod<bool>('speak', {'text': text});
        if (result != true && mounted && _session.running && _session.voice) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text(
                  'Voice unavailable. Install an English offline voice in Android text-to-speech settings. Cues remain on screen.')));
        }
        return result ?? false;
      },
    )..addListener(_changed);
  }

  void _changed() {
    if (!mounted) return;
    if (!_session.running)
      unawaited(_native?.invokeMethod<void>('pause').catchError((_) {}));
    setState(() {});
  }

  Future<void> _created(int id) async {
    _native = MethodChannel('gymfeed/live_coach/$id');
    _events = EventChannel('gymfeed/live_coach/$id/events')
        .receiveBroadcastStream()
        .listen((dynamic event) {
      if (!mounted) return;
      final data = event as Map;
      if (data['error'] != null) {
        _pause(data['error'].toString());
        return;
      }
      if (data['ready'] == true) {
        if (_backgrounded || !_starting) {
          unawaited(_native?.invokeMethod<void>('pause'));
          return;
        }
        setState(() {
          _ready = true;
          _starting = false;
        });
        _session.start();
        return;
      }
      if (data.containsKey('timestampMs')) {
        final sample = PoseSample.fromEvent(data, DateTime.now());
        if (!sample.usable)
          unawaited(_native?.invokeMethod<void>('stopSpeech'));
        _session.add(sample);
      }
    },
            onError: (Object error) =>
                _pause('Camera connection interrupted. Try again.'));
    await _start();
  }

  Future<void> _start() async {
    if (_starting || _backgrounded || _native == null || _session.busy) return;
    setState(() {
      _starting = true;
      _cameraError = null;
    });
    try {
      await _native!.invokeMethod<void>('start');
      // Native ready event starts the session after permission/model/camera setup.
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() {
        _starting = false;
        _cameraError = error.message ?? 'Camera could not start.';
      });
    }
  }

  void _pause([String? message]) {
    _starting = false;
    _session.pause(message ?? 'Paused. Camera and voice are off.');
    unawaited(_native?.invokeMethod<void>('pause').catchError((_) {}));
  }

  @override
  void didChangeMetrics() {
    if (_session.running)
      _pause('Phone orientation changed. Check framing, then resume.');
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Android permission prompts use inactive; native onPause already stops the
    // camera. Only background transitions invalidate a running session here.
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _backgrounded = true;
      _pause('Paused while the app was in the background.');
    } else if (state == AppLifecycleState.resumed) {
      _backgrounded = false;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _session.removeListener(_changed);
    _session.dispose();
    unawaited(_events?.cancel());
    unawaited(_native?.invokeMethod<void>('pause').catchError((_) {}));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: const Color(0xFF090909),
        appBar: AppBar(
            title: const Text('Live Coach · Test'),
            backgroundColor: const Color(0xFF090909)),
        body: SafeArea(
            child: !_consented
                ? _intro()
                : Column(children: [
                    Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 20, vertical: 8),
                        child: Text(widget.exercise,
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 20,
                                fontWeight: FontWeight.bold))),
                    Expanded(
                        child: Stack(fit: StackFit.expand, children: [
                      const SizedBox(),
                      if (liveCoachSupported)
                        AndroidView(
                            viewType: 'gymfeed/live_coach',
                            onPlatformViewCreated: _created),
                      if (_starting || !_ready && _cameraError == null)
                        const Center(
                            child: CircularProgressIndicator(
                                color: Color(0xFF1FE276))),
                      if (!_session.running && !_starting)
                        ColoredBox(
                            color: Colors.black87,
                            child: Center(
                                child: Padding(
                                    padding: const EdgeInsets.all(24),
                                    child: Text(_cameraError ?? _session.status,
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 18))))),
                    ])),
                    Padding(
                        padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
                        child: Column(children: [
                          Text(
                              _session.cue.isEmpty
                                  ? _session.status
                                  : _session.cue,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  fontSize: 18,
                                  color: _session.cue.isEmpty
                                      ? Colors.white70
                                      : const Color(0xFF1FE276))),
                          const SizedBox(height: 8),
                          Text(
                              '${_session.checks} AI checks · 1 interaction per check · About every 10s',
                              style: const TextStyle(
                                  color: Colors.white54, fontSize: 12)),
                          const SizedBox(height: 10),
                          Row(
                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                              children: [
                                IconButton(
                                    tooltip: _session.voice
                                        ? 'Mute voice'
                                        : 'Enable voice',
                                    onPressed: () {
                                      setState(() =>
                                          _session.voice = !_session.voice);
                                      if (!_session.voice)
                                        unawaited(_native
                                            ?.invokeMethod<void>('stopSpeech'));
                                    },
                                    icon: Icon(
                                        _session.voice
                                            ? Icons.volume_up
                                            : Icons.volume_off,
                                        color: Colors.white)),
                                FilledButton.icon(
                                    onPressed: _starting ||
                                            (!_session.running && _session.busy)
                                        ? null
                                        : () => _session.running
                                            ? _pause()
                                            : unawaited(_start()),
                                    icon: Icon(_session.running
                                        ? Icons.pause
                                        : Icons.play_arrow),
                                    label: Text(
                                        _session.running ? 'Pause' : 'Resume')),
                                IconButton(
                                    tooltip: 'Switch camera',
                                    onPressed: _starting || _session.busy
                                        ? null
                                        : () async {
                                            _pause();
                                            setState(() => _starting = true);
                                            try {
                                              await _native?.invokeMethod<void>(
                                                  'switchCamera');
                                            } on PlatformException catch (_) {
                                              _pause(
                                                  'Camera could not switch. Try again.');
                                            }
                                          },
                                    icon: const Icon(Icons.cameraswitch,
                                        color: Colors.white)),
                              ]),
                          const Text(
                              'Periodic AI guidance can be wrong or delayed. Stop if you feel pain.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  color: Colors.white54, fontSize: 11)),
                        ])),
                  ])),
      );

  Widget _intro() => SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.accessibility_new,
              size: 56, color: Color(0xFF1FE276)),
          const SizedBox(height: 20),
          Text('Practice ${widget.exercise} with Live Coach',
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 26,
                  fontWeight: FontWeight.bold)),
          const SizedBox(height: 20),
          const Text(
              'Place your phone on a stable support, far enough away to see your entire body. Keep other people out of frame. Start with an easy practice set.',
              style: TextStyle(color: Colors.white, fontSize: 16)),
          const SizedBox(height: 16),
          const Text(
              'With your permission, MediaPipe tracks body landmarks on this phone. About every 10 seconds, a short landmark sequence and two camera images are sent securely to GymFeed’s AI provider for a brief technique cue. No video or microphone audio is recorded. GymFeed does not save these session images or cues; AI-provider retention policies apply.',
              style: TextStyle(color: Colors.white70, fontSize: 15)),
          const SizedBox(height: 16),
          const Text(
              'Each AI check uses one of your shared daily AI interactions. Tracking alone uses none. Sessions pause after five minutes. Voice uses an installed offline English voice; cues also appear on screen.',
              style: TextStyle(color: Colors.white70, fontSize: 15)),
          const SizedBox(height: 16),
          const Text(
              'This experimental feature gives periodic general guidance. It cannot assess injury, guarantee safe form, or replace a qualified trainer. Use Pause to stop camera processing, sharing and voice. Stop exercising if something hurts.',
              style: TextStyle(color: Colors.white70, fontSize: 15)),
          const SizedBox(height: 24),
          SizedBox(
              width: double.infinity,
              child: FilledButton(
                  onPressed: !liveCoachSupported
                      ? null
                      : () => setState(() => _consented = true),
                  child: const Text('Allow camera + AI sharing and start'))),
        ],
      ));
}
