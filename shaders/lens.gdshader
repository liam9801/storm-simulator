shader_type canvas_item;
render_mode unshaded;

// Rain on the front element: beads that refract the scene, runs that slide
// down in heavy rain, plus vignetting and sensor noise.

#include "include/common.gdshaderinc"

uniform sampler2D screen : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform float wetness : hint_range(0.0, 1.0) = 0.0;
uniform float time = 0.0;
uniform float grain = 0.018;
uniform float darkness = 0.0;

// Height field of one layer of beads: xy slope, z coverage.
vec3 beads(vec2 p, float cells, float amount, float seed) {
	vec2 g = p * cells;
	vec2 id = floor(g);
	vec3 h = hash32(id + seed);
	// Each bead lands, spreads and dries on its own clock.
	float life = fract(time * (0.05 + h.z * 0.07) + h.x * 7.0);
	float on = step(1.0 - amount, fract(h.y * 13.7 + h.z)) * smoothstep(1.0, 0.75, life) * smoothstep(0.0, 0.015, life);
	vec2 q = fract(g) - 0.5 - (h.xy - 0.5) * 0.55;
	q.y *= 0.86;
	q.x += sin(q.y * 9.0 + h.x * 20.0) * 0.03;
	float r = mix(0.07, 0.24, h.x * h.x);
	// Surface tension loses to dust: no drop is a clean circle.
	float ang = atan(q.y, q.x);
	r *= 1.0 + 0.13 * sin(ang * 2.0 + h.x * 40.0) + 0.09 * sin(ang * 3.0 + h.y * 60.0);
	float d = length(q) / r;
	float inside = smoothstep(1.0, 0.70, d) * on;
	return vec3(q / r * inside, inside);
}

vec3 runs(vec2 p, float cells, float amount) {
	vec2 g = vec2(p.x * cells, p.y * 1.1);
	float col = floor(g.x);
	vec3 h = hash32(vec2(col, 71.0));
	// Water sticks and slips on its way down the glass.
	float t = time * (0.16 + 0.22 * h.x) + h.y * 9.0;
	float head = fract(t + 0.10 * sin(t * 11.0 + h.z * 6.0));
	float cycle = floor(t);
	float on = step(1.0 - amount, hash32(vec2(col, cycle)).x);
	float wander = 0.18 * sin(p.y * 13.0 + h.x * 30.0) + 0.09 * sin(p.y * 31.0 + h.y * 11.0);
	float x = fract(g.x) - 0.5 - wander - (h.z - 0.5) * 0.3;
	float y = fract(g.y) - head;
	vec2 q = vec2(x / 0.15, y / 0.022);
	float drop = smoothstep(1.0, 0.7, length(q));
	float trail = smoothstep(0.09, 0.0, abs(x)) * smoothstep(-0.35, 0.0, y) * step(y, 0.0) * 0.45;
	return vec3(q * drop + vec2(x * 9.0 * trail, 0.0), max(drop, trail)) * on;
}

void fragment() {
	vec2 res = 1.0 / SCREEN_PIXEL_SIZE;
	vec2 p = vec2(SCREEN_UV.x * res.x / res.y, SCREEN_UV.y);
	vec3 l = vec3(0.0);
	if (wetness > 0.01) {
		l += beads(p, 9.0, wetness * 0.16, 3.0);
		l += beads(p + 0.37, 19.0, wetness * 0.30, 19.0) * 0.8;
		l += beads(p + 0.71, 41.0, wetness * 0.35, 43.0) * 0.6;
		l += runs(p, 13.0, clamp(wetness * 1.4 - 0.55, 0.0, 0.6));
	}
	float cover = clamp(l.z, 0.0, 1.0);
	// A bead is a tiny wide-angle lens: it shows the scene inverted.
	vec2 uv = SCREEN_UV - l.xy * vec2(0.055 * res.y / res.x, 0.055);
	vec3 c = textureLod(screen, clamp(uv, vec2(0.002), vec2(0.998)), cover * 2.2).rgb;
	float rim = smoothstep(0.55, 1.0, length(l.xy)) * cover;
	c *= 1.0 - rim * 0.20;
	c += c * smoothstep(0.35, 0.0, length(l.xy - vec2(-0.35, -0.45))) * cover * 0.35;

	vec2 v = (SCREEN_UV - 0.5) * vec2(1.0, 0.9);
	c *= 1.0 - 0.42 * smoothstep(0.16, 0.62, dot(v, v) * 1.35);
	float n = hash32(FRAGCOORD.xy + fract(time * 7.13) * 911.0).x - 0.5;
	c += n * grain * (1.0 + darkness * 1.2) * (1.0 - 0.6 * smoothstep(0.4, 1.0, c.g));
	COLOR = vec4(c, 1.0);
}
