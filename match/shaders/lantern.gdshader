shader_type spatial;
// Enamelled lantern; the glass (CUSTOM0.b) carries the flame colour.
uniform vec4 tint : source_color = vec4(1.0, 0.72, 0.38, 1.0);
varying flat vec4 m;
varying flat float id;

void vertex() {
	m = CUSTOM0;
	id = float(INSTANCE_ID);
}

void fragment() {
	float flame = 0.86 + 0.09 * sin(TIME * 7.3 + id * 2.1) + 0.05 * sin(TIME * 17.0 + id * 5.0);
	float core = pow(clamp(dot(NORMAL, VIEW), 0.0, 1.0), 1.6);
	ALBEDO = COLOR.rgb * (1.0 - m.b);
	METALLIC = m.r;
	ROUGHNESS = mix(m.g * 1.4, 0.2, m.b);
	AO = COLOR.a;
	EMISSION = mix(tint.rgb * 1.6, vec3(1.0, 0.93, 0.8) * 5.0, core * core) * m.b * flame + tint.rgb * (1.0 - m.b) * 0.05;
}
