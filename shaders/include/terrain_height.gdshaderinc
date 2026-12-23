// Analytic landscape. Keep in sync with scripts/world/ground.gd.

const float ROAD_HALF = 3.6;

float road_z(float x) {
	return 26.0 * sin(x * 0.0011) + 7.0 * sin(x * 0.0031 + 0.6) - 3.95;
}

float terrain_raw(vec2 p) {
	float h = 5.5 * sin(p.x * 0.0021 + 1.3 * sin(p.y * 0.0013 + 0.7) + 0.4);
	h += 4.2 * sin(p.y * 0.0027 + 1.1 * sin(p.x * 0.0017) + 2.1);
	h += 1.5 * sin(p.x * 0.0071 + p.y * 0.0049 + 1.7 + 0.8 * sin(p.y * 0.0061));
	h += 0.55 * sin(-p.x * 0.0123 + p.y * 0.0151 + 0.3);
	h += 0.16 * sin(p.x * 0.041 + p.y * 0.027 + 1.9);
	h += 0.10 * sin(-p.x * 0.037 + p.y * 0.069 + 4.4);
	float r = length(p);
	if (r > 2600.0) {
		float a = atan(p.y, p.x);
		h += smoothstep(2600.0, 8200.0, r) * (46.0 + 34.0 * sin(a * 7.0 + 1.0) + 17.0 * sin(a * 19.0));
	}
	return h;
}

float terrain_height(vec2 p) {
	float rz = road_z(p.x);
	float d = abs(p.y - rz);
	float h = terrain_raw(p);
	if (d < 22.0) {
		h = mix(terrain_raw(vec2(p.x, rz)) + 0.30, h, smoothstep(6.0, 22.0, d));
	}
	float t = (d - 8.2) / 1.9;
	h -= 0.62 * exp(-t * t);
	h += 0.07 * (1.0 - smoothstep(0.0, ROAD_HALF, d));
	return h;
}
