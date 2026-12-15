#version 440
#extension GL_GOOGLE_include_directive : enable
#include "studio.glsl"

float distanceToSurface(vec3 p) {
    float a = time * speed;
    float c = cos(a), s = sin(a);
    p.yz = vec2(p.y * c + p.z * s, p.z * c - p.y * s);
    float torus = length(vec2(length(p.xy) - 0.26, p.z)) - 0.1;
    return mix(torus, length(p) - 0.32, 0.5 + 0.5 * sin(a * 0.8));
}

void main() {
    vec2 uv = qt_TexCoord0;
    vec3 ray = normalize(vec3(metric(uv), 1.25));
    vec3 p = vec3(0.0, 0.0, -1.35);
    for (int i = 0; i < 80; i++) {
        float d = distanceToSurface(p);
        if (d < 0.0006) {
            vec2 e = vec2(0.001, 0.0);
            vec3 n = normalize(vec3(distanceToSurface(p + e.xyy), distanceToSurface(p + e.yxy),
                                    distanceToSurface(p + e.yyx)) - d);
            vec3 l = normalize(vec3(-0.5, -0.7, -0.5));
            float spec = pow(clamp(dot(reflect(ray, n), l), 0.0, 1.0), 5.0 + 110.0 * gloss);
            vec3 lit = palette(n.y * 0.14) * (0.2 + 0.8 * clamp(dot(n, l), 0.0, 1.0)) + spec;
            show(lit + pow(1.0 - clamp(dot(-ray, n), 0.0, 1.0), 3.0) * 0.32);
            return;
        }
        p += d * ray;
        if (p.z > 1.0)
            break;
    }
    show(0.025 + palette(0.4) * 0.16 * (1.0 - uv.y));
}
