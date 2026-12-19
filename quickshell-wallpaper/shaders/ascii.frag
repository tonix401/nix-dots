#version 440
// Full-screen pass: each glyph cell reads one texel of the grid-sized source and draws the glyph
// whose ink matches its brightness, from the atlas (a row of glyphs, darkest first).
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;        // window size in px
    vec2 cell;        // glyph cell size in px
    vec2 grid;        // columns, rows
    float glyphCount;
    float time;
    float scramble;   // 1: lit cells flicker through random glyphs (rain)
    float colorMode;  // 0: palette by brightness, 1: the source's own colour
    float gain;
    vec4 background;
    vec4 dim;
    vec4 mid;
    vec4 bright;
};
layout(binding = 1) uniform sampler2D source;
layout(binding = 2) uniform sampler2D atlas;

float hash(vec2 p) {
    return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void main() {
    vec2 px = qt_TexCoord0 * size;
    vec2 c = floor(px / cell);
    vec2 local = fract(px / cell);
    vec3 src = texture(source, (c + 0.5) / grid).rgb;
    float l = clamp(dot(src, vec3(0.299, 0.587, 0.114)) * gain, 0.0, 1.0);

    float n = glyphCount;
    float idx = min(floor(l * n), n - 1.0);
    if (scramble > 0.5 && idx > 0.0)
        idx = 1.0 + floor(hash(c + floor(time * (2.0 + 6.0 * hash(c.xx)))) * (n - 1.0));
    float ink = texture(atlas, vec2((idx + local.x) / n, local.y)).a;

    vec3 col;
    if (colorMode > 0.5)
        col = src / max(max(src.r, max(src.g, src.b)), 0.001) * mix(0.35, 1.0, l);
    else
        col = l < 0.5 ? mix(dim.rgb, mid.rgb, l * 2.0) : mix(mid.rgb, bright.rgb, l * 2.0 - 1.0);
    fragColor = vec4(mix(background.rgb, col, ink), 1.0) * qt_Opacity;
}
