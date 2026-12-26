#[compute]
#version 450
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(rgba16f, set = 0, binding = 0) uniform restrict writeonly image2D img;
layout(set = 0, binding = 1, std430) restrict readonly buffer Lamps { vec4 lamp[]; }; // x, height above ground, z, strength
layout(push_constant, std430) uniform PC { vec4 rect; int count; float range; float decay; float pad; } pc;
void main() {
	ivec2 g = ivec2(gl_GlobalInvocationID.xy), s = imageSize(img);
	if (any(greaterThanEqual(g, s))) return;
	vec2 p = pc.rect.xy + (vec2(g) + 0.5) / vec2(s) * pc.rect.zw;
	vec4 sum = vec4(0.0);
	for (int i = 0; i < pc.count; i++) {
		vec3 l = vec3(lamp[i].x - p.x, lamp[i].y, lamp[i].z - p.y);
		float d = length(l);
		if (d >= pc.range) continue;
		// same curve as Godot's OmniLight3D, so walls (real lights) and ground (this map) agree
		float nd = d / pc.range; nd *= nd; nd *= nd; nd = 1.0 - nd; nd *= nd;
		float e = nd * pow(max(d, 0.0001), -pc.decay) * lamp[i].w;
		sum += vec4(l / d * e, e);
	}
	if (any(equal(g, ivec2(0))) || any(equal(g, s - 1))) sum = vec4(0.0);
	imageStore(img, ivec2(g), sum);
}
