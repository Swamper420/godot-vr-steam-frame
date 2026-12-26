shader_type spatial;
render_mode world_vertex_coords, cull_back, depth_draw_opaque;
// Stand-in ground snow until Atmosphere.snow_material() exists. COLOR: r snow depth, g trampled/slush, b AO.
#include "res://world/shaders/light_volume.gdshaderinc"
uniform sampler2DArray albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray surface_tex : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
varying vec3 wpos;
varying vec3 wnrm;
varying vec4 vc;
void vertex() { wpos = VERTEX; wnrm = NORMAL; vc = COLOR; }
void fragment() {
	vec2 p = wpos.xz;
	vec3 a = texture(surface_tex, vec3(p * 0.42, 18.0)).rgb, b = texture(surface_tex, vec3(p * 0.9, 19.0)).rgb;
	vec4 ca = texture(albedo_tex, vec3(p * 0.4, 17.0)); vec3 cs = texture(surface_tex, vec3(p * 0.4, 17.0)).rgb;
	float slush = smoothstep(0.15, 0.6, vc.g + (b.b - 0.5) * 0.3);
	float bare = smoothstep(0.45, 0.8, slush * (1.0 - vc.r * 2.5) + (ca.a - 0.5) * 0.5);
	vec2 s = mix((a.rg * 2.0 - 1.0) * 0.6, (b.rg * 2.0 - 1.0) * 0.8, slush); s = mix(s, cs.rg * 2.0 - 1.0, bare);
	vec3 Ng = normalize(wnrm), N = normalize(Ng + vec3(s.x, 0.0, -s.y));
	vec3 col = mix(vec3(0.85, 0.88, 0.93), vec3(0.62, 0.66, 0.72) * (0.8 + 0.4 * b.b), slush * 0.7); col = mix(col, ca.rgb * 0.4, bare);
	float sky; vec3 irr = city_light(wpos, Ng, N, 0.3 * (1.0 - bare), sky);
	ALBEDO = col; ROUGHNESS = mix(0.9, 0.35, bare); SPECULAR = mix(0.2, 0.5, bare);
	NORMAL = normalize((VIEW_MATRIX * vec4(N, 0.0)).xyz);
	AO = vc.b * mix(0.12, 1.0, sky); EMISSION = col * irr;
}
