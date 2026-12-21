shader_type spatial;
// One-draw-call pedestrian (see HumanFactory). UV2.x = body part:
// 0 torso, 1 head, 2 arm (-x), 3 arm (+x), 4 leg (-x), 5 leg (+x).
// The mesh holds the rest pose with the hips at y = 0.92; Npc.pose() sends
// the joint angles as instance uniforms, so animating a person moves no nodes.

instance uniform vec4 pose_a = vec4(0.0);                  // leg -x, leg +x, arm -x, arm +x (pitch)
instance uniform vec4 pose_b = vec4(0.0, 0.0, 0.92, 0.0);  // arm -x roll, arm +x roll, hips height, hips pitch
instance uniform float head_yaw = 0.0;

mat3 rot_x(float a) {
	float c = cos(a);
	float s = sin(a);
	return mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, c, s), vec3(0.0, -s, c));
}

mat3 rot_y(float a) {
	float c = cos(a);
	float s = sin(a);
	return mat3(vec3(c, 0.0, -s), vec3(0.0, 1.0, 0.0), vec3(s, 0.0, c));
}

mat3 rot_z(float a) {
	float c = cos(a);
	float s = sin(a);
	return mat3(vec3(c, s, 0.0), vec3(-s, c, 0.0), vec3(0.0, 0.0, 1.0));
}

void vertex() {
	int k = int(UV2.x + 0.5);
	vec3 h = VERTEX - vec3(0.0, 0.92, 0.0);
	vec3 n = NORMAL;
	if (k == 1) {
		vec3 pv = vec3(0.0, 0.7, 0.0);
		mat3 r = rot_y(head_yaw);
		h = pv + r * (h - pv);
		n = r * n;
	} else if (k == 2 || k == 3) {
		vec3 pv = vec3(k == 2 ? -0.23 : 0.23, 0.55, 0.0);
		mat3 r = rot_x(k == 2 ? pose_a.z : pose_a.w) * rot_z(k == 2 ? pose_b.x : pose_b.y);
		h = pv + r * (h - pv);
		n = r * n;
	} else if (k >= 4) {
		vec3 pv = vec3(k == 4 ? -0.1 : 0.1, 0.0, 0.0);
		mat3 r = rot_x(k == 4 ? pose_a.x : pose_a.y);
		h = pv + r * (h - pv);
		n = r * n;
	}
	mat3 hr = rot_x(pose_b.w);
	VERTEX = vec3(0.0, pose_b.z, 0.0) + hr * h;
	NORMAL = hr * n;
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.85;
	METALLIC = 0.0;
}
