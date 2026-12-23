shader_type spatial;
render_mode world_vertex_coords, cull_disabled, diffuse_lambert_wrap, specular_schlick_ggx;

// Pasture grass. Tuft instances are laid out in tiles that follow the viewer;
// height, colour and motion all come from world position so tiles are seamless.

#include "include/common.gdshaderinc"
#include "include/globals.gdshaderinc"
#include "include/terrain_height.gdshaderinc"

uniform sampler2D flat_noise : repeat_enable, filter_linear_mipmap;
uniform float fade_start = 16.0;
uniform float fade_end = 22.0;
uniform float blade_scale = 1.0;

#include "include/wind.gdshaderinc"
#include "include/ground_color.gdshaderinc"

varying vec3 v_color;
varying float v_height;
varying float v_seed;

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	vec3 local = VERTEX - root;
	vec2 p = root.xz;
	float dist = distance(p, storm_viewer.xz);
	float rnd = hash12(floor(p * 37.0));

	// Verges are slashed short; nothing grows on the road.
	float ad = abs(p.y - road_z(p.x));
	float grow = smoothstep(4.3, 5.4, ad + (rnd - 0.5) * 0.9);
	float tall = mix(0.34, 1.0, smoothstep(5.5, 12.0, ad));
	float patchy = textureLod(flat_noise, p * 0.043 + 0.5, 0.0).r;
	tall *= mix(0.55, 1.35, smoothstep(0.30, 0.70, patchy));
	// Thin out towards the edge of each ring instead of popping.
	float keep = 1.0 - smoothstep(fade_start, fade_end, dist + (rnd - 0.5) * (fade_end - fade_start) * 0.7);
	float size = grow * keep * tall * blade_scale;

	float v = UV.y;                     // 0 root .. 1 tip
	float len = local.y * size;
	float bend = wind_bend(p) * mix(0.8, 1.2, COLOR.r);
	float speed = storm_wind.z;
	float flutter = sin(storm_time * (5.0 + COLOR.r * 6.0 + speed * 0.22) + COLOR.g * 40.0 + p.x * 1.7 + p.y * 1.3);
	bend += flutter * (0.03 + 0.007 * speed) * (0.4 + bend);
	float ang = bend * 1.25 * v;
	vec2 dir = storm_wind.xy;
	dir += vec2(-dir.y, dir.x) * (sin(storm_time * 2.3 + COLOR.g * 30.0) * 0.20 + (COLOR.b - 0.5) * 0.5);

	vec3 offset = vec3(local.x * mix(1.0, size, 0.5), 0.0, local.z * mix(1.0, size, 0.5));
	offset.xz += dir * len * sin(ang * 0.78);
	offset.y = len * cos(ang * 0.78);
	// Rain knocks the canopy down.
	offset.y *= 1.0 - storm_wet.y * 0.14 * v;

	VERTEX = vec3(p.x, terrain_height(p) - 0.03, p.y) + offset * step(0.01, size);

	vec3 blade_n = normalize(NORMAL);
	NORMAL = normalize(mix(blade_n, vec3(0.0, 1.0, 0.0), 0.58) + vec3(dir.x, 0.0, dir.y) * sin(ang) * 0.35);

	vec3 base = pasture_color(p);
	float stalk = step(0.93, COLOR.g);
	base = mix(base, vec3(0.34, 0.265, 0.13), stalk * 0.65);
	base *= mix(0.84, 1.18, COLOR.r);
	v_color = base * mix(0.46, 1.10, pow(v, 0.7));
	v_height = v;
	v_seed = COLOR.b;
}

void fragment() {
	float wet = storm_wet.x;
	vec3 c = v_color * mix(1.0, 0.72, wet);
	ALBEDO = c;
	ROUGHNESS = mix(0.72, 0.34, wet * (0.4 + 0.6 * v_height));
	SPECULAR = mix(0.18, 0.42, wet) * v_height;
	BACKLIGHT = c * vec3(0.95, 1.05, 0.45) * v_height * 0.9;
	AO = mix(0.45, 1.0, v_height);
	AO_LIGHT_AFFECT = 0.55;
}
