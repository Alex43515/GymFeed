import 'dart:async';

import 'package:provider/provider.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_web_plugins/url_strategy.dart';

// Supabase auth — replaces Firebase user stream
import 'auth/supabase_auth/supabase_user_provider.dart';
import 'auth/supabase_auth/auth_util.dart';

// Firebase kept initialised to avoid runtime crashes in untouched widget files.
// Data access goes through Supabase; Firebase auth is unused.
import 'backend/firebase/firebase_config.dart';

// Supabase bootstrap
import 'backend/supabase/supabase.dart';
import 'backend/app_errors.dart';
import 'backend/marketing/marketing_attribution.dart';
import 'backend/marketing/meta_app_events.dart';

import 'backend/push_notifications/push_notifications_util.dart';
import 'backend/push_notifications/reminder_preferences.dart';
import 'components/first_run/first_run_flow.dart';
import 'flutter_flow/flutter_flow_util.dart';
import 'flutter_flow/internationalization.dart';
import 'flutter_flow/revenue_cat_util.dart' as revenue_cat;
import 'ai_workout/coach_home/coach_home_widget.dart';
import 'pages/core_pages/feed/feed_model.dart';
import 'workout/training_home/training_home_widget.dart';
import 'workout/routines/workout_routine_store.dart';
import 'web/desktop_app_shell.dart';
import 'components/light_status_bar.dart';
import 'custom_code/widgets/animated_splash.dart';
import 'custom_code/widgets/editor_surroundings.dart';

import '/backend/firebase_dynamic_links/firebase_dynamic_links.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  GoRouter.optionURLReflectsImperativeAPIs = true;
  usePathUrlStrategy();
  AppErrors.start(screen: () {
    final context = appNavigatorKey.currentContext;
    return context == null
        ? ''
        : GoRouter.of(context).routeInformationProvider.value.uri.path;
  });

  final appState = FFAppState();
  // These services are independent. Starting them together shortens the native
  // launch phase.
  await Future.wait([
    initFirebase(),
    SupaFlow.initialize(),
    appState.initializePersistedState(),
    FFLocalizations.initialize(),
    revenue_cat.initialize(
      "appl_DrfgwejWYIWlDHMOtMqkpNwYYCS",
      "goog_ZkSqtekliAdQqKzfcaldAABjLaZ",
      debugLogEnabled: kDebugMode,
      loadDataAfterLaunch: true,
    ),
  ]);
  // Bind a restored session before any premium access or native checkout.
  await revenue_cat.login(supabase.auth.currentUser?.id);
  await initializePushNotifications();
  unawaited(MetaAppEvents.start());
  if (kIsWeb) {
    await captureMarketingAttribution(Uri.base);
  }

  runApp(ChangeNotifierProvider(create: (context) => appState, child: MyApp()));
}

class MyApp extends StatefulWidget {
  @override
  State<MyApp> createState() => _MyAppState();

  static _MyAppState of(BuildContext context) =>
      context.findAncestorStateOfType<_MyAppState>()!;
}

class MyAppScrollBehavior extends MaterialScrollBehavior {
  @override
  Set<PointerDeviceKind> get dragDevices => {
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
  };
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  late Locale _locale;
  ThemeMode _themeMode = ThemeMode.system;

  late AppStateNotifier _appStateNotifier;
  late GoRouter _router;

  String getRoute([RouteMatch? routeMatch]) {
    final RouteMatch lastMatch =
        routeMatch ?? _router.routerDelegate.currentConfiguration.last;
    final RouteMatchList matchList = lastMatch is ImperativeRouteMatch
        ? lastMatch.matches
        : _router.routerDelegate.currentConfiguration;
    return matchList.uri.toString();
  }

  List<String> getRouteStack() => _router
      .routerDelegate
      .currentConfiguration
      .matches
      .map((e) => getRoute(e))
      .toList();

  late Stream<BaseAuthUser> userStream;

  // Revenue Cat login on auth change — Profile has .uid so this works.
  final authUserSub = authenticatedUserStream.listen((user) {
    revenue_cat.login(user?.uid);
  });

  final fcmTokenSub = fcmTokenRefreshStream.listen((registered) {
    if (registered) ReminderService.scheduleSync();
  });

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WorkoutRoutineStore.reminderCalendarChanges.addListener(
      ReminderService.scheduleSync,
    );

    _locale =
        FFLocalizations.getStoredLocale() ??
        createLocale(FFAppState().selectedLanguage ? 'sr' : 'en');
    _appStateNotifier = AppStateNotifier.instance;

    // Seed auth synchronously from Supabase's restored session so data can warm
    // up behind the splash instead of waiting for the first auth stream event.
    userStream = gymFeedSupabaseUserStream();
    final seededUser = currentUser;
    if (seededUser != null) {
      _appStateNotifier.update(seededUser);
      _warmUpUserData(seededUser);
    }
    _router = createRouter(_appStateNotifier);
    userStream.listen((user) {
      _appStateNotifier.update(user);
      _warmUpUserData(user);
    });

    // The first page is built while the logo stands still, just before
    // AnimatedSplash opens. Someone who is signed in waits a little longer if
    // the posts are not there yet, but not for long.
    unawaited(
      Future.wait([
        Future<void>.delayed(const Duration(milliseconds: 1200)),
        _firstPosts.timeout(const Duration(seconds: 3), onTimeout: () {}),
      ]).whenComplete(_appStateNotifier.stopShowingSplashImage),
    );
  }

  /// The first load of the Home posts; already done when nobody is signed in.
  Future<void> _firstPosts = Future.value();
  bool _askedForPosts = false;

  void _warmUpUserData(BaseAuthUser user) {
    if (!user.loggedIn) return;
    // New accounts are asked for push permission by the first-run flow on
    // Home (right after the Founding popup), not on a cold start.
    unawaited(
      FirstRunFlow.registerPushUnlessDeferred(
        user.uid ?? '',
      ).whenComplete(ReminderService.scheduleSync),
    );
    unawaited(claimPendingMarketingAttribution());
    unawaited(
      MetaAppEvents.reportSignup(
        userId: user.uid,
        createdAt: supabase.auth.currentUser?.createdAt,
      ),
    );
    final posts = FeedModel.warmUp().catchError((
      Object error,
      StackTrace stack,
    ) {
      debugPrint('Home feed warm-up failed: $error');
    });
    // A later call returns at once while the first one is still loading.
    if (!_askedForPosts) _firstPosts = posts;
    _askedForPosts = true;
    unawaited(posts);
    unawaited(
      TrainingHomeWidget.warmUp().catchError((Object error, StackTrace stack) {
        debugPrint('Workout Home warm-up failed: $error');
      }),
    );
    unawaited(
      CoachHomeWidget.warmUp().catchError((Object error, StackTrace stack) {
        debugPrint('Coach stats warm-up failed: $error');
      }),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) ReminderService.scheduleSync();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    WorkoutRoutineStore.reminderCalendarChanges.removeListener(
      ReminderService.scheduleSync,
    );
    authUserSub.cancel();
    fcmTokenSub.cancel();
    super.dispose();
  }

  Future<void> setLocale(String language) async {
    if (!FFLocalizations.languages().contains(language)) return;
    safeSetState(() => _locale = createLocale(language));
    await FFLocalizations.storeLocale(language);
    ReminderService.scheduleSync();
    unawaited(syncPushLanguage());
  }

  void setThemeMode(ThemeMode mode) => safeSetState(() {
    _themeMode = mode;
  });

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      debugShowCheckedModeBanner: false,
      title: '',
      scrollBehavior: MyAppScrollBehavior(),
      localizationsDelegates: [
        FFLocalizationsDelegate(),
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        FallbackMaterialLocalizationDelegate(),
        FallbackCupertinoLocalizationDelegate(),
        ...editorTexts,
      ],
      locale: _locale,
      supportedLocales: const [
        Locale('en'),
        Locale.fromSubtags(languageCode: 'sr', scriptCode: 'Latn'),
      ],
      theme: ThemeData(
        brightness: Brightness.light,
        useMaterial3: false,
        // The same move between screens as before the Flutter update.
        pageTransitionsTheme: const PageTransitionsTheme(
          builders: {
            TargetPlatform.android: ZoomPageTransitionsBuilder(),
            TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
            TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
          },
        ),
      ),
      themeMode: _themeMode,
      routerConfig: _router,
      builder: (context, child) {
        final routedApp = DynamicLinksHandler(router: _router, child: child!);
        return AnimatedSplash(
          app: _appStateNotifier,
          loading: () => _appStateNotifier.loading,
          child: !kIsWeb
              ? LightStatusBar(child: routedApp)
              : AnimatedBuilder(
                  animation: _router.routeInformationProvider,
                  builder: (context, _) => DesktopAppShell(
                    currentPath:
                        _router.routeInformationProvider.value.uri.path,
                    authenticated: _appStateNotifier.loggedIn,
                    loading: _appStateNotifier.loading,
                    router: _router,
                    child: routedApp,
                  ),
                ),
        );
      },
    );
  }
}
