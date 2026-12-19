#version 440
// Metaballs: six drifting blobs that merge where their fields overlap, each in its own hue.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 grid;
    float time;
    float aspect; // cell height / width
};

void main() {
    vec2 p = (qt_TexCoord0 - 0.5) * vec2(grid.x / (grid.y * aspect), 1.0);
    float ratio = grid.x / (grid.y * aspect);
    float f = 0.0;
    vec3 col = vec3(0.0);
    for (int i = 0; i < 6; i++) {
        float fi = float(i);
        vec2 c = vec2(ratio * 0.38 * sin(time * (0.21 + fi * 0.07) + fi * 1.7), 0.36 * sin(time * (0.17 + fi * 0.05) + fi * 2.3));
        vec2 d = p - c;
        float k = 0.012 / max(dot(d, d), 1e-5);
        f += k;
        col += k * (0.5 + 0.5 * cos(6.2831853 * (fi / 6.0 + vec3(0.0, 0.33, 0.67))));
    }
    vec3 hue = col / f;
    float b = max(smoothstep(0.9, 1.4, f), clamp(f * 0.22, 0.0, 0.3));
    fragColor = vec4(hue / max(hue.r, max(hue.g, hue.b)) * b, 1.0);
}
