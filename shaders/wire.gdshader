shader_type spatial;
render_mode world_vertex_coords, cull_disabled, diffuse_lambert, blend_mix;

// Conductors and fence wire: camera-facing ribbons that swing in the wind.
// UV.x side, UV.y position along the span. UV2.x sag, UV2.y radius.

#include "include/common.gdshaderinc"
#include "include/globals.gdshaderinc"
uniform sampler2D flat_noise : repeat_enable, filter_linear_mipmap;
#include "include/wind.gdshaderinc"

varying float v_cover;

void vertex() {
	vec3 t = normalize(NORMAL);
	float arc = 4.0 * UV.y * (1.0 - UV.y);
	float g = wind_bend(VERTEX.xz);
	float phase = floor(VERTEX.x * 0.018) * 2.7;
	float swing = g * 0.85 + sin(storm_time * 1.7 + phase) * 0.16 * (0.2 + g) + sin(storm_time * 4.1 + phase + UV.y * 9.0) * 0.03 * g;
	vec3 dir = vec3(storm_wind.x, 0.0, storm_wind.y);
	VERTEX += dir * swing * UV2.x * arc;
	VERTEX.y += (1.0 - cos(swing)) * UV2.x * arc;
	vec3 to_cam = storm_viewer.xyz - VERTEX;
	float d = length(to_cam);
	vec3 side = normalize(cross(t, to_cam / max(d, 0.01)) + 1e-5);
	float px = d * 2.0 / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y);
	float w = max(UV2.y, px * 0.55);
	v_cover = clamp(UV2.y / w, 0.12, 1.0);
	VERTEX += side * UV.x * w;
	NORMAL = normalize(to_cam);
}

void fragment() {
	ALBEDO = vec3(0.055, 0.057, 0.060);
	ROUGHNESS = 0.6;
	SPECULAR = 0.3;
	ALPHA = v_cover;
}
