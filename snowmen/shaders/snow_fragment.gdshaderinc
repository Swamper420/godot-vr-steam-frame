// Included inside fragment(). BODY_TEX adds the baked per-kind maps.
	vec3 N = normalize(v_nw);
	vec3 T = normalize(v_tw - N * dot(v_tw, N));
	vec3 B = cross(N, T);
	vec2 dux = dFdx(UV), duy = dFdy(UV);
	vec3 drx = dFdx(v_rest), dry = dFdy(v_rest);
	float dist = length(VERTEX);
	float near = clamp(1.6 - dist / max(detail_dist, 0.01) * 1.6, 0.0, 1.0);
	float ao = v_col.a;
	vec3 emi = vec3(0.0);
	float dust = 0.0;
	METALLIC = 0.0;
	SPECULAR = 0.35;
	bool is_snow = v_mat < 1.5;
	vec4 det = vec4(0.5);
	vec3 tw = pow(abs(normalize(v_nr)), vec3(4.0)); tw /= tw.x + tw.y + tw.z;
	if (near > 0.0) {
		vec3 q = v_rest * 2.9 + v_info.y * 7.0;
		det = tri_detail(q, drx * 2.9, dry * 2.9, tw);
	}
	det = det * 2.0 - 1.0;
	// Triplanar offsets are applied in a frame built from the world normal; grain is isotropic so the
	// exact projection axis does not matter.
	if (!is_snow) {
		vec3 lu = vec3(UV, v_mat - 2.0);
		vec4 c = textureGrad(props_c, lu, dux, duy);
		vec4 n4 = textureGrad(props_n, lu, dux, duy);
		vec2 nxy = n4.xy * 2.0 - 1.0;
		bool ice = v_mat > 10.5 && v_mat < 11.5;
		vec3 n = normalize(N + (T * nxy.y + B * nxy.x));
		ALBEDO = c.rgb * v_col.rgb;
		ROUGHNESS = n4.z;
		METALLIC = n4.w;
		if (v_mat > 2.5 && v_mat < 3.5) { // coal: frost on it, ember in the cracks when hunting
			float crack = smoothstep(0.62, 0.20, c.a);
			emi = vec3(1.0, 0.23, 0.03) * v_info.x * (0.05 + 1.5 * crack * crack) * (v_group < 1.5 ? 1.0 : 0.0);
			ROUGHNESS *= 0.8;
		}
		if (ice) {
			vec3 vw = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
			float f = pow(1.0 - max(dot(n, vw), 0.0), 2.0);
			ALBEDO = mix(ALBEDO, vec3(0.78, 0.86, 0.90), f * 0.5);
			SPECULAR = 0.55;
		}
		// Snow settles on whatever faces up.
		float up = n.y * 0.55 + N.y * 0.45 + (c.a - 0.5) * 0.35 + det.z * 0.25;
		dust = smoothstep(0.60, 0.80, up) * v_info.z * (v_mat > 2.5 && v_mat < 5.5 ? 0.18 : 0.85);
		ALBEDO = mix(ALBEDO, SNOW_ALB, dust);
		ROUGHNESS = mix(ROUGHNESS, 0.9, dust);
		METALLIC *= 1.0 - dust;
		N = normalize(n + (T * det.z + B * det.w) * 0.5 * dust);
	} else {
		vec3 alb = SNOW_ALB * v_col.rgb;
		float rough = 0.88;
		vec3 n = N;
		float ice = 0.0;
		float crumbs = 0.55;
#ifdef BODY_TEX
		if (v_mat < 0.5) {
			vec4 n4 = textureGrad(tex_n, UV, dux, duy);
			vec4 c4 = textureGrad(tex_c, UV, dux, duy);
			vec2 nxy = n4.xy * 2.0 - 1.0;
			float nz = sqrt(max(1.0 - dot(nxy, nxy), 0.04));
			n = normalize(T * nxy.x + B * nxy.y + N * nz);
			ao *= n4.z;
			rough = n4.w;
			ice = smoothstep(0.62, 0.34, rough);
			crumbs = smoothstep(0.76, 0.94, rough) * 0.8;
			alb = c4.rgb;
			float k = smoothstep(-0.10, 0.16, v_carve + det.z * 0.14 + (c4.a - 0.5) * 0.25);
			if (k > 0.0) { // freshly broken: bright, coarse, no dirt or glaze
				alb = mix(alb, vec3(0.90, 0.92, 0.94), k);
				vec3 cn = normalize(N + (T * nxy.x + B * nxy.y) * 0.35 + (h33(floor(v_rest * 70.0)) - 0.5) * 0.35);
				n = normalize(mix(n, cn, k));
				ao = mix(ao, 0.95 - 0.55 * clamp(v_carve, 0.0, 1.0), k);
				rough = mix(rough, 0.95, k); ice *= 1.0 - k; crumbs = max(crumbs, k * 1.7);
			}
		}
#endif
		vec2 dn = det.xy * 0.42 * (1.0 - ice * 0.8) + det.zw * 0.62 * crumbs;
		n = normalize(n + (T * dn.x + B * dn.y) * near);
		ao *= 1.0 - 0.16 * clamp(length(det.zw) * crumbs, 0.0, 1.0) * near;
		alb *= snow_tint(ao);
		ALBEDO = alb;
		ROUGHNESS = rough;
		SPECULAR = mix(0.32, 0.5, ice);
		N = n;
		dust = 1.0;
	}
	v_snow = dust;
	g_amt = 0.0;
	g_dir = vec3(0.0, 1.0, 0.0);
	if (sparkle > 0.0 && dust > 0.5 && dist < 14.0) {
		float cs = 0.0026 * exp2(max(floor(log2(max(dist, 0.5) / 1.1)), 0.0));
		vec3 q = v_rest / cs;
		vec3 id = floor(q);
		vec3 r = h33(id + 11.0);
		float m = step(0.80, r.x) * smoothstep(0.34, 0.12, length(fract(q) - 0.5));
		if (m > 0.0) {
			vec3 r2 = h33(id + 47.0) * 2.0 - 1.0;
			g_dir = normalize((VIEW_MATRIX * vec4(normalize(N + r2 * 0.75), 0.0)).xyz);
			g_amt = m * sparkle * (0.35 + r.y) * smoothstep(14.0, 5.0, dist);
		}
	}
	NORMAL = normalize((VIEW_MATRIX * vec4(N, 0.0)).xyz);
	AO = ao;
	AO_LIGHT_AFFECT = 0.45;
	if (lamp_color.r > 0.0) {
		vec3 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
		vec4 lm = textureLod(lamp_map, (wp.xz - lamp_rect.xy) * lamp_rect.zw, 0.0);
		vec3 w = mix(vec3(0.0), vec3(0.20, 0.27, 0.36), v_snow);
		vec3 irr = lamp_color * max((vec3(dot(N, lm.rgb)) + w * lm.a) / (1.0 + w), 0.0) * mix(1.0, ao, 0.6);
		emi += ALBEDO * (1.0 - METALLIC * 0.6) * irr;
		vec3 lv = (VIEW_MATRIX * vec4(lm.rgb, 0.0)).xyz + VIEW * lm.a;
		float gl = dot(lv, lv);
		if (gl > 1e-6) {
			lv /= sqrt(gl);
			float e = exp2(mix(9.0, 2.5, ROUGHNESS));
			emi += irr * pow(max(dot(NORMAL, lv), 0.0), e) * (e + 2.0) * 0.028 * mix(vec3(0.5), ALBEDO * 6.0, METALLIC);
			emi += irr * g_amt * smoothstep(0.985, 0.9985, dot(g_dir, lv)) * 3.0;
		}
	}
	if (rim_color.a > 0.0) {
		float f = 1.0 - max(dot(NORMAL, VIEW), 0.0);
		emi += rim_color.rgb * rim_color.a * f * f * (0.4 + 1.8 * f);
	}
	EMISSION = emi;
