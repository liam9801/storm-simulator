shader_type spatial;
render_mode world_vertex_coords, cull_disabled, diffuse_lambert_wrap, depth_prepass_alpha;

#include "include/common.gdshaderinc"
#include "include/globals.gdshaderinc"
uniform sampler2D flat_noise : repeat_enable, filter_linear_mipmap;
uniform sampler2D leaf_tex : repeat_disable, filter_linear_mipmap;
#include "include/wind.gdshaderinc"
#include "include/tree_wind.gdshaderinc"

varying float v_shade;
varying float v_far;

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	VERTEX = tree_sway(VERTEX, root, COLOR.r, COLOR.g);
	// Leaf flutter: cards shiver about their attachment point.
	float g = wind_bend(root.xz);
	float f = sin(storm_time * (7.0 + COLOR.g * 9.0) + COLOR.g * 90.0 + UV.x * 2.0) * (0.015 + 0.10 * g) * UV.y;
	VERTEX += NORMAL * f + vec3(storm_wind.x, 0.12, storm_wind.y) * g * UV.y * 0.34;
	v_shade = COLOR.b;
	v_far = smoothstep(60.0, 300.0, distance(VERTEX, storm_viewer.xyz));
}

void fragment() {
	// Mips blend separate leaves into a solid sheet. Staying near the sharp
	// levels keeps sky showing between them until they are smaller than a pixel.
	vec4 t = texture(leaf_tex, UV, mix(-1.6, -0.6, v_far));
	ALPHA = t.a;
	ALPHA_SCISSOR_THRESHOLD = mix(0.45, 0.22, v_far);
	vec3 green = mix(vec3(0.046, 0.064, 0.032), vec3(0.118, 0.140, 0.078), t.r);
	// New growth at the crown's edge is lighter and redder than old leaf.
	green = mix(green, vec3(0.150, 0.142, 0.066), smoothstep(0.80, 1.0, v_shade) * 0.35 * fract(COLOR.g * 7.3));
	green = mix(green, vec3(0.17, 0.13, 0.07), step(0.93, fract(COLOR.g * 13.7)) * 0.6);
	green += vec3(0.05, 0.05, 0.03) * t.g;
	float wet = storm_wet.x;
	vec3 c = green * v_shade * mix(1.0, 0.72, wet);
	ALBEDO = c;
	BACKLIGHT = c * vec3(0.95, 1.05, 0.5) * 0.9;
	ROUGHNESS = mix(0.62, 0.40, wet);
	SPECULAR = 0.12;
	AO = v_shade;
	AO_LIGHT_AFFECT = 0.35;
}
