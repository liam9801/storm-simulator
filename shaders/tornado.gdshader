shader_type spatial;
render_mode unshaded, cull_front, blend_premul_alpha, depth_draw_never, depth_test_disabled, shadows_disabled, fog_disabled, world_vertex_coords;

// Ray-marched condensation funnel and debris cloud, composited against scene
// depth so terrain, trees and power lines occlude it correctly. Metres.

#include "include/common.gdshaderinc"
#include "include/globals.gdshaderinc"

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler3D cloud_noise : repeat_enable, filter_linear;
uniform vec3 base_pos = vec3(0.0);   // ground contact
uniform float top = 620.0;           // height of the wall cloud above ground
uniform float strength = 0.7;        // 0 rope-out .. 1 violent wedge
uniform vec2 lean = vec2(0.12, 0.05);
uniform float spin = 0.0;            // accumulated radians
uniform int steps = 64;

varying vec3 v_world;

void vertex() {
	v_world = VERTEX;
}

vec2 axis_at(float h) {
	float k = h / top;
	vec2 c = lean * h * (1.0 - 0.45 * k);
	// The vortex wanders and kinks like a slack rope when it is weak.
	float w = mix(1.5, 0.45, strength);
	c += vec2(sin(h * 0.0062 + storm_time * 0.21), cos(h * 0.0049 - storm_time * 0.17)) * (10.0 + h * 0.055) * w;
	c += vec2(sin(h * 0.017 - storm_time * 0.6), cos(h * 0.014 + storm_time * 0.5)) * 6.0 * w;
	return c;
}

float funnel_radius(float h) {
	float k = clamp(h / top, 0.0, 1.0);
	float ground = mix(7.0, 105.0, strength * strength);
	float cloud = mix(70.0, 330.0, strength);
	return ground + (cloud - ground) * (0.16 * k + 0.84 * pow(k, 3.2));
}

// x: condensation, y: dust and debris. fold is high on ridges of the spiral
// and low in the grooves between them.
vec2 density(vec3 q, out float rim, out float fold) {
	vec2 d = q.xz - axis_at(q.y);
	float r = length(d);
	float R = funnel_radius(q.y);
	rim = r / R;
	fold = 0.5;
	float skirt_h = mix(40.0, 230.0, strength);
	float skirt_r = R * 1.5 + mix(35.0, 210.0, strength) * exp(-q.y / skirt_h);
	if (r > max(R * 1.55, skirt_r * 1.25)) {
		return vec2(0.0);
	}
	vec2 u = d / max(r, 1.0);
	// Faster inside, slower outside, wrapped into a helix with height.
	float a = spin - q.y * 0.011 + 38.0 / (r + 45.0);
	float c = cos(a);
	float s = sin(a);
	vec2 w = vec2(c * u.x - s * u.y, s * u.x + c * u.y);
	float n = textureLod(cloud_noise, vec3(w.x * 0.21, q.y * 0.0017 - storm_time * 0.012, w.y * 0.21) + r * 0.0007, 0.0).r;
	float f = textureLod(cloud_noise, vec3(w.x * 0.55, q.y * 0.0050 - storm_time * 0.03, w.y * 0.55) + r * 0.002, 0.0).g;

	// How far the condensation has reached down.
	float reach = top * (1.0 - smoothstep(0.02, 0.45, strength)) ;
	float tip = smoothstep(reach - 30.0, reach + 90.0, q.y);
	float edge = rim + (n - 0.55) * 0.62 + (0.5 - f) * 0.42;
	// Shreds of cloud peel off the wall; only the outer skin needs them.
	float g = 0.5;
	if (abs(edge - 0.87) < 0.32) {
		float b = a * 1.35 - q.y * 0.009;
		vec2 v = vec2(cos(b) * u.x - sin(b) * u.y, sin(b) * u.x + cos(b) * u.y);
		g = textureLod(cloud_noise, vec3(v.x * 1.15, q.y * 0.0105 - storm_time * 0.05, v.y * 1.15) + r * 0.005, 0.0).b;
		edge += (0.5 - g) * 0.26;
	}
	fold = clamp(0.5 + (f - 0.55) * 1.3 + (g - 0.5) * 0.8 - (n - 0.55) * 0.7, 0.0, 1.0);
	float cond = smoothstep(1.02, 0.80, edge) * tip;

	float dr = r / skirt_r;
	float dn = textureLod(cloud_noise, vec3(d.x * c - d.y * s, q.y * 1.1 - storm_time * 9.0, d.x * s + d.y * c) * 0.0042, 0.0).r;
	float dust = smoothstep(1.05, 0.35, dr + (dn - 0.5) * 0.9) * exp(-q.y / skirt_h * 1.15) * smoothstep(0.06, 0.4, strength);
	dust *= 0.35 + 1.2 * dn * f;
	return vec2(cond, dust);
}

void fragment() {
	vec3 ro = CAMERA_POSITION_WORLD - base_pos;
	vec3 rd = normalize(v_world - CAMERA_POSITION_WORLD);

	// Bound the march to a cylinder around the vortex.
	float bound = mix(200.0, 620.0, strength);
	vec2 mid = axis_at(top * 0.5);
	vec2 o = ro.xz - mid;
	float A = dot(rd.xz, rd.xz);
	float B = dot(o, rd.xz);
	float C = dot(o, o) - bound * bound;
	float disc = B * B - A * C;
	if (disc <= 0.0 || A < 1e-6) {
		discard;
	}
	float sq = sqrt(disc);
	float t0 = max((-B - sq) / A, 0.0);
	float t1 = (-B + sq) / A;
	if (abs(rd.y) > 1e-4) {
		float ya = -ro.y / rd.y;
		float yb = (top - ro.y) / rd.y;
		t0 = max(t0, min(ya, yb));
		t1 = min(t1, max(ya, yb));
	}

	float raw = texture(depth_tex, SCREEN_UV).r;
	vec4 vp = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, raw, 1.0);
	if (raw > 0.0) {
		t1 = min(t1, length(vp.xyz / vp.w));
	}
	if (t1 <= t0) {
		discard;
	}

	vec3 l = storm_sun_dir.xyz;
	float mu = dot(rd, l);
	float phase = mix(0.55, 1.6, pow(max(mu, 0.0), 6.0));
	float dt = (t1 - t0) / float(steps);
	float t = t0 + dt * ign(FRAGCOORD.xy + mod(storm_time * 60.0, 64.0) * 5.588);
	float trans = 1.0;
	vec3 acc = vec3(0.0);
	for (int i = 0; i < steps; i++) {
		vec3 q = ro + rd * t;
		float rim;
		float fold;
		vec2 dn = density(q, rim, fold);
		float sigma = dn.x * 0.085 + dn.y * 0.034;
		if (sigma > 0.0002) {
			vec2 n = q.xz - axis_at(q.y);
			n /= max(length(n), 1.0);
			float k = q.y / top;
			float outer = smoothstep(0.35, 1.05, rim);
			float sun_side = 0.5 + 0.5 * dot(n, normalize(l.xz + 1e-4));
			float view_side = 0.5 + 0.5 * dot(n, -normalize(rd.xz));
			vec3 amb = storm_ambient.rgb * mix(0.30, 0.86, outer) * mix(0.95, 0.13, smoothstep(0.05, 0.85, k)) * mix(0.70, 1.1, view_side);
			vec3 sun = storm_sun.rgb * sun_side * sun_side * outer * phase * mix(0.8, 0.04, smoothstep(0.0, 0.7, k));
			vec3 fl = vec3(0.72, 0.82, 1.0) * storm_flash.w * (0.10 + 0.32 * max(dot(vec3(n.x, 0.2, n.y), storm_flash.xyz), 0.0));
			vec3 white = (amb + sun + fl) * mix(0.58, 1.34, fold);
			vec3 soil = white * vec3(0.62, 0.47, 0.34);
			vec3 col = mix(white * vec3(0.88, 0.87, 0.84), soil, clamp(dn.y * 1.3 / (dn.x + dn.y + 1e-3), 0.0, 1.0));
			float seg = exp(-sigma * dt);
			acc += trans * (1.0 - seg) * col;
			trans *= seg;
			if (trans < 0.015) {
				break;
			}
		}
		t += dt;
	}
	float alpha = 1.0 - trans;
	// Melt into the wall cloud drawn by the sky.
	float hit_h = ro.y + rd.y * mix(t0, t1, 0.5);
	alpha *= smoothstep(top, top * 0.80, hit_h);
	acc *= smoothstep(top, top * 0.80, hit_h);
	float dist = length(o);
	float haze = 1.0 - exp(-dist * storm_haze.w * 0.75);
	acc = mix(acc, storm_haze.rgb * mix(0.8, 0.35, clamp(hit_h / top, 0.0, 1.0)) * alpha, haze);
	float veil = exp(-dist * storm_haze.w * 0.10);
	ALBEDO = acc * veil;
	ALPHA = alpha * veil;
}
