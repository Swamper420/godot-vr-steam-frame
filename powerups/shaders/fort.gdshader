shader_type spatial;
// Snow wall bricks (MultiMesh). INSTANCE_CUSTOM = health 0..1, seed, occlusion at the foot, wetness.
#include "res://powerups/shaders/prop.gdshaderinc"
varying flat vec4 c;
varying vec3 w;
varying vec3 nw;
varying float foot;
varying vec3 cell;

float lump(vec3 p) {
	return sin(p.x * 7.1 + p.y * 3.3) * cos(p.z * 6.3 - p.y * 5.1) + 0.55 * sin(p.x * 17.0 + p.z * 13.0) * cos(p.y * 15.0 + p.x * 4.0);
}

void vertex() {
	c = INSTANCE_CUSTOM;
	vec3 s = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	vec3 n = normalize(mat3(MODEL_MATRIX) * (NORMAL / max(s * s, vec3(1e-5))));
	w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 q = w + c.y * 3.0;
	float worn = 1.0 - c.x;
	float amp = 0.024 + 0.035 * worn;
	w += n * lump(q) * amp - n * worn * 0.035 * (0.5 + 0.5 * sin(q.x * 23.0 + q.y * 31.0));
	float e = 0.03;
	vec3 g = vec3(lump(q + vec3(e, 0, 0)), lump(q + vec3(0, e, 0)), lump(q + vec3(0, 0, e))) - lump(q);
	nw = normalize(n - (g - n * dot(g, n)) / e * amp * 0.8);
	foot = VERTEX.y + 0.5;
	cell = VERTEX * 2.0;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(w, 1.0)).xyz;
	NORMAL = normalize(transpose(mat3(MODEL_MATRIX)) * nw);
}

void fragment() {
	vec3 n = normalize(nw);
	vec3 an = pow(abs(n), vec3(4.0));
	an /= an.x + an.y + an.z;
	vec3 dx = texture(tex_detail, vec3(w.zy * 1.5, 3.0)).rgb;
	vec3 dy = texture(tex_detail, vec3(w.xz * 1.5, 3.0)).rgb;
	vec3 dz = texture(tex_detail, vec3(w.xy * 1.5, 3.0)).rgb;
	vec3 fz = texture(tex_detail, vec3(w.xy * 6.0 + w.z * 3.0, 3.0)).rgb;
	float cav = dx.b * an.x + dy.b * an.y + dz.b * an.z;
	vec3 bump = vec3(0.0, dx.g - 0.5, dx.r - 0.5) * an.x + vec3(dy.r - 0.5, 0.0, dy.g - 0.5) * an.y + vec3(dz.rg - 0.5, 0.0) * an.z;
	bump += vec3(fz.rg - 0.5, 0.0) * 0.5;
	vec3 n2 = normalize(n + bump * 1.5);
	NORMAL = normalize((VIEW_MATRIX * vec4(n2, 0.0)).xyz);
	float ao = mix(1.0 - 0.6 * c.z, 1.0, smoothstep(0.0, 0.8, foot)) * mix(1.0, cav, 0.8);
	// packed snow is dark in the joints between bricks, on the faces that meet a neighbour
	vec2 joint = smoothstep(vec2(0.72), vec2(1.0), abs(cell.xy) + (cav - 0.86) * 0.5);
	ao *= 1.0 - 0.32 * max(joint.x, joint.y * (1.0 - c.w)) * smoothstep(0.2, 0.0, abs(cell.z) - 0.95);
	vec3 snow = vec3(0.86, 0.9, 0.97);
	ALBEDO = mix(snow * vec3(0.62, 0.78, 1.0), snow, smoothstep(0.35, 0.9, ao));
	ROUGHNESS = 0.86;
	SPECULAR = 0.3;
	BACKLIGHT = vec3(0.28, 0.35, 0.46);
	AO = ao;
	AO_LIGHT_AFFECT = 0.45;
	vec3 view_world = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	EMISSION = vec3(1.0, 0.97, 0.92) * snow_glint(w, view_world, length(VERTEX)) * 1.2 * ao;
}
