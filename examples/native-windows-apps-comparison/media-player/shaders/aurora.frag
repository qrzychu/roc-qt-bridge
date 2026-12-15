#version 440
// Three levels of the music drive a bank of light trails.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform Scene {
    mat4 qt_Matrix;
    float qt_Opacity;
    float aspect;
    float time;
    float bass;
    float middle;
    float treble;
};

float hash(vec2 p) {
    vec3 v = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
    v += dot(v, v.yzx + 33.33);
    return fract((v.x + v.y) * v.z);
}

void main() {
    vec2 uv = qt_TexCoord0;
    vec2 p = (uv - 0.5) * vec2(aspect, 1.0);
    float t = time * 0.63;
    float x = p.x;
    float drive = bass * 0.48 + middle * 0.34 + treble * 0.18;
    vec3 ink = mix(vec3(0.015, 0.94, 1.0), vec3(0.46, 0.14, 1.0), smoothstep(0.05, 0.6, uv.x));
    ink = mix(ink, vec3(1.0, 0.095, 0.44), smoothstep(0.54, 1.0, uv.x));
    vec3 color = vec3(0.012, 0.016, 0.056) + ink * (0.085 + 0.09 * drive) * exp(-8.0 * p.y * p.y);

    // Drifting sparks.
    vec2 star = (p + vec2(t * 0.026, 0.0)) * 17.0;
    float seed = hash(floor(star));
    vec2 delta = fract(star) - (0.15 + 0.7 * vec2(seed, fract(seed * 47.0)));
    color += (0.5 + ink) * pow(seed, 7.0) * exp(-110.0 * dot(delta, delta))
             * (0.48 + 0.4 * sin(seed * 54.0 + time * 2.0) + treble);

    // Mirrored columns: a decorative wave, not a spectrum.
    float u = (floor(x * 22.0) + 0.5) / 22.0;
    float amp = 0.11 + 0.065 * sin(7.0 * u - t * 3.0) + drive * 0.29;
    amp *= 0.38 + 0.62 * abs(cos(3.7 * u + 0.8 * sin(3.0 * t + u) + 0.32 * sin(13.0 * u)));
    float bars = smoothstep(0.0, 0.012, amp - abs(p.y)) * step(0.32, fract(x * 22.0)) * step(0.25, fract(abs(p.y) * 43.0));
    color += ink * bars * (0.16 + 0.31 * drive);

    // Trails that share a pulse; half of them go the other way.
    for (int i = 0; i < 12; ++i) {
        float f = float(i) / 11.0;
        float side = i < 6 ? -1.0 : 1.0;
        float phase = f * 1.45;
        float wave = sin(3.8 * x + side * (1.8 * t + phase)) * (0.153 + 0.19 * bass) * cos(x * 0.93 - t + phase);
        wave += (0.056 + middle * 0.115) * sin(6.4 * x - t * 3.0 + 3.2 * f);
        wave += (0.009 + treble * 0.042) * cos(19.0 * x + 4.0 * t + phase);
        float away = abs(p.y - wave);
        vec3 tint = mix(ink, vec3(0.95, 0.96, 1.0), 0.08 + 0.15 * f);
        color += tint * (0.13 * exp(-38.0 * away) + (0.48 + drive * 0.42) * exp(-290.0 * away));
    }
    color *= 1.0 - smoothstep(0.35, 0.64, abs(p.y)) * 0.77;
    fragColor = vec4(1.0 - exp(-color * 1.6), 1.0) * qt_Opacity;
}
