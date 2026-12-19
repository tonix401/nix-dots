#!/usr/bin/env bash
# Shrink a video to the wallpaper's detail size (2x4 pixels per glyph cell), cropped to the screen's
# shape: a ~770x290 h264 decodes in software for next to nothing. Cached by name and size; prints the path.
# Usage: prepare-video.sh [--background] <video> <width> <height> <screen-width> <screen-height> <fps>
#   fps: a rate the display's refresh is a multiple of (50 on 100 Hz). A 30 fps video on a 100 Hz
#        screen holds frames for 3, 3, 4 refreshes, which judders in pans; `framerate` blends it to
#        an even cadence (1.7 s for 43 s; motion interpolation took 133 s on one core).
#   --background: prepare-all.sh's mode. NVDEC decodes and scales (about one core, ~12 s for 40 s of 4K)
#                 at the lowest priority. Without it the CPU decodes, faster (~7 s) for a pick being waited on.
set -euo pipefail
background=0
[ "${1:-}" = --background ] && { background=1; shift; }
in=$1 width=$2 height=$3 sw=$4 sh=$5 fps=$6
dir=$HOME/.cache/box-dots/wallpaper-videos
stem=$(basename "${in%.*}")
out=$dir/$stem-${width}x$height-${fps}fps.mp4
mkdir -p "$dir"

# One transcode per file: a pick waits for the background job already on it, and two screens of
# the same size share one.
exec 9>"$out.lock"
flock 9

if [ ! -e "$out" ] || [ "$in" -nt "$out" ]; then
    # crop to the screen aspect at 2x the target width first, so the area filter averages real pixels
    w=$((width * 2)) h=$(((width * 2 * sh / sw + 1) / 2 * 2))
    encode=(-an -c:v libx264 -preset veryfast -crf 16 -pix_fmt yuv420p -g $((fps * 2)) "$out.tmp.mp4")
    small="scale=$width:$height:flags=area,framerate=fps=$fps"
    if [ $background = 1 ]; then
        nice -n 19 ionice -c 3 ffmpeg -loglevel error -y -hwaccel cuda -hwaccel_output_format cuda -i "$in" \
            -vf "scale_cuda=$w:-2,hwdownload,format=nv12,crop=$w:$h,$small" "${encode[@]}" ||
            nice -n 19 ionice -c 3 ffmpeg -loglevel error -y -i "$in" \
                -vf "scale=$w:$h:force_original_aspect_ratio=increase,crop=$w:$h,$small" "${encode[@]}"
    else
        nice -n 10 ffmpeg -loglevel error -y -hwaccel cuda -i "$in" \
            -vf "scale=$w:$h:force_original_aspect_ratio=increase,crop=$w:$h,$small" "${encode[@]}"
    fi
    mv "$out.tmp.mp4" "$out"
fi
echo "$out"
