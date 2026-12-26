shader_type spatial;
// Snow in the hand. POSITION/NORMAL = packed ball, CUSTOM0/1 = loose clump. pack 0..1, grow 0..1.
render_mode cull_back;
uniform sampler2D snow_n : repeat_enable, filter_linear_mipmap;
instance uniform float pack : hint_range(0.0, 1.0) = 1.0;
instance uniform float grow : hint_range(0.0, 1.0) = 1.0;
instance uniform vec4 tone : source_color = vec4(1.0);   // a = glassiness
varying vec3 op;
varying vec3 on;
void vertex() {
	float k = smoothstep(0.0, 1.0, pack);
	vec3 p = mix(CUSTOM0.xyz * 1.22, VERTEX, k);
	op = p; on = mix(CUSTOM1.xyz, NORMAL, k);
	VERTEX = p * mix(0.25, 1.0, grow);
	NORMAL = normalize(on);
}
void fragment() {
	// triplanar by dominant axis: the ball is tiny, seams vanish in the grain
	vec3 a = abs(normalize(on)); a = pow(a, vec3(4.0)); a /= a.x + a.y + a.z;
	vec3 t = texture(snow_n, op.yz * 0.55).rgb * a.x + texture(snow_n, op.zx * 0.55 + 0.3).rgb * a.y + texture(snow_n, op.xy * 0.55 + 0.6).rgb * a.z;
	vec2 g = (t.rg - 0.5) * mix(2.2, 1.0, pack);
	vec3 e1 = normalize(cross(NORMAL, vec3(0.31, 0.93, 0.18))), e2 = cross(NORMAL, e1);
	vec3 n = normalize(NORMAL + (e1 * g.x + e2 * g.y) * 0.75);
	NORMAL = n;
	float cav = COLOR.r;
	float lo = clamp(t.b * 0.8 + mix(cav, 0.8, pack * 0.8) * 0.5, 0.0, 1.0);
	ALBEDO = mix(vec3(0.60, 0.72, 0.90), vec3(0.92, 0.95, 0.985), lo) * tone.rgb;
	// single crystals catching the light
	vec3 c = floor(op * 95.0); float r = fract(sin(dot(c, vec3(12.99, 78.23, 37.72))) * 43758.55);
	float sp = step(0.985, r) * pow(max(dot(n, normalize(VIEW + vec3(r - 0.5, fract(r * 91.0) - 0.5, 0.0) * 1.6)), 0.0), 24.0);
	EMISSION = vec3(0.55, 0.65, 0.8) * sp * 0.6 + tone.rgb * tone.a * 0.05;
	ROUGHNESS = mix(0.93, 0.12, tone.a);
	SPECULAR = mix(0.25, 0.6, tone.a);
	BACKLIGHT = vec3(0.12, 0.16, 0.22);
	AO = mix(0.45 + cav * 0.55, 1.0, pack);
	AO_LIGHT_AFFECT = 0.4;
}
