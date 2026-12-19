#!/usr/bin/env bash
# Prepares every video in the wallpaper folder ahead of time (prepare-video.sh --background: NVDEC,
# lowest priority), so picking one starts it at once. Cached ones cost a stat each.
# Usage: prepare-all.sh <wallpaper-dir> <width> <height> <screen-width> <screen-height> <fps>
shopt -s nullglob nocaseglob
for v in "$1"/*.{mp4,webm,mkv,mov}; do
    "$(dirname "$0")/prepare-video.sh" --background "$v" "$2" "$3" "$4" "$5" "$6" >/dev/null
done
