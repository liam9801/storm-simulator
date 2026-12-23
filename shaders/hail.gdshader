shader_type spatial;
render_mode world_vertex_coords, diffuse_burley, specular_schlick_ggx;

// Hailstones. Two thirds fall, the rest strike the ground, bounce and settle.

#include "include/common.gdshaderinc"
#include "include/globals.gdshaderinc"
#include "include/terrain_height.gdshaderinc"

uniform vec3 box = vec3(24.0, 12.0, 24.0);
uniform float ground_fraction = 0.45;

void vertex() {
	float id = float(INSTANCE_ID);
	vec3 s = hash32(vec2(mod(id, 211.0) + 1.5, floor(id / 211.0) + 4.5));
	float pick = hash12(vec2(id * 0.37, 5.0));
	float on = step(fract(pick * 37.7), storm_wet.w);
	float size = mix(0.004, 0.015, pow(s.y, 3.0)) * on;
	vec3 local = NORMAL; // unit sphere, so the normal is the shape
	vec3 cam = storm_viewer.xyz;
	vec3 c;
	if (pick < ground_fraction) {
		float phase = storm_time * (0.16 + s.x * 0.12) + s.z * 19.0;
		float cycle = mod(floor(phase), 509.0);
		float t = fract(phase) / (0.16 + s.x * 0.12); // seconds since impact
		vec3 r = hash32(vec2(id * 0.13 + 9.0, cycle));
		float rad = 11.0 * sqrt(r.x) + 0.8;
		vec2 p = cam.xz + vec2(cos(r.y * SS_TAU), sin(r.y * SS_TAU)) * rad;
		vec2 fling = (hash22(vec2(id, cycle)) - 0.5) * 1.6 + storm_wind.xy * 0.35;
		// Two decaying ballistic hops, then rest.
		float v0 = 1.2 + r.z * 1.5;
		float t1 = 2.0 * v0 / 9.81;
		float t2 = t1 * 0.45;
		float y = 0.0;
		float travel = min(t, t1 + t2);
		if (t < t1) {
			y = v0 * t - 4.905 * t * t;
		} else if (t < t1 + t2) {
			float q = t - t1;
			y = v0 * 0.45 * q - 4.905 * q * q;
		}
		p += fling * travel;
		c = vec3(p.x, terrain_height(p) + y + size * 0.8, p.y);
		size *= smoothstep(0.0, 0.02, fract(phase)) * smoothstep(1.0, 0.9, fract(phase));
	} else {
		float k = (6.0 + floor(pick * 4.99)) / 8.0;
		vec3 travel = storm_rain_travel.xyz * vec3(1.0, 2.0, 1.0) * k;
		c = cam + mod(s * box + travel - cam + box * 0.5, box) - box * 0.5;
		size *= step(terrain_height(c.xz), c.y);
		local *= 1.0 + abs(normalize(storm_rain_velocity.xyz)) * 1.6; // shutter smear
	}
	VERTEX = c + local * size;
}

void fragment() {
	ALBEDO = vec3(0.80, 0.84, 0.88);
	ROUGHNESS = 0.22;
	SPECULAR = 0.5;
	BACKLIGHT = vec3(0.35);
}
