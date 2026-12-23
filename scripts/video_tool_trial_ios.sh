#!/usr/bin/env bash
set -uo pipefail
app=com.flutterflow.gymfeedofficial
work="$RUNNER_TEMP/video-trial"
python3 scripts/video_tool_server.py "$work" > "$work/server.log" 2>&1 &
server=$!
trap 'kill $server' EXIT
phone="$(xcrun simctl list devices available -j | python3 -c 'import json,sys; print(next(d["udid"] for r,g in json.load(sys.stdin)["devices"].items() if ".iOS-" in r for d in g if d["name"].startswith("iPhone")))')"
xcrun simctl boot "$phone" || true
xcrun simctl bootstatus "$phone" -b
xcrun simctl install "$phone" build/ios/iphonesimulator/Runner.app || exit 1
xcrun simctl launch --stdout="$work/app.txt" --stderr="$work/app.txt" "$phone" "$app" || exit 1
for _ in $(seq 1 540); do
  sleep 5
  grep -q "TRIAL DONE" "$work/trial.log" 2>/dev/null && break
done
if ! cat "$work/trial.log"; then
  echo "The app reported nothing."
  tail -40 "$work/app.txt"
  xcrun simctl spawn "$phone" log show --last 46m --predicate 'process == "Runner"' --style compact | grep -iE "error|fatal|flutter" | tail -60
fi
python3 scripts/video_tool_check.py "$work" light || exit 1
grep -q "TRIAL DONE failed=0" "$work/trial.log"
