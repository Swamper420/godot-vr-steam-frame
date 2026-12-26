#include "snow_lib.gdshaderinc"
// Snowball. In flight an instance carries one integration window instead of a transform:
//   basis.x = v0   basis.y = v1   basis.z = p1 - p0   origin = p0
//   COLOR  = (radius, type + seed fraction, window start, end time)
//   CUSTOM = (spin rad/s, path start)
uniform float now = 0.0;
uniform sampler2D detail : hint_default_white, filter_linear_mipmap, repeat_enable;
#ifdef HELD
instance uniform float held_type = 0.0;
#endif

varying vec3 v_obj;
varying vec3 v_nobj;
varying flat vec4 v_q;
varying flat vec2 v_kind;        // type, seed
varying flat float v_rad;
varying vec3 v_glint;
varying float v_foot;
varying flat vec4 v_lamp;

void vertex() {
	vec3 centre;
	vec3 sc = vec3(1.0);
#ifdef HELD
	v_kind = vec2(held_type, 0.3);
	v_rad = length(MODEL_MATRIX[0].xyz);
	centre = MODEL_MATRIX[3].xyz;
	v_q = vec4(0.0, 0.0, 0.0, 1.0);
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_obj = VERTEX;
	v_nobj = NORMAL;
	vec3 wn = normalize(mat3(MODEL_MATRIX) * NORMAL);
#else
	float t = max(now, INSTANCE_CUSTOM.w);
	bool gone = COLOR.r <= 0.0 || now > COLOR.a;
	vec3 p0 = MODEL_MATRIX[3].xyz;
	centre = flight_pos(p0, MODEL_MATRIX[0].xyz, p0 + MODEL_MATRIX[2].xyz, MODEL_MATRIX[1].xyz, min(t, COLOR.a) - COLOR.b);
	float seed = fract(COLOR.g);
	v_kind = vec2(floor(COLOR.g), seed);
	v_rad = COLOR.r;
	vec3 r0 = normalize(hash3(vec3(seed * 91.7, 3.1, 7.7)) * 2.0 - 1.0);
	float w = length(INSTANCE_CUSTOM.xyz);
	vec4 q0 = qaxis(r0, seed * 40.0);
	vec4 q1 = qaxis(w > 1e-3 ? INSTANCE_CUSTOM.xyz / w : vec3(0.0, 1.0, 0.0), w * (t - INSTANCE_CUSTOM.w));
	v_q = vec4(q1.w * q0.xyz + q0.w * q1.xyz + cross(q1.xyz, q0.xyz), q1.w * q0.w - dot(q1.xyz, q0.xyz));
	sc = 1.0 + (hash3(vec3(seed * 57.3, 1.0, 2.0)) - 0.5) * 0.14;      // no two are equally round
	v_obj = VERTEX * sc;
	v_nobj = normalize(NORMAL / sc);
	vec3 wp = centre + qrot(v_q, v_obj) * (gone ? 0.0 : v_rad);
	vec3 wn = qrot(v_q, v_nobj);
#endif
	v_lamp = lamp_at(centre);
	VERTEX = (VIEW_MATRIX * vec4(wp, 1.0)).xyz;
	NORMAL = (VIEW_MATRIX * vec4(wn, 0.0)).xyz;
}

vec4 tri(vec3 p, vec3 w, out vec3 bump) {
	vec4 a = texture(detail, p.zy), b = texture(detail, p.xz), c = texture(detail, p.xy);
	vec2 na = a.xy * 2.0 - 1.0, nb = b.xy * 2.0 - 1.0, nc = c.xy * 2.0 - 1.0;
	bump = vec3(0.0, na.y, na.x) * w.x + vec3(nb.x, 0.0, nb.y) * w.y + vec3(nc.xy, 0.0) * w.z;
	return a * w.x + b * w.y + c * w.z;
}

float smooth_field(vec3 p, vec3 w) {
	return textureLod(detail, p.zy, 4.0).a * w.x + textureLod(detail, p.xz, 4.0).a * w.y + textureLod(detail, p.xy, 4.0).a * w.z;
}

void fragment() {
	int type = int(v_kind.x + 0.5);
	vec3 n = normalize(v_nobj);
	vec3 w = pow(abs(n), vec3(4.0));
	w /= w.x + w.y + w.z;
	// texture period in metres is constant, so big balls get more grain rather than bigger grain
	float freq = max(v_rad, 0.03) / 0.075;
	vec3 bump;
	vec4 d = tri(v_obj * freq + v_kind.y * 7.0, w, bump);
	vec3 b2;
	vec4 d2 = tri(v_obj * freq * 0.31 + v_kind.y * 3.0, w, b2);
	vec3 view_w = (INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz;
	v_foot = length(fwidth(v_obj)) * v_rad / 0.0011;
	v_glint = v_obj * v_rad / 0.0011;
	vec3 col = mix(vec3(0.80, 0.86, 0.94), vec3(0.93, 0.945, 0.96), d.b * 0.6 + d2.a * 0.5);
	float rough = 0.88;
	float ao = mix(0.55, 1.0, d.b) * mix(0.8, 1.0, d2.b);
	float spec = 0.25;
	vec3 emit = vec3(0.0);
	float bs = 0.7;
	if (type == 1) {                    // clear ice with white fractures inside
		vec3 vo = normalize(qrot(vec4(-v_q.xyz, v_q.w), -view_w));
		vec3 inside = v_obj + vo * 0.55;
		// fracture planes: thin bright lines where a smooth field crosses zero, at two depths
		float c1 = smooth_field(inside * 0.30 + v_kind.y, w), c2 = smooth_field((v_obj + vo * 0.22) * 0.23 + 4.0, w);
		float lines = smoothstep(0.02, 0.0, abs(c1 - 0.55)) * 0.45 + smoothstep(0.010, 0.0, abs(c2 - 0.52)) * 0.8;
		float f = pow(1.0 - abs(dot(n, -vo)), 3.0);
		float milky = smoothstep(0.55, 0.75, c1) * 0.3;
		col = mix(vec3(0.17, 0.25, 0.29), vec3(0.80, 0.89, 0.93), clamp(milky + lines * 0.6 + f * 0.55, 0.0, 1.0));
		rough = mix(0.05, 0.22, smoothstep(0.5, 0.9, d2.a));
		bump = b2 * 0.35;
		bs = 0.35;
		spec = 0.6;
		ao = 1.0;
	} else if (type == 2) {             // rolled up from the street
		float dirt = smoothstep(0.62, 0.8, d2.a) * 0.35;
		col = mix(col, vec3(0.42, 0.4, 0.37), dirt);
		bump += b2 * 0.8;
	} else if (type == 3) {             // six lumps pressed together
		vec3 a = abs(v_obj) / max(length(v_obj), 0.01);
		float seam = 1.0 - smoothstep(0.0, 0.13, min(abs(a.x - a.y), min(abs(a.y - a.z), abs(a.x - a.z))) * step(0.5, max(a.x, max(a.y, a.z))));
		col *= mix(vec3(1.0), vec3(0.5, 0.66, 0.84), seam * 0.8);
	} else if (type == 4 || type == 5) { // light trapped under the crust
		float vein = smoothstep(0.05, 0.0, abs(smooth_field(v_obj * 0.4 + v_kind.y, w) - 0.54)) * smoothstep(0.95, 0.5, d.b);
		vec3 g = type == 4 ? vec3(0.08, 0.75, 0.62) : vec3(0.25, 0.55, 1.0);
		float pulse = type == 4 ? 0.8 : 0.65 + 0.35 * sin(now * 16.0);
		emit = g * vein * pulse * 0.9;
		col = mix(col, g, vein * 0.4);
	} else if (type == 6) {             // half-melted, dirty, shiny
		col = mix(vec3(0.20, 0.22, 0.235), vec3(0.50, 0.54, 0.57), d.b * 0.6 + d2.a * 0.35);
		rough = mix(0.12, 0.45, d.a);
		spec = 0.5;
		bs = 0.6;
	}
	n = normalize(n - (bump - n * dot(bump, n)) * -bs);
#ifdef HELD
	vec3 wn = normalize(mat3(MODEL_MATRIX) * n);
#else
	vec3 wn = qrot(v_q, n);
#endif
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	ALBEDO = col;
	ROUGHNESS = rough;
	SPECULAR = spec;
	AO = ao;
	AO_LIGHT_AFFECT = 0.35;
	EMISSION = emit + col * lamp_light(v_lamp, wn, type == 1 ? 0.8 : 0.35) * mix(1.0, ao, 0.6);
}

void light() {
	int type = int(v_kind.x + 0.5);
	float ndl = dot(NORMAL, LIGHT);
	vec3 lc = LIGHT_COLOR * ATTENUATION / PI;
	vec3 h = normalize(LIGHT + VIEW);
	float ndh = max(dot(NORMAL, h), 0.0);
	if (type == 1) {
		DIFFUSE_LIGHT += lc * (max(ndl, 0.0) * 0.7 + pow(max(dot(-LIGHT, VIEW), 0.0), 3.0) * vec3(0.5, 0.8, 1.0) + max(-ndl, 0.0) * vec3(0.15, 0.3, 0.4));
		SPECULAR_LIGHT += lc * (pow(ndh, 900.0) * 60.0 + pow(ndh, 90.0) * 1.2) * step(0.0, ndl);
	} else {
		DIFFUSE_LIGHT += lc * snow_wrap(ndl, type == 6 ? 0.15 : 0.42);
		if (type == 6) {
			SPECULAR_LIGHT += lc * pow(ndh, 160.0) * 7.0 * step(0.0, ndl);
		} else {
			vec3 hw = (INV_VIEW_MATRIX * vec4(h, 0.0)).xyz;
			SPECULAR_LIGHT += lc * snow_glint(v_glint, v_foot, hw) * 9.0 * smoothstep(-0.1, 0.3, ndl);
		}
	}
}
