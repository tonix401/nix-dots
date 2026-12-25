#!/usr/bin/env bash
# A video for the text styles, cropped to the screen's shape and scaled down to the detail grid (2x4 px
# per cell). Cells aren't square, so neither are its pixels: their aspect is set so mpv shows it at the
# screen's shape again (cropped to the grid's shape, mpv cropped once more and the copy looked zoomed in
# next to the original). The mpv shader averages every frame down to that size anyway, so the small copy looks
# the same and decodes with a fraction of the memory and CPU. Exits 0 when the copy is ready at <out>;
# else exits 1 at once, makes it in the background and then tells the wallpaper instance
# (`ipc call wallpaper scaled <video>`), which plays it in place of the original. One transcode runs at a
# time; one queued behind others asks the instance first (`wants`) and is skipped if no screen wants it any
# more (an older size, another video). Copies unused for 30 days go, leftovers of killed runs after a day.
# Usage: scale-video.sh <video> <out.mp4> <width> <height> <screen-width> <screen-height> <shell-dir>
set -euo pipefail
src=$1 out=$2 w=$3 h=$4 sw=$5 sh=$6 shell=$7

if [ -s "$out" ] && [ ! "$src" -nt "$out" ]; then
    touch "$out" # in use: not pruned
    exit 0
fi
dir=$(dirname "$out")
mkdir -p "$dir"
find "$dir" -maxdepth 1 -name '*.mp4' ! -name '*.tmp.mp4' -mtime +30 -delete
find "$dir" -maxdepth 1 \( -name '*.tmp.mp4' -o -name '*.mp4.lock' \) -mtime +1 -delete
# the first flock: a second request for this copy (another screen, a quick reswitch) adds nothing;
# the second waits for any other transcode, so a few size changes don't run side by side
# crop in the source's pixels (scaling it to screen size first cost 2.5x the time on a 4K screen)
vf="crop='min(iw,ih*$sw/$sh)':'min(ih,iw*$sh/$sw)',scale=$w:$h:flags=area,setsar=r=$((sw * h))/$((sh * w)):max=1000"
setsid -f flock -n "$out.lock" flock "$dir/.transcode.lock" bash -c '
    src=$1 out=$2 vf=$3 shell=$4
    touch "$out.lock" # held: not pruned (flock leaves the mtime alone)
    [ "$(qs -p "$shell" ipc call wallpaper wants "$out" 2>/dev/null)" = yes ] || exit 0
    if nice -n 10 ffmpeg -loglevel error -y -i "$src" -an -vf "$vf" \
        -c:v libx264 -preset veryfast -crf 16 -pix_fmt yuv420p -movflags +faststart "$out.tmp.mp4"; then
        mv "$out.tmp.mp4" "$out"
        qs -p "$shell" ipc call wallpaper scaled "$src"
    else
        rm -f "$out.tmp.mp4"
    fi' _ "$src" "$out" "$vf" "$shell" >/dev/null 2>&1 </dev/null
exit 1
