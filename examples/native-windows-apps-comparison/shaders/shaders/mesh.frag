#version 440
#extension GL_GOOGLE_include_directive : enable
#include "studio.glsl"

void main() {
    float t = time * speed * 0.32;
    vec2 p = metric(qt_TexCoord0);
    vec2 a = p - vec2(cos(t) * 0.35 * aspect, sin(t) * 0.28);
    vec2 b = p - vec2(sin(t * 0.7) * 0.38 * aspect, cos(t) * 0.32);
    vec3 ground = mix(vec3(0.95, 0.96, 1.0), vec3(0.06, 0.07, 0.11), dark);
    vec3 color = mix(ground, palette(0.0), 0.55 * exp(-dot(a, a) * 3.0));
    show(mix(color, palette(0.19), (0.4 + 0.25 * gloss) * exp(-dot(b, b) * 3.0)));
}
