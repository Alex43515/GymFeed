import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'video_preparation.dart';

/// A picture from the start of [video], or null when this phone or browser
/// cannot take one out of it.
Future<Uint8List?> videoStill(
  Uint8List video, {
  VideoTool tool = const PhoneVideoTool(),
}) async {
  if (kIsWeb) return null;
  String? path;
  try {
    path = await tool.save(video);
    final info = await tool.read(path);
    if (info.size.isEmpty) return null;
    final scale = math.min(1.0, 720 / info.size.shortestSide);
    final frames = await tool.frames(path, [
      Duration(milliseconds: math.min(300, info.duration.inMilliseconds ~/ 2)),
    ], Size(info.size.width * scale, info.size.height * scale));
    return frames.firstOrNull;
  } catch (error) {
    debugPrint('No picture of the video: $error');
    return null;
  } finally {
    if (path != null) await tool.remove(path);
  }
}
