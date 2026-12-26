shader_type spatial;
render_mode blend_mix, depth_draw_opaque;
// A trampled band of snow with dye powder rubbed into it. UV.x runs round, UV.y across (0 outside).

uniform vec4 tint : source_color = vec4(1.0, 0.72, 0.38, 1.0);
uniform vec4 claim_tint : source_color = vec4(1.0);
uniform float progress = 0.0;
uniform float contested = 0.0;

varying vec3 world;

float h2(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h2(i), h2(i + vec2(1, 0)), f.x), mix(h2(i + vec2(0, 1)), h2(i + vec2(1, 1)), f.x), f.y);
}

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = world.xz;
	float n1 = noise(p * 5.0);
	float n2 = noise(p * 19.0);
	float n3 = noise(p * 61.0);
	float across = abs(UV.y - 0.5) * 2.0;
	float lit = step(UV.x, progress);
	vec3 dye = mix(tint.rgb, claim_tint.rgb, lit);
	// powder lies thick in the trough and thins out over the lips
	float amount = smoothstep(0.62, 0.12, across + (n1 - 0.5) * 0.5 + (n2 - 0.5) * 0.35);
	amount *= 0.55 + 0.45 * n3;
	vec3 snow = vec3(0.86, 0.9, 0.96) * (0.88 + 0.12 * n2);
	ALBEDO = mix(snow, dye * (0.75 + 0.25 * n2), amount * 0.92);
	ROUGHNESS = 0.92;
	SPECULAR = 0.25;
	BACKLIGHT = vec3(0.25, 0.3, 0.38);
	float e = 0.012;
	float hx = noise((p + vec2(e, 0)) * 19.0) - n2;
	float hz = noise((p + vec2(0, e)) * 19.0) - n2;
	vec3 nw = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz + vec3(-hx, 0.0, -hz) * 1.1);
	NORMAL = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);
	float beat = mix(1.0, 0.45 + 0.55 * step(0.5, fract(TIME * 1.6 + UV.x * 8.0)), contested);
	EMISSION = dye * amount * (0.35 + 0.5 * lit) * beat;
	ALPHA = smoothstep(1.0, 0.72, across + (n1 - 0.5) * 0.35);
}
