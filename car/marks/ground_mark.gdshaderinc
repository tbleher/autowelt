// Shared by everything that lies flat on the ground.

// Marks fade out towards this distance, where the terrain gets less detailed.
uniform float view_distance = 110.0;

// Converts a colour as chosen in the Inspector for calculating light. The Compatibility
// renderer (web build) calculates in screen colours: pass OUTPUT_IS_SRGB.
vec3 to_light_color(vec3 color, bool output_is_srgb) {
	if (output_is_srgb) {
		return color;
	}
	return mix(pow((color + 0.055) / 1.055, vec3(2.4)), color / 12.92, lessThan(color, vec3(0.04045)));
}

// Moves a point towards the camera in the depth buffer only, so that the ground
// between two points of the mark does not cover it. The picture is unchanged.
vec4 in_front_of_ground(vec4 view_position, mat4 projection) {
	float distance = length(view_position.xyz);
	float offset = min(0.05 + distance * 0.006, distance * 0.1);
	vec4 closer = projection * vec4(view_position.xyz * (1.0 - offset / distance), 1.0);
	vec4 clip = projection * view_position;
	clip.z = closer.z / closer.w * clip.w;
	return clip;
}

float near(vec3 view_position) {
	return 1.0 - smoothstep(0.6, 1.0, length(view_position) / view_distance);
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(cell), hash(cell + vec2(1.0, 0.0)), f.x),
			mix(hash(cell + vec2(0.0, 1.0)), hash(cell + vec2(1.0, 1.0)), f.x), f.y);
}
