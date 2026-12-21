shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
// Falling water: streaks that move down with the water. UV is metres across and
// seconds since leaving the lip; UV2.x tells the back sheet (0) from the front one (1).

uniform vec3 water_color : source_color = vec3(0.62, 0.74, 0.78);
uniform vec3 foam_color : source_color = vec3(0.95, 0.97, 1.0);
uniform float half_width = 4.0;
uniform float fall_time = 1.4;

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

void fragment() {
	float layer = UV2.x;
	float x = UV.x + layer * 17.0;
	float time = UV.y;
	// The pattern moves with the water: what is at the lip now is lower later.
	float flow = (time - TIME) * 2.2;
	float streaks = noise(vec2(x * 2.6, flow)) * 0.55 + noise(vec2(x * 7.0 + 3.0, flow * 2.3)) * 0.3
			+ noise(vec2(x * 15.0, flow * 4.0)) * 0.15;
	float down = clamp(time / fall_time, 0.0, 1.0);
	// The water breaks up and turns white on the way down.
	float white = smoothstep(0.45, 0.85, streaks + down * 0.35);
	ALBEDO = mix(water_color, foam_color, white);
	ROUGHNESS = mix(0.15, 0.6, white);
	SPECULAR = 0.5;
	// Ragged edges, which fray further on the way down.
	float fray = noise(vec2(flow * 0.8, UV.x * 0.3 + layer * 5.0)) * (0.6 + down * 1.4);
	float edge = smoothstep(half_width + 0.3, half_width - 0.6, abs(UV.x) + fray - 0.3);
	float start = smoothstep(0.0, 0.06, time);
	float body = mix(0.55, 0.92, streaks) - layer * 0.25;
	// Gaps open lower down, where the water breaks into strands.
	body *= mix(1.0, smoothstep(0.25, 0.55, streaks), down * 0.7);
	ALPHA = clamp(body, 0.0, 1.0) * edge * start;
}
