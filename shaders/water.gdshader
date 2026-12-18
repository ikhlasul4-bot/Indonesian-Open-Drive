shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;
#include "res://shaders/noise.gdshaderinc"

// Shallow water for rice paddies, irrigation channels and flooded roads.
uniform vec3 shallow : source_color = vec3(0.32, 0.36, 0.24);
uniform vec3 deep : source_color = vec3(0.16, 0.22, 0.2);
uniform float ripple = 1.0;
global uniform float wetness;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = world_pos.xz;
	float t = TIME * 0.4;
	float r1 = vnoise(p * 0.9 + vec2(t, t * 0.6));
	float r2 = vnoise(p * 2.3 - vec2(t * 0.7, t));
	vec3 bump = normalize(vec3((r1 - 0.5) * 0.25 * ripple, 1.0, (r2 - 0.5) * 0.25 * ripple));
	NORMAL = normalize(mix(NORMAL, (VIEW_MATRIX * vec4(bump, 0.0)).xyz, 0.6 + wetness * 0.3));
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	ALBEDO = mix(deep, shallow, vnoise(p * 0.08)) * COLOR.rgb;
	ROUGHNESS = 0.05;
	METALLIC = 0.1;
	SPECULAR = 0.6 + fres * 0.4;
}
