uniform sampler2D pose_tex : filter_nearest, repeat_disable;
uniform vec4 kinfo[28];    // 4 per kind: (waist y, neck y, arm len R, arm len L) (shoulder xyz, head r) (waist xz, neck xz) (crown xyz, hat scale)
uniform bool is_hat = false;
uniform float hat_group = 0.0;
uniform bool carve = true;

vec4 pt(int i, int slot) { return texelFetch(pose_tex, ivec2(i, slot), 0); }
mat3 rot_y(float a) { float s = sin(a), c = cos(a); return mat3(vec3(c, 0, -s), vec3(0, 1, 0), vec3(s, 0, c)); }
mat3 rot_xz(float x, float z) { // small tilts: exact enough, stays orthonormal
	float sx = sin(x), cx = cos(x), sz = sin(z), cz = cos(z);
	return mat3(vec3(cz, sz, 0.0), vec3(-sz * cx, cz * cx, sx), vec3(sz * sx, -cz * sx, cx));
}
vec4 arc(float side, vec3 d) { // shortest rotation from +-X to d
	vec3 a = vec3(side, 0.0, 0.0);
	return normalize(vec4(cross(a, d), 1.0 + max(dot(a, d), -0.96)));
}
vec3 qrot(vec4 q, vec3 v) { return v + 2.0 * cross(q.xyz, cross(q.xyz, v) + q.w * v); }
