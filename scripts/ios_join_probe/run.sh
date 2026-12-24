#!/usr/bin/env bash
# Measures joined videos on this Mac and in the iPhone Simulator.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; work="$1"
# The same picture, written by Apple's own encoder as an iPhone would.
avconvert --source "$work/rate.mp4" --output "$work/apple.mp4" --preset PresetHighestQuality || true
kinds=(); for f in wide plain rate tagged larger apple pattern second; do [ -f "$work/$f.mp4" ] && kinds+=("$f"); done
xcrun -sdk iphonesimulator swiftc -parse-as-library -target "$(uname -m)-apple-ios17.0-simulator" \
  "$here/probe.swift" -o "$work/phone"
swiftc -parse-as-library "$here/probe.swift" -o "$work/mac"
echo "== Mac"; "$work/mac" "$work" "${kinds[@]}" || echo "PROBE mac error"
phone=$(xcrun simctl list devices available -j | python3 -c "
import json,sys
print(next(d['udid'] for r,g in json.load(sys.stdin)['devices'].items() if '.iOS-' in r for d in g if d['name'].startswith('iPhone')))")
xcrun simctl boot "$phone" || true; xcrun simctl bootstatus "$phone" -b > /dev/null
echo "== iPhone Simulator"; xcrun simctl spawn "$phone" "$work/phone" "$work" "${kinds[@]}"
