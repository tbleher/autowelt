shader_type spatial;
// Glowing lava below dark, slowly drifting plates. Unshaded: it lights itself, day and night.
render_mode unshaded, shadows_disabled;

uniform vec3 hot : source_color = vec3(1.0, 0.72, 0.2);
uniform vec3 glow : source_color = vec3(0.95, 0.25, 0.04);
uniform vec3 crust : source_color = vec3(0.16, 0.05, 0.04);
uniform float plate_size = 5.0;

varying vec2 place;

void vertex() {
	place = VERTEX.xz / plate_size;
}

vec2 corner(vec2 cell) {
	return fract(sin(vec2(dot(cell, vec2(127.1, 311.7)), dot(cell, vec2(269.5, 183.3)))) * 43758.5);
}

void fragment() {
	// Distance to the edges between plates that wander.
	vec2 cell = floor(place);
	vec2 inside = fract(place);
	float nearest = 9.0;
	float second = 9.0;
	for (int x = -1; x <= 1; x++) {
		for (int y = -1; y <= 1; y++) {
			vec2 next = vec2(float(x), float(y));
			vec2 middle = 0.5 + 0.4 * sin(TIME * 0.35 + 6.28 * corner(cell + next));
			float away = length(next + middle - inside);
			second = min(second, max(away, nearest));
			nearest = min(nearest, away);
		}
	}
	float crack = 1.0 - smoothstep(0.02, 0.32, second - nearest);
	float pulse = 0.85 + 0.15 * sin(TIME * 0.9 + place.x + place.y);
	ALBEDO = mix(mix(crust, glow, smoothstep(0.0, 0.6, crack) * pulse), hot, smoothstep(0.65, 1.0, crack) * pulse);
}
