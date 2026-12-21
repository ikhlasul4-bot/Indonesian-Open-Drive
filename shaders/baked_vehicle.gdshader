shader_type spatial;
// One-draw-call NPC vehicle (see CarBaker). Per-vertex data:
//   COLOR = albedo, UV = (roughness, metallic),
//   UV2.x = part kind: 0 plain, 1 paint, 2 head lamp, 3 tail lamp, 4 reverse lamp,
//           5 indicator L, 6 indicator R, 7 beacon A, 8 beacon B, 9 front wheel, 10 rear wheel
// Lamp states, paint and wheel spin are instance uniforms: changing them
// touches no nodes and no materials.

instance uniform vec4 paint = vec4(0.8, 0.8, 0.8, 1.0);
instance uniform vec4 lamps = vec4(0.0);   // head, tail/brake, reverse energies
instance uniform vec4 ind = vec4(0.0);     // indicator L, indicator R, beacon A, beacon B energies
instance uniform vec4 wheel = vec4(0.0);   // front axle z, rear axle z, wheel centre y, spin angle

varying vec3 v_alb;
varying vec3 v_emi;
varying vec2 v_rm;

void vertex() {
	int k = int(UV2.x + 0.5);
	v_alb = k == 1 ? paint.rgb : COLOR.rgb;
	v_rm = UV;
	v_emi = vec3(0.0);
	if (k == 2) {
		v_emi = vec3(1.0, 0.97, 0.88) * lamps.x;
	} else if (k == 3) {
		v_emi = vec3(1.0, 0.08, 0.05) * lamps.y;
	} else if (k == 4) {
		v_emi = vec3(1.0) * lamps.z;
	} else if (k == 5) {
		v_emi = vec3(1.0, 0.55, 0.05) * ind.x;
	} else if (k == 6) {
		v_emi = vec3(1.0, 0.55, 0.05) * ind.y;
	} else if (k == 7) {
		v_emi = COLOR.rgb * ind.z;
	} else if (k == 8) {
		v_emi = COLOR.rgb * ind.w;
	} else if (k >= 9) {
		// wheels roll about the car's X axis through their hub
		vec2 hub = vec2(wheel.z, k == 9 ? wheel.x : wheel.y);
		float c = cos(-wheel.w);
		float s = sin(-wheel.w);
		vec2 p = VERTEX.yz - hub;
		VERTEX.yz = hub + vec2(c * p.x - s * p.y, s * p.x + c * p.y);
		NORMAL.yz = vec2(c * NORMAL.y - s * NORMAL.z, s * NORMAL.y + c * NORMAL.z);
	}
}

void fragment() {
	ALBEDO = v_alb;
	ROUGHNESS = v_rm.x;
	METALLIC = v_rm.y;
	EMISSION = v_emi;
}
