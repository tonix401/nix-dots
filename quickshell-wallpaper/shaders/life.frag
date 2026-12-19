#version 440
// Conway's Game of Life on the detail grid, one generation per frame. It reads its own last frame
// (prev, a recursive ShaderEffectSource): g = alive, r/b = a fading trail. seed fills it at random;
// rare random births keep it from dying out.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 grid;
    float time;
    float aspect; // cell height / width
    float seed;
};
layout(binding = 1) uniform sampler2D prev;

float hash(vec2 p) {
    return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void main() {
    vec2 res = grid * vec2(2.0, 4.0);
    vec2 t = floor(qt_TexCoord0 * res);
    if (seed > 0.5) {
        float alive = step(0.72, hash(t + fract(time) * 91.0));
        fragColor = vec4(alive, alive, alive, 1.0);
        return;
    }
    float n = 0.0;
    for (int y = -1; y <= 1; y++)
        for (int x = -1; x <= 1; x++)
            if (x != 0 || y != 0)
                n += step(0.5, texture(prev, fract((t + vec2(float(x), float(y)) + 0.5) / res)).g); // wraps around
    vec3 self = texture(prev, (t + 0.5) / res).rgb;
    bool alive = self.g > 0.5;
    bool next = alive ? abs(n - 2.5) < 1.0 : abs(n - 3.0) < 0.5;
    if (!next && hash(t + floor(time * 13.0)) > 0.9995)
        next = true;
    float trail = next ? 1.0 : self.r * 0.8;
    fragColor = vec4(trail, next ? 1.0 : 0.0, trail, 1.0);
}
