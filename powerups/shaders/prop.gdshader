shader_type spatial;
// One material for all solid props: pickups, lanterns, targets.
#include "res://powerups/shaders/prop.gdshaderinc"

instance uniform float glow = 0.0;      // collected / activated flash
instance uniform float dim = 1.0;

varying flat vec4 v_mat;
varying flat float v_layer;
varying vec3 v_local;

void vertex() {
	v_mat = CUSTOM0;
	v_layer = UV2.x;
	v_local = VERTEX;
}

vec3 globe(vec3 view_local, vec3 n_local) {
	// Looks into the sphere: three shells of drifting flakes over a dim blue haze.
	vec3 c = mix(vec3(0.015, 0.03, 0.07), vec3(0.16, 0.24, 0.36), clamp(n_local.y * -0.6 + 0.5, 0.0, 1.0));
	for (int i = 0; i < 3; i++) {
		vec3 p = n_local - view_local * (0.15 + 0.4 * float(i)); // a sheet deeper inside
		float swirl = TIME * (0.8 - 0.2 * float(i)) + p.y * 1.5;
		float cs = cos(swirl);
		float sn = sin(swirl);
		vec3 q = vec3(p.x * cs - p.z * sn, p.y + TIME * 0.10, p.x * sn + p.z * cs) * (4.5 + 1.5 * float(i));
		vec3 id = floor(q);
		float r = hash31(id + float(i) * 17.0);
		vec3 o = (vec3(r, fract(r * 57.0), fract(r * 131.0)) - 0.5) * 0.5;
		c += vec3(0.75, 0.88, 1.0) * smoothstep(0.24, 0.10, length(fract(q) - 0.5 - o)) * step(0.35, r) * (0.8 - 0.2 * float(i));
	}
	return c;
}

void fragment() {
	vec4 a = texture(tex_albedo, vec3(UV, v_layer));
	vec3 d = texture(tex_detail, vec3(UV, v_layer)).rgb;
	float s = v_mat.a;
	vec3 tint = COLOR.rgb;
	ALBEDO = tint * a.rgb * 4.67; // the array is normalised to sRGB 0.5
	ROUGHNESS = clamp(a.a * v_mat.g * 2.0, 0.04, 1.0);
	METALLIC = v_mat.r;
	float ao = COLOR.a * mix(1.0, d.b, 0.6);
	AO = ao;
	AO_LIGHT_AFFECT = 0.55;
	NORMAL_MAP = vec3(d.rg, 1.0);
	NORMAL_MAP_DEPTH = 0.8;
	vec3 view_world = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	vec3 emit = tint * v_mat.b * 3.0;
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	if (s > 0.7) { // glossy enamel and lacquer
		SPECULAR = 0.6;
		NORMAL_MAP_DEPTH = 0.15;
	} else if (s > 0.5) { // glass globe
		vec3 nl = normalize(v_local - vec3(0.0, 0.2, 0.0));
		emit += globe((inverse(MODEL_MATRIX) * vec4(-view_world, 0.0)).xyz * -1.0, nl) * 0.55;
		ALBEDO = vec3(0.02, 0.03, 0.05);
		ROUGHNESS = 0.05;
		SPECULAR = 0.8;
		NORMAL_MAP_DEPTH = 0.0;
	} else if (s > 0.3) { // solid ice, slush
		BACKLIGHT = tint * 0.5;
		ALBEDO = mix(ALBEDO * 0.75, vec3(0.8, 0.92, 1.0), fres * 0.6);
		emit += tint * 0.05 * (1.0 - fres);
		SPECULAR = 0.7;
	} else if (s > 0.1) { // snow
		BACKLIGHT = vec3(0.30, 0.36, 0.46);
		ALBEDO = mix(ALBEDO * vec3(0.72, 0.82, 0.97), ALBEDO, smoothstep(0.2, 0.9, ao));
		SPECULAR = 0.3;
		NORMAL_MAP_DEPTH = 1.1;
		emit += vec3(1.0, 0.97, 0.92) * snow_glint(v_local, view_world, length(VERTEX)) * 1.4 * ao;
	}
	EMISSION = emit + vec3(1.0, 0.9, 0.7) * glow * (0.15 + fres);
	ALBEDO *= dim;
}
