shader_type spatial;
// The display under its crystal: emissive panel plus a sharp sky reflection from the scene lights.
uniform sampler2D face : source_color, filter_linear;
uniform float light = 1.0;      // backlight 0..1
uniform float gain = 1.0;
void fragment() {
	vec2 dx = dFdx(UV);
	vec2 dy = dFdy(UV);
	vec3 c = texture(face, UV + dx * 0.125 + dy * 0.375).rgb + texture(face, UV - dx * 0.125 - dy * 0.375).rgb
		+ texture(face, UV + dx * 0.375 - dy * 0.125).rgb + texture(face, UV - dx * 0.375 + dy * 0.125).rgb;
	ALBEDO = vec3(0.004, 0.006, 0.010);
	EMISSION = c * 0.25 * gain * light;
	ROUGHNESS = 0.08;
	SPECULAR = 0.5;
	METALLIC = 0.0;
}
