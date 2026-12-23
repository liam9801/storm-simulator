shader_type spatial;
render_mode world_vertex_coords, unshaded, cull_disabled, blend_mix, depth_draw_never, shadows_disabled, fog_disabled;

// Impact crowns. Each sprite re-seeds its position every cycle.

#include "include/common.gdshaderinc"
#include "include/globals.gdshaderinc"
#include "include/terrain_height.gdshaderinc"

uniform float area = 18.0;
varying vec2 v_uv;
varying float v_t;
varying float v_seed;
varying float v_alpha;
varying vec3 v_light;

void vertex() {
	float id = float(INSTANCE_ID);
	float h = hash12(vec2(mod(id, 199.0), floor(id / 199.0) + 2.0));
	float phase = storm_time * (2.6 + h * 1.8) + h * 53.0;
	float cycle = floor(phase);
	v_t = fract(phase);
	vec3 r = hash32(vec2(id * 0.71 + 0.3, mod(cycle, 1021.0)));
	// Denser near the viewer.
	float rad = area * pow(r.x, 0.75);
	float a = r.y * SS_TAU;
	vec2 p = storm_viewer.xz + vec2(cos(a), sin(a)) * rad;
	float ad = abs(p.y - road_z(p.x));
	float on = step(r.z, pow(storm_wet.y, 0.75) * 1.05) * step(0.7, rad);
	// Over grass, drops burst on the blades and break up smaller.
	float grass = smoothstep(4.8, 6.5, ad);
	float size = mix(0.055, 0.030, grass) * (0.6 + h * 0.9);
	vec3 center = vec3(p.x, terrain_height(p) + grass * h * 0.22, p.y);
	vec3 to_cam = normalize(storm_viewer.xyz - center);
	vec3 side = normalize(vec3(to_cam.z, 0.0, -to_cam.x));
	vec3 up = normalize(mix(vec3(0.0, 1.0, 0.0), cross(to_cam, side), 0.35));
	VERTEX = center + (side * (UV.x - 0.5) * 2.0 + up * (1.0 - UV.y) * 1.3) * size * on;
	v_uv = vec2((UV.x - 0.5) * 2.0, 1.0 - UV.y);
	v_seed = h;
	v_alpha = on * mix(0.75, 0.42, grass) * smoothstep(area, area * 0.4, rad);
	v_light = storm_ambient.rgb * 1.7 + storm_sun.rgb * 0.5 + vec3(0.72, 0.82, 1.0) * storm_flash.w * 0.9;
}

void fragment() {
	float a = 0.0;
	float t = v_t;
	for (int i = 0; i < 6; i++) {
		float h = hash11(v_seed * 91.0 + float(i) * 7.7);
		float dir = (float(i) / 5.0 - 0.5) * 1.7 + (h - 0.5) * 0.4;
		vec2 c = vec2(dir * t * 0.95, (1.9 + h) * t - 2.9 * t * t);
		float r = mix(0.10, 0.045, t) * (0.6 + h);
		a += smoothstep(r, r * 0.25, distance(v_uv, max(c, vec2(-1.0, 0.0))));
	}
	// The thin sheet of the crown itself, early in the impact.
	float wall = smoothstep(0.10, 0.0, abs(abs(v_uv.x) - t * 0.62)) * smoothstep(0.42 * (1.0 - t), 0.0, v_uv.y) * step(t, 0.5);
	a = clamp(a + wall * 0.55, 0.0, 1.0) * (1.0 - t * t);
	ALBEDO = v_light;
	ALPHA = a * v_alpha;
}
