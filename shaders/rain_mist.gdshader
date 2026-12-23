shader_type fog;

// Rain-filled air streaming past in the wind, for the volumetric fog froxels.

#include "include/common.gdshaderinc"
#include "include/globals.gdshaderinc"

uniform sampler3D cloud_noise : repeat_enable, filter_linear;

void fog() {
	vec3 p = WORLD_POSITION;
	vec3 q = p - vec3(storm_wind_travel.x, storm_time * -1.5, storm_wind_travel.y);
	float n = textureLod(cloud_noise, q * vec3(0.0060, 0.0080, 0.0060), 0.0).r;
	float m = textureLod(cloud_noise, q * vec3(0.021, 0.012, 0.021), 0.0).g;
	float gusty = smoothstep(0.35, 0.95, n * 0.7 + m * 0.45);
	float low = exp(-max(p.y - storm_viewer.y + 1.5, 0.0) * 0.07);
	float rain = storm_wet.y;
	DENSITY = rain * (0.0025 + 0.022 * gusty * (0.35 + low));
	ALBEDO = vec3(0.82, 0.88, 0.93);
}
