import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '/ai_workout/premium/ai_usage_gate.dart';
import 'live_coach_ai.dart';
import 'live_coach_session.dart';
import 'live_coach_voice.dart';

bool get liveCoachSupported =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

class LiveCoachWidget extends StatefulWidget {
  const LiveCoachWidget(
      {super.key, required this.exercise, this.synthesizeVoice});
  final String exercise;
  @visibleForTesting
  final Future<Uint8List> Function(String)? synthesizeVoice;
  @override
  State<LiveCoachWidget> createState() => _LiveCoachWidgetState();
}

class _LiveCoachWidgetState extends State<LiveCoachWidget>
    with WidgetsBindingObserver {
  MethodChannel? _native;
  StreamSubscription<dynamic>? _events;
  late final LiveCoachSession _session;
  late final LiveCoachVoice _voice;
  bool _synthesizing = false;
  bool _consented = false;
  bool _starting = false;
  bool _ready = false;
  bool _backgrounded = false;
  String? _cameraError;
  String _voiceMessage = 'OpenAI British voice · AI-generated';
  String _voiceState = 'loading';

  Future<bool> _speak(String text, {bool advice = true}) async {
    if (!mounted || !_session.running || !_session.voice) return false;
    setState(() {
      _synthesizing = true;
      _voiceMessage = 'Generating OpenAI British voice…';
    });
    try {
      return await _voice.speak(text, advice: advice);
    } on PlatformException {
      if (mounted)
        setState(() {
          _voiceState = 'error';
          _voiceMessage =
              'Voice unavailable. Try Test voice or open Voice settings.';
        });
      return false;
    } finally {
      if (mounted) setState(() => _synthesizing = false);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final gate = AiUsageGate();
    _voice = LiveCoachVoice(
      synthesize: widget.synthesizeVoice == null
          ? null
          : (text, _) => widget.synthesizeVoice!(text),
      playAudio: (bytes, text, advice) async =>
          await _native?.invokeMethod<bool>(
              'speakAudio', {'bytes': bytes, 'text': text, 'advice': advice}) ??
          false,
      playOffline: (text, advice) async =>
          await _native
              ?.invokeMethod<bool>('speak', {'text': text, 'advice': advice}) ??
          false,
      stopPlayback: () => unawaited(
          _native?.invokeMethod<void>('stopSpeech').catchError((_) {})),
    );
    _session = LiveCoachSession(
      analyze: LiveCoachAi(widget.exercise,
          roastEnabled: () => _session.roastEnabled).analyze,
      claim: gate.claimUse,
      refund: gate.refundUse,
      speak: _speak,
      speakSetup: (text) => _speak(text, advice: false),
      stopAdvice: () => _voice.cancel(adviceOnly: true),
    )..addListener(_changed);
  }

  void _changed() {
    if (!mounted) return;
    if (!_session.running) {
      _voice.cancel();
      unawaited(_native?.invokeMethod<void>('pause').catchError((_) {}));
    }
    setState(() {});
  }

  Future<void> _created(int id) async {
    _native = MethodChannel('gymfeed/live_coach/$id');
    _events = EventChannel('gymfeed/live_coach/$id/events')
        .receiveBroadcastStream()
        .listen((dynamic event) {
      if (!mounted) return;
      final data = event as Map;
      if (data['voice'] is Map) {
        final info = data['voice'] as Map;
        setState(() {
          _voiceState = info['state']?.toString() ?? 'unavailable';
          _voiceMessage = info['muted'] == true
              ? 'Media volume is muted. Turn it up and tap Test voice.'
              : info['message']?.toString() ?? 'Voice unavailable';
        });
        return;
      }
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
        unawaited(_speak(
            'Right then. Your British coach is ready. Let us make the next rep a civilised affair.',
            advice: false));
        return;
      }
      if (data.containsKey('timestampMs')) {
        final sample = PoseSample.fromEvent(data, DateTime.now());
        _session.add(sample);
      }
    },
            onError: (Object error) =>
                _pause('Camera connection interrupted. Try again.'));
    await _native
        ?.invokeMethod<void>('setVoiceEnabled', {'enabled': _session.voice});
    await _native
        ?.invokeMethod<void>('setCloudVoiceEnabled', {'enabled': true});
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
    if (state == AppLifecycleState.inactive && _session.running) {
      _pause('Paused while the app was interrupted. Resume when ready.');
    }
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
    _voice.dispose();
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
                          if (_session.cue.isNotEmpty)
                            Text(_session.status,
                                style: const TextStyle(
                                    color: Colors.white60, fontSize: 12)),
                          Text(
                              '${_session.requests} AI requests · ${_session.checks} replies · 1 interaction per request',
                              style: const TextStyle(
                                  color: Colors.white54, fontSize: 12)),
                          if (_session.lastCheckSummary.isNotEmpty &&
                              _session.cue.isEmpty)
                            Text(_session.lastCheckSummary,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                    color: Colors.white70, fontSize: 12)),
                          const SizedBox(height: 10),
                          Text(
                              _session.voice
                                  ? _voiceMessage
                                  : 'Voice muted · AI feedback stays on screen',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  color: ['error', 'unavailable', 'muted']
                                          .contains(_voiceState)
                                      ? Colors.orangeAccent
                                      : Colors.white60,
                                  fontSize: 12)),
                          Wrap(
                              alignment: WrapAlignment.center,
                              spacing: 12,
                              children: [
                                TextButton.icon(
                                    icon: const Icon(Icons.record_voice_over,
                                        size: 18),
                                    label: const Text('Test voice'),
                                    onPressed: !_session.running ||
                                            !_session.voice ||
                                            _synthesizing ||
                                            _session.busy
                                        ? null
                                        : () async {
                                            try {
                                              _voice.cancel();
                                              await _speak(
                                                  'Your British coach is ready. Gravity hardly needs your enthusiastic assistance.',
                                                  advice: false);
                                            } on PlatformException {
                                              if (mounted)
                                                setState(() => _voiceMessage =
                                                    'Voice test failed. Open Voice settings.');
                                            }
                                          }),
                                TextButton(
                                    onPressed: () async {
                                      final opened =
                                          await _native?.invokeMethod<bool>(
                                                  'openVoiceSettings') ??
                                              false;
                                      if (!opened && mounted)
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(const SnackBar(
                                                content: Text(
                                                    'Open Android settings → Text-to-speech and install an offline English voice.')));
                                    },
                                    child: const Text('Voice settings')),
                              ]),
                          Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Text('British roast',
                                    style: TextStyle(color: Colors.white70)),
                                Switch(
                                    value: _session.roastEnabled,
                                    onChanged: _session.setRoastEnabled),
                              ]),
                          Row(
                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                              children: [
                                IconButton(
                                    tooltip: _session.voice
                                        ? 'Mute voice'
                                        : 'Enable voice',
                                    onPressed: () {
                                      _session.setVoiceEnabled(!_session.voice);
                                      if (!_session.voice) _voice.cancel();
                                      unawaited(_native?.invokeMethod<void>(
                                          'setVoiceEnabled',
                                          {'enabled': _session.voice}));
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
              'With your permission, MediaPipe tracks body landmarks on this phone. About every 10 seconds, a short landmark sequence and up to four camera images showing different movement positions are sent securely to GymFeed’s AI provider for a brief technique cue. The cue text is also sent for an AI-generated British voice; camera images are not sent to the speech endpoint. No video or microphone audio is recorded. GymFeed does not save these session images, cues or voice audio; AI-provider retention policies apply.',
              style: TextStyle(color: Colors.white70, fontSize: 15)),
          const SizedBox(height: 16),
          const Text(
              'Each AI check uses one of your shared daily AI interactions. Tracking and Test voice use none. Sessions pause after five minutes. Voice uses OpenAI speech with an offline device fallback; cues also appear on screen. British roast adds a brief playful joke after supported corrections and can be switched off.',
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
