shader_type spatial;
// Dirt drawn over the car's model (material_overlay), set by CarDirt. It sticks to the
// body: the pattern is calculated in the car's space. Low parts and the rear get dirty
// first; with more dirt it climbs higher and splashes reach the roof.
render_mode blend_mix, depth_draw_never, cull_back, specular_disabled;

// From world space into the car's space, updated every frame.
uniform mat4 to_car;
// 0 clean, 1 as dirty as it gets.
uniform float amount : hint_range(0.0, 1.0) = 0.0;
uniform vec3 dirt_color : source_color = vec3(0.42, 0.32, 0.22);
// Lowest and highest point and rear and front end of the body, in the car's space.
uniform vec2 height_range = vec2(0.0, 1.5);
uniform vec2 length_range = vec2(-2.0, 2.0);
// Front and rear axle along the car: the wheels throw dirt up behind them.
uniform vec2 axles = vec2(1.3, -1.3);

varying vec3 car_position;

float hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float value_noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x),
			mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
			mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x),
			mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void vertex() {
	car_position = (to_car * MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float h = clamp((car_position.y - height_range.x) / (height_range.y - height_range.x), 0.0, 1.0);
	float z = car_position.z;
	float rear = 1.0 - clamp((z - length_range.x) / (length_range.y - length_range.x), 0.0, 1.0);
	// Stretched along the car, as the airflow draws dirt out into streaks.
	vec3 p = car_position * vec3(1.0, 1.0, 0.45);
	float blotches = value_noise(p * 3.0) * 0.6 + value_noise(p * 8.0) * 0.4;
	float drops = value_noise(car_position * 11.0);
	// Behind each wheel the dirt is thrown higher.
	// Not pow(), which is undefined for negative numbers.
	float from_front = (z - axles.x + 0.55) / 0.6;
	float from_rear = (z - axles.y + 0.55) / 0.7;
	float behind_front = exp(-from_front * from_front);
	float behind_rear = exp(-from_rear * from_rear);
	float arches = max(behind_front, behind_rear);
	// How high the dirt reaches: the rear more than the front.
	float reach = amount * (0.55 + 0.3 * rear + 0.3 * arches) + 0.06;
	float edge = reach - h + (blotches - 0.5) * 0.4;
	float cover = smoothstep(0.0, 0.08, edge) * smoothstep(0.2 - amount * 0.4, 0.55, blotches + amount * 0.25);
	// Drops above the dirt line, more behind the wheels.
	float splashes = smoothstep(0.0, 0.04, drops - 1.0 + amount * (0.22 + 0.15 * arches))
			* smoothstep(-0.45, 0.0, edge);
	ALBEDO = dirt_color * mix(0.72, 1.12, blotches);
	ROUGHNESS = 1.0;
	ALPHA = clamp(max(cover * (0.62 + 0.25 * amount), splashes * 0.8), 0.0, 0.9);
}
