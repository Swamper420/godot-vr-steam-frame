#[versions]
copy = "#define COPY";
sharpen = "";

#[vertex]
#version 450
void main() { gl_Position = vec4(vec2((gl_VertexIndex << 1) & 2, gl_VertexIndex & 2) * 2.0 - 1.0, 0.0, 1.0); }

#[fragment]
#version 450
#VERSION_DEFINES
layout(set = 0, binding = 0) uniform sampler2D src;
layout(push_constant, std430) uniform PC { vec4 p; } pc; // sharpness 0..1
layout(location = 0) out vec4 col;
void main() {
	ivec2 q = ivec2(gl_FragCoord.xy);
	vec4 e = texelFetch(src, q, 0);
#ifdef COPY
	col = e;
#else
	// AMD FidelityFX RCAS (the sharpening half of FSR 1), before the bilinear upscale
	ivec2 m = textureSize(src, 0) - 1;
	vec3 b = texelFetch(src, max(q - ivec2(0, 1), ivec2(0)), 0).rgb, d = texelFetch(src, max(q - ivec2(1, 0), ivec2(0)), 0).rgb;
	vec3 f = texelFetch(src, min(q + ivec2(1, 0), m), 0).rgb, h = texelFetch(src, min(q + ivec2(0, 1), m), 0).rgb;
	vec3 mn = min(min(b, d), min(f, h)), mx = max(max(b, d), max(f, h));
	vec3 hit_min = mn / (4.0 * mx + 1e-4), hit_max = (1.0 - mx) / min(4.0 * mn - 4.0, -1e-3);
	vec3 l = max(-hit_min, hit_max);
	float lobe = max(-0.1875, min(max(l.r, max(l.g, l.b)), 0.0)) * pc.p.x;
	col = vec4(max((lobe * (b + d + f + h) + e.rgb) / (4.0 * lobe + 1.0), 0.0), e.a);
#endif
}
