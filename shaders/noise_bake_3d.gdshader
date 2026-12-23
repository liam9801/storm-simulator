shader_type canvas_item;
render_mode unshaded, blend_disabled;

// Bakes a tileable 128^3 noise volume into a 16x8 atlas of slices.
//   R  Perlin-Worley (billowy base shape)
//   G  Worley fBm, low frequency
//   B  Worley fBm, high frequency (edge erosion)
//   A  Perlin fBm (wispy warp)

uniform float tile = 128.0;
uniform vec2 grid = vec2(16.0, 8.0);

vec3 hash33(vec3 p) {
	uvec3 q = uvec3(ivec3(p)) * uvec3(1597334673u, 3812015801u, 2798796415u);
	uint n = (q.x ^ q.y ^ q.z);
	uvec3 r = n * uvec3(1597334673u, 3812015801u, 2798796415u);
	return vec3(r) * (1.0 / 4294967295.0);
}

float worley(vec3 uv, float freq) {
	vec3 id = floor(uv * freq);
	vec3 f = fract(uv * freq);
	float md = 10.0;
	for (int x = -1; x <= 1; x++) {
		for (int y = -1; y <= 1; y++) {
			for (int z = -1; z <= 1; z++) {
				vec3 o = vec3(float(x), float(y), float(z));
				vec3 h = hash33(mod(id + o, vec3(freq)) + vec3(freq * 3.0)) * 0.5 + 0.25;
				vec3 d = o + h - f;
				md = min(md, dot(d, d));
			}
		}
	}
	return clamp(1.0 - md, 0.0, 1.0);
}

float grad(vec3 c, vec3 f, float freq) {
	vec3 g = hash33(mod(c, vec3(freq)) + vec3(freq * 7.0)) * 2.0 - 1.0;
	return dot(normalize(g + 1e-4), f);
}

float perlin(vec3 uv, float freq) {
	vec3 p = uv * freq;
	vec3 i = floor(p);
	vec3 f = fract(p);
	vec3 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
	float a = mix(
		mix(mix(grad(i, f, freq), grad(i + vec3(1.0, 0.0, 0.0), f - vec3(1.0, 0.0, 0.0), freq), u.x),
			mix(grad(i + vec3(0.0, 1.0, 0.0), f - vec3(0.0, 1.0, 0.0), freq), grad(i + vec3(1.0, 1.0, 0.0), f - vec3(1.0, 1.0, 0.0), freq), u.x), u.y),
		mix(mix(grad(i + vec3(0.0, 0.0, 1.0), f - vec3(0.0, 0.0, 1.0), freq), grad(i + vec3(1.0, 0.0, 1.0), f - vec3(1.0, 0.0, 1.0), freq), u.x),
			mix(grad(i + vec3(0.0, 1.0, 1.0), f - vec3(0.0, 1.0, 1.0), freq), grad(i + vec3(1.0, 1.0, 1.0), f - vec3(1.0, 1.0, 1.0), freq), u.x), u.y),
		u.z);
	return a;
}

float perlin_fbm(vec3 uv, float freq, int oct) {
	float a = 0.0;
	float w = 0.5;
	float s = 0.0;
	for (int i = 0; i < oct; i++) {
		a += perlin(uv, freq) * w;
		s += w;
		w *= 0.5;
		freq *= 2.0;
	}
	return a / s;
}

void fragment() {
	vec2 px = floor(FRAGCOORD.xy);
	vec2 cell = floor(px / tile);
	vec3 uvw = vec3((mod(px, tile) + 0.5) / tile, (cell.x + cell.y * grid.x + 0.5) / (grid.x * grid.y));

	float w4 = worley(uvw, 4.0);
	float w8 = worley(uvw, 8.0);
	float w16 = worley(uvw, 16.0);
	float w32 = worley(uvw, 32.0);

	float p = clamp(perlin_fbm(uvw, 4.0, 5) * 1.1 + 0.5, 0.0, 1.0);
	float wl = w4 * 0.625 + w8 * 0.25 + w16 * 0.125;
	float wm = w8 * 0.625 + w16 * 0.25 + w32 * 0.125;
	float wh = w16 * 0.65 + w32 * 0.35;
	// Perlin-Worley: billows from Worley, connectivity from Perlin.
	float pw = clamp(mix(p, 1.0, wl * 0.62) * 1.0 - 0.28, 0.0, 1.0) / 0.72;
	float wisp = clamp(perlin_fbm(uvw + 0.37, 6.0, 4) * 1.1 + 0.5, 0.0, 1.0);

	COLOR = vec4(clamp(pw, 0.0, 1.0), wm, wh, wisp);
}
