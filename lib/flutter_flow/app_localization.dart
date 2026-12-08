import 'package:flutter/widgets.dart';

import 'serbian_ui.dart';

extension AppLocalization on BuildContext {
  /// Translates app copy only. Interpolated values can remain user content.
  String uiText(String source, [List<Object?> values = const []]) {
    final locale = Localizations.maybeLocaleOf(this);
    final template =
        locale?.languageCode == 'sr' ? serbianUi[source] ?? source : source;
    if (values.isEmpty) return template;
    return template.replaceAllMapped(RegExp(r'\{(\d+)\}'), (match) {
      final index = int.parse(match[1]!);
      return index < values.length ? '${values[index]}' : match[0]!;
    });
  }
}
