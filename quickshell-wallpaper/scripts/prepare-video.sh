#!/usr/bin/env bash
# Shrink a video to one pixel per glyph cell for the ASCII wallpaper, cropped to the screen's shape:
# a ~380x80 h264 decodes in software for next to nothing. Cached by name and size; prints the path.
# Usage: prepare-video.sh <video> <cols> <rows> <screen-width> <screen-height>
set -euo pipefail
in=$1 cols=$2 rows=$3 sw=$4 sh=$5
dir=$HOME/.cache/box-dots/wallpaper-videos
stem=$(basename "${in%.*}")
out=$dir/$stem-${cols}x$rows.mp4
mkdir -p "$dir"
if [ ! -e "$out" ] || [ "$in" -nt "$out" ]; then
    # crop to the screen aspect at 2x the grid width first, so the area filter averages real pixels
    w=$((cols * 2)) h=$(((cols * 2 * sh / sw + 1) / 2 * 2))
    ffmpeg -loglevel error -y -i "$in" -an \
        -vf "scale=$w:$h:force_original_aspect_ratio=increase,crop=$w:$h,scale=$cols:$rows:flags=area,fps=30" \
        -c:v libx264 -preset slow -crf 16 -pix_fmt yuv420p -g 60 "$out.tmp.mp4"
    mv "$out.tmp.mp4" "$out"
fi
echo "$out"
