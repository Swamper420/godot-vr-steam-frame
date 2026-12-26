// Street-lamp irradiance baked top-down for the whole city: any shader can be lit by every lamp for one
// texture read. rgb = sum(direction to lamp * E), a = sum(E). Atmosphere fills these in for materials
// passed to bind_material().
uniform sampler2D lamp_map : filter_linear, repeat_disable, hint_default_black;
uniform vec4 lamp_rect = vec4(0.0);     // origin.xz, 1/size.xz
uniform vec3 lamp_color = vec3(0.0);    // colour * energy, 0 by day

vec4 lamp_sample(vec2 xz) {
	return textureLod(lamp_map, (xz - lamp_rect.xy) * lamp_rect.zw, 0.0);
}

// Diffuse irradiance for a world-space normal. wrap 0 = hard Lambert, 0.5 = soft snow.
vec3 lamp_irradiance(vec4 lm, vec3 n, float wrap) {
	return lamp_color * max((dot(n, lm.rgb) + wrap * lm.a) / (1.0 + wrap), 0.0);
}
