shader_type sky;
render_mode disable_fog;

// Composites the clear-sky panorama, the marched storm and lightning.

#include "include/common.gdshaderinc"
#include "include/cloud_field.gdshaderinc"

uniform sampler2D atmosphere_lut : filter_linear, repeat_enable;
uniform sampler2D cloud_buffer : filter_linear, repeat_enable;
uniform vec2 cloud_size = vec2(2048.0, 640.0);

uniform vec3 camera_km = vec3(0.0, 0.002, 0.0);
uniform vec3 light_dir = vec3(0.0, 0.2, 1.0);
uniform float highlight_knee = 1.0;        // cloud luminance where the shoulder starts
uniform vec3 light_low = vec3(1.0);        // direct light at cloud base
uniform vec3 light_high = vec3(1.0);       // direct light in the upper cloud
uniform vec3 disk_color = vec3(1.0);
uniform vec3 ambient_high = vec3(0.3);     // sky light on the upper cloud
uniform vec3 ambient_low = vec3(0.2);      // horizon light on the cloud base
uniform vec3 ambient_glow = vec3(0.2);     // horizon light on the sunward side
uniform float is_moon = 0.0;
uniform float night = 0.0;
uniform float green_tint = 0.4;
uniform float haze_per_km = 0.018;
uniform vec3 haze_shade = vec3(1.0);       // darkening of haze under the storm
uniform float rainbow = 0.0;
uniform float rain_sigma_view = 0.0;       // rain around the viewer, 1/km
uniform vec3 veil_color = vec3(0.2);
uniform float storm_time_s = 0.0;
uniform float near_shade = 1.0;            // sunlight left on clouds around the viewer

// In-cloud flashes: xyz = position (km), w = intensity.
uniform vec4 flash_a = vec4(0.0);
uniform vec4 flash_b = vec4(0.0);
const vec3 FLASH_COLOR = vec3(0.70, 0.80, 1.0);

// B-spline filtered fetch in four bilinear taps. Hides march dither and gives
// upscaled cloud edges a soft, photographic falloff.
vec4 cloud_fetch(vec2 uv) {
	vec2 st = uv * cloud_size - 0.5;
	vec2 i = floor(st);
	vec2 f = st - i;
	vec2 f2 = f * f;
	vec2 f3 = f2 * f;
	vec2 w0 = (1.0 - f) * (1.0 - f) * (1.0 - f) / 6.0;
	vec2 w1 = (4.0 - 6.0 * f2 + 3.0 * f3) / 6.0;
	vec2 w2 = (1.0 + 3.0 * f + 3.0 * f2 - 3.0 * f3) / 6.0;
	vec2 w3 = f3 / 6.0;
	vec2 g0 = w0 + w1;
	vec2 g1 = w2 + w3;
	vec2 h0 = (i - 0.5 + w1 / g0) / cloud_size;
	vec2 h1 = (i + 1.5 + w3 / g1) / cloud_size;
	float vmax = 1.0 - 0.5 / cloud_size.y;
	float vmin = 0.5 / cloud_size.y;
	h0.y = clamp(h0.y, vmin, vmax);
	h1.y = clamp(h1.y, vmin, vmax);
	return textureLod(cloud_buffer, vec2(h0.x, h0.y), 0.0) * g0.x * g0.y
		+ textureLod(cloud_buffer, vec2(h1.x, h0.y), 0.0) * g1.x * g0.y
		+ textureLod(cloud_buffer, vec2(h0.x, h1.y), 0.0) * g0.x * g1.y
		+ textureLod(cloud_buffer, vec2(h1.x, h1.y), 0.0) * g1.x * g1.y;
}

vec3 lut(vec3 d) {
	vec2 uv = dome_dir_to_uv(d);
	uv.y = clamp(uv.y, 0.02, 0.99);
	return textureLod(atmosphere_lut, uv, 0.0).rgb;
}

// Light from a discharge at L reaching the visible cloud surface at p. A few
// density taps between the two give the flash the cloud's own structure.
float flash_light(vec3 p, vec4 flash, float quality, float jitter) {
	vec3 to = flash.xyz - p;
	float d2 = dot(to, to);
	float falloff = flash.w / (0.35 + d2) * exp(-sqrt(d2) * 0.22);
	if (falloff < 0.0005) {
		return 0.0;
	}
	float tau = 0.0;
	if (quality > 0.5) {
		// The taps run all the way to the discharge, so the cloud wrapped around
		// it counts too. Offsetting them per pixel trades banding for grain.
		for (int i = 0; i < 8; i++) {
			tau += cloud_density(p + to * (float(i) + jitter) * 0.125, 0.0);
		}
		tau *= 0.125 * min(sqrt(d2), 3.0);
		// p is a mean distance. Where a ray clips one cloud and ends in another
		// it falls in the clear gap between them, which nothing shadows. The
		// light seen there comes from the clouds either side, so nothing counts as
		// fully exposed. The floor is smooth: a threshold would draw a contour.
		// Gust fronts stack thin tiers with many such gaps, so theirs is deeper.
		tau = sqrt(tau * tau + mix(0.45, 2.6, storm_shelf));
	}
	// Strongly forward scattering medium: light leaks a long way through.
	return falloff * mix(1.0, 1.9, storm_shelf) * (0.30 * exp(-tau * 0.35) + 1.55 * exp(-tau * 1.5));
}

vec3 stars(vec3 d) {
	vec3 c = vec3(0.0);
	vec3 ad = abs(d);
	vec2 uv;
	float face;
	if (ad.y > ad.x && ad.y > ad.z) {
		uv = d.xz / ad.y; face = 1.0;
	} else if (ad.x > ad.z) {
		uv = d.yz / ad.x; face = 2.0 + step(0.0, d.x);
	} else {
		uv = d.xy / ad.z; face = 4.0 + step(0.0, d.z);
	}
	vec2 g = uv * 190.0;
	vec2 id = floor(g);
	vec3 h = hash32(id + face * 517.0);
	if (h.z > 0.955) {
		vec2 off = fract(g) - 0.25 - h.xy * 0.5;
		float m = pow(fract(h.z * 91.7), 7.0) * 1.0 + 0.04;
		float tw = 0.8 + 0.2 * sin(storm_time_s * (3.0 + h.x * 5.0) + h.y * 40.0);
		c = mix(vec3(1.0, 0.82, 0.66), vec3(0.75, 0.85, 1.0), h.x) * m * tw * smoothstep(0.16, 0.0, length(off));
	}
	return c * 0.35;
}

vec3 rainbow_color(float deg, float inner, float outer) {
	float x = (deg - inner) / (outer - inner); // 0 violet .. 1 red
	vec3 c;
	c.r = smoothstep(0.35, 0.85, x) * smoothstep(1.35, 0.95, x) + 0.28 * smoothstep(-0.15, 0.05, x) * smoothstep(0.30, 0.08, x);
	c.g = smoothstep(0.12, 0.50, x) * smoothstep(0.92, 0.55, x);
	c.b = smoothstep(-0.20, 0.15, x) * smoothstep(0.52, 0.18, x);
	return c;
}

void sky() {
	vec3 dir = EYEDIR;
	vec3 vdir = normalize(vec3(dir.x, max(dir.y, 0.0), dir.z));
	vec3 clear = lut(vdir);
	vec3 col = clear;

	float mu = dot(vdir, light_dir);

	if (night > 0.01 && !AT_CUBEMAP_PASS) {
		col += stars(vdir) * night * smoothstep(0.0, 0.25, vdir.y);
	}
	// Sun or moon disk, limb darkened.
	if (!AT_CUBEMAP_PASS) {
		float ang = acos(clamp(mu, -1.0, 1.0));
		float rad = mix(0.0053, 0.0062, is_moon);
		float disk = smoothstep(rad, rad * 0.86, ang);
		float limb = sqrt(max(1.0 - (ang * ang) / (rad * rad), 0.0));
		col += disk_color * disk * mix(0.45 + 0.55 * limb, 0.85, is_moon);
	}

	vec2 cuv = dome_dir_to_uv(vdir);
	vec4 c = textureLod(cloud_buffer, cuv, 0.0);
	if (!AT_CUBEMAP_PASS) {
		// The panorama is coarser than the screen. Fold the finest billows back
		// in by warping the lookup with noise anchored to the cloud surface.
		vec3 q = (camera_km + vdir * max(c.b * 100.0, 0.3)) * 1.7;
		q.xz += storm_time_s * 0.004;
		vec3 n = textureLod(cloud_noise, q, 0.0).gba;
		vec3 m = textureLod(cloud_noise, q * 2.7 + 0.4, 0.0).gba;
		vec2 warp = (n.xy + m.yx * 0.6 - 0.8) * 1.9 / cloud_size;
		c = cloud_fetch(cuv + warp);
		c.rg *= 1.0 + (n.y + m.x * 0.7 - 0.85) * 0.17 * smoothstep(0.0, 0.5, 1.0 - c.a);
	}
	float dist = max(c.b * 100.0, 0.05);
	vec3 p = camera_km + vdir * dist;

	// --- relight the clouds ----------------------------------------------------
	vec2 off = p.xz - storm_center;
	vec2 sun_az = normalize(light_dir.xz + 1e-4);
	float facing = 0.5 + 0.5 * dot(off / max(length(off), 0.5), sun_az);
	float hi = smoothstep(1.2, 9.0, p.y);
	vec3 amb = mix(mix(ambient_low, ambient_glow, facing * facing), ambient_high, hi);
	// Sunlight soaking down through an anvil greys the blue out of its shade.
	amb += light_high * 0.010 * hi;
	// Deep convection absorbs red; hail cores under a low sun glow teal.
	vec2 rc = p.xz - rain_center;
	float core = exp(-dot(rc, rc) / (rain_radius * rain_radius * 1.5)) * smoothstep(6.0, 1.0, p.y);
	amb *= mix(vec3(1.0), vec3(0.62, 1.0, 0.86), green_tint * core);

	vec3 light_color = mix(light_low, light_high, smoothstep(0.8, 9.0, p.y));
	light_color *= mix(near_shade, 1.0, smoothstep(2.0, 11.0, dist) * (1.0 - storm_shelf * 0.9));
	// Scud below the base sits in the storm's own shadow.
	light_color *= mix(1.0, smoothstep(storm_base - 0.25, storm_base + 0.7, p.y) * 0.85 + 0.15, smoothstep(storm_radius + 2.5, storm_radius, length(off)) * storm_power);
	float a = 1.0 - c.a;
	// Under a gust front nearly all light arrives from one side, which deepens
	// the undersides of the tiers relative to their faces.
	float lit = c.g / max(a, 0.01);
	lit = mix(lit, lit * lit * 3.1 / (1.0 + 2.2 * lit * lit) + 0.02, storm_shelf * 0.85);
	vec3 cloud = light_color * c.r + amb * lit * a;
	// A sunlit tower is the brightest thing in the scene. Roll its highlights
	// off so the relief survives the exposure.
	float lum = dot(cloud, vec3(0.25, 0.60, 0.15));
	cloud /= 1.0 + max(lum - highlight_knee, 0.0) / (highlight_knee * 2.6);

	// Aerial perspective between the viewer and the cloud.
	vec3 hz = lut(normalize(vec3(vdir.x, max(vdir.y * 0.35, 0.02), vdir.z))) * haze_shade;
	float air = 1.0 - exp(-dist * haze_per_km * (1.0 - 0.75 * hi));
	cloud = mix(cloud, hz * a, air);
	col = col * c.a + cloud;

	// --- rainbow -----------------------------------------------------------------
	if (rainbow > 0.001 && !AT_CUBEMAP_PASS) {
		float deg = degrees(acos(clamp(-mu, -1.0, 1.0)));
		vec3 bow = rainbow_color(deg, 40.4, 42.6) + rainbow_color(deg, 53.8, 50.2) * 0.32;
		bow += vec3(0.10) * smoothstep(41.0, 33.0, deg);
		col += bow * light_low * rainbow * 0.013 * smoothstep(-0.01, 0.05, vdir.y);
	}

	// --- rain between the viewer and everything else ---------------------------------
	float veil = 1.0 - exp(-rain_sigma_view * 0.9 / max(vdir.y, 0.10));
	col = mix(col, veil_color * mix(1.22, 1.5, smoothstep(0.0, 0.7, vdir.y)), veil);

	// --- lightning -----------------------------------------------------------------
	if (flash_a.w + flash_b.w > 0.0005) {
		float q = AT_CUBEMAP_PASS ? 0.0 : 1.0;
		float jitter = ign(FRAGCOORD.xy);
		// The march staggers its start per texel, so neighbouring distances
		// disagree where clouds overlap. Average them, or a flash close to such
		// an edge picks the stagger out as a halftone pattern.
		if (!AT_CUBEMAP_PASS) {
			vec2 sum = vec2(0.0);
			for (int i = 0; i < 9; i++) {
				vec2 o = vec2(float(i % 3 - 1), float(i / 3 - 1)) * 1.6 / cloud_size;
				vec4 s = textureLod(cloud_buffer, cuv + o, 0.0);
				float w = 1.001 - s.a;
				sum += vec2(s.b * w, w);
			}
			p = camera_km + vdir * max(sum.x / sum.y * 100.0, 0.05);
		}
		float f = 0.0;
		if (flash_a.w > 0.0005) {
			f += flash_light(p, flash_a, q, jitter);
		}
		if (flash_b.w > 0.0005) {
			f += flash_light(p, flash_b, q, jitter);
		}
		// Texture from the stored occlusion keeps folds and pouches readable.
		float tex = 0.35 + 1.1 * clamp(c.g * 1.4, 0.0, 1.0);
		col += FLASH_COLOR * f * a * tex * exp(-dist * 0.03) * (1.0 - veil * 0.75);
		// Rain and haze scatter the flash towards the viewer.
		vec3 la = flash_a.xyz - camera_km;
		float halo = max(dot(normalize(la), vdir), 0.0);
		col += FLASH_COLOR * flash_a.w * (0.0010 + 0.010 * pow(halo, 24.0) + 0.030 * veil) * exp(-length(la) * 0.05);
	}

	// Below the horizon: fade to haze so distant ground meets the sky cleanly.
	COLOR = max(col, vec3(0.0));
}
