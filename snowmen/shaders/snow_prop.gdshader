shader_type spatial;
render_mode cull_back, diffuse_lambert, specular_schlick_ggx;
// Shields, debris and melt piles: normal instance transforms. INSTANCE_CUSTOM: tint rgb, seed.
#include "snow_common.gdshaderinc"
void vertex() {
	vec4 inst = INSTANCE_CUSTOM;
	if (UV2.y > 29.5) { // slam wave: unit ring; inst.x radius, inst.y crest height, profile in UV/COLOR
		vec3 d = vec3(VERTEX.x, 0.0, VERTEX.z);
		float h = inst.y;
		vec2 pr = COLOR.rg * 4.0 - 2.0;                  // outward, up; in crest heights
		VERTEX = d * (inst.x + pr.x * h) + vec3(0.0, pr.y * h * (0.8 + 0.4 * COLOR.b) - 0.05, 0.0);
	}
	mat3 m = mat3(MODEL_MATRIX);
	float s = length(m[0]);
	v_mat = UV2.x;
	v_group = UV2.y;
	v_col = vec4(UV2.y > 29.5 ? vec3(1.0) : COLOR.rgb * 2.0 * inst.rgb, COLOR.a);
	v_rest = VERTEX * s + inst.a * 3.0;
	v_nr = NORMAL;
	v_nw = normalize(m * (NORMAL / vec3(dot(m[0], m[0]), dot(m[1], m[1]), dot(m[2], m[2]))));
	v_tw = normalize(m * TANGENT.xyz);
	v_info = vec4(0.0, inst.a, 0.65, 0.0);
	v_carve = -1.0;
}
void fragment() {
#include "snow_fragment.gdshaderinc"
}
#include "snow_light.gdshaderinc"
