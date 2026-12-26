shader_type spatial;
// One material for everything worn: jacket, gloves, boots, hats, straps, pouch.
// Vertex: COLOR rgb albedo (linear) a AO; CUSTOM0 r fabric layer, g tint mask, b metallic, a roughness scale/2.
// fabric layers: rg normal, b albedo multiplier, a roughness.
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2DArray fabric : repeat_enable, filter_linear_mipmap_anisotropic;
instance uniform vec4 tint : source_color = vec4(0.16, 0.55, 0.85, 1.0);
instance uniform float snow : hint_range(0.0, 1.0) = 0.12;
instance uniform vec4 rim : source_color = vec4(0.0);
varying flat vec4 mat;
varying vec3 up_v;

void vertex() {
	mat = CUSTOM0;
	up_v = (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
}

void fragment() {
	float layer = floor(mat.r * 16.0);
	vec4 f = texture(fabric, vec3(UV, layer));
	vec3 base = COLOR.rgb * mix(vec3(1.0), tint.rgb, mat.g);
	float ao = COLOR.a;
	vec3 n = NORMAL;
	NORMAL_MAP = vec3(f.rg, 1.0);
	NORMAL_MAP_DEPTH = 1.0;
	ALBEDO = base * f.b * 1.33;
	ROUGHNESS = clamp(f.a * mat.a * 3.2, 0.04, 1.0);
	METALLIC = mat.b;
	SPECULAR = layer == 0.0 ? 0.42 : (layer == 1.0 || layer == 3.0 ? 0.18 : 0.45);
	// powder settles on upward surfaces and in the weave
	float u = dot(n, up_v);
	float s = smoothstep(1.02 - snow, 1.22 - snow, u * 0.72 + f.b * 0.42);
	ALBEDO = mix(ALBEDO, vec3(0.80, 0.86, 0.94), s * 0.92);
	ROUGHNESS = mix(ROUGHNESS, 0.9, s);
	METALLIC *= 1.0 - s;
	AO = ao;
	AO_LIGHT_AFFECT = 0.45;
	// cloth fuzz (cheap sheen) + optional opponent highlight
	float fr = pow(1.0 - clamp(dot(n, VIEW), 0.0, 1.0), 3.0);
	ALBEDO += base * fr * ((layer == 1.0 || layer == 3.0) ? 0.55 : 0.12);
	EMISSION = rim.rgb * rim.a * fr * 2.5;
}
