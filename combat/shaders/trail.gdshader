shader_type spatial;
render_mode skip_vertex_transform, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
#include "snow_lib.gdshaderinc"
// Powder shed by a ball: a ribbon laid along the path already flown. Same instance data as ball.
uniform float now = 0.0;
uniform float strength = 1.0;
uniform sampler2D powder : hint_default_white, filter_linear_mipmap, repeat_enable;

varying vec4 v_uv;       // across, metres along, tail fraction, seed
varying float v_alpha;
varying flat vec3 v_tint;
varying vec3 v_lit;

void vertex() {
	float t = max(now, INSTANCE_CUSTOM.w);
	float r = COLOR.r;
	int type = int(floor(COLOR.g));
	vec3 p0 = MODEL_MATRIX[3].xyz, v0 = MODEL_MATRIX[0].xyz, v1 = MODEL_MATRIX[1].xyz;
	vec3 p1 = p0 + MODEL_MATRIX[2].xyz;
	float len = type == 2 ? 0.26 : (type >= 4 && type != 6 ? 0.2 : 0.14);
	float tail = max(t - len, INSTANCE_CUSTOM.w);
	float head = min(t, COLOR.a);
	float at = mix(head, min(tail, head), UV.y);
	float s = at - COLOR.b;
	vec3 c = flight_pos(p0, v0, p1, v1, s);
	vec3 vel = v0 + (v1 - v0) * (s / H);
	float speed = length(vel);
	float age = t - at;
	c += (hash3(vec3(floor(at * 40.0), COLOR.g * 9.0, 1.0)) - 0.5) * age * 0.12;
	c.y -= age * age * 1.2;
	vec3 cam = (INV_VIEW_MATRIX * vec4(EYE_OFFSET, 1.0)).xyz;
	vec3 side = normalize(cross(vel, cam - c) + vec3(1e-5, 0.0, 0.0));
	float width = r * mix(0.8, 1.5, UV.y);
	c += side * UV.x * width;
	bool dead = r <= 0.0 || strength <= 0.0 || head - min(tail, head) < 0.004 || speed < 2.0;
	// do not smear across the viewer's face when the ball leaves their own hand
	float near = smoothstep(0.35, 1.3, distance(cam, c));
	v_uv = vec4(UV.x, at * speed, UV.y, fract(COLOR.g));
	v_alpha = strength * near * smoothstep(3.0, 14.0, speed) * (type == 1 ? 0.35 : 1.0);
	v_tint = type == 6 ? vec3(0.45, 0.5, 0.54) : vec3(0.93, 0.95, 0.98);
	v_lit = lamp_color * lamp_at(c).a * 0.6;
	VERTEX = dead ? vec3(0.0) : (VIEW_MATRIX * vec4(c, 1.0)).xyz;
	NORMAL = normalize((VIEW_MATRIX * vec4(cam - c, 0.0)).xyz + vec3(0.0, 0.3, 0.0));
}

void fragment() {
	vec2 uv = vec2(v_uv.x * 0.11 + 0.25 + v_uv.w, v_uv.y * 0.27 + v_uv.w);
	float body = texture(powder, uv).r;
	float specks = texture(powder, vec2(v_uv.y * 0.55 + v_uv.w * 3.0, 0.36 + v_uv.x * 0.05)).g;
	float across = 1.0 - v_uv.x * v_uv.x;
	float fade = (1.0 - v_uv.z) * (1.0 - v_uv.z);
	ALBEDO = v_tint;
	EMISSION = v_tint * v_lit;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	ALPHA = clamp((across * across * (0.07 + body * 0.34) + specks * across * 0.8) * fade * v_alpha, 0.0, 1.0);
}

void light() {
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION / PI * (0.6 + 0.2 * dot(NORMAL, LIGHT));
}
