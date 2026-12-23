shader_type canvas_item;
render_mode unshaded, blend_disabled;

// Tileable 2D noise used by terrain, foliage, wind and puddles.
//   R  smooth fBm      G  fine grain fBm
//   B  Worley cells    A  ridged fBm

uniform float size = 1024.0;

vec2 h2(vec2 p) {
	uvec2 q = uvec2(ivec2(p)) * uvec2(1597334673u, 3812015801u);
	uint n = (q.x ^ q.y) * 1597334673u;
	uvec2 r = n * uvec2(1597334673u, 3812015801u);
	return vec2(r) * (1.0 / 4294967295.0);
}

float gnoise(vec2 uv, float freq, float seed) {
	vec2 p = uv * freq;
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
	vec2 s = vec2(seed * 131.0 + freq * 2.0);
	float a = dot(h2(mod(i, freq) + s) * 2.0 - 1.0, f);
	float b = dot(h2(mod(i + vec2(1.0, 0.0), freq) + s) * 2.0 - 1.0, f - vec2(1.0, 0.0));
	float c = dot(h2(mod(i + vec2(0.0, 1.0), freq) + s) * 2.0 - 1.0, f - vec2(0.0, 1.0));
	float d = dot(h2(mod(i + vec2(1.0, 1.0), freq) + s) * 2.0 - 1.0, f - vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 uv, float freq, int oct, float gain, float seed) {
	float a = 0.0;
	float w = 1.0;
	float s = 0.0;
	for (int i = 0; i < oct; i++) {
		a += gnoise(uv, freq, seed + float(i)) * w;
		s += w;
		w *= gain;
		freq *= 2.0;
	}
	return a / s;
}

float ridged(vec2 uv, float freq, int oct) {
	float a = 0.0;
	float w = 0.5;
	for (int i = 0; i < oct; i++) {
		a += (1.0 - abs(gnoise(uv, freq, 40.0 + float(i)) * 2.0)) * w;
		w *= 0.5;
		freq *= 2.0;
	}
	return a;
}

float worley(vec2 uv, float freq) {
	vec2 id = floor(uv * freq);
	vec2 f = fract(uv * freq);
	float md = 4.0;
	for (int x = -1; x <= 1; x++) {
		for (int y = -1; y <= 1; y++) {
			vec2 o = vec2(float(x), float(y));
			vec2 d = o + h2(mod(id + o, freq) + vec2(911.0)) - f;
			md = min(md, dot(d, d));
		}
	}
	return clamp(sqrt(md), 0.0, 1.0);
}

void fragment() {
	vec2 uv = FRAGCOORD.xy / size;
	COLOR = vec4(
		clamp(fbm(uv, 5.0, 6, 0.5, 1.0) * 1.35 + 0.5, 0.0, 1.0),
		clamp(fbm(uv, 32.0, 5, 0.72, 9.0) * 1.5 + 0.5, 0.0, 1.0),
		worley(uv, 48.0),
		clamp(ridged(uv, 9.0, 5) * 1.05, 0.0, 1.0));
}
