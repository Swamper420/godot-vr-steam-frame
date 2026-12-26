shader_type spatial;
// All floating labels, bars and numbers in one draw call. Instances carry size and offset in their
// basis; the quad turns to each eye around the world's up axis, so it never rolls with the head.
render_mode unshaded, blend_mix, cull_disabled, shadows_disabled, fog_disabled, depth_draw_never, skip_vertex_transform;
uniform sampler2D atlas : source_color, filter_linear;
varying flat vec4 data;
varying flat float mode;

void vertex() {
	vec3 anchor = MODEL_MATRIX[3].xyz;
	vec2 size = vec2(MODEL_MATRIX[0].x, MODEL_MATRIX[1].y);
	vec2 off = MODEL_MATRIX[2].xy;       // in the same units as size, before distance scaling
	mode = MODEL_MATRIX[2].z;
	vec3 eye = INV_VIEW_MATRIX[3].xyz;
	vec3 to = eye - anchor;
	float d = max(length(to), 0.05);
	vec3 f = to / d;
	vec3 r = normalize(cross(vec3(0.0, 1.0, 0.0), f) + vec3(1e-5, 0.0, 0.0));
	vec3 u = cross(f, r);
	float k = clamp(d / 4.0, 0.55, 6.0);  // keeps labels readable far away and small up close
	vec3 w = anchor + f * min(0.30, d * 0.3) + (r * (VERTEX.x * size.x + off.x) + u * (VERTEX.y * size.y + off.y)) * k;
	VERTEX = (VIEW_MATRIX * vec4(w, 1.0)).xyz;
	NORMAL = vec3(0.0, 0.0, 1.0);
	data = INSTANCE_CUSTOM;
	COLOR.a *= smoothstep(0.7, 1.2, d) * (1.0 - smoothstep(48.0, 60.0, d));
}

void fragment() {
	if (mode < 0.5) {                     // glyphs from the atlas (dark outline baked in)
		vec2 uv = mix(data.xy, data.zw, UV);
		vec2 dx = dFdx(uv);
		vec2 dy = dFdy(uv);
		vec4 c = texture(atlas, uv + dx * 0.125 + dy * 0.375) + texture(atlas, uv - dx * 0.125 - dy * 0.375)
			+ texture(atlas, uv + dx * 0.375 - dy * 0.125) + texture(atlas, uv - dx * 0.375 + dy * 0.125);
		c *= 0.25;
		ALBEDO = c.rgb / max(c.a, 0.01) * COLOR.rgb;
		ALPHA = c.a * COLOR.a;
	} else {                              // health bar: data.x fill, data.y recent loss, data.z aspect
		vec2 p = vec2((UV.x - 0.5) * data.z, UV.y - 0.5);
		float rr = length(vec2(max(abs(p.x) - data.z * 0.5 + 0.5, 0.0), p.y));
		float aa = fwidth(rr);
		float body = 1.0 - smoothstep(0.5 - aa, 0.5, rr);
		float inner = 1.0 - smoothstep(0.36 - aa, 0.36, rr);
		float x = (UV.x - 0.36 / data.z) / (1.0 - 0.72 / data.z);
		vec3 c = mix(vec3(0.16, 0.2, 0.3), vec3(1.0, 0.45, 0.2), step(x, data.y));
		c = mix(c, COLOR.rgb, step(x, data.x));
		ALBEDO = mix(vec3(0.004, 0.01, 0.025), c, inner);
		ALPHA = body * COLOR.a * 0.92;
	}
}
