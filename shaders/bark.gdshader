shader_type spatial;
render_mode world_vertex_coords, diffuse_burley;

// Smooth-barked gum: pale, streaked, shedding.

#include "include/common.gdshaderinc"
#include "include/globals.gdshaderinc"
uniform sampler2D flat_noise : repeat_enable, filter_linear_mipmap;
#include "include/wind.gdshaderinc"
#include "include/tree_wind.gdshaderinc"

varying float v_h;

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	v_h = VERTEX.y - root.y;
	VERTEX = tree_sway(VERTEX, root, COLOR.r, COLOR.g);
}

void fragment() {
	vec4 a = texture(flat_noise, vec2(UV.x * 0.35, UV.y * 0.045));
	vec4 b = texture(flat_noise, vec2(UV.x * 1.5, UV.y * 0.22));
	vec3 pale = vec3(0.40, 0.355, 0.295);
	vec3 shed = vec3(0.185, 0.125, 0.085);
	float m = smoothstep(0.46, 0.60, a.r + (1.0 - smoothstep(0.0, 2.8, v_h)) * 0.28);
	vec3 c = mix(pale, shed, m) * mix(0.72, 1.12, b.g);
	float wet = storm_wet.x;
	ALBEDO = c * mix(1.0, 0.52, wet) * COLOR.b;
	ROUGHNESS = mix(0.85, 0.38, wet);
	SPECULAR = mix(0.25, 0.5, wet);
}
