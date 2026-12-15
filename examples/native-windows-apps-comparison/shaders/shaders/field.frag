#version 440
#extension GL_GOOGLE_include_directive : enable
#include "studio.glsl"

void main() {
    vec2 uv = qt_TexCoord0;
    vec2 p = metric(uv);
    float t = time * speed;
    vec2 cursor = p - metric(mouse);
    float field = (0.018 + pressed * 0.044) / (0.001 + dot(cursor, cursor));
    for (int i = 0; i < 7; i++) {
        float n = float(i);
        vec2 q = p - vec2(0.36 * aspect * cos(t * 0.62 + n * 2.4), 0.32 * sin(t * (0.7 + 0.05 * n) + n));
        field += 0.012 / (0.001 + dot(q, q));
    }
    float rim = exp(-abs(field - 1.0) * (12.0 + 30.0 * gloss));
    vec3 light = palette(0.2 * uv.x + 0.06 * field) * (0.14 * field + 0.35 * smoothstep(0.97, 1.02, field));
    show(0.025 + light + rim * 0.7);
}
