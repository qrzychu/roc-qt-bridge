// Shared by the four studies. ShaderEffect sets each uniform from its property of the same name.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform Scene {
    mat4 qt_Matrix;
    float qt_Opacity;
    float aspect;
    float dark;
    float time;
    vec2 mouse;
    float pressed;
    float speed;
    float gloss;
    float hue;
};

vec3 palette(float phase) {
    return 0.55 + 0.44 * cos(6.2831853 * (hue + phase + vec3(0.0, 0.32, 0.63)));
}

// Distances are the same in both directions, with 0 in the middle.
vec2 metric(vec2 uv) {
    return (uv - 0.5) * vec2(aspect, 1.0);
}

void show(vec3 color) {
    fragColor = vec4(clamp(color, 0.0, 1.0), 1.0) * qt_Opacity;
}
