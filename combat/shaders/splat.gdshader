shader_type spatial;
render_mode skip_vertex_transform, shadows_disabled;
#include "snow_lib.gdshaderinc"
// Snow stuck to a surface: a disc lifted by a height map.
//   basis.x/y = scaled tangents   basis.z = normal * thickness   origin = contact point
//   COLOR  = how far the surface falls away at the rim in +x -x +y -y (metres)
//   CUSTOM = (birth, variant + 4*type + 64*slides, removal time, slide limit)
uniform float now = 0.0;
uniform sampler2D atlas : hint_default_black, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D detail : hint_default_white, filter_linear_mipmap, repeat_enable;

varying vec2 v_uv;
varying vec3 v_wp;
varying flat vec3 v_tx;
varying flat vec3 v_ty;
varying flat vec3 v_n;
varying flat vec4 v_info;   // type, thin 0..1, threshold, relief
varying vec3 v_glint;
varying float v_foot;
varying flat vec4 v_lamp;

void vertex() {
	vec3 X = MODEL_MATRIX[0].xyz, Y = MODEL_MATRIX[1].xyz, Z = MODEL_MATRIX[2].xyz, o = MODEL_MATRIX[3].xyz;
	float thick = length(Z), size = length(Y);
	vec3 n = Z / max(thick, 1e-5);
	float code = INSTANCE_CUSTOM.y;
	float slides = floor(code / 64.0);
	code -= slides * 64.0;
	float type = floor(code / 4.0), var = code - type * 4.0;
	float t = max(now - INSTANCE_CUSTOM.x, 0.0);
	vec2 p = VERTEX.xy;
	v_uv = (p * 0.495 + 0.5 + vec2(mod(var, 2.0), floor(var * 0.5))) * 0.5;
	float pop = 1.0 - 0.45 * exp(-t * 38.0);                    // spreads as it lands
	float steep = 1.0 - abs(n.y);
	float thin = 1.0 - 0.42 * smoothstep(3.0, 100.0, t);
	vec3 down = normalize(vec3(0.0, -1.0, 0.0) + n * n.y + vec3(0.0, -1e-4, 0.0));
	float slide = steep * 0.012 * smoothstep(1.0, 40.0, t);
	if (slides > 0.5) {                                         // wet glass: lets go, sticks, lets go
		float s = max(t - 0.5, 0.0);
		float seed = hash1(INSTANCE_CUSTOM.x);
		float run = s * mix(0.02, 0.05, seed) + 0.018 * sin(s * 1.7 + seed * 9.0) - 0.018 * sin(seed * 9.0);
		slide = steep * min(max(run, 0.0), INSTANCE_CUSTOM.w);
		thin *= 1.0 - 0.45 * smoothstep(0.0, 14.0, t);
	}
	float gone = 1.0 - smoothstep(INSTANCE_CUSTOM.z - 0.6, INSTANCE_CUSTOM.z, now);
	float h = textureLod(atlas, v_uv, 1.0).r;
	float along = dot(X * p.x + Y * p.y, -down);                // drags a thinner tail above itself
	vec4 sag = COLOR;
	float bend = (p.x > 0.0 ? sag.r : sag.g) * p.x * p.x + (p.y > 0.0 ? sag.b : sag.a) * p.y * p.y;
	vec3 wp = o + (X * p.x + Y * p.y) * pop - n * bend + n * (0.0012 + thick * h * thin * (1.35 - 0.35 * pop))
			+ down * (slide * (slides > 0.5 ? 1.0 - 0.22 * clamp(along / size, 0.0, 1.0) : 1.0));
	v_info = vec4(type, thin * gone, 0.045 + 0.2 * (1.0 - thin * gone), thick / max(size, 1e-4));
	v_tx = normalize(X);
	v_ty = Y / max(size, 1e-5);
	v_n = n;
	v_wp = wp;
	v_lamp = lamp_at(o + n * 0.05);
	bool dead = size <= 1e-4 || gone <= 0.0;
	VERTEX = dead ? vec3(0.0) : (VIEW_MATRIX * vec4(wp, 1.0)).xyz;
	NORMAL = (VIEW_MATRIX * vec4(n, 0.0)).xyz;
}

void fragment() {
	vec4 s = texture(atlas, v_uv);
	if (s.r < v_info.z) discard;
	float edge = smoothstep(v_info.z, v_info.z + 0.16, s.r);
	vec2 bump = (s.gb * 2.0 - 1.0) * (1.0 + v_info.w * 1.2);
	vec2 duv = vec2(dot(v_wp, v_tx), dot(v_wp, v_ty)) * 11.0;
	vec4 d = texture(detail, duv);
	bump += (d.xy * 2.0 - 1.0) * 0.45;
	vec3 wn = normalize(v_tx * bump.x + v_ty * bump.y + v_n);
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	int type = int(v_info.x + 0.5);
	float ao = min(s.a * 1.22, 1.0) * mix(0.7, 1.0, d.b) * mix(0.72, 1.0, edge);
	vec3 col = mix(vec3(0.74, 0.82, 0.92), vec3(0.93, 0.945, 0.96), clamp(edge * 0.6 + d.b * 0.5, 0.0, 1.0));
	float rough = 0.9, spec = 0.22;
	if (type == 1) { col = mix(vec3(0.42, 0.55, 0.62), vec3(0.86, 0.92, 0.95), s.r); rough = 0.22; spec = 0.6; }
	if (type == 6) { col = mix(vec3(0.17, 0.185, 0.195), vec3(0.48, 0.52, 0.55), s.r * 0.7 + d.b * 0.3); rough = 0.2; spec = 0.5; }
	v_glint = v_wp / 0.0011;
	v_foot = length(fwidth(v_wp)) / 0.0011;
	ALBEDO = col;
	ROUGHNESS = rough;
	SPECULAR = spec;
	EMISSION = col * lamp_light(v_lamp, wn, 0.3) * mix(1.0, ao, 0.7);
	AO = ao;
	AO_LIGHT_AFFECT = 0.55;
}

void light() {
	vec3 lc = LIGHT_COLOR * ATTENUATION / PI;
	float ndl = dot(NORMAL, LIGHT);
	DIFFUSE_LIGHT += lc * snow_wrap(ndl, v_info.x > 5.5 ? 0.1 : 0.35);
	vec3 h = normalize(LIGHT + VIEW);
	if (v_info.x > 5.5 || (v_info.x > 0.5 && v_info.x < 1.5)) SPECULAR_LIGHT += lc * pow(max(dot(NORMAL, h), 0.0), 120.0) * 5.0 * step(0.0, ndl);
	else SPECULAR_LIGHT += lc * snow_glint(v_glint, v_foot, (INV_VIEW_MATRIX * vec4(h, 0.0)).xyz) * 9.0 * smoothstep(0.0, 0.3, ndl);
}
