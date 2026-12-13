shader_type spatial;
// World-space grid, so that speed and distance are visible while driving.

uniform vec3 base_color : source_color = vec3(0.33, 0.45, 0.3);
uniform vec3 line_color : source_color = vec3(0.6, 0.7, 0.55);

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float grid(vec2 p, float size, float width) {
	vec2 coord = p / size;
	vec2 w = fwidth(coord);
	vec2 d = abs(fract(coord - 0.5) - 0.5);
	vec2 l = 1.0 - smoothstep(vec2(width / size), vec2(width / size) + w * 1.5, d);
	// Fade out before the lines get too dense to draw cleanly.
	return max(l.x, l.y) * (1.0 - smoothstep(0.15, 0.5, max(w.x, w.y)));
}

void fragment() {
	float lines = max(grid(world_pos.xz, 2.0, 0.015) * 0.35, grid(world_pos.xz, 10.0, 0.05));
	ALBEDO = mix(base_color, line_color, lines);
	ROUGHNESS = 0.95;
}
