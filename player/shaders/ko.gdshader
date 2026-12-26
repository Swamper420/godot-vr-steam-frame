shader_type canvas_item;
// Knocked out: drained, frosted view for desktop and couch players.
uniform float k = 0.0;
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
void fragment() {
	vec2 p = (UV - 0.5) * vec2(1.0, 0.8);
	float n = texture(noise_tex, UV * vec2(1.6, 0.9)).b, r = length(p);
	float frost = smoothstep(0.22, 0.62, r + (n - 0.5) * 0.35);
	COLOR = vec4(mix(vec3(0.30, 0.35, 0.43), vec3(0.74, 0.82, 0.92), frost * n * 1.2), k * mix(0.42, 0.92, frost));
}
