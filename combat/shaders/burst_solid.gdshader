shader_type spatial;
render_mode skip_vertex_transform, shadows_disabled;
#include "burst_lib.gdshaderinc"
uniform sampler2D detail : hint_default_white, filter_linear_mipmap, repeat_enable;

varying vec3 v_loc;
varying flat vec4 v_col;     // tint, type
varying flat float v_size;
varying vec3 v_lit;

void vertex() {
	float size = MODEL_MATRIX[2].x, t = max(now - MODEL_MATRIX[2].y, 0.0), seed = MODEL_MATRIX[2].z;
	vec3 n = MODEL_MATRIX[0].xyz, vin = MODEL_MATRIX[1].xyz, o = MODEL_MATRIX[3].xyz;
	int cls = int(UV.y + 0.5), type = int(COLOR.a + 0.5);
	vec3 r1 = hash3(vec3(UV.x, seed * 31.0, 1.0)), r2 = hash3(vec3(UV.x, seed * 17.0, 5.0)), r3 = hash3(vec3(UV.x, seed * 11.0, 9.0));
	float life = (cls == 0 ? 2.7 : (cls == 1 ? 2.3 : 1.7)) * mix(0.75, 1.2, r3.z);
	vec3 a, b;
	frame_of(n, a, b);
	float speed = length(vin) * INSTANCE_CUSTOM.z;
	float ang = r1.x * TAU_;
	vec3 radial = a * cos(ang) + b * sin(ang);
	vec3 vt = vin - n * dot(vin, n);
	float lively = cls == 0 ? 0.42 : (cls == 1 ? 0.8 : 1.25);
	vec3 v = radial * speed * mix(0.015, cls == 2 ? 0.34 : 0.22, r1.y * r1.y) * lively
			+ n * speed * mix(0.015, 0.17, r1.z * r1.z) * lively
			+ vt * mix(0.1, 0.45, r2.x) * INSTANCE_CUSTOM.z;
	if (type == 5) v = normalize(radial * mix(0.2, 1.0, r1.y) + n * mix(0.15, 1.1, r1.z)) * speed * mix(0.2, 1.0, r2.x) * lively;
	float psize = size * (cls == 0 ? mix(0.17, 0.42, r2.y * r2.y) : (cls == 1 ? mix(0.06, 0.17, r2.y * r2.y) : mix(0.014, 0.055, r2.y * r2.y * r2.y)));
	psize = max(psize, cls == 2 ? 0.0009 : 0.0);
	vec3 p = o + radial * size * sqrt(r2.z) * 0.8 + n * (size * 0.5 * r3.x + psize);
	float k = cls == 0 ? 0.5 : (cls == 1 ? mix(1.0, 2.2, r3.y) : mix(2.5, 6.5, r3.y));
	vec3 vterm = vec3(0.0, -9.81 / k, 0.0) + wind * clamp(k * 0.1, 0.0, 0.5);
	// landing time
	float fy = INSTANCE_CUSTOM.x + psize * 0.45;
	float drop = max(p.y - fy, 0.0);
	float tf = (v.y + sqrt(v.y * v.y + 19.62 * drop)) / 9.81;
	for (int i = 0; i < 4; i++) {
		float e = exp(-k * tf);
		float y = p.y + vterm.y * tf + (v.y - vterm.y) * (1.0 - e) / k - fy;
		float vy = vterm.y + (v.y - vterm.y) * e;
		tf = max(tf - y / min(vy, -0.05), 0.0);
	}
	float te = min(t, tf);
	vec3 c = drag_pos(p, v, vterm, k, te);
	c -= n * min(dot(c - o, n) - psize * 0.3, 0.0);             // never through the wall it came off
	if (t > tf) {                                                 // skids to rest
		vec3 vh = (v - vterm) * exp(-k * tf);
		c.xz += vh.xz * (1.0 - exp(-9.0 * (t - tf))) / 9.0 * 0.5;
		c.y = fy;
	}
	float roll = te + (t > tf ? (1.0 - exp(-9.0 * (t - tf))) / 9.0 : 0.0);
	float shrink = 1.0 - smoothstep(life * 0.72, life, t);
	vec3 shape = type == 1 ? vec3(1.9, 0.3 + r3.x * 0.3, 0.9) : 1.0 + (r3 - 0.5) * 0.7;
	vec4 q = qaxis(normalize(r1 * 2.0 - 1.0), r2.x * 6.0 + roll * mix(4.0, 26.0, r2.z));
	bool dead = size <= 0.0 || t >= life || UV2.x > INSTANCE_CUSTOM.y;
	vec3 wp = c + qrot(q, VERTEX * shape) * psize * shrink;
	v_loc = VERTEX * psize + r1 * 3.0;
	v_col = vec4(COLOR.rgb, float(type));
	v_size = psize;
	vec3 wn = normalize(qrot(q, NORMAL / shape));
	v_lit = lamp_light(lamp_at(c), wn, 0.6);
	VERTEX = dead ? vec3(0.0) : (VIEW_MATRIX * vec4(wp, 1.0)).xyz;
	NORMAL = (VIEW_MATRIX * vec4(wn, 0.0)).xyz;
}

void fragment() {
	bool ice = v_col.a > 0.5 && v_col.a < 1.5;
	if (ice) {
		NORMAL = normalize(cross(dFdy(VERTEX), dFdx(VERTEX)));
		if (dot(NORMAL, VIEW) < 0.0) NORMAL = -NORMAL;
		ALBEDO = vec3(0.45, 0.62, 0.70);
		ROUGHNESS = 0.06;
		SPECULAR = 0.7;
	} else {
		vec4 d = texture(detail, v_loc.xy * 11.0 + v_loc.zz * 7.0);
		float vis = smoothstep(0.0015, 0.005, v_size);
		NORMAL = normalize(NORMAL + vec3(d.xy * 2.0 - 1.0, 0.0) * 0.6 * vis);
		ALBEDO = v_col.rgb * mix(vec3(1.0), mix(vec3(0.82, 0.88, 0.95), vec3(1.0), d.b), vis);
		ROUGHNESS = v_col.a > 5.5 ? 0.25 : 0.9;
		SPECULAR = v_col.a > 5.5 ? 0.5 : 0.2;
	}
	EMISSION = ALBEDO * v_lit;
}

void light() {
	vec3 lc = LIGHT_COLOR * ATTENUATION / PI;
	float ndl = dot(NORMAL, LIGHT);
	DIFFUSE_LIGHT += lc * snow_wrap(ndl, 0.75) * 1.15;
	if (v_col.a > 0.5 && v_col.a < 1.5) SPECULAR_LIGHT += lc * pow(max(dot(NORMAL, normalize(LIGHT + VIEW)), 0.0), 200.0) * 25.0;
}
