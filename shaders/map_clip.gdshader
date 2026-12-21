shader_type canvas_item;
// Clips the minimap road layer to the round map frame.
uniform vec2 center;      // frame centre in canvas coordinates
uniform float radius;     // frame radius in canvas pixels
varying vec2 canvas_pos;

void vertex() {
	canvas_pos = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

void fragment() {
	if (distance(canvas_pos, center) > radius) {
		discard;
	}
}
