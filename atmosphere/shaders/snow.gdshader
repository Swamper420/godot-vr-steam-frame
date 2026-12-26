shader_type spatial;
render_mode world_vertex_coords, depth_draw_opaque, cull_back;
// Ground snow. Vertex COLOR: r = snow depth, g = trodden/slush, b = baked AO.
// Variants are chosen by atmosphere.gd, which inserts #defines after the first line:
//   DEFORM, DEFORM_LAYERS (couch play: one window per player), PARALLAX_STEPS n, SPARKLE, SPINDRIFT
#include "res://atmosphere/shaders/lamps.gdshaderinc"

uniform sampler2D fresh_tex : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;   // slope.xz, height, rough
uniform sampler2D packed_tex : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;  // slope.xz, height, cavity
uniform sampler2D cobble_tex : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;  // slope.xz, height, albedo
uniform sampler2D macro_tex : filter_linear_mipmap, repeat_enable, hint_default_white;               // slope.xz, patches, streaks
uniform sampler2D crystal_tex : filter_nearest, repeat_enable, hint_default_white;

// height m, slope.xz, compaction
#ifdef DEFORM_LAYERS
uniform sampler2DArray deform_map : filter_linear, repeat_enable, hint_default_black;
#define DEFORM_AT(uv, l) textureLod(deform_map, vec3(uv, l), 0.0)
#else
uniform sampler2D deform_one : filter_linear, repeat_enable, hint_default_black;
#define DEFORM_AT(uv, l) textureLod(deform_one, uv, 0.0)
#endif
uniform vec4 deform_win[4];             // centre.xz, 1/half size, 1/texel
uniform float deform_inv = 0.0;         // 1/period, m
uniform int deform_count = 0;
uniform float deform_vertex = 0.0;      // 1 when the terrain is dense enough to be displaced

uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
uniform float sparkle = 1.0;
uniform vec4 spin = vec4(1.0, 0.0, 0.0, 0.0);   // wind dir.xz, scroll m, strength

varying vec4 vcol;
varying vec3 wpos;
varying vec3 wnrm;
varying vec3 glint;                     // x sun glint, y forward scatter, z snowness
const mat2 R1 = mat2(vec2(0.7986, 0.6018), vec2(-0.6018, 0.7986));
const mat2 R2 = mat2(vec2(-0.2079, 0.9781), vec2(-0.9781, -0.2079));

void vertex() {
	vcol = COLOR;
#ifdef DEFORM
	if (deform_vertex > 0.5) {
		for (int i = 0; i < deform_count; i++) {
			vec2 q = abs(VERTEX.xz - deform_win[i].xy) * deform_win[i].z;
			if (max(q.x, q.y) < 0.9)
				VERTEX.y += DEFORM_AT(VERTEX.xz * deform_inv, float(i)).r * smoothstep(0.1, 0.5, COLOR.r);
		}
	}
#endif
	wpos = VERTEX;
	wnrm = NORMAL;
}

void fragment() {
	vec2 p = wpos.xz;
	float dist = length(VERTEX);
	mat3 v2w = mat3(INV_VIEW_MATRIX);
	float fp = max(length(dFdx(p)), length(dFdy(p)));     // pixel footprint on the ground, m
	float depth = vcol.r;
	float tread = vcol.g;
	vec3 Ng = normalize(wnrm);

	// --- footprints and craters
	vec4 df = vec4(0.0);
#ifdef DEFORM
	float dw = 0.0, lay = 0.0, inv_texel = 1.0;
	for (int i = 0; i < deform_count; i++) {
		vec2 q = abs(p - deform_win[i].xy) * deform_win[i].z;
		float w = 1.0 - smoothstep(0.84, 0.98, max(q.x, q.y));
		if (w > dw) { dw = w; lay = float(i); inv_texel = deform_win[i].w; }
	}
	dw *= smoothstep(0.08, 0.45, depth) * mix(1.0, 0.45, tread);
	if (dw > 0.0) {
#if PARALLAX_STEPS > 0
		float pf = 1.0 - smoothstep(5.0, 8.0, dist);
		if (pf > 0.0 && deform_vertex < 0.5) {
			vec3 Vw = v2w * VIEW;                         // per eye: real stereo depth inside the prints
			vec2 dir = -Vw.xz / max(Vw.y, 0.22) * pf;
			float st = 0.17 / float(PARALLAX_STEPS), s = -0.04, gap = 1.0;
			for (int i = 0; i <= PARALLAX_STEPS; i++) {
				gap = -DEFORM_AT((p + dir * s) * deform_inv, lay).r * dw - s;
				if (gap <= 0.0) break;
				s += st;
			}
			if (s > -0.039) {
				float lo = s - st, hi = min(s, 0.14), glo = 0.0, ghi = gap;
				glo = -DEFORM_AT((p + dir * lo) * deform_inv, lay).r * dw - lo;
				for (int i = 0; i < 2; i++) {                 // regula falsi: smooth walls from few steps
					s = mix(lo, hi, clamp(glo / max(glo - ghi, 1e-5), 0.0, 1.0));
					float g = -DEFORM_AT((p + dir * s) * deform_inv, lay).r * dw - s;
					if (g > 0.0) { lo = s; glo = g; } else { hi = s; ghi = g; }
				}
				s = mix(lo, hi, clamp(glo / max(glo - ghi, 1e-5), 0.0, 1.0));
			}
			p += dir * s;
		}
#endif
		df = DEFORM_AT(p * deform_inv, lay) * dw;
		df.yz /= 1.0 + pow(fp * inv_texel * 0.7, 2.0);    // no mips: fade relief before it aliases
	}
#endif

	// --- surface detail, as slopes (-dh/dx, -dh/dz)
	vec4 mac = texture(macro_tex, p / 17.0);
	float patches = texture(macro_tex, R1 * p / 61.0).b * 0.6 + mac.b * 0.4;
	vec4 f1 = texture(fresh_tex, p / 1.9);
	vec4 f2 = texture(fresh_tex, R1 * p / 0.47);
	vec2 slope = (mac.rg * 2.0 - 1.0) * 0.20 * smoothstep(0.15, 0.6, depth);
	float untouched = 1.0 - max(df.a, tread * 0.7);
	vec2 fs = (f1.rg * 2.0 - 1.0) * 1.0 + ((f2.rg * 2.0 - 1.0) * R1) * 0.85;
	float fh = f1.b * 0.65 + f2.b * 0.35;
	vec3 alb = mix(vec3(0.80, 0.84, 0.90), vec3(0.93, 0.945, 0.96), smoothstep(0.2, 0.7, fh));
	float rough = 0.92, spec = 0.18, cav = mix(0.60, 1.0, smoothstep(0.15, 0.65, fh)), snowness = 1.0;
	slope += fs * mix(0.55, 1.0, untouched);

	// trodden street: scanned boot-packed snow, two rotated layers swapped by height so nothing repeats
	float pw = smoothstep(0.12, 0.62, tread + (0.5 - fh) * 0.45 + (patches - 0.5) * 0.35);
	if (pw > 0.003) {
		vec4 a = texture(packed_tex, p / 2.13);
		vec4 b = texture(packed_tex, R2 * p / 2.31 + 0.37);
		float m = smoothstep(-0.12, 0.12, (mac.b - 0.5) * 1.6 + (b.b - a.b) * 0.35);
		vec2 ps = mix(a.rg * 2.0 - 1.0, (b.rg * 2.0 - 1.0) * R2, m);
		vec2 hc = mix(a.ba, b.ba, m);
		slope = mix(slope, slope * 0.35 + ps * 0.95, pw);
		vec3 pc = mix(vec3(0.50, 0.53, 0.58), vec3(0.83, 0.86, 0.90), smoothstep(0.0, 0.75, hc.y * 0.6 + hc.x * 0.4));
		alb = mix(alb, pc, pw);
		cav = mix(cav, mix(0.62, 1.0, hc.y), pw);
		rough = mix(rough, 0.72, pw);
		// polished ice where many feet have been
		float ice = smoothstep(0.52, 0.66, patches + (tread - 0.75) * 0.5 - hc.x * 0.22) * smoothstep(0.55, 0.85, tread);
		alb = mix(alb, vec3(0.42, 0.50, 0.58), ice * 0.55);
		rough = mix(rough, 0.20, ice);
		spec = mix(spec, 0.5, ice);
		slope *= mix(1.0, 0.30, ice);
		snowness -= ice * 0.8 + pw * 0.15;
		// bare setts, wet, poking through thin slush
		float lack = smoothstep(0.20, 0.02, depth);
		if (lack > 0.01) {
			vec4 c = texture(cobble_tex, p / 2.5);
			float bare = smoothstep(0.35, 0.60, lack * 1.25 + (c.b - 0.62) * 0.7 - hc.x * 0.35);
			float slush = smoothstep(0.0, 0.5, lack) * (1.0 - bare);
			alb = mix(alb, vec3(0.30, 0.31, 0.32) * mix(0.7, 1.3, hc.y), slush * 0.75);
			rough = mix(rough, 0.32, slush * 0.7);
			spec = mix(spec, 0.5, slush);
			alb = mix(alb, vec3(0.115, 0.110, 0.108) * (0.35 + c.a), bare);
			slope = mix(slope, (c.rg * 2.0 - 1.0) * 0.9, bare);
			rough = mix(rough, mix(0.22, 0.55, c.a), bare);
			spec = mix(spec, 0.5, bare);
			cav = mix(cav, mix(0.35, 1.0, c.b), bare);
			snowness *= 1.0 - max(bare, slush * 0.7);
		}
	}

	// footprints: compacted floor, bluer with depth
	float hole = clamp(-df.r * 11.0, 0.0, 1.0);
	slope = slope * (1.0 - df.a * 0.45) + df.yz * 1.15;
	alb = mix(alb, alb * vec3(0.70, 0.81, 0.95), hole * snowness);
	rough = mix(rough, 0.75, df.a * 0.6);

#ifdef SPINDRIFT
	vec2 wd = spin.xy;
	vec2 wp = vec2(dot(p, wd), dot(p, vec2(-wd.y, wd.x)));
	wp.y += sin(wp.x * 0.35 + spin.z * 0.12) * 0.35;
	float s1 = texture(macro_tex, vec2(wp.x - spin.z, wp.y * 1.6).yx / 9.0).a;
	float s2 = texture(macro_tex, vec2(wp.x - spin.z * 1.35, wp.y * 1.25 + 3.1).yx / 21.0).a;
	float drift = smoothstep(0.50, 0.92, s1 * 0.55 + s2 * 0.55) * spin.w;
	alb = mix(alb, vec3(0.95, 0.965, 0.98), drift * 0.85);
	slope *= 1.0 - drift * 0.75;
	hole *= 1.0 - drift;
	cav = mix(cav, 1.0, drift);
	rough = mix(rough, 0.95, drift);
	snowness = mix(snowness, 1.0, drift);
#endif

	vec3 N = normalize(vec3(Ng.x + slope.x * Ng.y, Ng.y, Ng.z + slope.y * Ng.y));
	float occ = vcol.b * cav * (1.0 - hole * 0.45);

	// --- lamps
	vec4 lm = lamp_sample(p);
	vec3 irr = lamp_irradiance(lm, N, 0.28 * snowness) * mix(1.0, occ, 0.6);

	glint = vec3(0.0, 0.0, snowness);
	vec3 Vc = v2w * normalize(-VERTEX);                   // head centre: both eyes see the same crystals
	float fres = pow(1.0 - clamp(dot(N, Vc), 0.0, 1.0), 4.0);
	glint.y = fres * max(dot(-Vc, sun_dir), 0.0) * snowness;  // light carried forward through the grains
#ifdef SPARKLE
	float gf = (1.0 - smoothstep(9.0, 20.0, dist)) * snowness * sparkle * (1.0 - df.a * 0.5);
	if (gf > 0.0) {
		// crystals live on a world grid; the grid doubles with distance so each stays about a pixel wide
		float l = log2(max(fp * 2.6, 0.007));
		float lf = fract(l), cell = exp2(floor(l));
		vec3 Hs = normalize(sun_dir + Vc), Hl = normalize(lm.rgb + Vc * (lm.a + 1e-3) + 1e-5);
		for (int i = 0; i < 2; i++) {
			vec2 g = p / cell;
			vec4 r = texelFetch(crystal_tex, ivec2(floor(g)) & ivec2(255), 0);
			vec2 c = 0.3 + 0.4 * fract(r.ba * 7.13);
			float k = smoothstep(0.24, 0.06, length(fract(g) - c)) * (i == 0 ? 1.0 - lf : lf);
			vec3 facet = normalize(vec3(r.x * 2.0 - 1.0, 0.9, r.y * 2.0 - 1.0));
			float b = 0.05 + r.b * r.b * r.b * 1.4;
			glint.x += k * b * smoothstep(0.9915, 0.9995, dot(facet, Hs));
			irr += lamp_color * lm.a * k * b * gf * 9.0 * smoothstep(0.9915, 0.9995, dot(facet, Hl));
			cell *= 2.0;
		}
		glint.x *= gf;
	}
#endif
	ALBEDO = alb;
	ROUGHNESS = rough;
	SPECULAR = spec;
	METALLIC = 0.0;
	NORMAL = normalize((VIEW_MATRIX * vec4(N, 0.0)).xyz);
	AO = occ;
	EMISSION = alb * irr;
}

void light() {
	float nl = dot(NORMAL, LIGHT);
	// light bleeds past the terminator, blue furthest: soft cold shadows
	vec3 w = vec3(0.16, 0.24, 0.36) * glint.z;
	vec3 wrapped = max((vec3(nl) + w) / ((1.0 + w) * (1.0 + w)), 0.0);
	vec3 at = pow(vec3(ATTENUATION), vec3(1.25, 1.0, 0.8));
	DIFFUSE_LIGHT += LIGHT_COLOR * wrapped * at / PI;
	if (LIGHT_IS_DIRECTIONAL) {
		SPECULAR_LIGHT += LIGHT_COLOR * ATTENUATION * (glint.x * 3.5 + glint.y * 0.35);
	}
	vec3 H = normalize(LIGHT + VIEW);
	float a2 = ROUGHNESS * ROUGHNESS * ROUGHNESS * ROUGHNESS + 1e-4;
	float nh = max(dot(NORMAL, H), 0.0);
	float dn = nh * nh * (a2 - 1.0) + 1.0;
	SPECULAR_LIGHT += LIGHT_COLOR * ATTENUATION * max(nl, 0.0) * min(a2 / (dn * dn), 30.0) * 0.012 * (1.0 - glint.z * 0.7);
}
