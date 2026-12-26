#[versions]
single = "#define SINGLE";
multi = "";

#[compute]
#version 450
#VERSION_DEFINES
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
// height m, -dh/dx, -dh/dz, compaction
#ifdef SINGLE
layout(rgba16f, set = 0, binding = 0) uniform restrict image2D img;
#define COORD ivec2
#else
layout(rgba16f, set = 0, binding = 0) uniform restrict image2DArray img;
#define COORD ivec3
#endif
layout(push_constant, std430) uniform PC {
	vec4 a;   // centre.xz, radius, depth
	vec4 b;   // dir.xz, rim, seed
	ivec4 c;  // first texel (world, unwrapped), size
	ivec4 d;  // mode, layer, map size, unused
	vec4 e;   // texel m, decay factor
} pc;

int wrapi(int v, int n) { v %= n; return v < 0 ? v + n : v; }
COORD at(ivec2 q) {
	q = ivec2(wrapi(q.x, pc.d.z), wrapi(q.y, pc.d.z));
#ifdef SINGLE
	return q;
#else
	return ivec3(q, pc.d.y);
#endif
}
float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

void main() {
	ivec2 g = ivec2(gl_GlobalInvocationID.xy);
	if (any(greaterThanEqual(g, pc.c.zw))) return;
	ivec2 q = pc.c.xy + g;
	COORD id = at(q);
	if (pc.d.x == 2) { imageStore(img, id, vec4(0.0)); return; }
	vec4 v = imageLoad(img, id);
	if (pc.d.x == 3) {
		v.rgb *= pc.e.y; v.a *= pc.e.y;
		if (abs(v.r) < 0.0006 && v.a < 0.02) v = vec4(0.0);
		imageStore(img, id, v); return;
	}
	if (pc.d.x == 1) {
		float k = 0.5 / pc.e.x;
		v.y = (imageLoad(img, at(q - ivec2(1, 0))).r - imageLoad(img, at(q + ivec2(1, 0))).r) * k;
		v.z = (imageLoad(img, at(q - ivec2(0, 1))).r - imageLoad(img, at(q + ivec2(0, 1))).r) * k;
		imageStore(img, id, v); return;
	}
	vec2 p = (vec2(q) + 0.5) * pc.e.x, o = p - pc.a.xy;
	float r = pc.a.z, depth = pc.a.w, sd, tread = 0.0;
	float n = noise(p * 38.0 + pc.b.w) * 0.6 + noise(p * 90.0) * 0.4;
	if (dot(pc.b.xy, pc.b.xy) > 0.25) {
		// boot: sole + heel, toes dig in
		vec2 l = vec2(dot(o, pc.b.xy), dot(o, vec2(-pc.b.y, pc.b.x))) / r;
		float sole = length((l - vec2(0.30, 0.0)) / vec2(0.70, 0.43));
		float heel = length((l - vec2(-0.62, 0.0)) / vec2(0.38, 0.35));
		float waist = length((l - vec2(-0.25, 0.0)) / vec2(0.45, 0.27));
		sd = min(min(sole, heel), waist);
		tread = 0.13 * smoothstep(0.2, 0.8, sin(l.x * 24.0) * 0.5 + 0.5) * step(pc.e.x, 0.022);
		depth *= 1.0 + l.x * 0.16;
		n *= 0.5;
	} else {
		sd = length(o) / r;
	}
	sd += (n - 0.45) * 0.34;
	float bowl = 1.0 - smoothstep(0.55, 1.12, sd);
	float h = -depth * (bowl * (1.0 - tread) - 0.10 * n * bowl);
	float rim = smoothstep(1.75, 1.15, sd) * smoothstep(0.85, 1.12, sd) * pc.b.z * depth * (0.4 + n);
	if (bowl > 0.0) v.r = min(v.r, h);
	v.r += max(rim - max(v.r, 0.0), 0.0) * smoothstep(-0.03, 0.0, v.r);  // piled-up edge, never fills another print
	v.a = max(v.a, bowl);
	imageStore(img, id, v);
}
