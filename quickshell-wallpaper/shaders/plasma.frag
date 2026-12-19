#version 440
// Classic sine plasma over the glyph grid, coloured with a cosine palette (used in source-colour mode).
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 grid;
    float time;
    float aspect; // cell height / width, so shapes aren't squashed
};

void main() {
    vec2 p = floor(qt_TexCoord0 * grid) * vec2(1.0, aspect) / grid.x * 26.0;
    float t = time * 0.35;
    float v = sin(p.x + t) + sin((p.y + t) * 0.8) + sin((p.x + p.y + t) * 0.6);
    vec2 q = p + vec2(sin(t * 0.7), cos(t * 0.5)) * 3.0;
    v += sin(length(q) * 1.3 - t * 1.5);
    float b = pow(0.5 + 0.5 * sin(v * 1.6), 1.4);
    vec3 col = 0.5 + 0.5 * cos(6.2831 * (vec3(0.0, 0.33, 0.67) + v * 0.15 + t * 0.1));
    fragColor = vec4(col * b, 1.0);
}
