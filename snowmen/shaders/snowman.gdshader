shader_type spatial;
render_mode cull_back, diffuse_lambert, specular_schlick_ggx;
// A whole snowman is one MultiMesh instance (identity transform, slot in custom data). The pose lives in
// pose_tex, one row per slot; see SnowmenRender for the layout.
#define BODY_TEX
uniform sampler2D tex_n : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_c : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
#include "snow_common.gdshaderinc"
#include "snow_pose.gdshaderinc"
void vertex() {
#include "snow_pose_vertex.gdshaderinc"
}
void fragment() {
#include "snow_fragment.gdshaderinc"
}
#include "snow_light.gdshaderinc"
