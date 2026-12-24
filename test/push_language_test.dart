import 'package:flutter_test/flutter_test.dart';
import 'package:gym_feed/backend/push_notifications/push_notifications_util.dart';
import 'package:gym_feed/flutter_flow/internationalization.dart';
import 'package:gym_feed/flutter_flow/serbian_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('pushes follow the language the app is shown in', () async {
    SharedPreferences.setMockInitialValues({});
    await FFLocalizations.initialize();
    expect(pushLanguage, 'en');
    await FFLocalizations.storeLocale('sr');
    expect(pushLanguage, 'sr');
    await FFLocalizations.storeLocale('en');
    expect(pushLanguage, 'en');
  });

  test('the times in the notification list are translated', () {
    for (final text in ['now', '{0}m', '{0}h', '{0}d', '{0}w']) {
      expect(serbianUi[text], isNotNull, reason: text);
    }
  });
}
