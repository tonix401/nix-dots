#!/usr/bin/env python3
"""Render the NixOS logo as a slowly turning ASCII solid, to a GIF that fastfetch's kitty-icat plays.

The same renderer as the homepage's fastfetch (src/apps/kitty/programs/logo3d.ts): the logo is
rasterised once, extruded into a point cloud (a front and back face, walls where a pixel borders an
empty one, rims leaning outwards), then each frame is turned about the vertical axis, projected,
z-buffered per cell, and shaded by a light with the donut's characters `.,-~:;=!*#$@`. A frame is an
SVG with each character placed in its own cell, so the font's width does not matter; rsvg-convert
draws it and ImageMagick joins the frames. fastfetch can't animate text, so it is an image of text.

usage: ascii-spin.py COLOR OUT.gif [FRAMES] [SECONDS_PER_TURN]
  COLOR is a hex colour, or a file holding one (what the matugen template writes).
"""
import math
import subprocess
import sys
import tempfile
from pathlib import Path

# The NixOS logo, 24 wide: the six lambdas of the official artwork (NixOS/nixos-artwork,
# logo/nix-snowflake-colours.svg, CC-BY), as one lambda's polygon turned in 60-degree steps.
NIXOS_PATH = (
    "M23.32 13.16 24.00 11.98 23.33 10.83 20.20 10.82 21.78 8.11 20.42 5.79 14.57 15.92 17.27 15.91 18.87 13.15ZM16.65 22.38 18.02 22.38 18.68 21.23 17.13 18.51 20.26 18.52 21.58 16.18 9.89 16.18 11.25 18.51 14.44 18.52ZM18.67 2.78 17.98 1.60 16.65 1.60 15.08 4.30 13.52 1.58 10.83 1.61 16.68 11.73 18.02 9.39 16.43 6.63ZM9.56 5.48 7.35 1.62 5.98 1.62 5.32 2.77 6.87 5.49 3.74 5.48 2.42 7.82 14.11 7.82 12.75 5.49ZM5.33 21.22 6.02 22.40 7.35 22.40 8.92 19.70 10.48 22.42 13.17 22.39 7.32 12.27 5.98 14.61 7.57 17.37ZM5.13 10.85 0.68 10.84 0.00 12.02 0.67 13.17 3.80 13.18 2.22 15.89 3.58 18.21 9.43 8.08 6.73 8.09Z"
)

# Cells of the area fastfetch gives the logo (config.jsonc: width 42, height 18).
COLS, ROWS = 42, 18
CELL_W, CELL_H = 12, 24  # pixels per cell: a cell is twice as tall as wide
SHADES = ".,-~:;=!*#$@"
SIZE = 34  # the logo's width in cells
HALF_DEPTH = 0.75
CAMERA = 120
TILT = 0.3
BEVEL = 0.7
MASK = 96
FONT = "JetBrainsMono Nerd Font Mono, DejaVu Sans Mono, monospace"


def normalise(v):
    length = math.sqrt(sum(c * c for c in v)) or 1
    return tuple(c / length for c in v)


LIGHT = normalise((-0.35, -0.45, 0.82))


def logo_mask():
    """MASK x MASK booleans, true where the logo is filled."""
    svg = f'<svg xmlns="http://www.w3.org/2000/svg" width="{MASK}" height="{MASK}" viewBox="0 0 24 24"><path d="{NIXOS_PATH}"/></svg>'
    png = subprocess.run(["rsvg-convert"], input=svg.encode(), capture_output=True, check=True).stdout
    raw = subprocess.run(["magick", "png:-", "-alpha", "extract", "-depth", "8", "gray:-"],
                         input=png, capture_output=True, check=True).stdout
    return [raw[i] > 127 for i in range(MASK * MASK)]


def build_cloud(mask):
    """The extruded surface: (x, y, z, nx, ny, nz) per point."""
    unit = SIZE / MASK
    step = 0.4

    def filled(i, j):
        return 0 <= i < MASK and 0 <= j < MASK and mask[j * MASK + i]

    points = []
    for j in range(MASK):
        for i in range(MASK):
            if not filled(i, j):
                continue
            x, y = (i + 0.5 - MASK / 2) * unit, (j + 0.5 - MASK / 2) * unit
            wx = wy = 0.0
            for dj in (-1, 0, 1):
                for di in (-1, 0, 1):
                    if (di or dj) and not filled(i + di, j + dj):
                        length = math.hypot(di, dj)
                        wx += di / length
                        wy += dj / length
            rim = wx != 0 or wy != 0
            ox, oy, _ = normalise((wx, wy, 0)) if rim else (0, 0, 0)
            for side in (1, -1):
                n = normalise((ox * BEVEL, oy * BEVEL, side * (1 - BEVEL * 0.5))) if rim else (0, 0, side)
                points.append((x, y, side * HALF_DEPTH, *n))
            if rim:
                z = -HALF_DEPTH + step
                while z < HALF_DEPTH:
                    points.append((x, y, z, ox, oy, 0))
                    z += step
    return points


def render(cloud, angle):
    """One frame: ROWS strings of COLS characters."""
    chars = [" "] * (COLS * ROWS)
    depth = [-math.inf] * (COLS * ROWS)
    sin_a, cos_a = math.sin(angle), math.cos(angle)
    sin_t, cos_t = math.sin(TILT), math.cos(TILT)
    for x, y, z, nx, ny, nz in cloud:
        x1 = x * cos_a + z * sin_a
        z1 = -x * sin_a + z * cos_a
        y2 = y * cos_t - z1 * sin_t
        z2 = y * sin_t + z1 * cos_t
        near = CAMERA / (CAMERA - z2)
        col = math.floor(COLS / 2 + x1 * near)
        row = math.floor(ROWS / 2 + y2 * near / 2)
        if not (0 <= col < COLS and 0 <= row < ROWS):
            continue
        cell = col + COLS * row
        if z2 <= depth[cell]:
            continue
        depth[cell] = z2
        nx1 = nx * cos_a + nz * sin_a
        nz1 = -nx * sin_a + nz * cos_a
        ny2 = ny * cos_t - nz1 * sin_t
        nz2 = ny * sin_t + nz1 * cos_t
        lit = max(0.0, nx1 * LIGHT[0] + ny2 * LIGHT[1] + nz2 * LIGHT[2])
        chars[cell] = SHADES[min(len(SHADES) - 1, math.floor((0.12 + 0.88 * lit) * len(SHADES)))]
    return ["".join(chars[r * COLS:(r + 1) * COLS]) for r in range(ROWS)]


def frame_svg(rows, color):
    texts = "".join(
        f'<text x="{c * CELL_W + CELL_W / 2}" y="{r * CELL_H + CELL_H * 0.78:.1f}">{ch}</text>'
        for r, row in enumerate(rows) for c, ch in enumerate(row) if ch != " "
    )
    return (f'<svg xmlns="http://www.w3.org/2000/svg" width="{COLS * CELL_W}" height="{ROWS * CELL_H}">'
            f'<g fill="{color}" font-family="{FONT}" font-size="{CELL_H * 0.85:.1f}" font-weight="bold" '
            f'text-anchor="middle">{texts}</g></svg>')


def main():
    color = sys.argv[1]
    if not color.startswith("#"):
        color = Path(color).expanduser().read_text().strip()
    gif = Path(sys.argv[2]).expanduser()
    frames = int(sys.argv[3]) if len(sys.argv) > 3 else 90
    turn = float(sys.argv[4]) if len(sys.argv) > 4 else 9.0

    cloud = build_cloud(logo_mask())
    with tempfile.TemporaryDirectory() as tmp:
        pngs = []
        for i in range(frames):
            svg = Path(tmp, f"{i:03d}.svg")
            svg.write_text(frame_svg(render(cloud, 2 * math.pi * i / frames), color))
            png = svg.with_suffix(".png")
            subprocess.run(["rsvg-convert", "-o", str(png), str(svg)], check=True)
            pngs.append(str(png))
        gif.parent.mkdir(parents=True, exist_ok=True)
        out = gif.with_name(gif.name + ".tmp.gif")  # swapped in whole, so fastfetch never reads half a file
        delay = max(2, round(turn * 100 / frames))  # GIF delays are in 1/100 s
        subprocess.run(["magick", "-delay", str(delay), "-loop", "0", "-dispose", "background", *pngs, str(out)], check=True)
        out.replace(gif)


main()
