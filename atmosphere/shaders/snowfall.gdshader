shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, skip_vertex_transform;
// One MultiMesh, no per-frame CPU work. Every flake lives in a world-anchored box that repeats around
// whichever camera is being drawn, so it serves the headset, couch views and debug cameras alike.
#include "res://atmosphere/shaders/lamps.gdshaderinc"
uniform sampler2D flake_tex : filter_linear_mipmap, repeat_disable, hint_default_white;
uniform vec3 drift = vec3(0.0);         // accumulated wind + fall, m
uniform vec3 velocity = vec3(0.0, -1.2, 0.0);
uniform vec3 color = vec3(1.0);
uniform float size = 1.0;
uniform float alpha = 0.9;
uniform float shutter = 0.012;
uniform float t = 0.0;
varying float a;
varying vec3 lit;

vec3 hash3(uint n) {
	n = (n << 13U) ^ n; n = n * (n * n * 15731U + 789221U) + 1376312589U;
	uvec3 k = n * uvec3(n, n * 16807U, n * 48271U);
	return vec3(k & uvec3(0x7fffffffU)) / float(0x7fffffff);
}

void vertex() {
	uint id = uint(INSTANCE_ID);
	vec3 h = hash3(id), h2 = hash3(id + 91813U);
	uint lay = id % 8U;                                   // 5 near, 2 middle, 1 far
	float box = lay < 5U ? 9.0 : (lay < 7U ? 22.0 : 52.0);
	float sz = (lay < 5U ? 0.0055 : (lay < 7U ? 0.0085 : 0.021)) * mix(0.6, 1.35, h2.x) * size;
	float k = mix(0.75, 1.25, h2.y);
	vec3 cam = INV_VIEW_MATRIX[3].xyz;
	vec3 flutter = vec3(sin(t * (1.1 + h2.x) + h.x * TAU), 0.0, cos(t * (0.9 + h2.z) + h.y * TAU)) * 0.16;
	vec3 pos = h * box * 7.0 + drift * k + flutter;
	pos = mod(pos - cam + box * 0.5, box) - box * 0.5;    // relative to the head
	float d = length(pos);
	vec3 f = pos / max(d, 1e-3);
	vec3 vel = velocity * k;
	vec3 across = normalize(cross(vel + vec3(1e-3, -1e-2, 0.0), f) + vec3(1e-5));
	vec3 along = cross(f, across);
	float px = 2.0 * d / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
	float s = max(sz, px * 0.95);
	a = alpha * min(sz * sz / (s * s) * 1.4, 1.0);
	float vis = length(vel - f * dot(vel, f)) * shutter * 0.5;
	a *= s / (s + vis * 0.75);
	a *= smoothstep(0.35, 1.1, d) * (1.0 - smoothstep(0.38, 0.5, d / box));
	vec2 q = VERTEX.xy * 2.0;
	vec3 world = pos + across * q.x * s + along * q.y * (s + vis);
	if (a < 0.01) world = pos;
	world += cam;
	vec4 lm = lamp_sample(world.xz);
	lit = color + lamp_color * lm.a * 1.6;
	UV = vec2((UV.x + float(id % 4U)) * 0.25, UV.y);
	VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	ALBEDO = lit;
	ALPHA = texture(flake_tex, UV).r * a;
}
