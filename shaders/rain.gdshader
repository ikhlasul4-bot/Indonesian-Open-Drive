shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, shadows_disabled, fog_disabled;
#include "res://shaders/noise.gdshaderinc"

// Rain streak curtain on nested cylinders around the camera.
uniform float intensity = 0.5;
uniform float brightness = 0.6;
uniform float wind = 0.3;

varying float layer;

void vertex() {
	layer = COLOR.a;
}

void fragment() {
	float ang = UV.x;
	float y = UV.y;
	float cols = mix(160.0, 60.0, layer);
	float speed = mix(9.0, 5.0, layer);
	vec2 p = vec2(ang * cols + y * wind * 3.0, y * 6.0 + TIME * speed);
	vec2 cell = floor(p);
	float rnd = hash12(cell * vec2(1.0, 0.37) + layer * 17.0);
	vec2 f = fract(p);
	float on = step(1.0 - intensity * 0.55, rnd);
	float streak = smoothstep(0.5, 0.0, abs(f.x - 0.5) * 6.0) * smoothstep(0.0, 0.25, f.y) * smoothstep(1.0, 0.55, f.y);
	float a = on * streak * mix(0.35, 0.18, layer);
	// fade top/bottom of the cylinder
	a *= smoothstep(0.0, 0.15, y) * smoothstep(1.0, 0.85, y);
	ALBEDO = vec3(0.75, 0.8, 0.88) * brightness;
	ALPHA = clamp(a, 0.0, 1.0);
}
