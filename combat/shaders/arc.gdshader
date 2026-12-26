shader_type spatial;
render_mode unshaded, skip_vertex_transform, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
#include "snow_lib.gdshaderinc"
// Aim arc. One instance per flight window (same basis layout as ball).
//   COLOR = (1 = landing ring, start fraction of the arc, length fraction, ring radius)   CUSTOM = tint, alpha
uniform float now = 0.0;
varying vec2 v_uv;
varying flat vec4 v_c;
varying flat float v_ring;

void vertex() {
	vec3 p0 = MODEL_MATRIX[3].xyz;
	vec3 cam = (INV_VIEW_MATRIX * vec4(EYE_OFFSET, 1.0)).xyz;
	vec3 wp;
	bool dead = false;
	float f = 0.0;
	v_ring = COLOR.r;
	if (COLOR.r > 0.5) {
		vec3 n = MODEL_MATRIX[0].xyz;
		vec3 a = normalize(abs(n.y) < 0.9 ? cross(n, vec3(0.0, 1.0, 0.0)) : cross(n, vec3(1.0, 0.0, 0.0)));
		float r = COLOR.a * (1.0 + 0.08 * sin(now * 5.0));
		wp = p0 + n * 0.02 + (a * VERTEX.x + cross(n, a) * VERTEX.y) * r;
		dead = UV2.y > 0.5;
	} else {
		float s = fract(UV2.x + 0.0);
		vec3 c = flight_pos(p0, MODEL_MATRIX[0].xyz, p0 + MODEL_MATRIX[2].xyz, MODEL_MATRIX[1].xyz, s * H);
		f = COLOR.g + COLOR.b * s;
		dead = f >= 1.0;
		vec3 to = cam - c;
		float d = length(to);
		to /= max(d, 1e-4);
		vec3 right = normalize(cross(vec3(0.0, 1.0, 0.0), to) + vec3(1e-5, 0.0, 0.0));
		// a soft pulse of size runs along the arc towards the target
		float wave = pow(0.5 + 0.5 * cos((f * 3.0 - now * 1.1) * TAU_), 6.0);
		float r = (0.0085 + d * 0.0022) * mix(1.0, 0.65, f) * (1.0 + 0.55 * wave);
		wp = c + (right * VERTEX.x + cross(to, right) * VERTEX.y) * r;
	}
	v_uv = UV;
	v_c = INSTANCE_CUSTOM;
	v_c.a *= smoothstep(0.0, 0.05, f + COLOR.r) * mix(1.0, 0.7, f);
	VERTEX = dead ? vec3(0.0) : (VIEW_MATRIX * vec4(wp, 1.0)).xyz;
}

void fragment() {
	float r = length(v_uv), aa = fwidth(r) * 1.2;
	float a, core;
	if (v_ring > 0.5) {
		a = smoothstep(1.0, 1.0 - aa - 0.04, r) * smoothstep(0.74 - aa, 0.8, r) + smoothstep(0.16 + aa, 0.12, r);
		core = 1.0;
	} else {
		a = smoothstep(1.0, 1.0 - aa - 0.12, r);
		core = smoothstep(0.78, 0.6, r);
	}
	if (a * v_c.a < 0.01) discard;
	ALBEDO = v_c.rgb * mix(0.12, 1.0, core);      // dark rim keeps it readable over snow
	ALPHA = a * v_c.a;
}
