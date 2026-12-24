#!/usr/bin/env bash
set -uo pipefail
app=com.flutterflow.gymfeedofficial
work="$RUNNER_TEMP/video-trial"
python3 scripts/video_tool_server.py "$work" > "$work/server.log" 2>&1 &
server=$!
trap 'kill $server' EXIT
adb install -r build/app/outputs/flutter-apk/app-release.apk || exit 1
adb logcat -c
adb shell am start -W -n "$app/.MainActivity"
for _ in $(seq 1 180); do
  sleep 5
  adb logcat -d | grep -q "TRIAL DONE\|FATAL EXCEPTION" && break
done
adb logcat -d | grep -E "TRIAL|AndroidRuntime|Fatal signal|DEBUG   :" | head -150
python3 scripts/video_tool_check.py "$work" || exit 1
adb logcat -d | grep -q "TRIAL DONE failed=0"
