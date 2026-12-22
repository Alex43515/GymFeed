import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  // The theme's primaryText is black, and these windows are nearly black.
  test('upload and preparation windows use readable text', () {
    for (final path in [
      'lib/custom_code/widgets/upload_progress_screen.dart',
      'lib/custom_code/widgets/video_prepare_screen.dart',
    ]) {
      final source = File(path).readAsStringSync();
      expect(source, isNot(contains('theme.primaryText')), reason: path);
    }
  });
}
