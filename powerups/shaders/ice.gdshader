shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_back;
// Clear block with frost, bubbles and a lid of snow, drawn over the object inside it.
#include "res://powerups/shaders/prop.gdshaderinc"
varying vec3 v_local;
varying vec3 v_nlocal;

void vertex() {
	v_local = VERTEX;
	v_nlocal = NORMAL;
}

void fragment() {
	vec3 view_world = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	vec3 vl = normalize((inverse(MODEL_MATRIX) * vec4(view_world, 0.0)).xyz);
	vec3 nl = normalize(v_nlocal);
	vec2 uv = abs(nl.x) > abs(nl.z) ? v_local.zy : v_local.xy;
	vec2 slide = abs(nl.x) > abs(nl.z) ? vl.zy : vl.xy;
	vec3 surf = texture(tex_detail, vec3(uv * 1.7, 3.0)).rgb;
	float frost = texture(tex_detail, vec3(uv * 3.1 + 0.37, 3.0)).b;
	// inside: two sheets of cracks and strings of bubbles at different depths
	float deep = 0.0;
	for (int i = 1; i <= 2; i++) {
		vec2 q = uv - slide * 0.07 * float(i);
		vec2 g = texture(tex_detail, vec3(q * (1.3 + 0.8 * float(i)), 3.0)).rg - 0.5;
		deep += smoothstep(0.035, 0.0, abs(g.x + g.y * 0.4)) * 0.30 / float(i);
		vec2 c = q * vec2(46.0, 30.0) * float(i);
		float h = hash21(floor(c));
		deep += smoothstep(0.28, 0.1, length(fract(c) - 0.5)) * step(0.93, h) * 0.5;
	}
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	float cap = smoothstep(0.55, 0.8, nl.y + (frost - 0.86) * 1.6);
	float foot = smoothstep(0.17, 0.06, v_local.y + (frost - 0.86) * 0.3);
	float rime = max(cap, foot * 0.8);
	vec3 ice = mix(vec3(0.20, 0.42, 0.56), vec3(0.72, 0.88, 0.98), clamp(deep + fres * 0.8, 0.0, 1.0));
	ALBEDO = mix(ice, vec3(0.9, 0.94, 0.99), rime);
	ALPHA = clamp(mix(0.16 + deep * 0.75 + fres * 0.6, 1.0, rime), 0.0, 1.0);
	ROUGHNESS = mix(0.06 + 0.25 * smoothstep(0.8, 1.0, frost), 0.9, rime);
	SPECULAR = mix(0.7, 0.3, rime);
	NORMAL_MAP = vec3(mix(vec2(0.5), surf.rg, 0.35 + 0.65 * rime), 1.0);
	BACKLIGHT = vec3(0.25, 0.38, 0.46);
	EMISSION = vec3(0.10, 0.22, 0.30) * (fres * 0.5 + deep * 0.25) * (1.0 - rime);
}
