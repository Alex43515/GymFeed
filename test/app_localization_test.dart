import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:gym_feed/flutter_flow/app_localization.dart';
import 'package:gym_feed/flutter_flow/internationalization.dart';
import 'package:gym_feed/pages/misc/language/language_widget.dart';
import 'package:gym_feed/workout/routines/workout_routine_models.dart';
import 'package:gym_feed/workout/routines/workout_routine_store.dart';
import 'package:gym_feed/workout/training_home/training_home_widget.dart';

Widget _localizedApp(Locale locale, Widget home) => MaterialApp(
      locale: locale,
      supportedLocales: [const Locale('en'), createLocale('sr')],
      localizationsDelegates: const [
        FFLocalizationsDelegate(),
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: home,
    );

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('app language is restored with the Serbian Latin script', () async {
    await FFLocalizations.initialize();
    expect(FFLocalizations.getStoredLocale(), isNull);
    await FFLocalizations.storeLocale('sr');
    await FFLocalizations.initialize();
    final selected = FFLocalizations.getStoredLocale()!;
    expect(selected.languageCode, 'sr');
    expect(selected.scriptCode, 'Latn');
    expect(FFLocalizations(selected).getText('78a8tfvc'), 'Jezik');

    await FFLocalizations.storeLocale('en');
    await FFLocalizations.initialize();
    expect(FFLocalizations.getStoredLocale(), const Locale('en'));
  });

  testWidgets('language picker displays the active choice in Serbian',
      (tester) async {
    await tester
        .pumpWidget(_localizedApp(createLocale('sr'), const LanguageWidget()));
    await tester.pumpAndSettle();

    expect(find.text('Jezik'), findsOneWidget);
    final selected =
        tester.widget<ListTile>(find.byKey(const ValueKey('app-language-sr')));
    expect(selected.selected, isTrue);
    expect(find.text('English'), findsOneWidget);
  });

  testWidgets('Train translates saved-workout UI without altering custom names',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final now = DateTime.now();
    final routine = WorkoutRoutine(
      id: 'chest',
      name: 'Grudi TRICEPS',
      category: 'Strength',
      createdAt: now,
      exercises: const [RoutineExercise(name: 'Bench Press')],
    );
    await WorkoutRoutineStore.saveRoutine(routine);
    await WorkoutRoutineStore.scheduleRoutine(now, routine.id);
    await WorkoutRoutineStore.saveHistory(WorkoutHistoryItem(
      id: 'chest-session',
      routineId: routine.id,
      name: routine.name,
      startedAt: now,
      durationSeconds: 1800,
      exercises: const [
        CompletedExercise(name: 'Incline Walk Pace 4 Incline 9', sets: [
          CompletedSet(
              weightKg: 0, reps: 0, durationSeconds: 1200, completed: true),
        ]),
      ],
    ));
    final train = TrainingHomeWidget(trainingsLoader: () async => []);
    await tester.pumpWidget(_localizedApp(createLocale('sr'), train));
    await tester.pumpAndSettle();

    expect(find.text('Današnji plan'), findsOneWidget);
    expect(find.text('Trening'), findsOneWidget);
    expect(find.textContaining('Završeno · Vežbe: 1'), findsOneWidget);
    final details = find.byKey(const ValueKey('view-today-workout'));
    await tester.ensureVisible(details);
    await tester.pumpAndSettle();
    await tester.tap(details);
    await tester.pumpAndSettle();

    expect(find.text('Trening završen'), findsOneWidget);
    final walk = find.text('Incline Walk Pace 4 Incline 9');
    await tester.scrollUntilVisible(walk, 220);
    expect(walk, findsOneWidget);
    expect(find.text('20 min'), findsOneWidget);
    await tester.tap(find.text('Gotovo'));
    await tester.pumpAndSettle();

    await tester.pumpWidget(_localizedApp(const Locale('en'), train));
    await tester.pumpAndSettle();
    tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .jumpTo(0);
    await tester.pumpAndSettle();
    expect(find.text("Today's plan"), findsOneWidget);
    expect(find.text('View workout'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('inserted user content cannot be replaced as a placeholder',
      (tester) async {
    await tester.pumpWidget(_localizedApp(
      createLocale('sr'),
      Builder(
        builder: (context) => Text(context.uiText('Set {0}', ['{1}'])),
      ),
    ));
    expect(find.text('Serija {1}'), findsOneWidget);
  });
}
