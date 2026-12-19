#version 440
// Spinning donut (after Andy Sloane's donut.c): a raymarched torus turning on two axes, lit from above.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 grid;
    float time;
    float aspect; // cell height / width
};

mat3 rotation(float a, float b) {
    float ca = cos(a), sa = sin(a), cb = cos(b), sb = sin(b);
    mat3 rx = mat3(1.0, 0.0, 0.0, 0.0, ca, sa, 0.0, -sa, ca);
    mat3 rz = mat3(cb, sb, 0.0, -sb, cb, 0.0, 0.0, 0.0, 1.0);
    return rz * rx;
}

float torus(vec3 q) {
    return length(vec2(length(q.xz) - 1.0, q.y)) - 0.45;
}

void main() {
    vec2 p = (qt_TexCoord0 - 0.5) * vec2(grid.x / (grid.y * aspect), 1.0);
    mat3 rot = rotation(time * 0.9, time * 0.45);
    vec3 ro = vec3(0.0, 0.0, -4.2);
    vec3 rd = normalize(vec3(p.x, -p.y, 0.95));
    float t = 0.0;
    float hit = 0.0;
    for (int i = 0; i < 64; i++) {
        float d = torus(rot * (ro + rd * t));
        if (d < 0.002) {
            hit = 1.0;
            break;
        }
        t += d;
        if (t > 9.0)
            break;
    }
    vec3 q = rot * (ro + rd * t);
    vec2 e = vec2(0.002, 0.0);
    vec3 n = normalize(vec3(torus(q + e.xyy) - torus(q - e.xyy), torus(q + e.yxy) - torus(q - e.yxy), torus(q + e.yyx) - torus(q - e.yyx)));
    vec3 light = normalize(rot * vec3(-0.4, 0.8, -0.6)); // the light is in view space; q and n are in the torus's frame
    float b = hit * (0.12 + 0.88 * max(dot(n, light), 0.0));
    fragColor = vec4(vec3(1.0, 0.92, 0.8) * b, 1.0);
}
