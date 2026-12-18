shader_type spatial;
#include "res://shaders/noise.gdshaderinc"
// Pedestrian crossing (UV.x across the road in metres).
global uniform float wetness;
varying vec3 world_pos;
void vertex() { world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float stripe = step(0.5, fract(UV.x / 1.2));
	float wear = smoothstep(0.3, 0.8, vnoise(world_pos.xz * 1.5));
	vec3 asphalt = vec3(0.19, 0.19, 0.2) * (0.85 + 0.25 * vnoise(world_pos.xz * 3.0));
	vec3 col = mix(asphalt, vec3(0.86), stripe * (1.0 - wear * 0.5));
	ALBEDO = col * mix(1.0, 0.6, wetness);
	ROUGHNESS = mix(0.85, 0.2, wetness);
}
