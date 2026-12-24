import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:share_plus/share_plus.dart';

import '/custom_code/widgets/media_request_headers.dart';

/// Puts photos into the gallery of the phone.
class PhoneGallery {
  const PhoneGallery();

  static PhoneGallery instance = const PhoneGallery();
  static const _channel = MethodChannel('gymfeed/gallery');

  bool get available =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  /// Loads and saves all of [urls]. False when the person did not allow it.
  Future<bool> save(List<String> urls) async {
    final files = [
      for (final url in urls)
        await DefaultCacheManager()
            .getSingleFile(url, headers: gymFeedMediaHeaders(url))
            .timeout(const Duration(seconds: 40)),
    ];
    for (final (i, file) in files.indexed) {
      final answer = await _channel.invokeMethod<String>('savePhoto', {
        'path': file.path,
        'name': 'GymFeed_${DateTime.now().millisecondsSinceEpoch}_$i.jpg',
      });
      if (answer == 'denied') return false;
      if (answer == 'share') {
        // Android 9 and older: the phone's own window offers to save it.
        await Share.shareXFiles([for (final one in files) XFile(one.path)]);
        return true;
      }
    }
    return true;
  }
}
