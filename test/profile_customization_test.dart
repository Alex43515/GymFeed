import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gym_feed/backend/supabase/repositories/profile_customization_repository.dart';
import 'package:gym_feed/backend/supabase/repositories/founding_repository.dart';
import 'package:gym_feed/components/profile_customization/profile_customization_editor.dart';
import 'package:gym_feed/components/profile_customization/profile_header_backdrop.dart';
import 'package:gym_feed/components/profile_customization/profile_training_stats.dart';
import 'package:gym_feed/components/founding_badge/founding_badge.dart';
import 'package:gym_feed/workout/routines/workout_routine_models.dart';
import 'package:gym_feed/workout/routines/workout_units.dart';

class _Repo extends ProfileCustomizationRepository {
  bool allowed = true, fail = false;
  ProfileCustomization? saved;
  @override
  String? get currentUserId => 'owner';
  @override
  Future<bool> canCustomize() async => allowed;
  @override
  Future<ProfileCustomization> load(String uid) async =>
      const ProfileCustomization();
  @override
  Future<void> save(ProfileCustomization style, {Uint8List? image}) async {
    if (fail) throw StateError('offline');
    saved = style;
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FoundingRegistry.overrideForTesting({'owner': 1});
  });
  test(
      'all six options survive serialization and safe default colors remain readable',
      () {
    const original = ProfileCustomization(
        background: '#F3ECFF',
        accent: '#7041A6',
        gradient: '#EAF0FF',
        coverPath: 'owner/cover.png',
        tagline: 'Train with intent',
        badgeStyle: 'silver',
        badgeColor: '#A01BF7',
        badgeAnimation: 'shine',
        pinnedPostIds: [
          'post'
        ],
        statsShown: [
          'sessions',
          'streak',
          'volume'
        ],
        statsSnapshot: {
          'sessions': 2,
          'streak': 1,
          'volume': 800,
          'unit': 'lb'
        });
    final restored = ProfileCustomization.fromJson(original.toJson());
    expect(restored.toJson(), original.toJson());
    expect(restored.coverUrl, contains('/profile-covers/owner/cover.png'));
    final invalid = ProfileCustomization.fromJson(
        {'background_color': 'javascript:evil', 'accent_color': 'transparent'});
    expect(invalid.background, '#FFFFFF');
    expect(invalid.accent, '#176D43');
    for (final background in ProfileCustomization.backgrounds) {
      expect(profileColor(background).computeLuminance(), greaterThan(.7));
    }
  });
  test(
      'statistics use completed weighted sets, timed sets, distinct dates and the chosen unit',
      () {
    WorkoutHistoryItem session(String id, DateTime day) => WorkoutHistoryItem(
            id: id,
            routineId: 'r',
            name: 'Training',
            startedAt: day,
            durationSeconds: 1800,
            exercises: const [
              CompletedExercise(name: 'Squat', sets: [
                CompletedSet(weightKg: 50, reps: 10, completed: true),
                CompletedSet(weightKg: 500, reps: 5, completed: false)
              ]),
              CompletedExercise(name: 'Plank', sets: [
                CompletedSet(
                    weightKg: 0, reps: 0, completed: true, durationSeconds: 60)
              ])
            ]);
    final stats = buildProfileTrainingStats([
      session('1', DateTime(2026, 12, 7)),
      session('2', DateTime(2026, 12, 6)),
      session('3', DateTime(2026, 12, 6))
    ], WorkoutWeightUnit.lb, now: DateTime(2026, 12, 7));
    expect(stats['sessions'], 3);
    expect(stats['streak'], 2);
    expect(stats['volume'], 3307);
    expect(stats['heaviest'], closeTo(110.23, .01));
    expect(stats['unit'], 'lb');
    final empty = buildProfileTrainingStats([], WorkoutWeightUnit.kg,
        now: DateTime(2026, 12, 7));
    expect(empty['heaviest'], isNull);
    expect(empty['streak'], 0);
  });
  testWidgets(
      'founder edits the theme and motto, retries a failed save, then persists',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = _Repo()..fail = true;
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => Scaffold(
                body: TextButton(
                    onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                            builder: (_) => ProfileCustomizationEditor(
                                repository: repo,
                                postsLoader: (_) async => []))),
                    child: const Text('Open'))))));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
        find.byKey(const ValueKey('Background color-#F3ECFF')), 250,
        scrollable: find
            .descendant(
                of: find.byType(ListView), matching: find.byType(Scrollable))
            .first);
    await tester.tap(find.byKey(const ValueKey('Background color-#F3ECFF')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byType(TextField), 300,
        scrollable: find
            .descendant(
                of: find.byType(ListView), matching: find.byType(Scrollable))
            .first);
    await tester.enterText(find.byType(TextField), 'Bulk season');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Your changes are still here'), findsOneWidget);
    expect(find.text('Bulk season'), findsWidgets);
    repo.fail = false;
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(repo.saved!.background, '#F3ECFF');
    expect(repo.saved!.tagline, 'Bulk season');
    expect(find.text('Open'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('nonfounder cannot save customization', (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: ProfileCustomizationEditor(
            repository: _Repo()..allowed = false,
            postsLoader: (_) async => [])));
    await tester.pumpAndSettle();
    expect(find.text('Profile customization is a Founding Member perk.'),
        findsOneWidget);
    final save =
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Save'));
    expect(save.onPressed, isNull);
  });
  testWidgets(
      'animated badge respects reduced motion and keeps the assigned number',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: FoundingBadge(userId: 'owner', badgeStyle: 'glow'))));
    await tester.pumpAndSettle();
    expect(find.text('Founding Member #0001'), findsOneWidget);
    expect(
        find.byWidgetPredicate(
            (widget) => widget.key == const ValueKey('fade')),
        findsNothing);
  });

  testWidgets(
      'post tiles toggle selection and incomplete statistics cannot save',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = _Repo();
    await tester.pumpWidget(MaterialApp(
      home: ProfileCustomizationEditor(
        repository: repo,
        postsLoader: (_) async => [
          for (var i = 0; i < 4; i++)
            {
              'id': 'post-$i',
              'caption': 'Workout $i',
              'created_at': '2026-12-07T12:00:00Z'
            },
        ],
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Highlights'));
    await tester.pumpAndSettle();
    for (var i = 0; i < 4; i++) {
      await tester.tap(find.byKey(ValueKey('pin-post-$i')));
      await tester.pump();
    }
    expect(find.text('Unpin a post to select another.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('pin-post-1')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('pin-post-3')));
    await tester.pumpAndSettle(const Duration(seconds: 5));
    final scroll = find
        .descendant(
            of: find.byType(ListView), matching: find.byType(Scrollable))
        .first;
    for (final key in ['sessions', 'volume', 'heaviest']) {
      final stat = find.byKey(ValueKey('stat-$key'));
      await tester.scrollUntilVisible(stat, 240, scrollable: scroll);
      await tester.ensureVisible(stat);
      await tester.pumpAndSettle();
      await tester.tap(stat);
      await tester.pumpAndSettle();
      final save = tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Save'));
      expect(save.onPressed == null, key != 'heaviest');
    }
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(repo.saved!.pinnedPostIds, ['post-0', 'post-2', 'post-3']);
    expect(repo.saved!.statsShown, ['sessions', 'volume', 'heaviest']);
  });

  testWidgets('all ten motion styles render inside a compact profile header',
      (tester) async {
    final motions = ProfileCustomization.badgeAnimations.keys.where(
      (key) => key != 'none',
    );
    expect(motions, hasLength(10));
    for (final motion in motions) {
      await tester.pumpWidget(MaterialApp(
        home: Center(
            child: SizedBox(
          width: 230,
          child: FoundingBadge(
            userId: 'owner',
            color: const Color(0xFFF3418A),
            animation: motion,
          ),
        )),
      ));
      for (final frame in [120, 300, 690]) {
        await tester.pump(Duration(milliseconds: frame));
        expect(tester.takeException(), isNull, reason: motion);
      }
      expect(find.text('Founding Member #0001'), findsOneWidget);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
