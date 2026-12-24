shader_type spatial;
render_mode cull_disabled;
// Moves the vertices with the bones like Godot does itself; see soft_skin.gd. Only for the
// Compatibility renderer, where colours are not converted. Vertex colours hold the
// materials' colours.
//FADE

const int MAX_BONES = 64;

// Three rows of a matrix for each bone.
uniform vec4 bones[192];
uniform vec3 glow = vec3(0.0);
// In place of everything else where alpha is 1, for silhouettes.
uniform vec4 only_color = vec4(0.0);
uniform float fade_from = 0.0;
uniform float fade_to = 0.0;

void vertex() {
	ivec4 bone = ivec4(CUSTOM0 + 0.5) * 3;
	vec4 row_x = bones[bone.x] * CUSTOM1.x + bones[bone.y] * CUSTOM1.y + bones[bone.z] * CUSTOM1.z + bones[bone.w] * CUSTOM1.w;
	bone += 1;
	vec4 row_y = bones[bone.x] * CUSTOM1.x + bones[bone.y] * CUSTOM1.y + bones[bone.z] * CUSTOM1.z + bones[bone.w] * CUSTOM1.w;
	bone += 1;
	vec4 row_z = bones[bone.x] * CUSTOM1.x + bones[bone.y] * CUSTOM1.y + bones[bone.z] * CUSTOM1.z + bones[bone.w] * CUSTOM1.w;
	vec4 place = vec4(VERTEX, 1.0);
	VERTEX = vec3(dot(row_x, place), dot(row_y, place), dot(row_z, place));
	NORMAL = normalize(vec3(dot(row_x.xyz, NORMAL), dot(row_y.xyz, NORMAL), dot(row_z.xyz, NORMAL)));
}

void fragment() {
#ifdef FADE
	float fade = smoothstep(fade_from, fade_to, length(VERTEX));
	if (fade < 0.001 || fade < fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))))) {
		discard;
	}
#endif
	ALBEDO = mix(COLOR.rgb, vec3(0.0), only_color.a);
	SPECULAR = 0.5 * (1.0 - only_color.a);
	ROUGHNESS = 1.0;
	EMISSION = mix(glow, only_color.rgb, only_color.a);
}
