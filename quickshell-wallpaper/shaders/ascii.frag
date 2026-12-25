#version 440
// Full-screen pass: draws each glyph cell from the source in one of four styles.
//   0 ramp:    the glyph whose ink matches the cell's brightness (atlas, darkest first)
//   1 edges:   ramp, but cells on a strong edge draw | / - \ along it (Sobel on the cells)
//   2 braille: 2x4 dots per cell, one per detail texel, ordered-dithered
//   3 blocks:  half blocks: the top and bottom half of each cell in their own colour
//   4 raw:     no text, the source itself, smoothly scaled (raw videos play in mpvpaper instead)
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;        // window size in px
    vec2 cell;        // glyph cell size in px
    vec2 grid;        // columns, rows
    float rampCount;  // ramp glyphs in the atlas; the four edge glyphs | / - \ follow them
    float time;
    float scramble;   // 1: lit cells flicker through random glyphs (rain)
    float colorMode;  // 0: palette by brightness, 1: the source's own colour
    float gain;
    float style;
    vec4 background;
    vec4 dim;
    vec4 mid;
    vec4 bright;
};
layout(binding = 1) uniform sampler2D cells;  // one texel per cell: its average
layout(binding = 2) uniform sampler2D detail; // 2x4 texels per cell
layout(binding = 3) uniform sampler2D atlas;

float hash(vec2 p) {
    return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float luma(vec3 c) {
    return clamp(dot(c, vec3(0.299, 0.587, 0.114)) * gain, 0.0, 1.0);
}

vec3 cellAt(vec2 c) {
    return texture(cells, (c + 0.5) / grid).rgb;
}

vec3 detailAt(vec2 t) {
    return texture(detail, (t + 0.5) / (grid * vec2(2.0, 4.0))).rgb;
}

// Glyph colour for brightness l: the palette ramp, or the source's hue kept readable when dark.
vec3 tint(vec3 src, float l) {
    if (colorMode > 0.5)
        return src / max(max(src.r, max(src.g, src.b)), 0.001) * mix(0.35, 1.0, l);
    return l < 0.5 ? mix(dim.rgb, mid.rgb, l * 2.0) : mix(mid.rgb, bright.rgb, l * 2.0 - 1.0);
}

// Solid fill (blocks): the source as is, or the palette fading into the background at black.
vec3 fill(vec3 src, float l) {
    if (colorMode > 0.5)
        return clamp(src * gain, 0.0, 1.0);
    return mix(background.rgb, tint(src, l), smoothstep(0.0, 0.3, l));
}

float glyph(float idx, vec2 local) {
    return texture(atlas, vec2((idx + local.x) / (rampCount + 4.0), local.y)).a;
}

// Rank 0..7 of a dot in a 2x4 ordered-dither matrix, so mid tones light some of a cell's dots.
float bayer(vec2 d) {
    if (d.y < 0.5)
        return d.x < 0.5 ? 0.0 : 4.0;
    if (d.y < 1.5)
        return d.x < 0.5 ? 6.0 : 2.0;
    if (d.y < 2.5)
        return d.x < 0.5 ? 1.0 : 5.0;
    return d.x < 0.5 ? 7.0 : 3.0;
}

void main() {
    vec2 px = qt_TexCoord0 * size;
    vec2 c = floor(px / cell);
    vec2 local = fract(px / cell);
    vec3 col;

    if (style > 3.5) {
        vec2 t = px / cell * vec2(2.0, 4.0) - 0.5; // in detail texels
        vec2 i = floor(t), f = fract(t);
        vec3 s = mix(mix(detailAt(i), detailAt(i + vec2(1.0, 0.0)), f.x), mix(detailAt(i + vec2(0.0, 1.0)), detailAt(i + vec2(1.0, 1.0)), f.x), f.y);
        col = fill(s, luma(s));
    } else if (style > 2.5) {
        float lower = step(0.5, local.y);
        vec2 t = c * vec2(2.0, 4.0) + vec2(0.0, lower * 2.0);
        vec3 s = (detailAt(t) + detailAt(t + vec2(1.0, 0.0)) + detailAt(t + vec2(0.0, 1.0)) + detailAt(t + vec2(1.0, 1.0))) * 0.25;
        col = fill(s, luma(s));
    } else if (style > 1.5) {
        vec2 d = floor(local * vec2(2.0, 4.0));
        vec3 s = detailAt(c * vec2(2.0, 4.0) + d);
        float l = luma(s);
        float r = length((local - (d + 0.5) / vec2(2.0, 4.0)) * cell); // px from the dot's centre
        float rad = max(1.2, min(cell.x / 2.0, cell.y / 4.0) * 0.36); // under ~1 px small cells lost their dots
        float ink = step((bayer(d) + 0.5) / 8.0, l) * (1.0 - smoothstep(rad - 0.7, rad + 0.7, r));
        col = mix(background.rgb, tint(s, max(l, 0.5)), ink);
    } else {
        vec3 s = cellAt(c);
        float l = luma(s);
        float idx = min(floor(l * rampCount), rampCount - 1.0);
        if (scramble > 0.5 && idx > 0.0)
            idx = 1.0 + floor(hash(c + floor(time * (2.0 + 6.0 * hash(c.xx)))) * (rampCount - 1.0));
        if (style > 0.5) {
            float tl = luma(cellAt(c + vec2(-1.0, -1.0))), tc = luma(cellAt(c + vec2(0.0, -1.0))), tr = luma(cellAt(c + vec2(1.0, -1.0)));
            float ml = luma(cellAt(c + vec2(-1.0, 0.0))), mr = luma(cellAt(c + vec2(1.0, 0.0)));
            float bl = luma(cellAt(c + vec2(-1.0, 1.0))), bc = luma(cellAt(c + vec2(0.0, 1.0))), br = luma(cellAt(c + vec2(1.0, 1.0)));
            float gx = (tr + 2.0 * mr + br) - (tl + 2.0 * ml + bl);
            float gy = (bl + 2.0 * bc + br) - (tl + 2.0 * tc + tr);
            if (length(vec2(gx, gy)) > 0.6) {
                // the edge runs across the gradient: a left-right change is a vertical edge (y points down)
                float a = mod(atan(gy, gx), 3.14159265) / 3.14159265;
                idx = rampCount + (a < 0.125 || a >= 0.875 ? 0.0 : a < 0.375 ? 1.0 : a < 0.625 ? 2.0 : 3.0);
                l = max(l, 0.6);
            }
        }
        col = mix(background.rgb, tint(s, l), glyph(idx, local));
    }
    fragColor = vec4(col, 1.0) * qt_Opacity;
}
