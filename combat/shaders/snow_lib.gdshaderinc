// Shared by every combat snow shader.
const float TAU_ = 6.2831853;
const float H = 0.0625;            // must equal BallsBallistics.H

// Baked street-lamp light, filled in by Atmosphere.bind_material(). rgb = sum(dir * E), a = sum(E).
uniform sampler2D lamp_map : filter_linear, repeat_disable, hint_default_black;
uniform vec4 lamp_rect = vec4(0.0);
uniform vec3 lamp_color = vec3(0.0);
// no map yet: the engine default texture is black with alpha 1, which would read as light
vec4 lamp_at(vec3 p) { return lamp_rect.z > 0.0 ? textureLod(lamp_map, (p.xz - lamp_rect.xy) * lamp_rect.zw, 0.0) : vec4(0.0); }
vec3 lamp_light(vec4 lm, vec3 n, float wrap) { return lamp_color * max((dot(n, lm.rgb) + wrap * lm.a) / (1.0 + wrap), 0.0); }

float hash1(float n) { return fract(sin(n) * 43758.5453); }
vec3 hash3(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.xxy + p.yxx) * p.zyx);
}
vec3 qrot(vec4 q, vec3 v) { return v + 2.0 * cross(q.xyz, cross(q.xyz, v) + q.w * v); }
vec4 qaxis(vec3 axis, float a) { return vec4(axis * sin(a * 0.5), cos(a * 0.5)); }

// Position inside (or slightly before) a flight window.
vec3 flight_pos(vec3 p0, vec3 v0, vec3 p1, vec3 v1, float s) {
	if (s < 0.0) return p0 + v0 * s + (v1 - v0) * (0.5 * s * s / H);
	float u = s / H, u2 = u * u, u3 = u2 * u;
	return p0 * (2.0 * u3 - 3.0 * u2 + 1.0) + v0 * ((u3 - 2.0 * u2 + u) * H)
			+ p1 * (3.0 * u2 - 2.0 * u3) + v1 * ((u3 - u2) * H);
}

// Light scattered inside snow: wraps past the terminator, turning blue as the path through it grows.
vec3 snow_wrap(float ndl, float wrap) {
	float d = max(0.0, (ndl + wrap) / ((1.0 + wrap) * (1.0 + wrap)));
	return d * mix(vec3(0.55, 0.78, 1.12), vec3(1.0), smoothstep(-wrap, 0.55, ndl));
}

// One mirror-like crystal per cell. p in crystal cells, footprint = fwidth of p.
float snow_glint(vec3 p, float footprint, vec3 half_world) {
	vec3 h = hash3(floor(p));
	vec3 f = normalize(h * 2.0 - 1.0);
	vec3 c = fract(p) - 0.5;
	return smoothstep(0.988, 0.9995, dot(f, half_world)) * step(dot(c, c), 0.16) * clamp(1.6 - footprint * 1.6, 0.0, 1.0);
}
