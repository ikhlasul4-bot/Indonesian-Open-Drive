shader_type spatial;
render_mode diffuse_lambert, cull_disabled;
#include "res://shaders/noise.gdshaderinc"

// Vertex colour rgb = albedo, alpha = sway weight (0 trunk base .. 1 leaf tip).
global uniform float wind_strength;
global uniform float wetness;
uniform float sway_amount = 0.25;

varying vec3 world_pos;

void vertex() {
	vec3 origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float phase = origin.x * 0.13 + origin.z * 0.11;
	float w = COLOR.a * sway_amount * (0.3 + wind_strength);
	VERTEX.x += sin(TIME * 1.3 + phase) * w * (0.6 + 0.4 * sin(TIME * 2.9 + phase * 2.0));
	VERTEX.z += cos(TIME * 1.1 + phase * 1.3) * w * 0.6;
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float n = vnoise(world_pos.xz * 0.5 + world_pos.y);
	vec3 col = COLOR.rgb * (0.85 + 0.3 * n);
	ALBEDO = col * mix(1.0, 0.8, wetness);
	ROUGHNESS = mix(0.8, 0.45, wetness);
	BACKLIGHT = col * 0.35;
}
