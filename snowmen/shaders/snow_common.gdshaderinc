// Shared surface + lighting for snowmen, their props and debris.
// Material ids (UV2.x): 0 baked body snow, 1 loose snow, 2.. props_* array layer + 2.

uniform sampler2DArray props_c : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray props_n : hint_default_black, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_n : hint_default_white, filter_linear_mipmap, repeat_enable; // rg packed grain, ba crumbs
uniform float detail_dist = 9.0;      // metres; 0 turns the triplanar detail off
uniform float sparkle = 1.0;
uniform vec4 rim_color = vec4(0.0);   // access/outline: rgb, a = strength

// Street lamps: same convention (and uniform names) as Atmosphere.bind_material().
uniform sampler2D lamp_map : filter_linear, repeat_disable, hint_default_black;
uniform vec4 lamp_rect = vec4(0.0);
uniform vec3 lamp_color = vec3(0.0);

varying flat float v_mat;
varying flat float v_group;
varying vec3 v_rest;      // rest-pose position, metres (texture space for detail, sparkle)
varying vec3 v_nr;        // rest-pose normal
varying vec3 v_nw;        // world normal
varying vec3 v_tw;        // world tangent
varying vec4 v_col;       // tint, ao
varying flat vec4 v_info; // x ember, y seed, z dusting of snow on props, w wetness/ice
varying float v_carve;    // >0 inside a crater
varying vec3 g_dir;       // sparkle micro-facet (view space), set in fragment
varying float g_amt;
varying float v_snow;     // 1 = shade as snow in light(), set in fragment

const vec3 SNOW_ALB = vec3(0.86, 0.885, 0.91);

float h13(vec3 p) { p = fract(p * 0.1031); p += dot(p, p.zyx + 31.32); return fract((p.x + p.y) * p.z); }
vec3 h33(vec3 p) { p = fract(p * vec3(0.1031, 0.1030, 0.0973)); p += dot(p, p.yxz + 33.33); return fract((p.xxy + p.yxx) * p.zyx); }

vec4 tri_detail(vec3 q, vec3 dx, vec3 dy, vec3 w) {
	return textureGrad(detail_n, q.zy, dx.zy, dy.zy) * w.x + textureGrad(detail_n, q.xz, dx.xz, dy.xz) * w.y
		+ textureGrad(detail_n, q.xy, dx.xy, dy.xy) * w.z;
}

vec3 snow_tint(float ao) { return mix(vec3(0.60, 0.77, 0.96), vec3(1.0), smoothstep(0.1, 0.95, ao)); }
