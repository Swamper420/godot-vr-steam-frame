shader_type spatial;
// The floating menu. The source holds premultiplied sRGB; four rotated samples keep text crisp when
// the panel is smaller on the lenses than in the texture (viewport textures have no mipmaps).
render_mode unshaded, blend_premul_alpha, cull_disabled, shadows_disabled, fog_disabled, depth_draw_never;
uniform sampler2D tex : filter_linear, repeat_disable;
uniform float gain = 1.0;
uniform float fade = 1.0;

vec3 to_linear(vec3 c) {
	return mix(pow((c + 0.055) / 1.055, vec3(2.4)), c / 12.92, lessThan(c, vec3(0.04045)));
}

void fragment() {
	vec2 uv = FRONT_FACING ? UV : vec2(1.0 - UV.x, UV.y);
	vec2 dx = dFdx(uv);
	vec2 dy = dFdy(uv);
	vec4 c = texture(tex, uv + dx * 0.125 + dy * 0.375);
	c += texture(tex, uv - dx * 0.125 - dy * 0.375);
	c += texture(tex, uv + dx * 0.375 - dy * 0.125);
	c += texture(tex, uv - dx * 0.375 + dy * 0.125);
	c *= 0.25;
	vec3 rgb = to_linear(clamp(c.rgb / max(c.a, 0.001), 0.0, 1.0));
	ALBEDO = rgb * gain * c.a * fade;
	ALPHA = c.a * fade;
}
