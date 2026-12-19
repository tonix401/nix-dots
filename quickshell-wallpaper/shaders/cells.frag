#version 440
// Middle pass: averages each cell's 2x4 detail texels into one, for the ramp and edge styles.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 grid;
};
layout(binding = 1) uniform sampler2D detail;

void main() {
    vec2 c = floor(qt_TexCoord0 * grid);
    vec2 res = grid * vec2(2.0, 4.0);
    vec3 s = vec3(0.0);
    for (int y = 0; y < 4; y++)
        for (int x = 0; x < 2; x++)
            s += texture(detail, (c * vec2(2.0, 4.0) + vec2(float(x), float(y)) + 0.5) / res).rgb;
    fragColor = vec4(s / 8.0, 1.0);
}
