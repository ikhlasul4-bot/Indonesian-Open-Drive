shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;
#include "res://shaders/noise.gdshaderinc"

global uniform float wetness;
global uniform float reflection_quality;

varying vec3 world_pos;
varying vec3 world_nrm;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 base = COLOR.rgb;
	vec2 wp = world_pos.xz;
	float n1 = fbm3(wp * 0.11);
	float n2 = vnoise(wp * 1.7);
	float n3 = vnoise(wp * 0.013);
	// macro + micro variation so large fields never look flat
	vec3 col = base * (0.82 + 0.3 * n1) * (0.92 + 0.12 * n2);
	col = mix(col, col * vec3(1.08, 1.02, 0.85), smoothstep(0.55, 0.8, n3) * 0.6);
	// steep slopes become exposed volcanic soil / rock
	float slope = 1.0 - clamp(world_nrm.y, 0.0, 1.0);
	vec3 rock = vec3(0.36, 0.31, 0.27) * (0.75 + 0.4 * n2);
	col = mix(col, rock, smoothstep(0.38, 0.62, slope + (n1 - 0.5) * 0.2));
	float wet = wetness * (0.6 + 0.4 * n1);
	col *= mix(1.0, 0.62, wet);
	ALBEDO = col;
	ROUGHNESS = mix(0.95, 0.55, wet * reflection_quality * 0.6);
	SPECULAR = 0.3 + wet * 0.2;
}
