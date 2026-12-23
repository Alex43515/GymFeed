#!/usr/bin/env bash
# Makes the videos that tool/video_tool_trial.dart edits.
set -euo pipefail
work="$1"; mkdir -p "$work"
# "light" is for the iPhone Simulator, which needs minutes for each 1080p video:
# smaller sources, and a short 1080p one for the 1080p export.
wide=1920x1080 tall=1080x1920 rate=60 long=12 bits=20M
if [ "${2:-}" = light ]; then wide=960x540 tall=540x960 rate=30; bits=6M; long=4; fi
# A phone video held upright: stored sideways, with a location.
phone_video() { # name, size, pictures a second, seconds, bits a second
  ffmpeg -v error -f lavfi -i "testsrc2=s=$2:r=$3:d=$4" -f lavfi -i "sine=440:d=$4" \
    -c:v libx264 -preset veryfast -pix_fmt yuv420p -b:v "$5" -c:a aac "$work/flat.mp4"
  ffmpeg -v error -display_rotation 90 -i "$work/flat.mp4" -c copy \
    -metadata location="+25.7617-080.1918/" "$work/$1.mp4"
  rm "$work/flat.mp4"
}
phone_video source "$wide" "$rate" 12 "$bits"
phone_video big 1920x1080 60 "$long" 20M
ffmpeg -v error -f lavfi -i "testsrc=s=$tall:r=30:d=4" -f lavfi -i sine=440:d=4 \
  -c:v libx264 -preset veryfast -pix_fmt yuv420p -b:v 8M -c:a aac "$work/second.mp4"
# Wide, blue and without sound, to join with the upright one. A little noise,
# as in every camera video: a flat colour came out empty on the iPhone Simulator.
ffmpeg -v error -f lavfi -i "color=0x0000ff:s=960x540:r=30:d=3,noise=alls=12:allf=t" \
  -c:v libx264 -preset veryfast -pix_fmt yuv420p "$work/wide.mp4"
ffmpeg -v error -f lavfi -i sine=1500:d=5 -c:a aac "$work/voice.m4a"
ffprobe -v error -show_entries stream_side_data=rotation:format_tags "$work/source.mp4"
