shader_type spatial;
render_mode cull_back;
// Pole plus pennant in one mesh: UV2.y marks the cloth.
uniform vec4 tint : source_color = vec4(1.0, 0.72, 0.38, 1.0);
varying flat float cloth;

void vertex() {
	cloth = UV2.y;
	if (UV2.y > 0.5) {
		float x = UV.x;
		float t = TIME * 5.0;
		float w = sin(x * 7.0 - t) * 0.16 * x + sin(x * 13.0 - t * 1.7 + UV.y * 2.0) * 0.05 * x;
		VERTEX.z += w;
		VERTEX.y -= x * x * 0.22 + 0.03 * sin(t * 0.7) * x;
		float slope = cos(x * 7.0 - t) * 0.16 * x * 7.0 / 1.7;
		NORMAL = normalize(vec3(-slope * NORMAL.z, 0.12, NORMAL.z));
	}
}

void fragment() {
	float seam = smoothstep(0.03, 0.0, abs(UV.y - 0.5) - 0.44) * cloth;
	ALBEDO = mix(COLOR.rgb, tint.rgb * mix(0.55, 0.85, seam), cloth);
	METALLIC = 0.0;
	ROUGHNESS = 0.9;
	AO = mix(COLOR.a, 1.0, cloth);
	BACKLIGHT = tint.rgb * 0.5 * cloth;
	EMISSION = tint.rgb * 0.10 * cloth; // enough to find it at night
}
