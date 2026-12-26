shader_type spatial;
// Soft vapour puff. Billboard faces the camera position (not its roll) so it is calm in VR.
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform vec4 tone : source_color = vec4(0.78, 0.86, 1.0, 0.16);
varying float seed;
void vertex() {
	vec3 c = MODEL_MATRIX[3].xyz;
	vec3 f = normalize(CAMERA_POSITION_WORLD - c);
	vec3 r = normalize(cross(vec3(0.0, 1.0, 0.0), f)), u = cross(f, r);
	float sc = length(MODEL_MATRIX[0].xyz), a = INSTANCE_CUSTOM.x;
	vec2 p = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a))) * VERTEX.xy * sc;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(c + r * p.x + u * p.y, 1.0);
	seed = float(INSTANCE_ID % 7) * 0.37;
}
void fragment() {
	vec2 d = UV - 0.5; float r = 1.0 - smoothstep(0.08, 0.5, length(d));
	float n = texture(noise_tex, UV * 0.42 + seed).b;
	ALBEDO = tone.rgb; ALPHA = tone.a * COLOR.a * r * smoothstep(0.15, 0.85, n + r * 0.35);
}
