#!/usr/bin/env bash
# Shrink a video to the wallpaper's detail size (2x4 pixels per glyph cell), cropped to the screen's
# shape: a ~770x290 h264 decodes in software for next to nothing. Cached by name and size; prints the path.
# Usage: prepare-video.sh <video> <width> <height> <screen-width> <screen-height>
set -euo pipefail
in=$1 width=$2 height=$3 sw=$4 sh=$5
dir=$HOME/.cache/box-dots/wallpaper-videos
stem=$(basename "${in%.*}")
out=$dir/$stem-${width}x$height.mp4
mkdir -p "$dir"
if [ ! -e "$out" ] || [ "$in" -nt "$out" ]; then
    # crop to the screen aspect at 2x the target width first, so the area filter averages real pixels
    w=$((width * 2)) h=$(((width * 2 * sh / sw + 1) / 2 * 2))
    ffmpeg -loglevel error -y -i "$in" -an \
        -vf "scale=$w:$h:force_original_aspect_ratio=increase,crop=$w:$h,scale=$width:$height:flags=area,fps=30" \
        -c:v libx264 -preset slow -crf 16 -pix_fmt yuv420p -g 60 "$out.tmp.mp4"
    mv "$out.tmp.mp4" "$out"
fi
echo "$out"
