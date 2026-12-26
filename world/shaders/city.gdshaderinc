// One material for the whole city: every surface is a layer of the same two texture arrays, so a chunk of
// buildings + props is a single draw call. CUSTOM0.x packs layer | snow << 6 | emission << 10 | flags << 15.
#include "res://world/shaders/light_volume.gdshaderinc"
uniform sampler2DArray albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;  // rgb, a = cavity (alpha for foliage)
uniform sampler2DArray surface_tex : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white; // rg normal, b rough, a metal (snow mask for foliage)
uniform float snow_amount = 1.0;
const float SNOW_LAYER = 18.0;
varying flat vec4 info;      // layer, snow, emission, flags
varying vec3 wpos;
varying vec3 wnrm;

float vnoise(vec2 p) {
	vec2 i = floor(p), f = fract(p); f = f * f * (3.0 - 2.0 * f);
	vec4 h = fract(sin(vec4(0.0, 1.0, 157.0, 158.0) + dot(i, vec2(1.0, 157.0))) * 43758.5453);
	return mix(mix(h.x, h.y, f.x), mix(h.z, h.w, f.x), f.y);
}

void vertex() {
	int k = int(CUSTOM0.x + 0.5);
	info = vec4(float(k & 63), float((k >> 6) & 15) / 15.0, float((k >> 10) & 31) / 31.0, float(k >> 15));
	wpos = VERTEX;
	wnrm = NORMAL;
#ifdef FOLIAGE
	float sway = COLOR.a * COLOR.a * 0.03;
	VERTEX += vec3(sin(TIME * 1.1 + wpos.x * 0.7 + wpos.y), 0.0, sin(TIME * 0.9 + wpos.z * 0.6 + wpos.y * 0.7)) * sway;
#endif
}

void fragment() {
	vec4 al = texture(albedo_tex, vec3(UV, info.x));
	vec4 su = texture(surface_tex, vec3(UV, info.x));
	vec3 Ng = normalize(wnrm);
#ifdef FOLIAGE
	if (!FRONT_FACING) Ng = normalize(vec3(Ng.x, -abs(Ng.y) * 0.4, Ng.z));
	ALPHA = clamp((al.a - 0.42) / max(fwidth(al.a), 0.001) + 0.5, 0.0, 1.0);
	ALPHA_SCISSOR_THRESHOLD = 0.5;
#endif
	// tangent frame from derivatives: no tangents stored
	vec3 p1 = dFdx(wpos), p2 = dFdy(wpos);
	vec2 u1 = dFdx(UV), u2 = dFdy(UV);
	vec3 c2 = cross(p2, Ng), c1 = cross(Ng, p1);
	vec3 T = c2 * u1.x + c1 * u2.x, B = c2 * u1.y + c1 * u2.y;
	float inv = inversesqrt(max(max(dot(T, T), dot(B, B)), 1e-20)) * sign(dot(cross(p1, p2), Ng) + 1e-20);
	vec2 nt = (su.rg * 2.0 - 1.0);
	vec3 N = normalize(Ng + (T * nt.x - B * nt.y) * inv);

	vec3 base = al.rgb * COLOR.rgb;
	float rough = su.b, metal = su.a, spec = 0.4;
	float cav = al.a, ao = COLOR.a;
#ifdef FOLIAGE
	float mask = su.a;
	metal = 0.0; cav = 1.0;
	float cover = smoothstep(0.25, 0.7, mask) * smoothstep(-0.05, 0.35, Ng.y) * smoothstep(0.35, 0.6, vnoise(wpos.xz * 1.3 + wpos.y) * 0.5 + COLOR.a * 0.45) * snow_amount;
#else
	// snow settles on whatever faces up, catches on rough ledges, and dusts the windward side of walls
	float n1 = vnoise(wpos.xz * 1.7 + wpos.y * 0.9), n2 = vnoise(wpos.xz * 7.0 + wpos.y * 6.0);
	float up = N.y * 0.55 + Ng.y * 0.55;
	float cover = smoothstep(0.34, 0.60, up + (n1 - 0.5) * 0.30 + (n2 - 0.5) * 0.16);
	float dust = smoothstep(0.62, 1.05, n1 * 0.5 + n2 * 0.28 + N.y * 0.9 + (1.0 - cav) * 0.25 + max(dot(Ng, vec3(0.55, 0.0, 0.35)), 0.0) * 0.32) * 0.55;
	cover = max(cover, dust * step(-0.2, Ng.y)) * info.y * snow_amount;
	if (info.x == SNOW_LAYER) cover = 1.0;
#endif
	if (cover > 0.003) {
		vec2 suv = abs(Ng.y) > 0.4 ? wpos.xz : wpos.zy + wpos.xx;
		vec3 sn = texture(surface_tex, vec3(suv * 0.55, SNOW_LAYER)).rgb;
		vec2 s = (sn.rg * 2.0 - 1.0) * 0.8;
		vec3 Ns = normalize(mix(Ng, vec3(0.0, 1.0, 0.0), 0.18) + vec3(s.x, 0.0, -s.y) * 0.55);
		N = normalize(mix(N, Ns, cover));
		base = mix(base, vec3(0.83, 0.865, 0.915) * mix(0.93, 1.03, sn.b), cover);
		rough = mix(rough, 0.86, cover);
		metal *= 1.0 - cover;
		spec = mix(spec, 0.2, cover);
		cav = mix(cav, 1.0, cover);
	}
	float sky;
	vec3 irr = city_light(wpos, Ng, N, 0.35 * cover, sky);
	float occ = ao * cav;
	ALBEDO = base;
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = spec;
	NORMAL = normalize((VIEW_MATRIX * vec4(N, 0.0)).xyz);
	AO = occ * mix(0.12, 1.0, sky);
	AO_LIGHT_AFFECT = 0.0;
	float em = info.z * info.z * (1.0 - cover);
	EMISSION = base * irr * mix(0.45, 1.0, occ);
	if (em > 0.0) {
		float tw = info.w > 0.5 && info.w < 1.5 ? 0.75 + 0.25 * sin(TIME * 2.1 + wpos.x * 9.0 + wpos.y * 13.0 + wpos.z * 7.0) : 1.0;
		ALBEDO = mix(ALBEDO, COLOR.rgb * 0.6, 0.8);
		EMISSION += COLOR.rgb * em * tw * (0.12 + 2.6 * min(night_level() * 0.6, 1.0));
	}
}
