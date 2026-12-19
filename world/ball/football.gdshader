shader_type spatial;
// Pattern of a football (a truncated icosahedron) on a sphere: 12 black
// pentagons and 20 white hexagons with seams between them.

uniform vec3 light_color : source_color = vec3(0.93);
uniform vec3 dark_color : source_color = vec3(0.03);
uniform vec3 seam_color : source_color = vec3(0.35);
uniform float seam_width : hint_range(0.0, 0.1) = 0.018;

varying vec3 direction;

// Distances of the faces from the middle of the body; the nearest face wins.
const float PENTAGON = 1.0 / 2.327438;
const float HEXAGON = 1.0 / 2.267284;
const float G = 1.618034;

void vertex() {
	direction = VERTEX;
}

void add_face(float value, bool pentagon, inout vec2 best, inout bool dark) {
	if (value > best.x) {
		best = vec2(value, best.x);
		dark = pentagon;
	} else {
		best.y = max(best.y, value);
	}
}

void fragment() {
	// Every face has a twin on the other side, hence abs().
	vec3 n = normalize(direction);
	vec2 best = vec2(0.0);
	bool dark = false;
	vec2 p = normalize(vec2(1.0, G)) * PENTAGON;
	add_face(abs(n.y * p.x + n.z * p.y), true, best, dark);
	add_face(abs(n.y * p.x - n.z * p.y), true, best, dark);
	add_face(abs(n.x * p.x + n.y * p.y), true, best, dark);
	add_face(abs(n.x * p.x - n.y * p.y), true, best, dark);
	add_face(abs(n.z * p.x + n.x * p.y), true, best, dark);
	add_face(abs(n.z * p.x - n.x * p.y), true, best, dark);
	float c = HEXAGON / sqrt(3.0);
	add_face(abs(n.x + n.y + n.z) * c, false, best, dark);
	add_face(abs(n.x + n.y - n.z) * c, false, best, dark);
	add_face(abs(n.x - n.y + n.z) * c, false, best, dark);
	add_face(abs(-n.x + n.y + n.z) * c, false, best, dark);
	vec2 h = normalize(vec2(1.0 / G, G)) * HEXAGON;
	add_face(abs(n.y * h.y + n.z * h.x), false, best, dark);
	add_face(abs(n.y * h.y - n.z * h.x), false, best, dark);
	add_face(abs(n.x * h.y + n.y * h.x), false, best, dark);
	add_face(abs(n.x * h.y - n.y * h.x), false, best, dark);
	add_face(abs(n.z * h.y + n.x * h.x), false, best, dark);
	add_face(abs(n.z * h.y - n.x * h.x), false, best, dark);
	float gap = (best.x - best.y) / HEXAGON;
	float smoothing = max(fwidth(gap), 0.0001);
	float seam = 1.0 - smoothstep(seam_width - smoothing, seam_width + smoothing, gap);
	ALBEDO = mix(dark ? dark_color : light_color, seam_color, dark ? 0.0 : seam);
	ROUGHNESS = 0.55;
}
