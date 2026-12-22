shader_type spatial;
render_mode cull_disabled, shadows_disabled, specular_schlick_ggx;
// Calm lake water: clear at the shore, darker where it is deep.

uniform vec3 shallow_color : source_color = vec3(0.16, 0.42, 0.42);
uniform vec3 deep_color : source_color = vec3(0.02, 0.11, 0.17);
// Water depth in metres at which the ground is no longer visible.
uniform float visible_depth : hint_range(0.1, 10.0) = 2.6;
uniform float foam_width : hint_range(0.0, 1.0) = 0.16;
uniform float wave_strength : hint_range(0.0, 1.0) = 0.22;
// Calm water mirrors the sky; muddy water hardly does.
uniform float roughness : hint_range(0.0, 1.0) = 0.08;
uniform sampler2D waves : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D depth_texture : hint_depth_texture, filter_nearest, repeat_disable;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 a = texture(waves, world_pos.xz * 0.11 + TIME * vec2(0.018, 0.011)).xy;
	vec2 b = texture(waves, world_pos.xz * 0.043 - TIME * vec2(0.007, 0.012)).xy;
	vec2 slope = (a + b - 1.0) * wave_strength;
	NORMAL = normalize((VIEW_MATRIX * vec4(slope.x, 1.0, slope.y, 0.0)).xyz);

	// Position of the ground behind this pixel, to get the depth below it.
	float depth = texture(depth_texture, SCREEN_UV).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	depth = depth * 2.0 - 1.0;  // OpenGL (the web build) has depths from -1 to 1
#endif
	vec4 ground = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	vec3 ground_world = (INV_VIEW_MATRIX * vec4(ground.xyz / ground.w, 1.0)).xyz;
	float below = max(world_pos.y - ground_world.y, 0.0);

	float murk = 1.0 - exp(-below * 3.0 / visible_depth);
	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 5.0);
	float foam = 1.0 - smoothstep(0.0, foam_width * (0.7 + (a.x + b.y) * 0.6), below);
	ALBEDO = mix(mix(shallow_color, deep_color, murk), vec3(0.85), foam * 0.6);
	ALPHA = clamp(max(mix(0.25, 0.93, murk) + fresnel * 0.5, foam * 0.55), 0.0, 1.0) * smoothstep(0.0, 0.03, below);
	ROUGHNESS = mix(roughness, 0.7, foam);
	SPECULAR = 0.6;
}
