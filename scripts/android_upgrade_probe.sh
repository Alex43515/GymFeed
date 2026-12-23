#!/usr/bin/env bash
# Installs the live app's probe, then this branch's over it, then the real app.
set -uo pipefail
app=com.flutterflow.gymfeedofficial
out="$RUNNER_TEMP/probe"
(cd "$out" && python3 -m http.server 8098 > /dev/null 2>&1) &
server=$!
trap 'kill $server' EXIT
bad=0
log() { adb logcat -d; }
wait_for() { for _ in $(seq 1 "$2"); do log | grep -qE "$1|FATAL EXCEPTION|Fatal signal" && return; sleep 1; done; }
start() { adb shell am start -W -n "$app/.MainActivity" > /dev/null; }
# Share of the middle of the screen that is the colour of the test video.
magenta() {
  python3 - "$1" <<'P'
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert('RGB').resize((90, 180))
px = [im.getpixel((x, y)) for x in range(10, 80) for y in range(30, 150)]
print(round(100 * sum(r > 150 and g < 110 and b > 150 for r, g, b in px) / len(px)))
P
}

adb logcat -c
adb install -r "$out/old.apk" || exit 1
start; wait_for "PROBE WRITTEN" 60
log | grep -E "PROBE|FATAL" ; log | grep -q "PROBE WRITTEN" || { echo "the live probe did not write"; exit 1; }
sleep 2; adb shell am force-stop "$app"

adb logcat -c
adb install -r "$out/new.apk" || exit 1
start; wait_for "PROBE PLAYING" 150
sleep 1; adb exec-out screencap -p > "$out/video-before.png"
adb shell input keyevent KEYCODE_HOME; sleep 6
start; sleep 4
adb exec-out screencap -p > "$out/video-after.png"
wait_for "PROBE DONE" 60
log | grep -E "PROBE|AndroidRuntime|Fatal signal|UnsatisfiedLink" | head -80
log | grep -q "PROBE DONE failed=0" || bad=1
before=$(magenta "$out/video-before.png"); after=$(magenta "$out/video-after.png")
echo "PROBE picture before=$before% after=$after%"
[ "$before" -gt 50 ] && [ "$after" -gt 50 ] || bad=1

# The real apps, without internet so that they do not touch live services. The
# live one runs too, to tell a new fault from what people already have.
adb shell svc wifi disable; adb shell svc data disable
real() {
  adb shell pm clear "$app" > /dev/null
  adb logcat -c
  adb install -r -d "$out/$1.apk" || return 1
  start
  for second in 5 15 30 60; do
    sleep $((second - ${last:-0})); last=$second
    adb exec-out screencap -p > "$out/$1-$second.png"
  done
  last=0
  adb shell input keyevent KEYCODE_HOME; sleep 2; start; sleep 3
  adb exec-out screencap -p > "$out/$1-again.png"
  # The clock must be readable on the black page.
  python3 - "$out/$1-60.png" <<'P' || bad=1
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert('RGB')
top = im.crop((0, 0, im.width, im.height // 20))
bright = max(sum(p) for p in top.getdata())
print('PROBE clock brightness', bright)
sys.exit(bright < 500)
P
  echo "== $1"
  log | grep -E " flutter |AndroidRuntime: (FATAL|java|Caused)|Fatal signal|MissingPlugin|Purchases|FirebaseMess" | cut -c1-300 | head -60
  if [ -n "$(adb shell pidof "$app")" ] && ! log | grep -qE "FATAL EXCEPTION|Fatal signal|MissingPlugin"; then
    echo "PROBE $1 runs"
  else
    echo "PROBE BAD $1"; bad=1
  fi
}
real app
real liveapp
exit $bad
