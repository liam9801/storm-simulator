shader_type spatial;
render_mode world_vertex_coords, unshaded, cull_disabled, blend_mix, depth_draw_never, shadows_disabled, fog_disabled;

// Falling rain with no particle simulation: every drop's position is a pure
// function of its id and the distance the rain has fallen, wrapped in a box
// around the viewer. Streak length is fall speed times shutter time.

#include "include/common.gdshaderinc"
#include "include/globals.gdshaderinc"
#include "include/terrain_height.gdshaderinc"

uniform vec3 box = vec3(48.0, 24.0, 48.0);
uniform float shutter = 0.016;
uniform float drop_width = 0.0016;
uniform float opacity = 0.32;
uniform float full_rate = 1.0; // rain level at which every instance is used

varying vec2 v_uv;
varying float v_alpha;
varying vec3 v_light;

void vertex() {
	float id = float(INSTANCE_ID);
	vec3 seed = hash32(vec2(mod(id, 251.0) + 0.5, floor(id / 251.0) + 7.5));
	float pick = hash12(vec2(floor(id / 173.0) + 3.1, mod(id, 173.0) + 11.9));
	// Speeds are eighths so wrapping the travel on the CPU stays seamless.
	float k = (6.0 + floor(pick * 4.99)) / 8.0;
	vec3 cam = storm_viewer.xyz;
	vec3 pos = seed * box + storm_rain_travel.xyz * k;
	vec3 center = cam + mod(pos - cam + box * 0.5, box) - box * 0.5;

	vec3 vel = storm_rain_velocity.xyz * k;
	float len = length(vel) * shutter * mix(0.7, 1.4, seed.y);
	vec3 axis = normalize(vel);
	vec3 to_cam = cam - center;
	float dist = length(to_cam);
	vec3 side = normalize(cross(axis, to_cam / max(dist, 0.05)) + 1e-5);
	float px = dist * 2.0 / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y);
	float w = max(drop_width, px * 0.62);

	float level = clamp(storm_wet.y / full_rate, 0.0, 1.0);
	float on = step(fract(pick * 71.3 + seed.x), pow(level, 0.7));
	on *= step(terrain_height(center.xz), center.y);

	VERTEX = center + (axis * len * (UV.y - 0.5) + side * w * (UV.x - 0.5) * 2.0) * on;
	v_uv = UV;
	// Thin streaks widened to a pixel give the energy back as transparency.
	v_alpha = opacity * on * clamp(drop_width / w * 1.8, 0.22, 1.0)
		* smoothstep(0.35, 1.1, dist) * smoothstep(box.x * 0.5, box.x * 0.30, dist);

	vec3 rd = -to_cam / max(dist, 0.05);
	float fwd = pow(max(dot(rd, storm_sun_dir.xyz), 0.0), 10.0);
	float flash_fwd = 0.35 + pow(max(dot(rd, storm_flash.xyz), 0.0), 4.0);
	v_light = storm_ambient.rgb * mix(1.15, 1.9, max(rd.y, 0.0))
		+ storm_sun.rgb * (0.16 + fwd * 3.0)
		+ vec3(0.72, 0.82, 1.0) * storm_flash.w * flash_fwd * 0.9;
}

void fragment() {
	float x = abs(v_uv.x - 0.5) * 2.0;
	float body = (1.0 - x * x) * smoothstep(0.0, 0.25, v_uv.y) * smoothstep(1.0, 0.6, v_uv.y);
	ALBEDO = v_light;
	ALPHA = v_alpha * body;
}
