// Included inside vertex().
	int slot = int(INSTANCE_CUSTOM.x + 0.5);
	vec3 p = VERTEX, n = NORMAL;
	vec4 tang = vec4(TANGENT, 1.0), cust = CUSTOM0, col = COLOR;
	vec2 uv2 = UV2;
	vec4 t0 = pt(0, slot), t1 = pt(1, slot), t2 = pt(2, slot), t3 = pt(3, slot), t4 = pt(4, slot), t5 = pt(5, slot), t6 = pt(6, slot);
	vec4 t11 = pt(11, slot), t12 = pt(12, slot);
	vec4 em = pt(8, slot);
	int kind = int(t12.w) & 15;
	int hits = int(t12.w) >> 4;
	vec4 k0 = kinfo[kind * 4], k1 = kinfo[kind * 4 + 1], k2 = kinfo[kind * 4 + 2], k3 = kinfo[kind * 4 + 3];
	uint mask = uint(t1.w);
	float wt = cust.x, wh = cust.y, side = cust.z, extra = cust.w;
	uint grp = uint(uv2.y + 0.5);
	v_mat = uv2.x;
	v_group = uv2.y;
	col.rgb *= 2.0;
	v_col = col;
	v_carve = -1.0;
	v_info = vec4(em.w, t11.w, 1.0, 0.0);
	vec3 t = tang.xyz;
	if (is_hat) {
		vec4 t13 = pt(13, slot);
		mat3 ht = rot_xz(t13.x, t13.y);
		p = k3.xyz + ht * (p * k3.w * t13.z);
		n = ht * n; t = ht * t;
		wt = 1.0; wh = 1.0; grp = 20u;
		if (uv2.y > 0.5) v_col.rgb *= t12.rgb;       // hats: group 1 = tintable cloth
	}
	if (uv2.x > 5.5 && uv2.x < 6.5 && !is_hat) v_col.rgb *= t11.rgb; // scarf
	v_rest = p;
	v_nr = n;
	bool hide = (mask & (1u << grp)) == 0u;
	if (grp == 0u && wh > 0.5 && (mask & 2u) == 0u) { // head gone: close the neck with a broken stump
		p = vec3(k2.z + p.x * 0.42, k0.y + 0.015 + 0.02 * sin(p.x * 40.0) * sin(p.z * 37.0), k2.w + (p.z - k2.w) * 0.42);
		n = vec3(0.0, 1.0, 0.0); wh = 0.0; v_carve = 0.35; v_rest = p;
	}
	if (carve && grp == 0u && uv2.x < 0.5) {
		for (int i = 0; i < hits; i++) {
			vec4 s = pt(14 + i, slot);
			vec3 d = p - s.xyz;
			float l = length(d);
			float c = 1.0 - l / s.w;
			v_carve = max(v_carve, c * 1.6);
			if (c > 0.0) {
				float b = dot(d, n);
				float q = b + sqrt(max(b * b - l * l + s.w * s.w, 0.0));
				p -= n * q * smoothstep(0.0, 0.16, c);
				vec3 cn = normalize(s.xyz - p);
				n = normalize(mix(n, cn, smoothstep(0.0, 0.10, c) * 0.85));
				t = normalize(t - n * dot(t, n) + vec3(0.0, 1e-4, 0.0));
			}
		}
	}
	if (grp == 6u) p.y += pt(10, slot).w * extra * extra * k1.w * 0.22; // mouth curve
	float st = t4.z;                                    // squash and stretch, volume preserving
	vec2 sq = vec2(inversesqrt(max(st, 0.2)), st);
	vec3 sB = vec3(t3.x * sq.x, t3.y * sq.y, t3.x * sq.x) * t2.x;
	vec3 sT = t3.zwz * t2.y;
	vec3 sH = t4.xyx * t2.z;
	vec3 W = vec3(k2.x, k0.x, k2.y), K = vec3(k2.z, k0.y, k2.w);
	mat3 qt = rot_y(t6.w) * rot_xz(t5.z, t5.w);
	mat3 qh = qt * rot_y(t6.x) * rot_xz(t6.y, t6.z);
	float hy = clamp(p.y / k0.x, 0.0, 1.0);
	vec3 pb = p * sB + vec3(t5.x, 0.0, t5.y) * hy * hy;
	vec3 W1 = W * sB + vec3(t5.x, 0.0, t5.y);
	if (abs(side) > 0.5) {
		vec4 u = pt(side > 0.0 ? 7 : 9, slot), f = pt(side > 0.0 ? 8 : 10, slot);
		vec3 S = vec3(k1.x * side, k1.y, k1.z);
		float len = side > 0.0 ? k0.z : k0.w;
		float el = len * 0.48;
		if (grp == 11u || grp == 12u) { // held snowball: vertices sit on its centre, offsets are in COLOR
			vec3 o = (col.rgb - 0.5) * 4.0 * u.w;
			v_col = vec4(1.0); n = normalize(o + vec3(0.0, 1e-5, 0.0));
			if (u.w < 0.002) hide = true;
			p += o; v_rest = o * 1.0 + 3.0;
		}
		vec4 qu = arc(side, normalize(u.xyz)), qf = arc(side, normalize(f.xyz));
		vec3 EL = vec3(side * el, 0.0, 0.0);
		vec3 l = p - S;
		vec3 a = qrot(qu, l), b = qrot(qu, EL) + qrot(qf, l - EL);
		p = S + mix(a, b, extra) * t2.w;
		n = normalize(mix(qrot(qu, n), qrot(qf, n), extra));
		t = normalize(mix(qrot(qu, t), qrot(qf, t), extra));
	}
	if (grp == 8u && extra > 0.0) p += vec3(-t5.x, 0.0, -t5.y) * extra * 0.8 + vec3(sin(t0.w * 3.0 + extra * 4.0) * 0.012 * extra, 0.0, -abs(t5.y) * extra * 0.3);
	vec3 ptq = W1 + qt * ((p - W) * sT);
	vec3 K1 = W1 + qt * ((K - W) * sT);
	vec3 phd = K1 + qh * ((p - K) * sH);
	vec3 q = mix(mix(pb, ptq, wt), phd, wh);
	n = mix(mix(n, qt * n, wt), qh * n, wh);
	t = mix(mix(t, qt * t, wt), qh * t, wh);
	if (t4.w > 0.0) q += n * t4.w * (h13(floor(v_rest * 26.0)) - 0.25) * 0.16; // still loose while assembling
	mat3 R = rot_y(t0.w) * rot_xz(t1.x, t1.y);
	q = t0.xyz + R * (q * t1.z);
	if (hide) q = t0.xyz - vec3(0.0, 5.0, 0.0);
	v_nw = R * n;
	v_tw = R * t;
	v_rest *= t1.z;
	VERTEX = q;
	NORMAL = v_nw;
	TANGENT = v_tw;
