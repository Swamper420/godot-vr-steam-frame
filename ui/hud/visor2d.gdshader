shader_type canvas_item;
render_mode blend_premul_alpha;
#include "res://ui/hud/visor.gdshaderinc"
varying vec4 vcol;
void vertex() { vcol = COLOR; }
void fragment() {
	vec4 c = visor(UV, vcol);
	COLOR = vec4(c.rgb * c.a, c.a);
}
