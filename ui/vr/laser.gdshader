shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, shadows_disabled, fog_disabled, depth_draw_never;
uniform vec4 tint : source_color = vec4(1.0, 0.78, 0.45, 1.0);
uniform float strength = 0.7;
void fragment() {
	// UV.y runs from hand (0) to tip (1); UV.x across the ribbon
	float across = 1.0 - abs(UV.x * 2.0 - 1.0);
	ALBEDO = tint.rgb;
	ALPHA = strength * across * smoothstep(0.0, 0.08, UV.y) * mix(0.35, 1.0, UV.y);
}
