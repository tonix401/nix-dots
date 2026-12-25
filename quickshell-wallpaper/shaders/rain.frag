#version 440
// Falling streams, one texel per glyph cell: bright head, fading tail, two layers of drops.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 grid;
    float time;
    float cellPx; // glyph cell height in px: speeds and lengths are tuned for 20 (the 15 px font)
};

float hash(float n) {
    return fract(sin(n) * 43758.5453);
}

float drop(vec2 c, float seed) {
    float k = 20.0 / max(cellPx, 1.0); // so the same on screen at every cell size
    float speed = (3.0 + hash(c.x + seed) * 9.0) * k; // cells per second
    float len = (6.0 + hash(c.x + seed + 7.0) * 26.0) * k;
    float period = grid.y + len + hash(c.x + seed + 3.0) * grid.y * 1.5;
    float head = mod(time * speed + hash(c.x + seed + 11.0) * period, period);
    float d = head - c.y; // cells behind the head
    if (d < 0.0 || d >= len)
        return 0.0;
    return d < 1.0 ? 1.0 : 0.75 * pow(1.0 - d / len, 1.6);
}

void main() {
    vec2 c = floor(qt_TexCoord0 * grid);
    float b = max(drop(c, 0.0), drop(c, 57.0) * 0.6);
    fragColor = vec4(vec3(b), 1.0);
}
