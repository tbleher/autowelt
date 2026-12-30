shader_type spatial;
// Glowing arrows that run along a built object with a turbo. UV is in metres: across from the
// middle, and along the way.
render_mode unshaded, shadows_disabled;

uniform vec3 color : source_color = vec3(1.0, 0.6, 0.1);
uniform vec3 back : source_color = vec3(0.03, 0.035, 0.05);
uniform float speed = 2.0;
// Half the width of an arrow.
uniform float reach = 0.8;

void vertex() {
	// A little towards the camera, or the object's own surface would show through far away.
	POSITION = PROJECTION_MATRIX * vec4((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz * 0.998, 1.0);
}

void fragment() {
	float across = abs(UV.x) / reach;
	// Along the way, an arrow every 1.2 m; its sides lag behind its tip.
	float phase = fract((UV.y + abs(UV.x) * 0.8 - TIME * speed) / 1.2);
	float soft = fwidth(UV.y) / 1.2 + 0.02;
	float arrow = smoothstep(0.0, soft, phase) * (1.0 - smoothstep(0.42, 0.42 + soft, phase));
	arrow *= 1.0 - smoothstep(0.95, 1.0, across);
	// Far away the arrows are too fine to be drawn one by one.
	arrow = mix(arrow, 0.4 * step(across, 1.0), clamp(soft * 2.0 - 0.6, 0.0, 1.0));
	ALBEDO = mix(back, color, arrow);
}
