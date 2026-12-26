shader_type spatial;
render_mode cull_back, diffuse_lambert, specular_schlick_ggx;
// Hats: same pose, their own shared meshes, no baked body maps.

#include "snow_common.gdshaderinc"
#include "snow_pose.gdshaderinc"
void vertex() {
#include "snow_pose_vertex.gdshaderinc"
}
void fragment() {
#include "snow_fragment.gdshaderinc"
}
#include "snow_light.gdshaderinc"
