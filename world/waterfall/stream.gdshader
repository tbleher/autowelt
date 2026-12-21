shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
// The stream on top of the rock, flowing towards +Z (the lip). UV is in metres;
// UV2.x goes from -1 at one bank to 1 at the other, COLOR.a fades it in at the spring.

uniform vec3 water_color : source_color = vec3(0.2, 0.44, 0.5);
uniform vec3 foam_color : source_color = vec3(0.9, 0.95, 0.97);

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
	// Lit from above, whichever side of the triangles is seen.
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	vec2 flow = vec2(UV.x * 1.6, UV.y * 0.7 - TIME * 2.4);
	float ripples = noise(flow) * 0.6 + noise(flow * 3.1 + 7.0) * 0.4;
	float lines = noise(vec2(UV.x * 4.0, UV.y * 0.25 - TIME * 1.5));
	float bank = abs(UV2.x);
	// White water near the banks and towards the lip, where it speeds up.
	float foam = smoothstep(0.6, 0.85, ripples) * 0.4 + smoothstep(0.65, 0.9, lines) * 0.35
			+ smoothstep(0.7, 1.0, bank) * 0.3 + smoothstep(-2.0, 0.0, UV.y) * 0.4;
	ALBEDO = mix(water_color, foam_color, clamp(foam, 0.0, 1.0));
	ROUGHNESS = 0.12;
	SPECULAR = 0.6;
	float edge = smoothstep(1.0, 0.75, bank + (ripples - 0.5) * 0.3);
	ALPHA = (0.82 + foam * 0.15) * edge * smoothstep(0.0, 0.25, COLOR.a);
}
