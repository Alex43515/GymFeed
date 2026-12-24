import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart' show DateFormat;

import 'serbian_ui.dart';

extension AppLocalization on BuildContext {
  /// A date in the language of the app, in Latin script for Serbian.
  String uiDate(String pattern, DateTime date) => DateFormat(
          pattern,
          Localizations.maybeLocaleOf(this)?.languageCode == 'sr'
              ? 'sr_Latn'
              : null)
      .format(date);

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
