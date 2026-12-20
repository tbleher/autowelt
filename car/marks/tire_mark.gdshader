shader_type spatial;
// Strip on the ground. COLOR: colour and visibility. UV: across and along (in m).
// UV2.x: how clear the tread is; 0 for sliding wheels.
render_mode blend_mix, depth_draw_never, cull_disabled, specular_disabled;

#include "ground_mark.gdshaderinc"

uniform float tread_length = 0.16;

varying float tread;

void vertex() {
	tread = UV2.x;
	POSITION = in_front_of_ground(MODELVIEW_MATRIX * vec4(VERTEX, 1.0), PROJECTION_MATRIX);
}

void fragment() {
	// Godot turns the normal of back faces, but the ground is always lit from above.
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	float across = abs(UV.x - 0.5) * 2.0;
	// V-shaped tread; too fine to see from far away, where it would flicker.
	float line = fract(UV.y / tread_length - across * 0.6);
	float clear = tread * clamp(1.5 - fwidth(UV.y / tread_length) * 3.0, 0.0, 1.0);
	float ribs = smoothstep(0.1, 0.3, line) * (1.0 - smoothstep(0.6, 0.8, line));
	float rough = 0.75 + 0.25 * noise(vec2(UV.x * 3.0, UV.y * 2.0));
	ALBEDO = to_light_color(COLOR.rgb, OUTPUT_IS_SRGB) * mix(1.0, 0.75 + 0.5 * ribs, clear);
	ALPHA = COLOR.a * rough * (1.0 - smoothstep(0.75, 1.0, across)) * near(VERTEX);
	// Strips thinner than a pixel would break up into dashes.
	ALPHA *= 1.0 - smoothstep(0.35, 0.9, fwidth(UV.x));
	ROUGHNESS = 1.0;
}
