shader_type spatial;
// Snow on the goggles, frost where a hit came from, and incoming markers. Head-locked quads, no screen reads.
render_mode unshaded, blend_premul_alpha, cull_disabled, shadows_disabled, fog_disabled, depth_draw_never, depth_test_disabled;
#include "res://ui/hud/visor.gdshaderinc"
void fragment() {
	vec4 c = visor(UV, COLOR);
	ALBEDO = pow(c.rgb, vec3(2.2)) * c.a;
	ALPHA = c.a;
}
