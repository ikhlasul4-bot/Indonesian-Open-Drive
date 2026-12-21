shader_type spatial;
// One-draw-call traffic signal (pole, housing and three lamps in one mesh).
// UV2.x = 0 pole/housing, 1 red lamp, 2 yellow lamp, 3 green lamp.
// `lit` (instance uniform) picks the lamp that is on: 0 red, 1 yellow, 2 green.

instance uniform float lit = 0.0;

varying vec3 v_alb;
varying vec3 v_emi;
varying vec3 v_rms;

void vertex() {
	int k = int(UV2.x + 0.5);
	v_alb = COLOR.rgb;
	v_emi = vec3(0.0);
	v_rms = vec3(0.6, 0.3, 0.5);
	if (k >= 1) {
		// lenses look unlit (flat colour), like the old unshaded lamp materials
		bool on = int(lit + 0.5) == k - 1;
		vec3 c_on = k == 1 ? vec3(1.0, 0.12, 0.08) : (k == 2 ? vec3(1.0, 0.7, 0.05) : vec3(0.1, 1.0, 0.45));
		vec3 c_off = k == 1 ? vec3(0.25, 0.04, 0.03) : (k == 2 ? vec3(0.25, 0.18, 0.02) : vec3(0.03, 0.2, 0.08));
		v_alb = vec3(0.0);
		v_emi = on ? c_on : c_off;
		v_rms = vec3(1.0, 0.0, 0.0);
	}
}

void fragment() {
	ALBEDO = v_alb;
	ROUGHNESS = v_rms.x;
	METALLIC = v_rms.y;
	SPECULAR = v_rms.z;
	EMISSION = v_emi;
}
