void light() {
	float nl = dot(NORMAL, LIGHT);
	vec3 h = normalize(LIGHT + VIEW);
	float nh = max(dot(NORMAL, h), 0.0);
	float nv = max(dot(NORMAL, VIEW), 0.05);
	float a = max(ROUGHNESS * ROUGHNESS, 0.02);
	float a2 = a * a;
	float dd = nh * nh * (a2 - 1.0) + 1.0;
	float l = max(nl, 0.0);
	float ggx = a2 / (PI * dd * dd) * 0.25 / max(mix(l * nv * 4.0, 1.0, a) * 0.5, 0.08);
	float fr = pow(1.0 - max(dot(VIEW, h), 0.0), 5.0);
	vec3 lc = LIGHT_COLOR * ATTENUATION;
	if (v_snow > 0.5) {
		// Multiple scattering inside snow: light bleeds past the terminator, blue travels furthest.
		vec3 w = vec3(0.16, 0.25, 0.38);
		vec3 d = clamp((vec3(nl) + w) / ((1.0 + w) * (1.0 + w)), 0.0, 1.0);
		DIFFUSE_LIGHT += d * lc / PI;
		SPECULAR_LIGHT += lc * ggx * l * (0.028 + 0.5 * fr) / PI;
		if (g_amt > 0.0) {
			float g = max(dot(g_dir, h), 0.0);
			SPECULAR_LIGHT += lc * g_amt * smoothstep(0.985, 0.9985, g) * (l * 0.8 + 0.2) * 1.6;
		}
	} else {
		DIFFUSE_LIGHT += l * lc / PI * (1.0 - METALLIC);
		SPECULAR_LIGHT += lc * ggx * l * (mix(vec3(0.04), ALBEDO, METALLIC) + (1.0 - METALLIC) * 0.6 * fr) / PI;
	}
}
