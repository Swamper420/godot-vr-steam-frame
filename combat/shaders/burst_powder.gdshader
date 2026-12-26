shader_type spatial;
render_mode skip_vertex_transform, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
#include "burst_lib.gdshaderinc"
uniform sampler2D powder : hint_default_white, filter_linear_mipmap, repeat_disable;

varying vec2 v_uv;
varying vec4 v_fade;       // wall distance, floor distance, alpha, erosion
varying flat vec4 v_tint;  // rgb, is grain sheet
varying flat vec2 v_rot;
varying flat float v_soft;
varying flat vec3 v_lit;

void vertex() {
	float size = MODEL_MATRIX[2].x, t = max(now - MODEL_MATRIX[2].y, 0.0), seed = MODEL_MATRIX[2].z;
	vec3 n = MODEL_MATRIX[0].xyz, vin = MODEL_MATRIX[1].xyz, o = MODEL_MATRIX[3].xyz;
	int type = int(COLOR.a + 0.5);
	bool grain = UV2.y > 0.5;
	float amount = INSTANCE_CUSTOM.w;
	vec3 r1 = hash3(vec3(UV2.x + 200.0, seed * 31.0, 1.0)), r2 = hash3(vec3(UV2.x + 200.0, seed * 17.0, 5.0));
	vec3 a, b;
	frame_of(n, a, b);
	float speed = length(vin) * INSTANCE_CUSTOM.z;
	float ang = r1.x * TAU_;
	vec3 radial = a * cos(ang) + b * sin(ang);
	vec3 vt = vin - n * dot(vin, n);
	bool blast = type == 5;
	float life = blast ? mix(1.6, 3.4, r2.x) : (grain ? mix(0.22, 0.55, r2.x) : mix(0.4, 1.3, r2.x * r2.x));
	// sprays stay centred on the hit and grow; the haze barely leaves it
	vec3 v = radial * speed * (grain ? 0.02 : mix(0.02, 0.10, r1.y)) + n * speed * mix(0.015, grain ? 0.10 : 0.07, r1.z) + vt * mix(0.05, 0.2, r2.y) * INSTANCE_CUSTOM.z;
	if (blast) v = (radial * mix(0.1, 1.0, r1.y) + n * mix(0.1, 0.9, r1.z)) * speed * 0.8;
	float k = blast ? 3.6 : (grain ? 3.5 : 6.5);
	vec3 vterm = vec3(0.0, grain ? -1.6 : -0.28, 0.0) + wind * (grain ? 0.3 : 0.75);
	vec3 c = drag_pos(o + (radial * r1.y * 0.7 + n * 0.6) * size, v, vterm, k, t);
	float x = clamp(t / life, 0.0, 1.0);
	float grow = 1.0 - exp(-t * (blast ? 3.5 : 7.0));
	float cap = grain && !blast ? pow(0.07 / max(size, 0.07), 0.7) : 1.0;     // specks stay specks on big bursts
	float rad = size * mix(grain ? 0.8 : 1.2, (grain ? (blast ? 3.6 : 9.0 * cap) : 3.4) * mix(0.55, 1.25, r2.z), grow) + (blast ? 0.0 : t * 0.05);
	c += n * rad * 0.35;
	vec3 cam = (INV_VIEW_MATRIX * vec4(EYE_OFFSET, 1.0)).xyz;
	vec3 to = normalize(cam - c);
	vec3 right = normalize(cross(vec3(0.0, 1.0, 0.0), to) + vec3(1e-5, 0.0, 0.0));
	vec3 up = cross(to, right);
	float rot = r2.y * TAU_ + (r1.x - 0.5) * t * 0.8;
	vec2 cr = vec2(cos(rot), sin(rot));
	vec2 q = vec2(UV.x * cr.x - UV.y * cr.y, UV.x * cr.y + UV.y * cr.x);
	vec3 wp = c + (right * q.x + up * q.y) * rad;
	bool dead = size <= 0.0 || t >= life || r1.z * 0.9 > amount || amount <= 0.0;
	float d = distance(cam, c);
	float alpha = (grain ? (blast ? 0.6 : 0.95) : (blast ? 0.62 : 0.34)) * pow(1.0 - x, grain ? 1.0 : 1.5) * smoothstep(rad * 0.4, rad * 1.4 + 0.12, d);
	dead = dead || alpha < 0.004;
	v_fade = vec4(dot(wp - o, n), wp.y - INSTANCE_CUSTOM.x, alpha, grain ? x * 0.35 : x * 0.4);
	v_soft = clamp(rad * 0.4, 0.01, 0.4);
	v_tint = vec4(COLOR.rgb, grain ? 1.0 : 0.0);
	v_rot = cr;
	float cell = floor(r2.z * 3.999);
	v_uv = (UV * 0.49 + 0.5 + vec2(mod(cell, 2.0), floor(cell * 0.5))) * 0.5;
	v_lit = lamp_color * lamp_at(c).a * 0.62;
	VERTEX = dead ? vec3(0.0) : (VIEW_MATRIX * vec4(wp, 1.0)).xyz;
	vec3 sph = normalize(right * q.x * 0.6 + up * (q.y * 0.6 + 0.7) + to * 0.4);
	NORMAL = (VIEW_MATRIX * vec4(sph, 0.0)).xyz;
}

void fragment() {
	vec4 s = texture(powder, v_uv);
	float planes = smoothstep(0.0, v_soft, v_fade.x) * smoothstep(0.0, v_soft, v_fade.y + v_soft * 0.3);
	float dens = v_tint.a > 0.5 ? smoothstep(v_fade.w, v_fade.w + 0.3, s.g)
			: smoothstep(v_fade.w * 0.7, v_fade.w * 0.7 + 0.55, s.r);
	vec2 b = s.ba * 2.0 - 1.0;
	b = vec2(b.x * v_rot.x + b.y * v_rot.y, -b.x * v_rot.y + b.y * v_rot.x);
	NORMAL = normalize(NORMAL + vec3(b, 0.0) * 0.35);
	ALBEDO = v_tint.rgb;
	EMISSION = v_tint.rgb * v_lit;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	ALPHA = clamp(dens * v_fade.z * planes, 0.0, 1.0);
}

void light() {
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION / PI * (0.62 + 0.22 * dot(NORMAL, LIGHT))   /* thin cloud: light comes out on every side */;
}
