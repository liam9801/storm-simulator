shader_type spatial;
render_mode world_vertex_coords, diffuse_burley, specular_schlick_ggx;

// Paddocks, table drains and a two-lane bitumen road, with a full wet-surface
// response: soaking, sheen, puddles that fill in the low spots, and ripples.

#include "include/common.gdshaderinc"
#include "include/globals.gdshaderinc"
#include "include/terrain_height.gdshaderinc"

uniform sampler2D flat_noise : repeat_enable, filter_linear_mipmap_anisotropic;

#include "include/wind.gdshaderinc"
#include "include/ground_color.gdshaderinc"
#include "include/ripples.gdshaderinc"

varying vec3 v_world;
varying vec3 v_normal;

void vertex() {
	vec2 p = VERTEX.xz;
	float h = terrain_height(p);
	float e = clamp(length(p - storm_viewer.xz) * 0.012, 0.25, 40.0);
	float hx = terrain_height(p + vec2(e, 0.0));
	float hz = terrain_height(p + vec2(0.0, e));
	VERTEX.y = h;
	v_world = VERTEX;
	v_normal = normalize(vec3(h - hx, e, h - hz));
	NORMAL = v_normal;
}

vec2 noise_slope(vec2 uv, float bias_e) {
	float e = bias_e;
	float a = texture(flat_noise, uv).g;
	float b = texture(flat_noise, uv + vec2(e, 0.0)).g;
	float c = texture(flat_noise, uv + vec2(0.0, e)).g;
	return vec2(a - b, a - c);
}

void fragment() {
	vec2 p = v_world.xz;
	float dist = length(v_world - storm_viewer.xyz);
	float near = smoothstep(60.0, 8.0, dist);
	float rd = p.y - road_z(p.x);
	float ad = abs(rd);

	vec4 n_lo = texture(flat_noise, p * 0.021);
	vec4 n_mid = texture(flat_noise, p * 0.17);
	vec4 n_hi = texture(flat_noise, p * 1.35);

	// --- pasture ------------------------------------------------------------------
	vec3 grass = pasture_color(p);
	float clump = mix(0.5, n_mid.g, 0.8);
	// Under standing grass the ground is thatch and shade; far away it has to
	// stand in for the canopy itself.
	vec3 thatch = grass * mix(0.36, 0.62, n_hi.g) + vec3(0.010, 0.007, 0.004);
	vec3 canopy = grass * mix(0.62, 1.12, clump);
	float gust = gust_at(p);
	canopy *= 1.0 + (gust - 0.45) * 0.55 * smoothstep(3.0, 16.0, storm_wind.z);
	vec3 albedo = mix(thatch, canopy, smoothstep(12.0, 70.0, dist));
	float rough = 0.92;
	float spec = 0.28;
	vec2 slope = noise_slope(p * 0.31, 0.004) * mix(5.0, 2.0, near);
	float porous = 0.55;

	// --- bare soil and gravel shoulder ----------------------------------------------
	float edge_wob = (n_mid.r - 0.5) * 0.9 + (n_hi.r - 0.5) * 0.25;
	float gravel = smoothstep(5.3, 4.4, ad + edge_wob);
	vec3 stone = mix(vec3(0.150, 0.098, 0.062), vec3(0.300, 0.225, 0.165), n_hi.b) * mix(0.7, 1.15, n_mid.g);
	albedo = mix(albedo, stone, gravel);
	slope = mix(slope, noise_slope(p * 1.7, 0.003) * 7.0 * near, gravel);

	// --- bitumen ----------------------------------------------------------------------
	float rim = ad + (n_mid.r - 0.5) * 0.28 + (n_hi.g - 0.5) * 0.12;
	float road = smoothstep(ROAD_HALF + 0.05, ROAD_HALF - 0.05, rim);
	float lane = abs(ad - 1.75);
	float track = smoothstep(0.42, 0.10, abs(lane - 0.72));
	if (road > 0.0) {
		float grain = texture(flat_noise, p * 5.3).g;
		float chips = texture(flat_noise, p * 2.1 + 0.4).b;
		vec3 tar = vec3(0.078, 0.077, 0.077) * mix(0.60, 1.60, grain) + vec3(0.045) * smoothstep(0.42, 0.12, chips);
		tar *= mix(1.0, 0.74, track * 0.8);
		tar *= mix(0.85, 1.15, n_lo.r);
		// Crack sealing and old patches.
		float crack = smoothstep(0.985, 1.0, texture(flat_noise, p * 0.23 + 0.11).a + 0.02) * near;
		tar *= 1.0 - crack * 0.6;
		float patch_m = smoothstep(0.71, 0.72, texture(flat_noise, vec2(floor(p.x * 0.35) * 0.137, floor(rd * 0.55) * 0.31)).r);
		tar *= mix(1.0, 0.72, patch_m);
		// Line marking, worn by traffic.
		float wear = smoothstep(0.30, 0.55, grain * 0.5 + n_mid.g * 0.5);
		float dash = smoothstep(0.075, 0.055, ad) * step(fract(p.x / 12.0), 0.25);
		float edge_line = smoothstep(0.065, 0.045, abs(ad - 3.28));
		float paint = max(dash, edge_line) * mix(0.35, 0.95, wear);
		tar = mix(tar, vec3(0.52, 0.52, 0.49), paint);
		albedo = mix(albedo, tar, road);
		rough = mix(rough, mix(0.86, 0.68, paint), road);
		spec = mix(spec, 0.45, road);
		vec2 rs = noise_slope(p * 3.7, 0.004) * 1.5 * near;
		slope = mix(slope, rs * (1.0 - paint * 0.6), road);
		porous = mix(porous, 0.42, road);
	}

	// --- water ----------------------------------------------------------------------------
	float wet = storm_wet.x;
	albedo *= mix(1.0, 1.0 - porous, wet);
	rough = mix(rough, mix(0.62, 0.30, road), wet);
	spec = mix(spec, 0.5, wet);

	// Depth of standing water: low spots, wheel ruts, table drains.
	float hollow = n_lo.r * 0.55 + n_mid.r * 0.45;
	float basin = hollow * 0.75 + track * 0.13 * road + smoothstep(3.0, 3.7, ad) * smoothstep(5.0, 4.0, ad) * 0.16;
	basin += exp(-pow((ad - 8.2) / 1.25, 2.0)) * 0.36;
	// Pasture soaks up most of what the road and drains hold.
	basin -= smoothstep(9.5, 13.0, ad) * 0.13;
	float level = 1.0 - storm_wet.z * 0.44;
	float puddle = smoothstep(level - 0.055, level + 0.045, basin + 0.18) * smoothstep(0.02, 0.15, storm_wet.z);
	// A moving film sheets across the crown of the road in heavy rain.
	float film = road * smoothstep(0.25, 0.9, storm_wet.y) * 0.55;
	float water = max(puddle, film * smoothstep(0.35, 0.6, n_mid.r + 0.15));

	vec3 up = normalize(v_normal);
	vec3 nrm = normalize(up + vec3(slope.x, 0.0, slope.y) * (1.0 - wet * 0.35) * mix(0.35, 1.0, near));
	if (water > 0.001) {
		vec2 rip = vec2(0.0);
		if (dist < 38.0 && storm_wet.y > 0.004) {
			rip = rain_ripples(p, storm_time, clamp(storm_wet.y * 2.4, 0.05, 1.0)) * smoothstep(38.0, 6.0, dist) * 0.32;
		}
		// Wind chop on open water.
		vec2 wq = p * 0.9 - storm_wind_travel.xy * 0.10;
		rip += noise_slope(wq, 0.006) * clamp(storm_wind.z * 0.022, 0.0, 0.6) * near;
		vec3 wn = normalize(vec3(rip.x, 1.0, rip.y));
		nrm = normalize(mix(nrm, wn, water));
		albedo = mix(albedo, albedo * 0.45 + vec3(0.010, 0.009, 0.006), water);
		rough = mix(rough, 0.035 + 0.06 * storm_wet.y, water);
		spec = mix(spec, 0.34, water);
	}

	ALBEDO = albedo;
	ROUGHNESS = rough;
	SPECULAR = spec;
	METALLIC = 0.0;
	NORMAL = normalize((VIEW_MATRIX * vec4(nrm, 0.0)).xyz);
	AO = mix(mix(0.72, 1.0, smoothstep(10.0, 50.0, dist)), 1.0, max(road, gravel));
	AO_LIGHT_AFFECT = 0.4;
}
