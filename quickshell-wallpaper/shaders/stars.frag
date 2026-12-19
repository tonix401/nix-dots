#version 440
// Starfield: four depth layers of hashed stars rushing toward the viewer.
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

void main() {
    vec2 p = (qt_TexCoord0 - 0.5) * vec2(grid.x / (grid.y * aspect), 1.0);
    float b = 0.0;
    for (int i = 0; i < 4; i++) {
        float z = fract(float(i) * 0.25 - time * 0.07); // 1 far, 0 passing the camera
        vec2 q = p / max(z, 0.02) * 5.0 + float(i) * 17.3;
        vec2 id = floor(q);
        vec2 star = vec2(hash(id), hash(id + 3.1)) * 0.7 + 0.15;
        float d = length(fract(q) - star);
        float size = mix(0.22, 0.06, z); // nearer stars are bigger
        b += step(0.5, hash(id + 7.7)) * smoothstep(size, size * 0.3, d) * pow(1.0 - z, 0.7) * smoothstep(0.0, 0.08, z) * 2.2;
    }
    fragColor = vec4(vec3(0.8, 0.9, 1.0) * min(b, 1.0), 1.0);
}
