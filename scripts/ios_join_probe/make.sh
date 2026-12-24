#!/usr/bin/env bash
# Makes the videos that run.sh joins. Runs on Linux, where ffmpeg is quick to get.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; work="$1"
bash "$here/../video_tool_sources.sh" "$work" light
blue=(-v error -f lavfi -i "color=0x0000ff:s=960x540:r=30:d=2,noise=alls=12:allf=t" -pix_fmt yuv420p)
ffmpeg "${blue[@]}" -c:v libx264 -bf 0 "$work/plain.mp4"
ffmpeg "${blue[@]}" -c:v libx264 -preset veryfast -b:v 6M "$work/rate.mp4"
ffmpeg "${blue[@]}" -c:v libx264 -preset veryfast -color_primaries bt709 -color_trc bt709 -colorspace bt709 "$work/tagged.mp4"
ffmpeg "${blue[@]}" -vf scale=1280:720 -c:v libx264 -preset veryfast "$work/larger.mp4"
ffmpeg -v error -f lavfi -i "testsrc2=s=960x540:r=30:d=2" -c:v libx264 -preset veryfast -pix_fmt yuv420p "$work/pattern.mp4"
for file in source wide plain rate tagged larger pattern second; do
  echo "FILE $file $(ffprobe -v error -select_streams v -show_entries stream=profile,level,width,height,pix_fmt,color_space,has_b_frames -of csv=p=0 "$work/$file.mp4") middle $(ffmpeg -v error -ss 0.25 -i "$work/$file.mp4" -frames:v 1 -vf crop=2:2,scale=1:1 -f rawvideo -pix_fmt rgb24 - | xxd -p)"
done
rm -f "$work/big.mp4" "$work/voice.m4a"
