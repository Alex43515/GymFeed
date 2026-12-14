#!/usr/bin/env bash
set -uo pipefail
app=com.flutterflow.gymfeedofficial
adb install -r build/app/outputs/flutter-apk/app-release.apk || exit 1
for name in health.READ_STEPS health.READ_ACTIVE_CALORIES_BURNED health.READ_HEART_RATE POST_NOTIFICATIONS; do
  adb shell pm grant "$app" "android.permission.$name" || true
done
adb shell appops set "$app" SCHEDULE_EXACT_ALARM allow || true
adb logcat -c
adb shell am start -W -n "$app/.MainActivity"
for _ in $(seq 1 24); do
  sleep 5
  adb logcat -d | grep -q "SMOKE ALL PASSED\|FATAL EXCEPTION" && break
done
adb logcat -d | grep -E "SMOKE|AndroidRuntime|FLUTTER_HEALTH|Rest alert|Fatal signal|DEBUG   :" | head -150
adb logcat -d | grep -q "SMOKE ALL PASSED" && ! adb logcat -d | grep -q "FATAL EXCEPTION"
