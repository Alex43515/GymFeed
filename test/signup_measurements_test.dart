import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:gym_feed/ai_workout/starter_plan/starter_plan_service.dart';
import 'package:gym_feed/app_state.dart';
import 'package:gym_feed/auth/supabase_auth/email_verification_service.dart';
import 'package:gym_feed/singup/height/height_widget.dart';
import 'package:gym_feed/singup/weight/weight_widget.dart';
import 'package:gym_feed/singup/work_out_level/work_out_level_widget.dart';
import 'package:gym_feed/workout/routines/workout_units.dart';

void main() {
  setUp(FFAppState.reset);

  Future<void> openSignup(WidgetTester tester) async {
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, __) => const WeightWidget()),
      GoRoute(
        path: '/height',
        name: HeightWidget.routeName,
        builder: (_, __) => const HeightWidget(),
      ),
      GoRoute(
        path: '/level',
        name: WorkOutLevelWidget.routeName,
        builder: (_, __) => const Scaffold(body: Text('Workout level')),
      ),
    ]);
    addTearDown(router.dispose);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
  }

  testWidgets('pounds, feet and inches reach the profile and starter plan',
      (tester) async {
    await openSignup(tester);
    expect(find.text('Weight (lb)'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), '180.5');
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Feet (ft)'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).first, '5');
    await tester.enterText(find.byType(TextFormField).last, '11');
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Workout level'), findsOneWidget);
    final profile = starterPlanProfileFromOnboarding();
    expect(profile.weightKg, 82);
    expect(profile.heightCm, 180);
    expect(profile.weightUnit, WorkoutWeightUnit.lb);
    expect(signupMetadataFromOnboarding()['signup_workout_weight_unit'], 'lb');
  });

  testWidgets('switching units converts the input and preserves kg for Train',
      (tester) async {
    await openSignup(tester);
    await tester.enterText(find.byType(TextFormField), '180');
    await tester.tap(find.text('kg'));
    await tester.pumpAndSettle();
    expect(find.text('81.647'), findsOneWidget);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Height (cm)'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), '180,5');
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Workout level'), findsOneWidget);
    final profile = starterPlanProfileFromOnboarding();
    expect(profile.weightKg, 82);
    expect(profile.heightCm, 181);
    expect(profile.weightUnit, WorkoutWeightUnit.kg);
    expect(signupMetadataFromOnboarding()['signup_workout_weight_unit'], 'kg');
  });
}
