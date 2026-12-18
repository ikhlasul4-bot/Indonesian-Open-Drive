shader_type spatial;
render_mode diffuse_lambert, cull_disabled;
#include "res://shaders/noise.gdshaderinc"

// Shell-textured rice canopy: several stacked quads per paddy; each layer
// discards fragments outside thin "blade" cells, so the field reads as dense
// rice plants with depth, swaying in the wind. COLOR.rgb = crop colour,
// COLOR.a = layer height fraction (0 bottom .. 1 top).
global uniform float wind_strength;
global uniform float wetness;

varying vec3 world_pos;
varying float layer;

void vertex() {
	layer = COLOR.a;
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float sway = sin(TIME * 1.6 + wp.x * 0.21 + wp.z * 0.17) * (0.12 + wind_strength * 0.25) * layer * layer;
	VERTEX.x += sway;
	VERTEX.z += sway * 0.6;
	world_pos = wp;
}

void fragment() {
	vec2 p = world_pos.xz * 7.0;
	vec2 cell = floor(p);
	vec2 f = fract(p) - 0.5;
	float h = thash(cell);
	vec2 off = vec2(thash(cell + vec2(97.0, 13.0)), thash(cell + vec2(41.0, 173.0))) - 0.5;
	float d = length(f - off * 0.5);
	float radius = mix(0.42, 0.06, layer) * (0.7 + 0.5 * h);
	if (d > radius || h < layer * 0.55) {
		discard;
	}
	float big = tn(world_pos.xz * 0.15);
	vec3 col = COLOR.rgb * (0.7 + 0.45 * layer) * (0.88 + 0.24 * big);
	ALBEDO = col * mix(1.0, 0.85, wetness);
	ROUGHNESS = 0.75;
	BACKLIGHT = col * 0.4;
}
