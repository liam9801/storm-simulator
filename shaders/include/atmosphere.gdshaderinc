// Single scattering with an isotropic multiple-scattering estimate.
// Rayleigh + Mie + ozone, kilometres. Requires common.gdshaderinc.

const float ATM_R0 = 6360.0;
const float ATM_R1 = 6460.0;
const vec3 ATM_RAY = vec3(5.802, 13.558, 33.1) * 1e-3;
const float ATM_MIE = 3.996e-3;
const vec3 ATM_OZONE = vec3(0.650, 1.881, 0.085) * 1e-3;

float atm_exit(vec3 p, vec3 d, float radius) {
	float b = dot(p, d);
	float c = dot(p, p) - radius * radius;
	float disc = b * b - c;
	return disc < 0.0 ? -1.0 : -b + sqrt(disc);
}

vec3 atm_density(float h) {
	return vec3(exp(-h / 8.0), exp(-h / 1.2), max(0.0, 1.0 - abs(h - 25.0) / 15.0));
}

vec3 atm_extinction(vec3 od, float turbidity) {
	return exp(-(ATM_RAY * od.x + vec3(ATM_MIE * 1.11 * turbidity) * od.y + ATM_OZONE * od.z));
}

vec3 atm_light_depth(vec3 p, vec3 l) {
	// Fade light smoothly through the planet's shadow.
	float len = atm_exit(p, l, ATM_R1);
	vec3 od = vec3(0.0);
	float prev = 0.0;
	for (int i = 0; i < 8; i++) {
		float k = float(i + 1) / 8.0;
		float s = len * k * k;
		vec3 q = p + l * mix(prev, s, 0.5);
		od += atm_density(max(length(q) - ATM_R0, 0.0)) * (s - prev);
		prev = s;
	}
	return od;
}

vec3 atmosphere(vec3 dir, vec3 l, float turbidity) {
	vec3 p0 = vec3(0.0, ATM_R0 + 0.05, 0.0);
	dir.y = max(dir.y, 0.0015);
	dir = normalize(dir);
	float len = atm_exit(p0, dir, ATM_R1);
	float mu = dot(dir, l);
	float pr = 3.0 / (16.0 * SS_PI) * (1.0 + mu * mu);
	float pm = hg(mu, 0.78);
	vec3 od = vec3(0.0);
	vec3 sum_r = vec3(0.0);
	vec3 sum_m = vec3(0.0);
	vec3 sum_i = vec3(0.0);
	float prev = 0.0;
	for (int i = 0; i < 24; i++) {
		float k = float(i + 1) / 24.0;
		float s = len * k * k;
		float dt = s - prev;
		vec3 p = p0 + dir * mix(prev, s, 0.5);
		prev = s;
		float h = max(length(p) - ATM_R0, 0.0);
		vec3 den = atm_density(h) * dt;
		od += den * 0.5;
		float shadow = smoothstep(-0.10, 0.03, dot(normalize(p), l) + sqrt(max(2.0 * h / ATM_R0, 0.0)));
		vec3 tr = atm_extinction(od + atm_light_depth(p, l), turbidity) * shadow;
		vec3 tv = atm_extinction(od, turbidity);
		od += den * 0.5;
		sum_r += tr * den.x;
		sum_m += tr * den.y;
		// Multiply scattered light: isotropic, less reddened than direct light.
		sum_i += (sqrt(tr * tv) * 0.055 + tr * 0.03) * shadow * (ATM_RAY * den.x + vec3(ATM_MIE * turbidity) * den.y);
	}
	return sum_r * ATM_RAY * pr + sum_m * ATM_MIE * turbidity * pm + sum_i;
}
