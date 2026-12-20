shader_type spatial;
// Round dent that is only painted: dark in the middle, with a lit rim.
// UV: position from -1 to 1. COLOR: colour of the ground below the surface.
render_mode blend_mix, depth_draw_never, cull_disabled, specular_disabled;

#include "ground_mark.gdshaderinc"

// Steepness of the painted slopes.
uniform float depth = 1.1;
uniform vec3 rim_tint = vec3(1.5);

varying vec3 right;
varying vec3 forward;

void vertex() {
	right = (MODELVIEW_MATRIX * vec4(TANGENT, 0.0)).xyz;
	forward = (MODELVIEW_MATRIX * vec4(cross(NORMAL, TANGENT), 0.0)).xyz;
	POSITION = in_front_of_ground(MODELVIEW_MATRIX * vec4(VERTEX, 1.0), PROJECTION_MATRIX);
}

// UV2.x makes every crater different. Height: bowl, rim, then flat.
float height(vec2 p, float seed) {
	float angle_noise = noise(normalize(p + vec2(0.0001)) * 2.5 + seed);
	float r = length(p) * (0.85 + 0.45 * angle_noise);
	float bowl = -0.55 * (1.0 - smoothstep(0.0, 0.62, r));
	float rim = 0.3 * smoothstep(0.35, 0.68, r) * (1.0 - smoothstep(0.68, 1.0, r));
	float lumps = (noise(p * 7.0 + seed) - 0.5) * 0.12 + (noise(p * 17.0 + seed) - 0.5) * 0.05;
	return bowl + rim + lumps;
}

void fragment() {
	// Godot turns the normal of back faces, but the ground is always lit from above.
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	float seed = UV2.x;
	float h = height(UV, seed);
	float step = 0.03;
	vec2 slope = vec2(height(UV + vec2(step, 0.0), seed) - h, height(UV + vec2(0.0, step), seed) - h) / step;
	NORMAL = normalize(normalize(NORMAL) - (normalize(right) * slope.x + normalize(forward) * slope.y) * depth);
	float r = length(UV) * (0.85 + 0.45 * noise(normalize(UV + vec2(0.0001)) * 2.5 + seed));
	float inside = 1.0 - smoothstep(0.2, 0.7, r);
	ALBEDO = to_light_color(COLOR.rgb, OUTPUT_IS_SRGB) * mix(rim_tint, vec3(0.8), inside) * (0.8 + 0.4 * noise(UV * 12.0 + seed));
	// The edge breaks up into clods.
	float clods = noise(UV * 9.0 + seed) * 0.5 + noise(UV * 21.0) * 0.3;
	ALPHA = COLOR.a * (1.0 - smoothstep(0.55, 0.75, r - 0.3 * clods + 0.05)) * near(VERTEX);
	// Never reach the straight edge of the mesh.
	ALPHA *= 1.0 - smoothstep(0.8, 0.98, length(UV));
	ROUGHNESS = 1.0;
}
