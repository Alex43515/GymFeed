import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_feed/flutter_flow/serbian_ui.dart';

/// Nothing may be shown in one language only: every text that goes through
/// uiText needs a Serbian one, with the same numbered places.
void main() {
  const literal = r"""(?:'(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*")""";
  final call = RegExp('uiText\\(\\s*($literal(?:\\s*$literal)*)');
  final part = RegExp(literal);
  final place = RegExp(r'\{\d+\}');

  String read(String source) => part
      .allMatches(source)
      .map((m) => m[0]!.substring(1, m[0]!.length - 1))
      .join()
      .replaceAll(r'\n', '\n')
      .replaceAllMapped(RegExp(r'\\(.)'), (m) => m[1]!);

  test('every text of the app has a Serbian one', () {
    final missing = <String>[];
    var found = 0;
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      for (final match in call.allMatches(file.readAsStringSync())) {
        found++;
        final text = read(match[1]!);
        if (!serbianUi.containsKey(text)) missing.add('${file.path}: $text');
      }
    }
    expect(found, greaterThan(1000));
    expect(missing, isEmpty);
  });

  test('numbers and names keep their place', () {
    serbianUi.forEach((english, serbian) {
      expect(
        place.allMatches(serbian).map((m) => m[0]).toSet(),
        place.allMatches(english).map((m) => m[0]).toSet(),
        reason: english,
      );
    });
  });
}
