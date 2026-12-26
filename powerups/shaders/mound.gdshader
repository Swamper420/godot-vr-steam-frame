shader_type spatial;
// Heaped snow round a pickup. INSTANCE_CUSTOM = colour of the light buried in it, a = random phase.
#include "res://powerups/shaders/prop.gdshaderinc"
varying flat vec4 v_glow;
varying vec3 v_world;
varying vec3 v_local;

void vertex() {
	v_glow = INSTANCE_CUSTOM;
	v_local = VERTEX;
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 uv = v_world.xz * 1.6;
	vec4 a = texture(tex_albedo, vec3(uv, 3.0));
	vec3 d = texture(tex_detail, vec3(uv, 3.0)).rgb;
	vec3 fine = texture(tex_detail, vec3(uv * 3.7, 3.0)).rgb;
	float ao = COLOR.a * d.b;
	vec3 snow = vec3(0.84, 0.88, 0.95) * a.rgb * 4.67;
	ALBEDO = mix(snow * vec3(0.70, 0.81, 0.97), snow, smoothstep(0.25, 0.95, ao));
	ROUGHNESS = 0.88;
	SPECULAR = 0.3;
	BACKLIGHT = vec3(0.30, 0.36, 0.46);
	NORMAL_MAP = vec3((d.rg + fine.rg) * 0.5, 1.0);
	NORMAL_MAP_DEPTH = 1.6;
	AO = ao;
	AO_LIGHT_AFFECT = 0.5;
	// Light scattering through the snow from the warm (or cold) thing inside it.
	float r = length(v_local.xz);
	float breathe = 0.85 + 0.15 * sin(TIME * 1.7 + v_glow.a * 6.28);
	float scatter = exp(-r * r * 9.0) * 0.9 + exp(-r * 3.4) * 0.28;
	vec3 view_world = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	EMISSION = v_glow.rgb * scatter * breathe * (0.55 + 0.45 * d.b)
		+ (vec3(1.0, 0.97, 0.92) + v_glow.rgb) * snow_glint(v_world, view_world, length(VERTEX)) * 1.2 * ao;
	ALPHA = smoothstep(1.02, 0.86, r + (d.b - 0.86) * 0.5);
}
