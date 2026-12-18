shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;
#include "res://shaders/noise.gdshaderinc"

// Vertex colour = base albedo. UV2.x = surface kind:
//  0 plaster/wall, 1 window glass, 2 illuminated sign, 3 lamp bulb, 4 metal/roof sheet
// UV2.y = per-element random seed (which windows are lit at night).
global uniform float night_factor;
global uniform float wetness;

varying vec3 world_pos;
varying vec3 obj_pos;
varying float kind;
varying float seed;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	obj_pos = VERTEX;
	kind = UV2.x;
	seed = UV2.y;
}

void fragment() {
	vec3 col = COLOR.rgb;
	float k = floor(kind + 0.5);
	if (k < 0.5 || k > 3.5) {
		vec2 p = world_pos.xz + world_pos.y * 0.7;
		float n = fbm3(p * 0.8);
		col *= 0.86 + 0.24 * n;
		// tropical rain staining: darker, greener toward the ground
		float h = obj_pos.y;
		float stain = (1.0 - smoothstep(0.0, 1.6, h)) * 0.35 + vnoise(vec2(p.x * 0.4, h * 0.3)) * 0.12;
		col = mix(col, col * vec3(0.62, 0.66, 0.55), clamp(stain, 0.0, 0.6));
		col *= mix(1.0, 0.72, wetness);
		ALBEDO = col;
		ROUGHNESS = k > 3.5 ? mix(0.45, 0.2, wetness) : mix(0.92, 0.6, wetness);
		METALLIC = k > 3.5 ? 0.35 : 0.0;
	} else if (k < 1.5) {
		// glass: dark reflective by day, randomly lit warm/cool by night
		ALBEDO = col * 0.35;
		ROUGHNESS = 0.08;
		METALLIC = 0.2;
		SPECULAR = 0.8;
		float lit = step(0.42, fract(seed * 13.17 + floor(world_pos.y * 0.3) * 0.37));
		vec3 warm = mix(vec3(1.0, 0.78, 0.45), vec3(0.8, 0.9, 1.0), step(0.7, fract(seed * 7.3)));
		EMISSION = warm * lit * night_factor * 1.6;
	} else if (k < 2.5) {
		ALBEDO = col;
		ROUGHNESS = 0.5;
		EMISSION = col * (0.15 + night_factor * 1.4);
	} else {
		ALBEDO = vec3(1.0, 0.95, 0.85);
		EMISSION = vec3(1.0, 0.82, 0.55) * night_factor * 5.0;
	}
}
