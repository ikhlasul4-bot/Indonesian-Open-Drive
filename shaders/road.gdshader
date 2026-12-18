shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;
#include "res://shaders/noise.gdshaderinc"

// UV.x = metres from the left road edge, UV.y = metres along the road.
// Lane lines: positions (metres) and types: 1 dashed white, 2 solid white,
// 3 solid yellow, 4 double solid white, 5 short dash (edge of junction).
uniform int line_count = 0;
uniform float line_pos[10];
uniform int line_type[10];
uniform vec3 asphalt_color : source_color = vec3(0.19, 0.19, 0.2);
uniform float wear = 0.4;
uniform float dash_length = 3.0;
uniform float dash_gap = 5.0;

global uniform float wetness;
global uniform float reflection_quality;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float line_mask(float x, float along, float pos, int type, float w) {
	float d = abs(x - pos);
	float m = 0.0;
	if (type == 1) {
		float cyc = mod(along, dash_length + dash_gap);
		m = step(d, w) * step(cyc, dash_length);
	} else if (type == 2 || type == 3) {
		m = step(d, w);
	} else if (type == 4) {
		m = step(abs(d - 0.12), w * 0.8);
	} else if (type == 5) {
		float cyc = mod(along, 1.5);
		m = step(d, w) * step(cyc, 0.75);
	}
	return m;
}

void fragment() {
	vec2 wp = world_pos.xz;
	float n = fbm3(wp * 0.35);
	float fine = vnoise(wp * 9.0);
	float patches = smoothstep(0.62, 0.66, vnoise(wp * 0.06 + 11.0));
	vec3 col = asphalt_color * COLOR.rgb * (0.85 + 0.25 * n) * (0.9 + 0.18 * fine);
	col = mix(col, col * 0.72, patches * wear);                 // patched asphalt
	// tyre tracks: slightly polished/darker in the wheel paths
	float paint = 0.0;
	vec3 paint_col = vec3(0.0);
	for (int i = 0; i < 10; i++) {
		if (i >= line_count) break;
		float m = line_mask(UV.x, UV.y, line_pos[i], line_type[i], 0.075);
		if (m > 0.0) {
			paint = max(paint, m);
			paint_col = line_type[i] == 3 ? vec3(0.85, 0.66, 0.12) : vec3(0.86, 0.86, 0.82);
		}
	}
	float paint_wear = smoothstep(0.25, 0.75, vnoise(wp * 2.2)) * wear * 0.7;
	paint *= 1.0 - paint_wear;
	col = mix(col, paint_col, paint);
	float puddle = smoothstep(0.58, 0.72, vnoise(wp * 0.23 + 3.0)) * wetness;
	float wet = clamp(wetness * 0.85 + puddle, 0.0, 1.0);
	col *= mix(1.0, 0.55, wet * (1.0 - paint * 0.5));
	ALBEDO = col;
	float rough = mix(0.88, 0.12 + 0.2 * (1.0 - reflection_quality * 0.5), wet);
	ROUGHNESS = mix(rough, 0.03, puddle * 0.9);
	SPECULAR = mix(0.35, 0.75, wet);
	METALLIC = 0.0;
}
