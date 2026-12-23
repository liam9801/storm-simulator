shader_type canvas_item;
render_mode unshaded, blend_disabled;

// Ray-marches the storm into a sky panorama.
//
// Only 1/16 of the texels are refreshed per frame (4x4 interleave) and the
// target is never cleared, so an expensive march costs very little per frame.
// Lighting is stored un-tinted so the sky shader can relight instantly:
//   R  in-scattered sunlight     G  in-scattered ambient light
//   B  mean distance / 100 km    A  transmittance to the sky behind

#include "include/common.gdshaderinc"
#include "include/cloud_field.gdshaderinc"

uniform vec2 target_size = vec2(2048.0, 640.0);
uniform int slice = -1; // 0..15, or -1 to refresh everything
uniform int march_steps = 210;
uniform vec3 camera_km = vec3(0.0, 0.002, 0.0);
uniform vec3 light_dir = vec3(0.0, 0.2, 1.0);

const float MAX_DIST = 75.0;

// detail resolves the nearest billows so they cast shadows on each other.
float sun_tau(vec3 p, float detail) {
	float tau = 0.0;
	float prev = 0.0;
	float s = 0.12;
	for (int i = 0; i < 7; i++) {
		vec3 q = p + light_dir * (prev + (s - prev) * 0.6);
		if (q.y > 14.0 || q.y < 0.0) {
			break;
		}
		tau += cloud_density(q, i < 2 ? detail : 0.0) * (s - prev);
		prev = s;
		s *= 2.15;
	}
	return tau * CLOUD_SIGMA;
}

// Light arriving from the open sky around the storm. Two cones: one towards the
// sky above the storm's flank, one towards the dimmer ground and horizon. The
// difference between them is what separates the bright top of each striation
// from its dark underside.
float ambient_visibility(vec3 p) {
	vec2 o = p.xz - storm_center;
	vec2 out_dir = o / max(length(o), 0.5);
	vec2 to_cam = normalize(camera_km.xz - p.xz + 1e-4);
	vec2 h = normalize(mix(out_dir, to_cam, 0.5) + 1e-4);
	vec3 up = normalize(vec3(h.x, 0.85, h.y));
	vec3 down = normalize(vec3(h.x, -0.75, h.y));
	float tu = cloud_density(p + up * 0.13, 0.0) * 0.22 + cloud_density(p + up * 0.45, 0.0) * 0.45 + cloud_density(p + up * 1.3, 0.0) * 1.0;
	float td = cloud_density(p + down * 0.13, 0.0) * 0.22 + cloud_density(p + down * 0.45, 0.0) * 0.45;
	float sky_light = exp(-tu * CLOUD_SIGMA * 0.20);
	float ground_light = exp(-td * CLOUD_SIGMA * 0.24);
	float height = smoothstep(0.8, 10.0, p.y);
	float around = 0.0;
	if (p.y > storm_top - 5.0) {
		// Pouches under the anvil are modelled by the bright horizon beside them,
		// strongest on the side the sun is on.
		vec2 az = normalize(light_dir.xz + 1e-4);
		vec3 near_side = p + vec3(az.x, -0.25, az.y) * 0.30;
		vec3 far_side = p + vec3(az.x, -0.25, az.y) * 0.85;
		float ts = cloud_density(near_side, 0.0) * 0.4 + cloud_density(far_side, 0.0) * 0.6;
		around = exp(-ts * CLOUD_SIGMA * 0.55) * 0.42 * smoothstep(storm_top - 5.0, storm_top - 3.0, p.y);
	}
	return 0.05 + around + sky_light * mix(0.62, 1.0, height) + ground_light * mix(0.24, 0.16, height);
}

// Kilometres of cloud overhead starve the base of light. The short taps above
// cannot see that far, so the storm's own shape stands in for them.
float overhead_shade(vec3 p) {
	float inside = storm_radius - length(p.xz - storm_center);
	float under = smoothstep(mix(-0.5, 0.9, storm_shelf), mix(2.4, 3.6, storm_shelf), inside);
	return 1.0 - storm_power * under * smoothstep(storm_base + 3.6, storm_base + 0.1, p.y);
}

void fragment() {
	ivec2 px = ivec2(FRAGCOORD.xy);
	if (slice >= 0) {
		// Bayer order spreads each refresh evenly over the dome.
		int x = px.x & 3;
		int y = px.y & 3;
		int xy = x ^ y;
		int order = ((xy & 1) << 3) | ((y & 1) << 2) | (xy & 2) | ((y & 2) >> 1);
		if (order != slice) {
			discard;
		}
	}
	vec2 uv = FRAGCOORD.xy / target_size;
	vec3 rd = dome_uv_to_dir(uv);
	vec3 ro = camera_km;

	float t_end = MAX_DIST;
	if (rd.y > 0.0) {
		t_end = min(t_end, (storm_top + 1.9 - ro.y) / max(rd.y, 1e-4));
	} else {
		t_end = min(t_end, max(ro.y, 0.001) / max(-rd.y, 1e-4));
	}

	float mu = dot(rd, light_dir);
	// Three octaves approximate multiple scattering.
	float ph0 = mix(hg(mu, 0.72), hg(mu, -0.22), 0.32);
	float ph1 = mix(hg(mu, 0.40), hg(mu, -0.12), 0.35);
	float ph2 = hg(mu, 0.12);

	float jitter = ign(FRAGCOORD.xy);
	float t = 0.03 + jitter * 0.06;
	float trans = 1.0;
	float sun = 0.0;
	float amb = 0.0;
	float dist_acc = 0.0;
	float w_acc = 0.0;
	float empty = 1.0;
	int fine = 0;
	int skin = 0;
	// Light changes slower than density, so neighbouring samples share it.
	int lit = 0;
	float s = 0.0;
	float a = 0.0;

	for (int i = 0; i < march_steps; i++) {
		if (t > t_end || trans < 0.012) {
			break;
		}
		// Short steps through the outer skin, where a ray gathers most of its
		// light, keep the start offset from showing up as a dither pattern.
		float dt = (0.045 + t * 0.0165) * (skin > 0 ? 0.38 : empty);
		skin--;
		vec3 p = ro + rd * (t + dt * jitter);
		float detail = clamp(exp(-(t - 5.0) * 0.11), 0.02, 1.0);
		float d = cloud_density(p, detail);
		float rn = rain_density(p);
		if (d + rn > 0.002) {
			if (empty > 1.0) {
				// Stepped into cloud with a long stride: back up and refine.
				t -= dt * 0.80;
				empty = 1.0;
				fine = 5;
				skin = 8;
				lit = 0;
				continue;
			}
			float sigma = d * CLOUD_SIGMA + rn * rain_sigma;
			float rain_w = rn * rain_sigma / max(sigma, 1e-4);
			if (lit <= 0) {
				lit = skin > 5 ? 1 : 2;
				float tau = sun_tau(p, detail);
				float powder = 1.0 - 0.55 * exp(-d * 4.0);
				s = 1.15 * ph0 * exp(-tau) + 0.55 * ph1 * exp(-tau * 0.42) + 0.17 * ph2 * exp(-tau * 0.12);
				s *= powder;
				a = ambient_visibility(p);
				// Rain scatters forward and is lit by whatever clears the base.
				a = mix(a, 0.40 + 0.25 * a, rain_w);
				a *= mix(mix(mix(0.20, 0.13, storm_shelf), mix(0.34, 0.24, storm_shelf), rain_w), 1.0, overhead_shade(p));
			}
			lit--;

			float seg = exp(-sigma * dt);
			float w = trans * (1.0 - seg);
			sun += w * s;
			amb += w * a;
			dist_acc += w * t;
			w_acc += w;
			trans *= seg;
		} else if (fine > 0) {
			fine--;
		} else {
			empty = min(empty * 1.15, 1.55);
		}
		t += dt;
	}

	float dist = w_acc > 1e-4 ? dist_acc / w_acc : 40.0;
	COLOR = vec4(sun, amb, dist * 0.01, clamp((trans - 0.012) / 0.988, 0.0, 1.0));
}
