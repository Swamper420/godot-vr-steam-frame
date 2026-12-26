uniform sampler2D tex_c : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D tex_n : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D detail : repeat_disable, filter_linear_mipmap;
uniform float uv_scale = 1.5;
uniform float metal = 0.0;       // whole face is metal
uniform float ice = 0.0;
uniform float rough_mul = 1.0;
uniform float normal_depth = 1.0;
uniform vec4 back_col : source_color = vec4(1.0);
instance uniform float damage : hint_range(0.0, 1.0) = 0.0;
varying vec3 lp;

void vertex() { lp = VERTEX; }

vec4 crack_at(vec2 uv, float dmg) {
	vec3 d = texture(detail, uv).rgb;
	float on = d.r * smoothstep(0.0, 0.04, dmg * 0.98 - d.g);
	return vec4(on, d);
}

void fragment() {
	vec2 uv = UV * uv_scale;
	vec4 c = texture(tex_c, uv);
	vec3 nm = texture(tex_n, uv).rgb;
	float iron = COLOR.r;
	vec4 ck = crack_at(UV, damage);
	float cr = ck.x;
	vec3 alb = c.rgb;
	float ro = c.a * rough_mul;
	float me = metal;
	// hammered iron fittings
	alb = mix(alb, vec3(0.115, 0.112, 0.112) * (0.75 + 0.5 * ck.w), iron);
	ro = mix(ro, 0.42 + 0.22 * ck.w, iron);
	me = mix(me, 0.9, iron);
	NORMAL_MAP = vec3(nm.rg, 1.0);
	NORMAL_MAP_DEPTH = normal_depth * (1.0 - iron * 0.8);
	if (ice > 0.5) {
		// second, deeper sample = fractures inside the slab
		vec3 vt = vec3(dot(VIEW, TANGENT), dot(VIEW, BINORMAL), max(dot(VIEW, NORMAL), 0.25));
		vec2 off = vt.xy / vt.z * 0.045;
		vec3 deep = texture(tex_c, (UV + off) * uv_scale * 0.83 + 0.37).rgb;
		float fr = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.5);
		float frost = smoothstep(0.50, 0.95, ck.w + smoothstep(0.17, 0.31, length(lp.xy)) * 0.42);
		alb = mix(vec3(0.075, 0.20, 0.265), vec3(0.42, 0.66, 0.76), clamp(dot(c.rgb, vec3(0.9)) * 0.55 + dot(deep, vec3(0.7)) * 0.75, 0.0, 1.0));
		alb = mix(alb, vec3(0.80, 0.90, 0.96), max(frost * 0.8, cr));
		ro = mix(clamp(c.a * 0.35 + 0.05, 0.05, 1.0), 0.65, max(frost, cr));
		EMISSION = vec3(0.045, 0.12, 0.16) * (0.25 + fr) * (1.0 - frost);
		SPECULAR = 0.35;
		cr = 0.0;
	}
	// cracks: dark open splits in wood, bright scored dents in metal
	alb = mix(alb, metal > 0.5 ? alb * 0.32 : vec3(0.02, 0.014, 0.01), cr * (1.0 - iron));
	ro = mix(ro, 0.85, cr * (1.0 - iron));
	me *= 1.0 - cr * 0.7;
	ALBEDO = alb;
	ROUGHNESS = ro;
	METALLIC = me;
#ifdef FADE
	ALPHA = mix(0.28, 1.0, smoothstep(0.20, 0.42, distance(CAMERA_POSITION_WORLD, NODE_POSITION_WORLD)));
#endif
}
