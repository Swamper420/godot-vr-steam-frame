shader_type spatial;
// Grid resting just behind a shield's face; hits write height into snow_tex and it bulges out.
render_mode cull_back;
uniform sampler2D snow_tex : repeat_disable, filter_linear;
uniform sampler2D snow_n : repeat_enable, filter_linear_mipmap;
uniform float thick = 0.036;
uniform float melt = 0.0;
float snow_at(vec2 uv) { return max(textureLod(snow_tex, uv, 0.0).r - melt, 0.0); }
varying float h;
void vertex() {
	h = snow_at(UV) * COLOR.r;
	VERTEX += NORMAL * (h * thick - 0.013);
	vec2 e = vec2(1.0 / 64.0, 0.0);
	float dx = snow_at(UV + e.xy) - snow_at(UV - e.xy);
	float dy = snow_at(UV + e.yx) - snow_at(UV - e.yx);
	NORMAL = normalize(NORMAL + vec3(-dx, dy, 0.0) * thick / 0.028);
}
void fragment() {
	if (h < 0.05) { discard; }
	vec3 t = texture(snow_n, UV * 3.0).rgb;
	NORMAL_MAP = vec3(t.rg, 1.0);
	ALBEDO = mix(vec3(0.66, 0.76, 0.90), vec3(0.90, 0.93, 0.97), clamp(t.b * 0.9 + 0.2, 0.0, 1.0));
	ROUGHNESS = 0.92;
	SPECULAR = 0.25;
	BACKLIGHT = vec3(0.10, 0.13, 0.18);
}
