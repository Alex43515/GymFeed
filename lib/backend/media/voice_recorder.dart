import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

/// The phone's microphone, separate so that tests can replace it.
abstract class VoiceRecorder {
  /// Asks the person the first time.
  Future<bool> allowed();

  /// Returns once the microphone is recording.
  Future<void> start();

  /// Returns the path of the recording.
  Future<String?> stop();

  /// Also throws away a recording that was not stopped.
  Future<void> dispose();
}

class PhoneVoiceRecorder implements VoiceRecorder {
  final _recorder = AudioRecorder();
  String? _path;

  @override
  Future<bool> allowed() => _recorder.hasPermission();

  @override
  Future<void> start() async {
    final folder = await getTemporaryDirectory();
    final path = _path =
        '${folder.path}/gymfeed-voice-${DateTime.now().microsecondsSinceEpoch}.m4a';
    await _recorder.start(
      const RecordConfig(
        numChannels: 1,
        noiseSuppress: true,
        // The video plays silently meanwhile and must not pause the recording.
        audioInterruption: AudioInterruptionMode.none,
      ),
      path: path,
    );
  }

  @override
  Future<String?> stop() async {
    final path = await _recorder.stop();
    _path = null;
    return path;
  }

  @override
  Future<void> dispose() async {
    await _recorder.dispose();
    final path = _path;
    if (path == null) return;
    final file = File(path);
    if (await file.exists()) await file.delete();
  }
}
