#!/usr/bin/env bash
# Measures joined videos on this Mac and in the iPhone Simulator.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; work="$1"
bash "$here/../video_tool_sources.sh" "$work" light
blue=(-v error -f lavfi -i "color=0x0000ff:s=960x540:r=30:d=2,noise=alls=12:allf=t" -pix_fmt yuv420p)
ffmpeg "${blue[@]}" -c:v libx264 -bf 0 "$work/plain.mp4"
ffmpeg "${blue[@]}" -c:v libx264 -preset veryfast -b:v 6M "$work/rate.mp4"
ffmpeg "${blue[@]}" -c:v libx264 -preset veryfast -color_primaries bt709 -color_trc bt709 -colorspace bt709 "$work/tagged.mp4"
ffmpeg "${blue[@]}" -vf scale=1280:720 -c:v libx264 -preset veryfast "$work/larger.mp4"
ffmpeg "${blue[@]}" -c:v h264_videotoolbox -allow_sw 1 -b:v 6M "$work/apple.mp4" || true
ffmpeg -v error -f lavfi -i "testsrc2=s=960x540:r=30:d=2" -c:v libx264 -preset veryfast -pix_fmt yuv420p "$work/pattern.mp4"
for file in source wide plain rate tagged larger apple pattern second; do
  [ -f "$work/$file.mp4" ] || continue
  echo "FILE $file $(ffprobe -v error -select_streams v -show_entries stream=profile,level,width,height,pix_fmt,color_space,has_b_frames -of csv=p=0 "$work/$file.mp4") middle $(ffmpeg -v error -ss 0.25 -i "$work/$file.mp4" -frames:v 1 -vf crop=2:2,scale=1:1 -f rawvideo -pix_fmt rgb24 - | xxd -p)"
done
kinds=(); for f in wide plain rate tagged larger apple pattern second; do [ -f "$work/$f.mp4" ] && kinds+=("$f"); done
swiftc -parse-as-library "$here/probe.swift" -o "$work/mac"
echo "== Mac"; "$work/mac" "$work" "${kinds[@]}"
xcrun -sdk iphonesimulator swiftc -parse-as-library -target "$(uname -m)-apple-ios17.0-simulator" \
  "$here/probe.swift" -o "$work/phone"
phone=$(xcrun simctl list devices available -j | python3 -c "
import json,sys
print(next(d['udid'] for r in json.load(sys.stdin)['devices'].values() for d in r if d['name'].startswith('iPhone')))")
xcrun simctl boot "$phone" || true; xcrun simctl bootstatus "$phone" -b > /dev/null
echo "== iPhone Simulator"; xcrun simctl spawn "$phone" "$work/phone" "$work" "${kinds[@]}"
