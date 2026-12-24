import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_feed/custom_code/widgets/animated_splash.dart';

class _App extends ChangeNotifier {
  bool loading = true;
  void ready() {
    loading = false;
    notifyListeners();
  }
}

class _Home extends StatefulWidget {
  const _Home();
  static int started = 0, pressed = 0;
  @override
  State<_Home> createState() => _HomeState();
}

class _HomeState extends State<_Home> {
  @override
  void initState() {
    super.initState();
    _Home.started++;
  }

  @override
  Widget build(BuildContext context) => Center(
    child: TextButton(
      onPressed: () => _Home.pressed++,
      child: const Text('Home'),
    ),
  );
}

void main() {
  final painter = find.byWidgetPredicate(
    (w) => w is CustomPaint && w.painter is OpeningPainter,
  );
  OpeningPainter drawn(WidgetTester tester) =>
      tester.widget<CustomPaint>(painter).painter! as OpeningPainter;

  Future<_App> open(WidgetTester tester, {bool still = false}) async {
    _Home.started = _Home.pressed = 0;
    final app = _App();
    addTearDown(app.dispose);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: AnimatedSplash(
            app: app,
            loading: () => app.loading,
            child: child!,
          ),
        ),
        home: const _Home(),
      ),
    );
    return app;
  }

  testWidgets('opens the app once the logo is drawn, without a restart', (
    tester,
  ) async {
    final app = await open(tester);
    app.ready();
    await tester.pump(const Duration(milliseconds: 1000));
    expect(painter, findsOneWidget);
    expect(find.text('Where Fitness Meets Community'), findsOneWidget);
    await tester.tap(find.text('Home'), warnIfMissed: false);
    expect(_Home.pressed, 0, reason: 'still covered');

    await tester.pump(const Duration(milliseconds: 501));
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(const Duration(milliseconds: 200));
    expect(drawn(tester).exit, greaterThan(0));
    await tester.pumpAndSettle();
    expect(painter, findsNothing);
    await tester.tap(find.text('Home'));
    expect(_Home.pressed, 1);
    expect(_Home.started, 1);
  });

  testWidgets('the line circles the logo until a slow app is ready', (
    tester,
  ) async {
    final app = await open(tester);
    await tester.pump(const Duration(milliseconds: 1501));
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(const Duration(milliseconds: 700));
    expect(drawn(tester).circle, greaterThan(0));
    expect(drawn(tester).exit, 0);
    await tester.pump(const Duration(seconds: 20));
    expect(painter, findsOneWidget);

    app.ready();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 460));
    await tester.pump();
    expect(painter, findsNothing);
    // Later news about the account does not bring it back.
    app.ready();
    await tester.pumpAndSettle();
    expect(painter, findsNothing);
  });

  testWidgets('nothing flies when the phone asks for less motion', (
    tester,
  ) async {
    final app = await open(tester, still: true);
    await tester.pump(const Duration(milliseconds: 20));
    expect(drawn(tester).intro, 1);
    expect(drawn(tester).flies, isFalse);
    app.ready();
    await tester.pumpAndSettle();
    expect(painter, findsNothing);
  });

  testWidgets('fits a small phone with large text', (tester) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final app = await open(tester);
    await tester.pump(const Duration(milliseconds: 1300));
    expect(tester.takeException(), isNull);
    app.ready();
    await tester.pumpAndSettle();
  });
}
