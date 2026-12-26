shader_type sky;
render_mode use_debanding;
// Two photographic panoramas (upper hemisphere, CC0) graded per time of day and blended by cloud cover.
// Below the horizon: light bounced off the snow, so undersides are lit believably.
uniform sampler2D sky_clear : filter_linear, repeat_enable, hint_default_black;
uniform sampler2D sky_cloud : filter_linear, repeat_enable, hint_default_black;
uniform vec4 rot = vec4(0.0);           // x clear, y cloud (turns, brightest part lines up with the light)
uniform float cloud_mix = 0.0;
uniform vec3 tint_clear = vec3(1.0);
uniform vec3 tint_cloud = vec3(1.0);
uniform vec2 saturation = vec2(1.0);
uniform vec2 contrast = vec2(1.0);      // around the panorama's median of 0.5
uniform vec3 zenith = vec3(1.0);
uniform vec3 haze_color = vec3(0.5);
uniform float haze = 0.3;               // 0 crisp horizon .. 1 whiteout
uniform vec3 glow_color = vec3(0.0);    // band along the horizon under the light
uniform vec3 light_dir = vec3(0.0, 0.5, 0.0);
uniform vec3 ground_color = vec3(0.3);

vec3 grade(vec3 c, float sat, float con, vec3 tint) {
	float l = dot(c, vec3(0.2126, 0.7152, 0.0722));
	c = max(mix(vec3(l), c, sat), 0.0);
	return pow(c * 2.0, vec3(con)) * 0.5 * tint;
}

void sky() {
	vec3 d = EYEDIR;
	float y = max(d.y, 0.0);
	float u = atan(d.x, -d.z) / TAU;
	float v = clamp(acos(clamp(y, 0.0, 1.0)) / PI * 2.0, 0.001, 0.998);
	vec3 a = grade(textureLod(sky_clear, vec2(u + rot.x, v), 0.0).rgb, saturation.x, contrast.x, tint_clear);
	vec3 b = grade(textureLod(sky_cloud, vec2(u + rot.y, v), 0.0).rgb, saturation.y, contrast.y, tint_cloud);
	vec3 c = mix(a, b, cloud_mix) * mix(vec3(1.0), zenith, sqrt(y));
	vec2 h = normalize(d.xz + 1e-5), lh = normalize(light_dir.xz + 1e-5);
	c += glow_color * exp(-y * 7.0) * pow(max(dot(h, lh) * 0.5 + 0.5, 0.0), 3.0);
	c = mix(c, haze_color, haze + (1.0 - haze) * exp(-y * mix(16.0, 3.5, haze)));
	COLOR = mix(c, ground_color, smoothstep(0.0, -0.08, d.y));
}
