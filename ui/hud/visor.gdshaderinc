// col = (mode + sprite, dissolve, warmth, alpha). mode 0..3 snow blob sprite, 4 frost corner, 5 chevron
uniform sampler2D blobs : filter_linear_mipmap, repeat_disable;
uniform sampler2D frost : filter_linear_mipmap, repeat_disable;

vec4 visor(vec2 uv, vec4 col) {
	int m = int(col.r * 10.0 + 0.5);
	if (m < 4) {
		vec2 cell = vec2(float(m % 2), float(m / 2)) * 0.5;
		vec4 t = texture(blobs, cell + clamp(uv, 0.01, 0.99) * 0.5);
		float h = t.b * t.a;
		float a = smoothstep(col.g, col.g + 0.16, h + 0.02) * step(0.02, t.a);
		vec2 n = t.rg * 2.0 - 1.0;
		float light = clamp(0.62 + dot(n, vec2(-0.25, -0.85)) * 0.8 + h * 0.25, 0.0, 1.15);
		vec3 rgb = mix(vec3(0.42, 0.53, 0.74), vec3(0.95, 0.97, 1.0), light);
		return vec4(rgb, a * mix(0.55, 0.97, smoothstep(0.1, 0.5, h)) * col.a);
	}
	if (m == 4) {
		vec4 t = texture(frost, uv);
		float d = length(uv);
		float a = t.a * (1.0 - smoothstep(0.55, 0.95, d));
		return vec4(vec3(0.86, 0.94, 1.0), a * col.a);
	}
	vec2 p = uv * 2.0 - 1.0;
	float band = abs(p.y * 1.0 + abs(p.x) * 0.75 + 0.1);
	float a = (1.0 - smoothstep(0.16, 0.22, band)) * (1.0 - smoothstep(0.8, 0.86, abs(p.x)));
	float o = (1.0 - smoothstep(0.28, 0.36, band)) * (1.0 - smoothstep(0.88, 0.96, abs(p.x)));
	vec3 rgb = mix(vec3(0.05, 0.03, 0.01), vec3(1.0, 0.70, 0.28), a);
	return vec4(rgb, max(a, o * 0.6) * col.a);
}
