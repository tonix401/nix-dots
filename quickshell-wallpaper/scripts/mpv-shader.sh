#!/usr/bin/env bash
# Writes the mpv text shader for videos: shaders/mpv-ascii.glsl.in with the grid, the settings and the
# glyph atlas filled in. The atlas (the glyphs in JetBrainsMono Nerd Font at <fontPx>, as Wallpaper.qml
# draws them) is rendered with ImageMagick once per cell size and cached. Earlier shaders of the same
# prefix go once they're a minute old: a player that is still starting may not have read its file yet
# (deleting them at once left it without a shader), and a running one has its shader compiled.
# Usage: mpv-shader.sh <out.glsl> <cellW> <cellH> <cols> <rows> <glyphs> <rampCount>
#                      <style 0-3> <colorMode 0|1> <gain> <#bg> <#dim> <#mid> <#bright> <fontPx>
set -euo pipefail
out=$1 cw=$2 ch=$3 cols=$4 rows=$5 glyphs=$6 nramp=$7 style=$8 colormode=$9 gain=${10}
bg=${11} dim=${12} mid=${13} bright=${14} px=${15}
here=$(cd "$(dirname "$0")/.." && pwd)

cache=$HOME/.cache/box-dots
atlas=$cache/mpv-atlas-${px}px-${cw}x$ch-$(printf '%s' "$glyphs" | md5sum | cut -c1-8).hex
if [ ! -e "$atlas" ] || [ "$0" -nt "$atlas" ]; then
    mkdir -p "$cache"
    font=$(fc-match -f '%{file}' "JetBrainsMono Nerd Font")
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    cells=()
    for ((i = 0; i < ${#glyphs}; i++)); do
        g=${glyphs:i:1}
        case $g in # ImageMagick reads % as an escape, \ as an escape and a leading @ as a file name
            %) g=%% ;;
            \\) g='\\' ;;
            @) g='\@' ;;
        esac
        magick -size "${cw}x$ch" xc:black -font "$font" -density 72 -pointsize "$px" -fill white \
            -gravity center -annotate +0+0 "$g" "$tmp/$i.png"
        cells+=("$tmp/$i.png")
    done
    magick "${cells[@]}" +append -colorspace gray -depth 8 "gray:$tmp/atlas.raw"
    # into place whole: another screen's run may be reading it
    od -An -v -tx1 "$tmp/atlas.raw" | tr -d ' \n' > "$atlas.$$" && mv "$atlas.$$" "$atlas"
fi

vec3() { # #rrggbb -> vec3(r, g, b)
    awk -v r=$((16#${1:1:2})) -v g=$((16#${1:3:2})) -v b=$((16#${1:5:2})) \
        'BEGIN { printf "vec3(%.4f, %.4f, %.4f)", r / 255, g / 255, b / 255 }'
}

s=$(<"$here/shaders/mpv-ascii.glsl.in")
s=${s//@CW@/$cw}
s=${s//@CH@/$ch}
s=${s//@COLS@/$cols}
s=${s//@ROWS@/$rows}
s=${s//@DW@/$((cols * 2))}
s=${s//@DH@/$((rows * 4))}
s=${s//@AW@/$((cw * ${#glyphs}))}
s=${s//@AH@/$ch}
s=${s//@NRAMP@/$nramp}
s=${s//@STYLE@/$style}
s=${s//@COLORMODE@/$colormode}
s=${s//@GAIN@/$gain}
s=${s//@BG@/$(vec3 "$bg")}
s=${s//@DIM@/$(vec3 "$dim")}
s=${s//@MID@/$(vec3 "$mid")}
s=${s//@BRIGHT@/$(vec3 "$bright")}
s=${s//@ATLAS@/$(<"$atlas")}

find "$(dirname "$out")" -maxdepth 1 -name "$(basename "${out%-*}")-*.glsl" ! -newermt '-60 seconds' -delete
printf '%s\n' "$s" > "$out.tmp" && mv "$out.tmp" "$out"
echo "$out"
