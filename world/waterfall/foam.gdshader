shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
// Foam where the water lands, spreading out from the line it falls on (local z 0... set by the mesh).

uniform vec2 half_size = vec2(6.5, 3.0);
uniform float half_width = 4.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
			mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

varying vec2 at;

void vertex() {
	at = VERTEX.xz;
}

void fragment() {
	// The water lands half a metre behind the middle of the plane.
	vec2 from = vec2(max(abs(at.x) - half_width, 0.0), at.y + 0.5);
	float away = length(from * vec2(1.0, 1.3));
	float flow = away * 1.5 - TIME * 1.2;
	float bubbles = noise(vec2(at.x * 2.0, flow)) * 0.6 + noise(at * 5.0 + vec2(0.0, -TIME * 2.0)) * 0.4;
	float reach = 1.0 - smoothstep(0.3, 2.8, away);
	ALBEDO = vec3(0.93, 0.96, 0.98);
	ROUGHNESS = 0.7;
	ALPHA = clamp(reach * smoothstep(0.25, 0.7, bubbles + reach * 0.35), 0.0, 0.9);
}
