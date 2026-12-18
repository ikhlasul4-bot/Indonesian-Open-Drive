shader_type sky;
#include "res://shaders/noise.gdshaderinc"

// Day/night sky with sun, moon, stars and drifting tropical clouds.
uniform vec3 top_color : source_color = vec3(0.25, 0.45, 0.8);
uniform vec3 horizon_color : source_color = vec3(0.7, 0.8, 0.9);
uniform vec3 ground_color : source_color = vec3(0.3, 0.32, 0.3);
uniform vec3 sun_color : source_color = vec3(1.0, 0.95, 0.85);
uniform float sun_size = 0.9995;
uniform float cloud_cover = 0.35;
uniform vec3 cloud_color : source_color = vec3(1.0);
uniform float cloud_darkness = 0.0;
uniform float star_amount = 0.0;
uniform float flash = 0.0;

void sky() {
	vec3 d = EYEDIR;
	float h = d.y;
	vec3 col;
	if (h >= 0.0) {
		col = mix(horizon_color, top_color, pow(clamp(h, 0.0, 1.0), 0.55));
	} else {
		col = mix(horizon_color, ground_color, clamp(-h * 4.0, 0.0, 1.0));
	}
	if (!AT_CUBEMAP_PASS) {
		vec3 sd = LIGHT0_DIRECTION;
		float sdot = dot(d, sd);
		col += sun_color * smoothstep(sun_size - 0.0004, sun_size, sdot) * 6.0 * LIGHT0_ENERGY * (1.0 - cloud_cover * 0.7);
		col += sun_color * pow(max(sdot, 0.0), 12.0) * 0.35 * LIGHT0_ENERGY;
		// moon roughly opposite the sun
		float mdot = dot(d, -sd);
		col += vec3(0.85, 0.88, 0.95) * smoothstep(0.9993, 0.9996, mdot) * star_amount * 1.5;
		if (h > 0.0 && star_amount > 0.01) {
			vec2 sp = d.xz / (h + 0.25) * 140.0;
			float s = step(0.9965, hash12(floor(sp))) * smoothstep(0.0, 0.25, h);
			col += vec3(s) * star_amount * (1.0 - cloud_cover);
		}
	}
	if (h > 0.0) {
		vec2 cp = d.xz / (h + 0.12) * 1.6 + vec2(TIME * 0.004, TIME * 0.0025);
		float c = fbm3(cp) * 0.65 + fbm3(cp * 2.7 + 5.0) * 0.35;
		float cov = smoothstep(1.0 - cloud_cover - 0.08, 1.0 - cloud_cover + 0.28, c);
		cov *= smoothstep(0.0, 0.12, h);
		vec3 cc = mix(cloud_color, cloud_color * 0.45, cloud_darkness * (0.6 + 0.4 * c));
		col = mix(col, cc, cov * 0.95);
	}
	col += vec3(0.75, 0.8, 1.0) * flash;
	COLOR = col;
}
