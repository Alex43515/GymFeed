import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_feed/flutter_flow/app_localization.dart';
import 'package:gym_feed/flutter_flow/flutter_flow_util.dart';

void main() {
  Future<BuildContext> open(WidgetTester tester, Locale locale) async {
    late BuildContext found;
    await tester.pumpWidget(MaterialApp(
      locale: locale,
      supportedLocales: [locale],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: Builder(builder: (context) {
        found = context;
        return const SizedBox();
      }),
    ));
    await tester.pumpAndSettle();
    return found;
  }

  final day = DateTime(2026, 12, 24, 15, 30);
  final cyrillic = RegExp(r'[Ѐ-ӿ]');

  testWidgets('dates are English by default', (tester) async {
    final context = await open(tester, const Locale('en'));
    expect(context.uiDate('EEE, MMM d', day), 'Thu, Dec 24');
    expect(dateTimeFormat('MMM yyyy', day, locale: 'en'), 'Dec 2026');
    expect(
      dateTimeFormat('relative',
          DateTime.now().subtract(const Duration(minutes: 5)), locale: 'en'),
      '5 minutes ago',
    );
  });

  testWidgets('dates are Serbian in Latin script', (tester) async {
    final context = await open(
      tester,
      const Locale.fromSubtags(languageCode: 'sr', scriptCode: 'Latn'),
    );
    final texts = [
      context.uiDate('EEEE, MMMM d', day),
      context.uiDate('jm', day),
      dateTimeFormat('yMMMd', day, locale: 'sr'),
      dateTimeFormat('relative',
          DateTime.now().subtract(const Duration(minutes: 5)), locale: 'sr'),
    ];
    for (final text in texts) {
      expect(text, isNot(matches(cyrillic)));
    }
    expect(texts.first, contains('decemb'));
    expect(texts.last, 'pre 5 min');
  });
}
