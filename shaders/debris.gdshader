shader_type spatial;
render_mode world_vertex_coords, cull_disabled, diffuse_lambert_wrap;

// Leaves and straw lofted once the wind passes gale force.

#include "include/common.gdshaderinc"
#include "include/globals.gdshaderinc"
#include "include/terrain_height.gdshaderinc"

uniform vec3 box = vec3(44.0, 7.0, 44.0);
varying vec3 v_color;

mat3 axis_rotation(vec3 a, float ang) {
	float c = cos(ang);
	float s = sin(ang);
	float o = 1.0 - c;
	return mat3(
		vec3(o * a.x * a.x + c, o * a.x * a.y + a.z * s, o * a.z * a.x - a.y * s),
		vec3(o * a.x * a.y - a.z * s, o * a.y * a.y + c, o * a.y * a.z + a.x * s),
		vec3(o * a.z * a.x + a.y * s, o * a.y * a.z - a.x * s, o * a.z * a.z + c));
}

void vertex() {
	float id = float(INSTANCE_ID);
	vec3 s = hash32(vec2(mod(id, 97.0) + 0.7, floor(id / 97.0) + 13.0));
	vec3 s2 = hash32(vec2(id + 0.4, 77.0));
	float lofted = smoothstep(11.0, 30.0, storm_wind.z);
	float on = step(s2.x, lofted);
	vec2 p = s.xz * box.xz + storm_wind_travel.xy * mix(0.75, 1.15, s2.y);
	p += vec2(sin(storm_time * 1.3 + s.x * 30.0), cos(storm_time * 1.1 + s.z * 30.0)) * 0.8;
	vec2 c = storm_viewer.xz + mod(p - storm_viewer.xz + box.xz * 0.5, box.xz) - box.xz * 0.5;
	float hop = 0.5 + 0.5 * sin(storm_time * (0.7 + s2.z * 1.4) + s.y * 40.0);
	float y = terrain_height(c) + 0.05 + hop * hop * box.y * pow(s.y, 1.8) * mix(0.35, 1.0, lofted);
	float straw = step(0.55, s2.z);
	vec3 shape = vec3((UV.x - 0.5) * mix(0.030, 0.007, straw), 0.0, (UV.y - 0.5) * mix(0.075, 0.17, straw));
	shape.y = (abs(UV.x - 0.5) + abs(UV.y - 0.5)) * 0.012;
	mat3 m = axis_rotation(normalize(s2 - 0.5 + 1e-3), storm_time * (5.0 + s.x * 13.0) + s.z * 20.0);
	VERTEX = vec3(c.x, y, c.y) + m * shape * on * mix(0.7, 1.5, s.x);
	NORMAL = m * vec3(0.0, 1.0, 0.0);
	v_color = mix(mix(vec3(0.085, 0.080, 0.030), vec3(0.18, 0.10, 0.04), s.x), vec3(0.32, 0.25, 0.12), straw);
}

void fragment() {
	// Taper the quad into a leaf.
	float w = abs(UV.x - 0.5) * 2.0;
	float t = UV.y * 2.0 - 1.0;
	if (w > 1.0 - t * t) {
		discard;
	}
	ALBEDO = v_color * mix(1.0, 0.7, storm_wet.x);
	BACKLIGHT = v_color * 0.8;
	ROUGHNESS = 0.7;
}
