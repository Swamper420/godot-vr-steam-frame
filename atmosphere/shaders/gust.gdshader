shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, skip_vertex_transform;
// Ground-hugging ribbons and curtains of blown powder. Instances repeat around the camera like the snowfall.
#include "res://atmosphere/shaders/lamps.gdshaderinc"
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform vec3 wind_dir = vec3(1.0, 0.0, 0.0);
uniform float scroll = 0.0;
uniform vec3 color = vec3(0.8);
uniform float strength = 0.0;
uniform float ground_y = 0.0;
uniform float t = 0.0;
varying vec4 v;
varying vec3 lit;

float hash(float n) { return fract(sin(n * 127.1) * 43758.5453); }

void vertex() {
	float id = float(INSTANCE_ID);
	const float box = 34.0;
	vec3 cam = INV_VIEW_MATRIX[3].xyz;
	vec2 wd = wind_dir.xz, wn = vec2(-wd.y, wd.x);
	vec2 c = vec2(hash(id + 1.0), hash(id + 17.0)) * box * 5.0 + wd * scroll * mix(0.7, 1.1, hash(id + 5.0));
	c = mod(c - cam.xz + box * 0.5, box) - box * 0.5;
	float life = sin(t * mix(0.25, 0.5, hash(id + 3.0)) + id * 2.4) * 0.5 + 0.5;
	float len = mix(3.5, 7.0, hash(id + 7.0)), hgt = mix(0.35, 1.25, hash(id + 9.0) * hash(id + 9.0));
	float d = length(c);
	vec2 q = vec2(VERTEX.x * 2.0, VERTEX.y + 0.5);
	vec2 xz = c + wd * q.x * len * 0.5 + wn * sin(q.x * 2.5 + id + t * 0.8) * 0.35;
	v = vec4(q, id * 0.37, strength * life * smoothstep(2.5, 6.0, d) * (1.0 - smoothstep(0.34, 0.5, d / box)));
	vec3 pos = vec3(xz.x + cam.x, ground_y - 0.05 + q.y * hgt, xz.y + cam.z);
	if (v.w < 0.01) pos = cam;
	lit = color + lamp_color * lamp_sample(pos.xz).a * 0.8;
	VERTEX = (VIEW_MATRIX * vec4(pos, 1.0)).xyz;
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	float n = texture(noise_tex, vec2(v.x * 0.22 - scroll * 0.05 + v.z, v.y * 0.35 + v.z)).b;
	float n2 = texture(noise_tex, vec2(v.x * 0.5 - scroll * 0.11 + v.z, v.y * 0.6)).b;
	float a = (1.0 - v.x * v.x) * (1.0 - v.y) * smoothstep(0.0, 0.12, v.y);
	ALBEDO = lit;
	ALPHA = clamp(a * smoothstep(0.30, 0.85, n * 0.6 + n2 * 0.45), 0.0, 1.0) * v.w;
}
