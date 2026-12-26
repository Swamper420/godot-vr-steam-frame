// City light baked at generation time into two small 3D textures covering the whole district.
// vol_a: r street lamps, g windows/shops/string lights (sqrt encoded, 0..4), a sky visibility.
// vol_b: rgb dominant light direction (length = how directional), a unused.
// lamp_color is colour * energy of the street lamps and follows the time of day (Atmosphere.bind_material).
uniform sampler3D vol_a : filter_linear, repeat_disable, hint_default_black;
uniform sampler3D vol_b : filter_linear, repeat_disable, hint_default_black;
uniform vec3 vol_origin = vec3(0.0);
uniform vec3 vol_inv = vec3(0.01);
uniform vec3 lamp_color = vec3(0.0);
uniform vec3 window_color = vec3(1.0, 0.60, 0.29);

float night_level() { return max(lamp_color.r, max(lamp_color.g, lamp_color.b)); }

// Irradiance on a surface at p facing n. wrap > 0 for snow. sky receives the visible sky fraction.
vec3 city_light(vec3 p, vec3 ng, vec3 n, float wrap, out float sky) {
	vec3 q = (p + ng * 0.55 - vol_origin) * vol_inv;
	vec4 a = textureLod(vol_a, q.xzy, 0.0);
	vec3 d = textureLod(vol_b, q.xzy, 0.0).rgb * 2.0 - 1.0;
	sky = a.a;
	vec2 e = a.rg * a.rg * 4.0;
	float len = clamp(length(d), 0.0, 1.0);
	float dir = max((dot(n, d) + wrap * len) / (1.0 + wrap), 0.0) * 1.35;
	float k = dir + (1.0 - len) * 0.42 + 0.05;
	return (lamp_color * e.r + window_color * night_level() * e.g) * k;
}
