// Shared constants, hashes and mappings used by every storm shader.

const float SS_PI = 3.14159265359;
const float SS_TAU = 6.28318530718;

float saturate(float x) {
	return clamp(x, 0.0, 1.0);
}

float remap(float v, float a, float b, float c, float d) {
	return c + (v - a) * (d - c) / (b - a);
}

float remap01(float v, float a, float b) {
	return clamp((v - a) / (b - a), 0.0, 1.0);
}

float hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.xx + p3.yz) * p3.zy);
}

vec3 hash32(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yxz + 33.33);
	return fract((p3.xxy + p3.yzz) * p3.zyx);
}

// Interleaved gradient noise: a cheap, well distributed ray-march dither.
float ign(vec2 px) {
	return fract(52.9829189 * fract(dot(px, vec2(0.06711056, 0.00583715))));
}

float hg(float mu, float g) {
	float g2 = g * g;
	return (1.0 - g2) / (4.0 * SS_PI * pow(max(1.0 + g2 - 2.0 * g * mu, 1e-4), 1.5));
}

// --- Sky dome mapping -------------------------------------------------------
// The cloud and atmosphere buffers are panoramas. Elevation is warped so that
// most of the texels land in the first 40 degrees above the horizon, which is
// where storm structure lives.
const float DOME_MIN_EL = -0.05;
const float DOME_POW = 1.7;

vec3 dome_uv_to_dir(vec2 uv) {
	float az = uv.x * SS_TAU;
	float el = mix(DOME_MIN_EL, SS_PI * 0.5, pow(clamp(uv.y, 0.0, 1.0), DOME_POW));
	float c = cos(el);
	return vec3(sin(az) * c, sin(el), -cos(az) * c);
}

vec2 dome_dir_to_uv(vec3 d) {
	float az = atan(d.x, -d.z);
	float el = asin(clamp(d.y, -1.0, 1.0));
	float v = pow(clamp((el - DOME_MIN_EL) / (SS_PI * 0.5 - DOME_MIN_EL), 0.0, 1.0), 1.0 / DOME_POW);
	return vec2(fract(az / SS_TAU), v);
}
