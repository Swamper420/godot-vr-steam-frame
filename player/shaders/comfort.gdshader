shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never, shadows_disabled, fog_disabled;
uniform float vig = 0.0;
uniform float fade = 0.0;
uniform float ko = 0.0;
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
varying float t;
void vertex() {
	t = UV.x;
	float open = mix(1.25, 0.30, vig);                 // half-angle of the clear hole, rad
	open = mix(open, 0.0, step(0.004, max(fade, ko)));
	float a = mix(open, 2.3, t * t * 0.55 + t * 0.45), p = UV.y * TAU;
	VERTEX = vec3(sin(a) * cos(p), sin(a) * sin(p), -cos(a)) * 1.6;
	UV2 = vec2(cos(p), sin(p)) * a;
}
void fragment() {
	float ang = length(UV2);
	float open = mix(1.25, 0.30, vig);
	float v = smoothstep(open, open + 0.42, ang) * smoothstep(0.0, 0.15, vig);
	vec3 col = vec3(0.006, 0.008, 0.012);
	float al = max(v, fade);
	if (ko > 0.004) {
		float n = texture(noise_tex, UV2 * 0.55).b;
		float frost = smoothstep(0.25, 0.95, ang * 0.62 + n * 0.45);
		vec3 fc = mix(vec3(0.16, 0.20, 0.26), vec3(0.55, 0.63, 0.74), frost * (0.5 + 0.5 * n));
		float fa = ko * mix(0.50, 0.93, frost);
		col = mix(fc, col, fade); al = max(al, fa);
	}
	ALBEDO = col; ALPHA = al;
}
