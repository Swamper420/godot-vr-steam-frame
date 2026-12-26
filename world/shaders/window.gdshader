shader_type spatial;
render_mode world_vertex_coords, cull_back, depth_draw_opaque;
// Glass with a parallax room behind it. Rooms are CC0 interior panoramas projected onto the walls of a box.
// UV: metres from the lower left corner. CUSTOM0: width, height, seed, kind (0 home, 1 shop, 2 far away).
// COLOR: rgb light tint, a brightness (0 = nobody home).
#include "res://world/shaders/light_volume.gdshaderinc"
uniform sampler2DArray rooms : source_color, filter_linear_mipmap, repeat_enable;
uniform bool interiors = true;
varying flat vec4 cfg;
varying vec3 wpos;
varying vec3 wnrm;

float h1(float n) { return fract(sin(n * 91.345 + 3.1) * 47453.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p), f = fract(p); f = f * f * (3.0 - 2.0 * f);
	vec4 h = fract(sin(vec4(0.0, 1.0, 157.0, 158.0) + dot(i, vec2(1.0, 157.0))) * 43758.5453);
	return mix(mix(h.x, h.y, f.x), mix(h.z, h.w, f.x), f.y);
}

void vertex() { cfg = CUSTOM0; wpos = VERTEX; wnrm = NORMAL; }

void fragment() {
	vec3 N = normalize(wnrm);
	vec3 R = normalize(cross(vec3(0.0, 1.0, 0.0), N));
	vec2 p = UV, sz = cfg.xy;
	float seed = cfg.z, shop = step(0.5, cfg.w) * step(cfg.w, 1.5), far = step(1.5, cfg.w);
	float px = max(fwidth(p.x), fwidth(p.y));
	vec3 ray = -normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	vec3 d = vec3(dot(ray, R), ray.y, max(-dot(ray, N), 0.02));
	vec3 room;
	float lod = log2(max(px / 0.035, 1.0));
	float layer = shop > 0.5 ? 10.0 + floor(h1(seed) * 5.99) : floor(h1(seed) * 9.99);
	float mir = h1(seed + 4.0) < 0.5 ? -1.0 : 1.0;
	vec3 o = vec3(p.x - sz.x * 0.5, p.y + mix(0.85, 0.45, shop), 0.0);
	if (interiors && far < 0.5) {
		vec3 dim = mix(vec3(max(sz.x + 1.6, 3.4), max(2.75, sz.y + 1.0), 3.2 + 1.4 * h1(seed + 1.0)), vec3(sz.x + 0.8, sz.y + 0.9, 5.5), shop);
		float ox = (h1(seed + 2.0) - 0.5) * (dim.x - sz.x) * 0.7;
		vec3 lo = vec3(ox - dim.x * 0.5, 0.0, 0.0), hi = vec3(ox + dim.x * 0.5, dim.y, dim.z);
		vec3 t3 = (mix(lo, hi, step(0.0, d)) - o) / (d + sign(d) * 1e-5 + 1e-7);
		float t = min(t3.x, min(t3.y, t3.z));
		vec3 q = o + d * t - vec3(ox, dim.y * 0.46, dim.z * 0.28);
		q /= vec3(dim.x * 0.5, dim.y * 0.5, dim.z * 0.72);
		q *= vec3(1.35, 0.75, 1.35);
		vec2 e = vec2(atan(q.x * mir, q.z) / TAU + 0.5, acos(clamp(normalize(q).y, -1.0, 1.0)) / PI);
		room = textureLod(rooms, vec3(e, layer), lod).rgb;
		room *= mix(1.0, 0.72, t3.z > t ? 0.6 : 0.0);
	} else {
		room = textureLod(rooms, vec3(0.5, 0.5, layer), 5.0).rgb * (0.75 + 0.35 * p.y / sz.y);
	}
	// curtains, sheers and blinds hang just behind the glass
	float kind = h1(seed + 7.0);
	vec2 cp = o.xy + d.xy / d.z * 0.10; cp.x += sz.x * 0.5; cp.y -= mix(0.85, 0.45, shop);
	vec2 cu = cp / sz;
	float fold = 0.5 + 0.5 * sin(cp.x * 46.0 + sin(cp.y * 1.5 + seed) * 0.9);
	vec3 cloth = mix(vec3(0.95, 0.88, 0.75), h1(seed + 8.0) < 0.5 ? vec3(0.75, 0.32, 0.22) : vec3(0.5, 0.58, 0.45), h1(seed + 9.0) * 0.8);
	float cur = 0.0, thick = 0.85;
	if (shop < 0.5) {
		float open = 0.16 + 0.22 * h1(seed + 10.0);
		float pinch = 1.0 - 0.45 * exp(-pow((cu.y - 0.38) * 3.6, 2.0));
		if (kind < 0.46) cur = smoothstep(0.0, 0.03, open * pinch - min(cu.x, 1.0 - cu.x));
		else if (kind < 0.64) { cur = 0.62 + 0.3 * fold; cloth = vec3(1.0, 0.95, 0.86); thick = 0.55; }
		else if (kind < 0.78) { cur = smoothstep(0.0, 0.02, cu.y - 0.35 - 0.5 * h1(seed + 11.0)); fold = 0.75; cloth = vec3(0.95, 0.86, 0.68); }
	}
	float av = 0.42;
	vec3 lit = room * 1.25;
	lit = mix(lit, cloth * av * (0.55 + 0.6 * fold) * mix(0.8, 1.15, cu.y), cur * thick);
	float on = COLOR.a;
	float nl = night_level();
	vec3 inside = lit * COLOR.rgb * (on * min(nl * 0.55, 1.0) * 2.1 + 0.05 * step(0.01, nl) + (1.0 - min(nl, 1.0)) * 0.10);

	// painted frame, also at distances where the modelled bars are gone
	float bars;
	vec2 aa = vec2(px);
	if (shop > 0.5) {
		float n = max(floor(sz.x / 1.25 + 0.5), 1.0), cell = sz.x / n;
		float x = abs(fract(p.x / cell + 0.5) - 0.5) * cell;
		bars = max(1.0 - smoothstep(0.028, 0.028 + px, x), max(1.0 - smoothstep(0.05, 0.05 + px, p.y), smoothstep(sz.y - 0.05 - px, sz.y - 0.05, p.y)));
		bars = max(bars, 1.0 - smoothstep(0.022, 0.022 + px, abs(p.y - sz.y * 0.80)));
	} else {
		vec2 b = min(p, sz - p);
		bars = 1.0 - smoothstep(0.055, 0.055 + px, min(b.x, b.y));
		bars = max(bars, 1.0 - smoothstep(0.035, 0.035 + px, abs(p.x - sz.x * 0.5)));
		if (sz.y > 1.3) bars = max(bars, 1.0 - smoothstep(0.028, 0.028 + px, abs(p.y - sz.y * 0.70)));
		bars = max(bars, (1.0 - smoothstep(0.011, 0.011 + px, abs(fract(p.y / sz.y * 3.35) - 0.5) * sz.y / 3.35)) * 0.8 * step(p.y, sz.y * 0.68));
	}
	bars *= 1.0 - far * 0.4;
	// frost feathers in from the corners
	vec2 c = min(p, sz - p);
	float fr = vnoise(p * 23.0 + seed) * 0.5 + vnoise(p * 61.0 + seed) * 0.3 + vnoise(p * 7.0 + seed) * 0.35;
	float frost = smoothstep(0.45, 0.95, fr + 0.62 - p.y * 1.7 - c.x * 0.6) * (1.0 - bars) * (1.0 - far);
	frost = max(frost, smoothstep(0.055, 0.0, p.y - 0.05 - 0.05 * vnoise(vec2(p.x * 6.0, seed))) * 0.9);

	float sky;
	vec3 irr = city_light(wpos, N, N, 0.1, sky);
	vec3 paint = mix(vec3(0.70, 0.68, 0.63), vec3(0.10, 0.085, 0.07), max(shop, step(0.7, h1(floor(seed / 64.0)))));
	ALBEDO = mix(mix(vec3(0.015), vec3(0.72, 0.77, 0.84), frost), paint, bars);
	ROUGHNESS = mix(mix(0.05, 0.8, frost), 0.55, bars);
	METALLIC = 0.0;
	SPECULAR = 0.5;
	vec2 w = (vec2(vnoise(p * 1.7 + seed), vnoise(p * 1.9 + seed + 9.0)) - 0.5) * 0.035 * (1.0 - bars);
	NORMAL = normalize((VIEW_MATRIX * vec4(N + R * w.x + vec3(0.0, w.y, 0.0), 0.0)).xyz);
	AO = mix(0.2, 1.0, sky);
	AO_LIGHT_AFFECT = 0.0;
	float f = pow(1.0 - clamp(dot(-ray, N), 0.0, 1.0), 5.0);
	EMISSION = ALBEDO * irr + inside * (1.0 - bars) * (1.0 - frost * 0.45) * (1.0 - f * 0.9);
}
