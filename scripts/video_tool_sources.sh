#!/usr/bin/env bash
# Makes the videos that tool/video_tool_trial.dart edits.
set -euo pipefail
work="$1"; mkdir -p "$work"
# A phone video held upright: stored sideways, 60 pictures a second, with a location.
ffmpeg -v error -f lavfi -i testsrc2=s=1920x1080:r=60:d=12 -f lavfi -i sine=440:d=12 \
  -c:v libx264 -preset veryfast -pix_fmt yuv420p -b:v 20M -c:a aac "$work/flat.mp4"
ffmpeg -v error -display_rotation 90 -i "$work/flat.mp4" -c copy \
  -metadata location="+25.7617-080.1918/" "$work/source.mp4"
ffmpeg -v error -f lavfi -i testsrc=s=1080x1920:r=30:d=4 -f lavfi -i sine=440:d=4 \
  -c:v libx264 -preset veryfast -pix_fmt yuv420p -b:v 8M -c:a aac "$work/second.mp4"
ffmpeg -v error -f lavfi -i sine=1500:d=5 -c:a aac "$work/voice.m4a"
ffprobe -v error -show_entries stream_side_data=rotation:format_tags "$work/source.mp4"
