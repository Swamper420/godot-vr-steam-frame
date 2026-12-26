shader_type spatial;
// Same look, blended. Only swapped in while the shield covers the wearer's eyes.
render_mode cull_back, depth_draw_always;
#define FADE
#include "shield.gdshaderinc"
