// Expanding rings from raindrop impacts. Returns a slope in xz.
// Requires common.gdshaderinc.

vec2 ripple_layer(vec2 p, float time, float amount) {
	vec2 cell = floor(p);
	vec2 slope = vec2(0.0);
	for (int y = -1; y <= 0; y++) {
		for (int x = -1; x <= 0; x++) {
			vec2 c = cell + vec2(float(x), float(y));
			vec2 h = hash22(c);
			float phase = time * (0.95 + h.x * 0.35) + h.y * 7.0;
			float cycle = floor(phase);
			vec2 r = hash22(c + cycle * 17.31);
			if (r.x * r.y > amount * 0.62) {
				continue;
			}
			vec2 d = p - (c + 0.5 + r);
			float dist = length(d);
			float t = fract(phase);
			float radius = t * 0.52;
			float wave = sin((dist - radius) * 46.0) * smoothstep(0.13, 0.0, abs(dist - radius));
			slope += d / max(dist, 1e-3) * wave * (1.0 - t) * (1.0 - t);
		}
	}
	return slope;
}

vec2 rain_ripples(vec2 p, float time, float amount) {
	return ripple_layer(p * 2.6, time * 1.35, amount)
		+ ripple_layer(p * 4.1 + 19.7, time * 1.7, amount) * 0.7
		+ ripple_layer(p * 6.3 + 7.3, time * 2.0, amount) * 0.45;
}
