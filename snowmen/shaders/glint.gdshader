shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
// Sniper telegraph: a cold four-point star. Faces the eye, stays upright in the world (no head roll).
varying float v_e;
void vertex() {
	vec3 c = MODEL_MATRIX[3].xyz;
	float s = length(MODEL_MATRIX[0].xyz);
	vec3 f = normalize(CAMERA_POSITION_WORLD - c);
	vec3 r = normalize(cross(vec3(0.0, 1.0, 0.0), f));
	vec3 u = cross(f, r);
	VERTEX = (inverse(MODEL_MATRIX) * vec4(c + (r * VERTEX.x + u * VERTEX.y) * s, 1.0)).xyz;
	v_e = INSTANCE_CUSTOM.x;
}
void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float d = length(p);
	float core = exp(-d * d * 60.0) * 2.2;
	float halo = exp(-d * 5.0) * 0.35;
	float ray = exp(-abs(p.x) * 34.0) * exp(-abs(p.y) * 3.4) + exp(-abs(p.y) * 34.0) * exp(-abs(p.x) * 4.6);
	ALBEDO = vec3(0.72, 0.90, 1.0) * (core + halo + ray) * v_e * smoothstep(1.0, 0.7, d) * 1.6;
}
