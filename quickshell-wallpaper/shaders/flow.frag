#version 440
// Drifting value-noise fbm, domain-warped, for slow smoke-like motion.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 grid;
    float time;
    float aspect;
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
    for (int i = 0; i < 4; i++) {
        v += a * noise(p);
        p = p * 2.03 + 17.0;
        a *= 0.5;
    }
    return v;
}

void main() {
    vec2 p = floor(qt_TexCoord0 * grid) * vec2(1.0, aspect) / grid.x * 16.0;
    float t = time * 0.08;
    vec2 w = vec2(fbm(p + t), fbm(p + vec2(5.2, 1.3) - t));
    float v = fbm(p + 3.0 * w + vec2(t * 2.0, 0.0));
    float b = smoothstep(0.3, 0.75, v);
    vec3 col = mix(vec3(0.2, 0.4, 1.0), vec3(1.0, 0.5, 0.8), w.x) * b;
    fragColor = vec4(col, 1.0);
}
