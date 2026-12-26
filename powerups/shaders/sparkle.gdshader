shader_type spatial;
render_mode unshaded, blend_premul_alpha, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
// Glints and steam for every pickup in one MultiMesh. Billboards stay upright when the head rolls.
// INSTANCE_CUSTOM = kind (0 glint, 1 steam), seed, size, strength; COLOR = tint
uniform float ambient = 0.35;
varying flat vec4 c;
varying float life;

void vertex() {
	c = INSTANCE_CUSTOM;
	vec3 base = MODEL_MATRIX[3].xyz;
	vec3 to_cam = CAMERA_POSITION_WORLD - base;
	float dist = length(to_cam);
	vec3 right = normalize(cross(vec3(0.0, 1.0, 0.0), to_cam));
	vec3 up = normalize(cross(to_cam, right));
	vec2 q = VERTEX.xy;
	float size = c.z;
	if (c.x > 0.5) {
		life = fract(TIME * 0.32 + c.y);
		base += vec3(sin(TIME * 0.9 + c.y * 9.0 + life * 3.0) * 0.05 * life, life * 0.42, cos(TIME * 0.7 + c.y * 5.0) * 0.04 * life);
		size *= 0.45 + 1.3 * life;
		float a = c.y * 40.0 + life * 1.2;
		q = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a))) * q;
	} else {
		float t = fract(TIME * 0.21 + c.y);
		life = smoothstep(0.0, 0.035, t) * smoothstep(0.11, 0.035, t);
		size *= clamp(dist * 0.16, 0.6, 3.5) * (0.4 + 0.6 * life); // stays findable down a long street
	}
	size *= step(0.001, c.w);
	vec3 p = base + (right * q.x + up * q.y) * size;
	POSITION = PROJECTION_MATRIX * (VIEW_MATRIX * vec4(p, 1.0));
	if (life <= 0.0) POSITION = vec4(2.0, 2.0, 2.0, 1.0);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	if (c.x > 0.5) {
		float a = smoothstep(1.0, 0.0, r);
		a *= a * smoothstep(0.0, 0.2, life) * smoothstep(1.0, 0.35, life) * 0.6 * c.w;
		ALBEDO = COLOR.rgb * ambient * a;
		ALPHA = a;
	} else {
		float star = max(0.0, 1.0 - r) * (0.018 / (abs(p.x) + 0.018) + 0.018 / (abs(p.y) + 0.018)) + 0.6 * smoothstep(0.16, 0.0, r);
		ALBEDO = COLOR.rgb * star * life * c.w;
		ALPHA = 0.0;
	}
}
