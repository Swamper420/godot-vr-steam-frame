#include "snow_lib.gdshaderinc"
// One instance = one burst. Every particle's flight is a closed-form function of its age.
//   basis.x = surface normal   basis.y = incoming velocity   basis.z = (ball radius, birth, seed)
//   COLOR = tint, type   CUSTOM = (floor height, piece fraction, energy, powder amount)
uniform float now = 0.0;
uniform vec3 wind = vec3(0.0);

void frame_of(vec3 n, out vec3 a, out vec3 b) {
	a = normalize(abs(n.y) < 0.9 ? cross(n, vec3(0.0, 1.0, 0.0)) : cross(n, vec3(1.0, 0.0, 0.0)));
	b = cross(n, a);
}
// Linear drag: exact position after t seconds.
vec3 drag_pos(vec3 p, vec3 v, vec3 vt, float k, float t) { return p + vt * t + (v - vt) * ((1.0 - exp(-k * t)) / k); }
