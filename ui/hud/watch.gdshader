shader_type spatial;
// Watch body: vertex-colour albedo, UV2 = roughness, metallic. Fine grain and brushed steel are procedural.
varying vec2 rm;
varying vec3 lp;
float h21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5); }
void vertex() { rm = UV2; lp = VERTEX; }
void fragment() {
	float g = h21(floor(lp.xy * 6000.0) + floor(lp.z * 6000.0));
	float brushed = h21(vec2(floor(UV.x * 180.0), 3.0));
	ALBEDO = COLOR.rgb * mix(0.9 + 0.2 * g, 0.82 + 0.36 * brushed, rm.y);
	ROUGHNESS = clamp(rm.x + (g - 0.5) * 0.12 + (brushed - 0.5) * 0.14 * rm.y, 0.05, 1.0);
	METALLIC = rm.y;
	SPECULAR = 0.45;
}
