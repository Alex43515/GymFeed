#!/usr/bin/env bash
set -euo pipefail

live_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
: "${RUNNER_TEMP:?}"
: "${ANDROID_HOME:?}"
: "${ANDROID_KEYSTORE_PATH:?}"
: "${ANDROID_KEY_ALIAS:?}"
: "${ANDROID_STORE_PASSWORD:?}"
: "${ANDROID_KEY_PASSWORD:?}"
: "${PLAY_VERSION_CODE:?}"
: "${APP_MARKETING_VERSION:?}"

trap 'adb -e logcat -d -v threadtime > "$RUNNER_TEMP/live-coach-device.log" 2>&1 || true' EXIT

cd "$live_root/android"
./gradlew :app:assembleRelease :app:assembleReleaseAndroidTest \
  -Ptarget-platform=android-x64 -Ptarget=lib/main.dart \
  -Pflutter.versionCode="$PLAY_VERSION_CODE" \
  -Pflutter.versionName="$APP_MARKETING_VERSION"

live_build_tools="$ANDROID_HOME/build-tools/36.0.0"
live_target_apk="$live_root/build/app/outputs/apk/release/app-release.apk"
live_test_apk="$live_root/build/app/outputs/apk/androidTest/release/app-release-androidTest.apk"
test -s "$live_target_apk"
test -s "$live_test_apk"

# Instrumenting a non-debuggable release requires matching certificates.
# Re-sign only the test harness; the distributed AAB is never modified here.
"$live_build_tools/apksigner" sign \
  --ks "$ANDROID_KEYSTORE_PATH" --ks-key-alias "$ANDROID_KEY_ALIAS" \
  --ks-pass env:ANDROID_STORE_PASSWORD --key-pass env:ANDROID_KEY_PASSWORD \
  --out "$RUNNER_TEMP/live-coach-instrumentation.apk" "$live_test_apk"

adb -e install -r "$live_target_apk"
adb -e install -r -t "$RUNNER_TEMP/live-coach-instrumentation.apk"
adb -e logcat -c
timeout 120s adb -e shell am instrument -w -r \
  com.flutterflow.gymfeedofficial.test/com.flutterflow.gymfeedofficial.LiveCoachRuntimeInstrumentation \
  | tee "$RUNNER_TEMP/live-coach-instrumentation.txt"

# am instrument can exit zero when the app/runner crashed. Require both an
# explicit assertion-completion marker and a successful instrumentation result.
grep -Fq 'GYMFEED_LIVE_COACH_RUNTIME_OK' "$RUNNER_TEMP/live-coach-instrumentation.txt"
grep -Fq 'INSTRUMENTATION_CODE: -1' "$RUNNER_TEMP/live-coach-instrumentation.txt"
