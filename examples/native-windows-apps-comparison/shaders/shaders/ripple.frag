#version 440
#extension GL_GOOGLE_include_directive : enable
#include "studio.glsl"

void main() {
    vec2 uv = qt_TexCoord0;
    float d = length(metric(uv) - metric(mouse));
    float t = time * speed;
    float phase = d * (58.0 + pressed * 28.0) - t * 6.0;
    float wave = 0.5 + 0.5 * cos(phase + sin(8.0 * uv.x + t));
    float crest = pow(wave, 5.0 + gloss * 35.0);
    vec3 water = palette(0.15 * d + wave * 0.08) * (0.12 + wave * 0.48);
    show(water + (0.45 + 0.45 * pressed) * crest * exp(-d));
}
