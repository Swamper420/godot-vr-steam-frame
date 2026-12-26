shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, skip_vertex_transform, fog_disabled;
// One draw call for every street lamp: a shaft of lit air and a halo. Each is a single quad that turns
// about the world vertical (never rolls with the head). CUSTOM: x lamp height, y strength.
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform sampler2D crystal_tex : filter_nearest, repeat_enable, hint_default_white;
uniform vec3 color = vec3(1.0, 0.6, 0.3);
uniform float shaft = 0.2;              // 0 hides the shafts
uniform float halo = 0.5;
uniform float halo_size = 0.55;
uniform float flakes = 1.0;
uniform float fog = 0.01;               // same density as the environment fog
uniform vec2 drift = vec2(0.0);         // wind-blown, falling (m, accumulated)
uniform float max_dist = 48.0;
varying vec4 v;                         // x, y in quad; brightness; part
varying vec2 w;
varying float off;

void vertex() {
	vec3 lamp = MODEL_MATRIX[3].xyz;
	vec3 cam = INV_VIEW_MATRIX[3].xyz;
	vec3 to = cam - lamp;
	float d = length(to);
	float part = UV2.x;
	vec3 right = normalize(vec3(to.z, 0.0, -to.x) + vec3(1e-4, 0.0, 0.0));
	vec3 pos;
	off = 0.0;
	float b = INSTANCE_CUSTOM.y * exp(-d * fog);
	if (part < 0.5) {
		float hd = length(to.xz);
		b *= shaft * smoothstep(1.2, 4.0, hd) * (1.0 - smoothstep(max_dist * 0.6, max_dist, d));
		float h = INSTANCE_CUSTOM.x;
		off = (UV.x * 2.0 - 1.0) * mix(0.16, 1.9, UV.y);
		pos = lamp + right * off + vec3(0.0, 0.05 - UV.y * h, 0.0);
		w = vec2(dot(pos, right), pos.y);
	} else {
		vec3 f = to / max(d, 0.01);
		vec3 up = cross(f, right); up *= sign(up.y + 1e-5);
		float s = max(halo_size, d * 0.018);
		b *= halo * smoothstep(0.6, 2.5, d) * mix(0.55, 1.0, clamp(d / 30.0, 0.0, 1.0)) * (halo_size / s);
		pos = lamp + f * min(0.30, d * 0.3) + (right * (UV.x * 2.0 - 1.0) + up * (UV.y * 2.0 - 1.0)) * s;
		w = vec2(0.0);
	}
	if (b < 0.002) pos = lamp;
	v = vec4(UV.x * 2.0 - 1.0, UV.y, b, part);
	VERTEX = (VIEW_MATRIX * vec4(pos, 1.0)).xyz;
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	float a;
	if (v.w < 0.5) {
		float x = off / mix(0.16, 1.9, v.y);         // per pixel: a trapezoid does not interpolate evenly
		float side = max(1.0 - x * x, 0.0); side *= side;
		float down = 0.10 / (0.10 + v.y * v.y * 1.4) * smoothstep(1.0, 0.45, v.y) + 0.10 * smoothstep(1.0, 0.7, v.y);
		float n = texture(noise_tex, vec2(w.x * 0.16 + drift.x * 0.10, (w.y - drift.y) * 0.11)).b;
		a = side * down * mix(0.55, 1.35, n);
		vec2 g = vec2(w.x + drift.x * 0.6, w.y - drift.y) * 19.0;
		vec4 r = texelFetch(crystal_tex, ivec2(floor(g)) & ivec2(255), 0);
		float k = smoothstep(0.24, 0.05, length(fract(g) - 0.3 - r.rg * 0.4)) * step(0.90, r.b);
		a += k * side * down * 3.5 * flakes;
	} else {
		float r = length(vec2(v.x, v.y * 2.0 - 1.0));
		float e = max(1.0 - r, 0.0);
		a = e * e * e * 0.55 + exp(-r * r * 60.0) * 0.6;
	}
	ALBEDO = color * a * v.z;
}
