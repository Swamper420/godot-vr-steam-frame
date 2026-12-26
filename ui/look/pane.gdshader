shader_type canvas_item;
// The menu background: a cold window pane with frost ferns growing from the frame. No screen reads.
uniform sampler2D frost : filter_linear_mipmap, repeat_disable;
uniform vec4 top : source_color = vec4(0.030, 0.062, 0.125, 0.9);
uniform vec4 bottom : source_color = vec4(0.065, 0.120, 0.215, 0.9);
uniform vec4 lamp : source_color = vec4(1.0, 0.66, 0.30, 1.0);
uniform float frost_amount = 0.55;
uniform float side = 0.0;        // 1 = title page: solid on the left, clear to the right
uniform float radius = 0.0;      // rounded corners (VR), in units
uniform vec2 size = vec2(1600.0, 900.0);

void fragment() {
	vec2 p = UV * size;
	vec4 c = mix(top, bottom, smoothstep(0.0, 1.0, UV.y));
	float a = c.a;
	if (side > 0.5) {
		a *= 1.0 - smoothstep(0.10, 0.62, UV.x + 0.06 * UV.y);
	}
	// frost: one corner texture, mirrored to the four corners at different scales
	vec2 q = min(p, size - p);
	vec2 s = mix(vec2(620.0, 560.0), vec2(500.0, 520.0), vec2(step(size.x * 0.5, p.x), step(size.y * 0.5, p.y)));
	vec2 uv = q / s;
	uv = mix(uv, uv.yx, step(0.5, abs(step(size.x * 0.5, p.x) - step(size.y * 0.5, p.y))));
	float f = texture(frost, uv).a * step(max(uv.x, uv.y), 1.0);
	if (side > 0.5) {
		f *= 1.0 - smoothstep(0.15, 0.7, UV.x) * 0.55;
	}
	// a street lamp outside warms the lower left of the glass and the ice in front of it
	float warm = exp(-3.2 * length((UV - vec2(0.02, 1.02)) * vec2(1.0, 0.8)));
	vec3 ice = mix(vec3(0.74, 0.86, 1.0), lamp.rgb, clamp(warm * 1.4, 0.0, 0.75));
	vec3 rgb = c.rgb + lamp.rgb * warm * 0.10;
	float fa = f * frost_amount;
	float oa = fa + a * (1.0 - fa);
	rgb = mix(rgb, ice, fa / max(oa, 0.001));
	if (radius > 0.0) {
		vec2 d = abs(p - size * 0.5) - size * 0.5 + radius;
		oa *= 1.0 - smoothstep(-1.0, 0.5, length(max(d, 0.0)) - radius);
	}
	COLOR = vec4(rgb, oa);
}
