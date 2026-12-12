import 'package:facebook_app_events/facebook_app_events.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Measurement for Meta (Facebook/Instagram) app-install ads.
///
/// Only three things are ever reported: the app was opened (install), an
/// account was created, and a subscription was started. Never pass user
/// identifiers or health, body, food, workout or Coach data through here: the
/// privacy policy promises that health data is not used for advertising.
///
/// Reporting stays off until the Meta app id is set in
/// `android/gradle.properties` and `ios/Flutter/Meta.xcconfig`, and it only runs
/// on devices that look American because that is where the ads run.
class MetaAppEvents {
  MetaAppEvents._();

  static final _events = FacebookAppEvents();
  static Future<bool>? _ready;

  static const _signupWindow = Duration(hours: 24);

  /// Reports the install. Call once at launch; never throws.
  static Future<void> start() async {
    if (kIsWeb) return;
    final now = DateTime.now();
    await (_ready ??= _start(
      isAdAudience(
        PlatformDispatcher.instance.locale.countryCode,
        now.timeZoneOffset,
      ),
    ));
  }

  static Future<bool> _start(bool adAudience) async {
    if (!adAudience) return false;
    try {
      final appId = await _events.getApplicationId();
      if (appId == null || appId.trim().isEmpty) return false;
      await _events.activateApp();
      return true;
    } catch (error) {
      // Includes the native SDK refusing to start without an app id.
      debugPrint('Meta app events are off: $error');
      return false;
    }
  }

  /// The region alone is not enough: phones elsewhere are often set to
  /// "English (United States)", so the clock has to agree.
  @visibleForTesting
  static bool isAdAudience(String? countryCode, Duration utcOffset) =>
      countryCode == 'US' &&
      utcOffset.inHours <= -4 &&
      utcOffset.inHours >= -10;

  /// Reports a new account once. Safe to call on every sign-in: accounts older
  /// than a day are existing members, not signups.
  static Future<void> reportSignup({
    required String? userId,
    required String? createdAt,
  }) async {
    if (userId == null || userId.isEmpty) return;
    final created = DateTime.tryParse(createdAt ?? '');
    if (created == null || DateTime.now().difference(created) > _signupWindow) {
      return;
    }
    await _send(() async {
      final preferences = await SharedPreferences.getInstance();
      final key = 'gymfeed_meta_signup_$userId';
      if (preferences.getBool(key) == true) return;
      await preferences.setBool(key, true);
      await _events.logCompletedRegistration();
    });
  }

  static Future<void> reportPurchase({
    required double amount,
    required String currency,
  }) =>
      _send(() => _events.logPurchase(amount: amount, currency: currency));

  /// A free trial is not revenue, so it is reported without a price.
  static Future<void> reportTrial() => _send(
      () => _events.logEvent(name: FacebookAppEvents.eventNameStartTrial));

  static Future<void> _send(Future<void> Function() send) async {
    try {
      if (await (_ready ?? Future.value(false))) await send();
    } catch (error) {
      debugPrint('Meta app event failed: $error');
    }
  }

  @visibleForTesting
  static Future<void> startForTest({required bool adAudience}) =>
      _ready = _start(adAudience);

  @visibleForTesting
  static void resetForTest() => _ready = null;
}
