#!/usr/bin/env bash
# Compile the fragment shaders to .qsb (Qt 6 ShaderEffect only loads precompiled shaders).
# Run after editing a .frag; the .qsb files are committed.
set -euo pipefail
cd "$(dirname "$0")"
nix shell nixpkgs#qt6.qtshadertools -c sh -c 'for f in *.frag; do qsb --glsl "100 es,120,150" --hlsl 50 --msl 12 -o "$f.qsb" "$f"; done'
