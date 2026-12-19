#version 440
// Tunnel: flying down a checkered tube that wobbles, darker toward the far end.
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
    p += 0.07 * vec2(sin(time * 0.5), cos(time * 0.37));
    float r = length(p);
    float u = 0.25 / max(r, 0.001) + time * 0.7; // depth along the tube
    float v = atan(p.y, p.x) / 6.2831853 * 10.0; // around it
    float check = smoothstep(-0.25, 0.25, sin(u * 6.2831853) * sin(v * 6.2831853));
    float b = mix(0.25, 1.0, check) * clamp(r * 2.6, 0.0, 1.0);
    vec3 hue = 0.5 + 0.5 * cos(6.2831853 * (u * 0.08 + vec3(0.0, 0.33, 0.67)));
    fragColor = vec4(hue / max(hue.r, max(hue.g, hue.b)) * b, 1.0);
}
