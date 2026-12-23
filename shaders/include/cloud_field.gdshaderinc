// The storm as a density field. All lengths are kilometres, world XZ / height Y.
//
// The field is an implicit surface (distance inside an idealised storm shape)
// displaced by noise that lives in the storm's rotating frame. That keeps the
// large scale structure of a real mesocyclone - flat rain-free base, stacked
// striations, wall cloud, flanking inflow bands, anvil with mammatus - under
// control while the noise supplies the turbulence.
//
// Requires common.gdshaderinc.

uniform sampler3D cloud_noise : repeat_enable, filter_linear;

uniform vec2 storm_center = vec2(0.0, -9.0);
uniform float storm_power = 1.0;     // 0 = no cell, 1 = mature cell
uniform float storm_radius = 3.2;    // updraft radius at cloud base
uniform float storm_base = 1.1;      // cloud base height
uniform float storm_top = 12.0;      // equilibrium level
uniform float storm_rotation = 0.0;  // accumulated mesocyclone rotation, radians
uniform float storm_rise = 0.0;      // how far the convective towers have climbed, km
uniform float storm_plates = 1.0;    // laminar striation strength
uniform float storm_wall = 0.0;      // wall cloud development
uniform float storm_shelf = 0.0;     // 0 = isolated supercell, 1 = gust front shelf
uniform float storm_anvil = 24.0;    // anvil radius
uniform vec2 storm_shear = vec2(0.6, -0.2); // anvil-level wind, unit-ish

uniform float deck_cover = 0.3;      // surrounding low cloud coverage
uniform float deck_base = 1.7;
uniform float deck_thickness = 1.3;
uniform vec2 deck_drift = vec2(0.0);
uniform float scud = 0.3;            // ragged fractus below base

uniform vec2 rain_center = vec2(3.0, -9.0);
uniform float rain_radius = 3.0;
uniform float rain_sigma = 1.5;      // extinction of the precipitation core, 1/km
uniform vec2 rain_slant = vec2(0.3, 0.0);

const float CLOUD_SIGMA = 15.0;      // extinction of dense cloud, 1/km

vec2 rot2(vec2 v, float a) {
	float c = cos(a);
	float s = sin(a);
	return vec2(c * v.x - s * v.y, s * v.x + c * v.y);
}

// Distance (km) inside the storm body, before noise. Positive inside.
float storm_inside(vec3 p, vec2 d, float r, out float base_h, out float laminar) {
	float hn = p.y - storm_base;
	// Helical phase: adding the azimuth makes the plates one continuous spiral.
	float th = atan(d.y, d.x) + storm_rotation;
	float density_k = mix(1.55, 1.75, storm_shelf);
	float f = fract(hn * density_k + th / SS_TAU + 0.12 * sin(th * 2.0 + r * 0.7));
	// Sharp lower lip, sloping back towards the top of each plate.
	float plate = pow(1.0 - f, 1.3) * smoothstep(0.0, 0.10, f);
	laminar = storm_plates * smoothstep(-0.35, 0.05, hn) * smoothstep(mix(3.6, 2.6, storm_shelf), 1.0, hn);

	float neck = mix(1.0, 0.74, smoothstep(0.7, 5.0, hn));
	// The updraft spreads as it meets the stable stratosphere.
	neck += 0.55 * smoothstep(storm_top - 4.5, storm_top - 1.2, p.y);
	neck = mix(neck, 1.0, storm_shelf);
	// Shelf clouds slope back from the leading edge.
	float rad = storm_radius * neck - storm_shelf * (clamp(hn, 0.0, 1.9) * 1.55 - smoothstep(1.7, 5.0, hn) * 1.7);
	rad += plate * laminar * mix(0.62, 1.05, storm_shelf);
	// Overshooting dome.
	rad *= smoothstep(storm_top + 1.6, storm_top - 2.0, p.y + r * 0.25 * (1.0 - storm_shelf));

	float e = rad - r;
	base_h = storm_base;
	base_h -= storm_wall * 0.52 * smoothstep(1.35, 0.5, r) * (1.0 - storm_shelf);
	base_h -= storm_shelf * 0.42 * smoothstep(2.6, 0.2, storm_radius - r);
	base_h += storm_shelf * 0.62 * smoothstep(0.8, 3.2, storm_radius - r);
	return e;
}

// detail 1: fully eroded surface, 0: cheap version for lighting taps. March
// samples lower it with distance so erosion never drops below a texel.
float cloud_density(vec3 p, float detail) {
	float dens = 0.0;

	// --- main cell -----------------------------------------------------------
	if (storm_power > 0.01) {
		vec2 d = p.xz - storm_center - storm_shear * max(p.y - 3.0, 0.0) * 0.12 * (1.0 - storm_shelf);
		float r = length(d);
		// The precipitation core falls from its own, lower flank of the storm.
		float flank_r = min(rain_radius, 3.6) * mix(1.45, 0.45, smoothstep(storm_base, storm_base + 7.0, p.y));
		float flank = flank_r - length(p.xz - rain_center);
		flank = mix(flank, -9.0, max(storm_shelf, 1.0 - smoothstep(0.4, 1.2, rain_sigma)));
		float bound = storm_radius + 2.6;
		if ((r < bound || flank > -1.8) && p.y > 0.25 && p.y < storm_top + 1.8) {
			float base_h;
			float laminar;
			float e = storm_inside(p, d, r, base_h, laminar);
			if (flank > -1.8) {
				float k = clamp(0.5 + 0.5 * (flank - e) / 1.1, 0.0, 1.0);
				e = mix(e, flank, k) + 1.1 * k * (1.0 - k);
				laminar *= 1.0 - 0.8 * k;
			}
			if (e > -1.6) {
				float hn = p.y - storm_base;
				float twist = storm_rotation + 1.1 * log(r + 0.6) * (1.0 - storm_shelf) + hn * 0.12;
				vec2 q = rot2(d, twist);
				vec3 np = vec3(q.x, p.y * 1.15, q.y);

				float convect = smoothstep(1.0, 4.5, hn);
				// Gust fronts lift cool stable air, so their tiers stay glassy.
				float glass = storm_shelf * (1.0 - convect);
				float amp = mix(0.85, 1.5, convect) * (1.0 - 0.55 * glass);
				np.y -= storm_rise * convect;
				float n = textureLod(cloud_noise, np * 0.135, 0.0).r;
				float s = e + (n - 0.58) * amp;
				// Convection stacks bubbles on bubbles: kilometre turrets first,
				// each one carrying smaller billows.
				if (convect > 0.02) {
					float big = textureLod(cloud_noise, np * 0.062 + 0.6, 0.0).g;
					float mid = textureLod(cloud_noise, np * 0.19 + 0.13, 0.0).g;
					s += ((big - 0.66) * 4.2 + (mid - 0.66) * 1.5) * convect;
				}

				float streaks = 0.0;
				if (laminar > 0.05 || abs(p.y - base_h) < 0.45) {
					// Streaks drawn out along the direction of rotation.
					vec2 u = q / max(r, 0.2);
					float ring = mix(0.32, 1.5, storm_shelf);
					vec3 lp = vec3(u.x * ring, p.y * 0.95 + r * 0.16, u.y * ring);
					streaks = textureLod(cloud_noise, lp, 0.0).a - 0.5;
					if (detail > 0.0) {
						streaks += (textureLod(cloud_noise, lp * vec3(2.3, 3.1, 2.3) + 0.5, 0.0).a - 0.5) * 0.55;
					}
				}
				s += laminar * streaks * (0.75 - 0.33 * storm_shelf);
				base_h += streaks * 0.42;
				if (detail > 0.0 && s > -0.7) {
					float n2 = textureLod(cloud_noise, np * 0.47 + 0.31, 0.0).g;
					float n3 = mix(0.45, textureLod(cloud_noise, np * 1.25, 0.0).b, detail);
					s -= (1.0 - n2) * mix(0.34, 0.46, convect) + (1.0 - n3) * mix(0.14, 0.17, convect);
					base_h += (n2 - 0.5) * 0.26 + (n3 - 0.5) * 0.12;
				} else {
					s -= mix(0.22, 0.25, convect);
				}
				float body = smoothstep(0.0, mix(0.30, 0.18, convect) - 0.14 * glass, s);
				body *= smoothstep(base_h - 0.05, base_h + 0.07, p.y);
				dens = max(dens, body * storm_power);
			}
		}

		// --- anvil ---------------------------------------------------------------
		if (storm_anvil > 1.0 && p.y > storm_top - 4.2 && p.y < storm_top + 0.7) {
			vec2 ad = p.xz - storm_center - storm_shear * storm_anvil * 0.45;
			// Stretch downwind.
			vec2 sd = normalize(storm_shear + 1e-4);
			vec2 al = vec2(dot(ad, sd), dot(ad, vec2(-sd.y, sd.x)));
			float ar = length(al * vec2(0.72, 1.0));
			if (ar < storm_anvil * 1.1) {
				float edge = 1.0 - ar / storm_anvil;
				vec3 ap = vec3(p.x + deck_drift.x * 0.6, p.y * 1.6, p.z + deck_drift.y * 0.6);
				float n = textureLod(cloud_noise, ap * vec3(0.045, 0.10, 0.045), 0.0).r;
				edge += (n - 0.6) * 0.75;
				// Mammatus: rounded pouches hanging from the underside.
				float pouch = textureLod(cloud_noise, vec3(ap.x * 0.115, 0.37, ap.z * 0.115), 0.0).g;
				// Pouches come in fields, with smoother cloud between them.
				float field = smoothstep(0.42, 0.62, textureLod(cloud_noise, vec3(ap.x * 0.021, 0.81, ap.z * 0.021), 0.0).a);
				float drop = mix(0.45, smoothstep(0.35, 0.95, pouch) * 1.35, field);
				float under = storm_top - 1.0 - smoothstep(0.0, 0.5, edge) * 1.7 - drop * smoothstep(0.05, 0.35, edge) + (n - 0.6) * 1.2;
				float a = smoothstep(0.0, 0.30, edge) * smoothstep(under - 0.08, under + 0.18, p.y) * smoothstep(storm_top + 0.5, storm_top - 0.2, p.y);
				dens = max(dens, a * 0.26 * storm_power);
			}
		}

		// --- inflow bands and scud -----------------------------------------------
		if (p.y > 0.35 && p.y < storm_base + 1.1 && r < storm_radius * 2.7 + 2.0) {
			vec2 q = rot2(d, storm_rotation * 0.6 + 1.7 * log(r + 0.8) * (1.0 - storm_shelf));
			float arm = pow(0.5 + 0.5 * cos(atan(q.y, q.x) * 2.0), 3.0) * (1.0 - storm_shelf);
			float fall = smoothstep(storm_radius * 2.6 + 1.0, storm_radius * 0.8, r);
			float hh = smoothstep(storm_base - 0.05, storm_base + 0.10, p.y) * smoothstep(storm_base + 1.0, storm_base + 0.35, p.y);
			float n = textureLod(cloud_noise, vec3(q.x, p.y * 1.4, q.y) * 0.26, 0.0).r;
			float band = remap01(n + arm * 0.42 * fall, 0.86, 1.12) * hh * fall;
			float sh = smoothstep(0.38, 0.62, p.y) * smoothstep(storm_base + 0.25, storm_base - 0.15, p.y);
			if (scud * sh > 0.01) {
				float m = textureLod(cloud_noise, vec3(q.x, p.y * 1.2, q.y) * 0.62 + 0.17, 0.0).r;
				band = max(band, remap01(m, 0.93 - scud * 0.20, 1.02) * sh * fall * 0.7);
			}
			dens = max(dens, band * storm_power * 0.85);
		}
	}

	// --- surrounding deck ------------------------------------------------------
	float dh = (p.y - deck_base) / deck_thickness;
	if (deck_cover > 0.01 && dh > 0.0 && dh < 1.0) {
		vec3 np = vec3(p.x + deck_drift.x, p.y * 1.3, p.z + deck_drift.y);
		float n = textureLod(cloud_noise, np * 0.085, 0.0).r;
		float big = textureLod(cloud_noise, vec3(np.x * 0.017, 0.63, np.z * 0.017), 0.0).a;
		float cov = clamp(deck_cover + (big - 0.5) * 0.7 * (1.0 - deck_cover), 0.0, 1.0);
		// Sinking air clears a moat around an isolated cell.
		cov *= mix(1.0, smoothstep(storm_radius + 0.8, storm_radius * 1.6 + 2.5, length(p.xz - storm_center)), storm_power * smoothstep(0.7, 0.4, deck_cover));
		float grad = smoothstep(0.0, 0.16, dh) * smoothstep(1.0, 0.35, dh);
		float k = remap01(n * mix(0.72, 1.0, grad), 1.0 - cov * 0.98, 1.12 - cov * 0.35) * grad;
		if (detail > 0.0 && k > 0.0) {
			float n2 = textureLod(cloud_noise, np * 0.36, 0.0).g;
			float n3 = mix(0.45, textureLod(cloud_noise, np * 1.1, 0.0).b, detail);
			k = remap01(k, (1.0 - n2) * 0.42 + (1.0 - n3) * 0.14, 1.0);
		} else {
			k = remap01(k, 0.2, 1.0);
		}
		dens = max(dens, k * 0.8);
	}
	return dens;
}

// Precipitation core below cloud base. Returns relative density.
float rain_density(vec3 p) {
	if (rain_sigma < 0.01 || p.y > storm_base + 0.35) {
		return 0.0;
	}
	vec2 fall = rain_slant * (storm_base - p.y);
	vec2 d = p.xz - rain_center - fall;
	float r = length(d);
	if (r > rain_radius * 1.6) {
		return 0.0;
	}
	vec2 s = p.xz - fall;
	float n = textureLod(cloud_noise, vec3(s.x * 0.075, p.y * 0.03, s.y * 0.075), 0.0).a;
	float curtain = textureLod(cloud_noise, vec3(s.x * 0.21, p.y * 0.05 + 0.4, s.y * 0.21), 0.0).a;
	float streak = textureLod(cloud_noise, vec3(s.x * 0.85, p.y * 0.06 + 0.7, s.y * 0.85), 0.0).a;
	float e = smoothstep(rain_radius * 1.35, rain_radius * 0.15, r + (n - 0.5) * rain_radius * 0.9);
	// Isolated cores fade out softly; behind a gust front rain is a solid wall.
	e = mix(e * e * e, smoothstep(0.02, 0.40, e), storm_shelf);
	e *= 0.25 + 1.0 * curtain + 0.55 * streak;
	return e * smoothstep(storm_base + 0.35, storm_base - 0.1, p.y);
}
