import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_feed/backend/push_notifications/push_notifications_util.dart';
import 'package:gym_feed/flutter_flow/internationalization.dart';
import 'package:gym_feed/flutter_flow/serbian_ui.dart';
import 'package:gym_feed/pages/messages/messaging_shared.dart';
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

  for (final (language, workout, post) in [
    ('en', 'Shared a workout: Push day', 'Shared a post'),
    ('sr', 'Podeljen trening: Push day', 'Podeljena objava'),
  ]) {
    testWidgets('the chat list speaks $language', (tester) async {
      late BuildContext context;
      await tester.pumpWidget(MaterialApp(
        locale: Locale(language),
        supportedLocales: const [Locale('en'), Locale('sr')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Builder(builder: (value) {
          context = value;
          return const SizedBox();
        }),
      ));
      String show(String text) => conversationPreview(context, text);
      expect(show('Shared a workout: Push day'), workout);
      expect(show('Shared a post.'), post);
      expect(show('__gymfeed_share__:{"type":"meal"}'), isNot(contains('_')));
      // What a person wrote is never touched.
      expect(show('Shared a post with you'), 'Shared a post with you');
      expect(show('Hi'), 'Hi');
      final monday = DateTime(2026, 12, 21, 12);
      expect(
        conversationTime(context, monday, now: DateTime(2026, 12, 24, 12)),
        language == 'sr' ? 'Pon' : 'Mon',
      );
    });
  }
}
