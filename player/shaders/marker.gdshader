shader_type spatial;
// Teleport target: a soft ring pressed into the snow.
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
uniform vec4 col : source_color = vec4(0.75, 0.90, 1.0, 1.0);
void fragment() {
	vec2 p = UV * 2.0 - 1.0; float r = length(p);
	float ring = smoothstep(0.10, 0.0, abs(r - 0.80)), inner = smoothstep(0.80, 0.2, r) * 0.22;
	float tick = smoothstep(0.05, 0.0, abs(p.x)) * step(p.y, -0.45) * step(-0.72, p.y);
	ALBEDO = col.rgb; ALPHA = clamp(ring + inner + tick, 0.0, 1.0) * col.a * 0.85;
}
