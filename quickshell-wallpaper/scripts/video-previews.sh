#!/usr/bin/env bash
# Menu thumbnails for the videos in the wallpaper folder: one frame at 480x201 (the wallpaper menu's
# tile shape), cropped like the wallpaper. Prints the name of each new one, so the menu knows to reload.
# Usage: video-previews.sh <wallpaper-dir> <out-dir>
set -euo pipefail
src=$1 out=$2
mkdir -p "$out"
shopt -s nullglob nocaseglob
for v in "$src"/*.{mp4,webm,mkv,mov}; do
    png=$out/$(basename "${v%.*}").png
    [ -e "$png" ] && [ ! "$v" -nt "$png" ] && continue
    # a frame a little way in: the first one is often black
    ffmpeg -loglevel error -y -ss 2 -i "$v" -frames:v 1 \
        -vf "scale=480:201:force_original_aspect_ratio=increase,crop=480:201" "$png" ||
        ffmpeg -loglevel error -y -i "$v" -frames:v 1 \
            -vf "scale=480:201:force_original_aspect_ratio=increase,crop=480:201" "$png"
    basename "$v"
done
