shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, shadows_disabled, fog_disabled, depth_draw_never, depth_test_disabled;
uniform float press = 0.0;
void fragment() {
	float r = length(UV * 2.0 - 1.0);
	float aa = fwidth(r) * 1.2;
	float core = 1.0 - smoothstep(0.42 - aa, 0.42 + aa, r - press * 0.2);
	float ring = smoothstep(0.98, 0.98 - aa * 1.5, r) * smoothstep(0.62 - aa, 0.62 + aa, r);
	ALBEDO = mix(vec3(0.02, 0.05, 0.12), mix(vec3(1.0), vec3(1.0, 0.46, 0.08), press), core);
	ALPHA = max(core, ring * 0.65);
}
