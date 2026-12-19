#version 440
// Rising flames: fbm noise scrolled upward and fading with height, black -> red -> yellow -> white.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 grid;
    float time;
    float aspect; // cell height / width
};

float hash(vec2 p) {
    return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

float fbm(vec2 p) {
    float v = 0.0, a = 0.5;
    for (int i = 0; i < 5; i++) {
        v += a * noise(p);
        p = p * 2.03 + 17.0;
        a *= 0.5;
    }
    return v;
}

void main() {
    float h = 1.0 - qt_TexCoord0.y; // 0 at the bottom
    vec2 p = vec2(qt_TexCoord0.x * grid.x / (grid.y * aspect) * 5.0, h * 3.0 - time * 1.4);
    float n = fbm(p + vec2(fbm(p * 0.6 + time * 0.2) * 1.5, 0.0));
    float heat = clamp(n * 1.9 - h * 1.5 - 0.15, 0.0, 1.0);
    vec3 col = clamp(vec3(heat * 1.8, heat * heat * 1.6, pow(heat, 4.0) * 1.2), 0.0, 1.0);
    fragColor = vec4(col, 1.0);
}
