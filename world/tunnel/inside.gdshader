shader_type spatial;
render_mode unshaded, shadows_disabled;
// Walls and road inside a tunnel. The light of the lamps and the daylight from the
// entrances are calculated here: cheap, and the same in all renderers.

uniform sampler2D surface : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float texture_size = 2.7;
uniform bool is_road = false;
uniform float half_length = 56.0;
uniform float half_width = 4.5;
uniform float lamp_height = 5.7;
uniform float lamp_spacing = 14.0;
uniform vec3 lamp_color : source_color = vec3(1.0, 0.88, 0.68);
uniform float lamp_strength = 1.9;
uniform vec3 daylight : source_color = vec3(0.75, 0.82, 0.9);
// Distance from the entrance at which about a third of the daylight is left.
uniform float daylight_reach = 6.0;

varying vec3 place;
varying vec3 facing;

// In the Compatibility renderer (web) unshaded materials work with the colours of
// the screen: source_color does not make them linear, and ALBEDO is shown as it is.
vec3 to_linear(vec3 color) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	return pow(color, vec3(2.2));
#else
	return color;
#endif
}

vec3 to_screen(vec3 color) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	return pow(color, vec3(1.0 / 2.2));
#else
	return color;
#endif
}

void vertex() {
	place = VERTEX;
	facing = NORMAL;
}

void fragment() {
	vec3 color = to_linear(texture(surface, UV / texture_size).rgb);
	float dirt = to_linear(texture(surface, UV / (texture_size * 7.3)).rgb).g;
	vec3 normal = normalize(facing);
	if (is_road) {
		// Lines at the edges and a dashed one in the middle.
		float blur = fwidth(place.x);
		float line = 1.0 - smoothstep(0.07, 0.07 + blur, abs(abs(place.x) - half_width + 0.45));
		float dash = step(fract(place.z / 9.0), 0.45);
		line = max(line, dash * (1.0 - smoothstep(0.07, 0.07 + blur, abs(place.x))));
		color = mix(color, vec3(0.7), line * 0.8);
	} else {
		// Soot: darker towards the bottom and in patches.
		color *= mix(0.55, 1.0, smoothstep(0.0, 1.6, place.y)) * (0.7 + 0.6 * dirt);
		// Joints between the concrete segments.
		float joint = abs(fract(place.z / 4.0) - 0.5) * 4.0;
		color *= mix(0.6, 1.0, smoothstep(1.96, 1.9, joint));
	}
	vec3 light = vec3(0.035, 0.032, 0.03);
	// The nearest three lamps; there is half a space before the entrances.
	float index = floor((place.z + half_length) / lamp_spacing);
	for (int i = -1; i <= 1; i++) {
		float z = (index + float(i) + 0.5) * lamp_spacing - half_length;
		if (abs(z) > half_length) {
			continue;
		}
		vec3 to_lamp = vec3(0.0, lamp_height, z) - place;
		float distance_2 = dot(to_lamp, to_lamp);
		// The vault beside a lamp is lit at a flat angle, so do not go to zero.
		float angle = max(dot(normal, to_lamp) / sqrt(distance_2), 0.0) * 0.8 + 0.2;
		light += to_linear(lamp_color) * lamp_strength * angle * 6.0 / (distance_2 + 6.0);
	}
	float inwards = half_length - abs(place.z);
	light += to_linear(daylight) * 0.9 * exp(-inwards / daylight_reach);
	ALBEDO = to_screen(color * light);
}
