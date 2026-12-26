shader_type canvas_item;
uniform sampler2D map : filter_linear_mipmap, repeat_disable;
uniform vec2 center = vec2(0.5);
uniform vec2 span = vec2(0.3);
uniform float angle = 0.0;
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float ca = cos(angle);
	float sa = sin(angle);
	vec2 q = vec2(p.x * ca - p.y * sa, p.x * sa + p.y * ca);
	vec2 uv = center + q * span * 0.5;
	vec3 c = texture(map, uv).rgb;
	float inside = step(0.0, uv.x) * step(uv.x, 1.0) * step(0.0, uv.y) * step(uv.y, 1.0);
	c = mix(vec3(0.04, 0.08, 0.14), c * 0.92, inside);
	COLOR = vec4(c, (1.0 - smoothstep(0.97, 1.0, r)) * 0.9 * COLOR.a);
}
