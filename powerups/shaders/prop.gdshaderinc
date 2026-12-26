// Shared by everything built with powerups/tools/mesh_kit.gd.
// COLOR.rgb linear tint, COLOR.a occlusion, UV2.x texture layer,
// CUSTOM0 = metallic, roughness/2, emission, special (0 std, .2 snow, .4 ice, .6 globe, .8 enamel)
uniform sampler2DArray tex_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray tex_detail : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float hash31(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

// Glints: cells on the surface with random facet directions that catch the eye one at a time.
float snow_glint(vec3 local, vec3 view_world, float dist) {
	vec3 cell = floor(local * 420.0);
	float r = hash31(cell);
	vec3 facet = vec3(r, hash31(cell + 7.1), hash31(cell + 13.7)) * 2.0 - 1.0;
	float g = pow(max(dot(normalize(facet), view_world), 0.0), 90.0);
	return g * step(0.55, r) * smoothstep(7.0, 1.5, dist);
}
