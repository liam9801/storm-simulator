shader_type canvas_item;
render_mode unshaded, blend_disabled;

// Paints a spray of drooping gum leaves. R shade, G midrib, A coverage.

#include "include/common.gdshaderinc"

uniform float size = 512.0;

void fragment() {
	vec2 uv = FRAGCOORD.xy / size;
	vec4 o = vec4(0.5, 0.0, 0.0, 0.0);
	for (int i = 0; i < 30; i++) {
		float fi = float(i);
		vec3 h = hash32(vec2(fi * 3.7 + 1.0, 9.2));
		vec3 g = hash32(vec2(fi * 1.9 + 4.0, 21.4));
		// Leaves hang from twigs that fan out from the top centre.
		vec2 root = vec2(0.5 + (h.x - 0.5) * 0.74, 0.04 + h.y * 0.62);
		root.x = mix(0.5, root.x, 0.35 + 0.65 * smoothstep(0.0, 0.45, h.y));
		float ang = (g.x - 0.5) * 1.5 + (root.x - 0.5) * 1.3;
		vec2 dir = vec2(sin(ang), cos(ang));
		float len = mix(0.17, 0.31, g.y);
		vec2 d = uv - root;
		float t = dot(d, dir) / len;
		float s = dot(d, vec2(dir.y, -dir.x));
		s += (t - 0.5) * (t - 0.5) * 0.035 * (g.z - 0.5) * 4.0; // sickle curve
		if (t > 0.0 && t < 1.0) {
			float w = 0.0165 * sin(pow(t, 0.72) * SS_PI) * mix(0.8, 1.25, h.z) + 0.0012;
			float a = smoothstep(w, w - 0.003, abs(s));
			if (a > 0.0) {
				o.r = mix(o.r, 0.35 + 0.65 * h.z, a);
				o.g = mix(o.g, smoothstep(0.002, 0.0, abs(s)), a);
				o.a = max(o.a, a);
			}
		}
	}
	// Twigs.
	for (int i = 0; i < 6; i++) {
		float x = (hash11(float(i) * 5.1 + 2.0) - 0.5) * 0.62;
		vec2 e = vec2(0.5 + x, 0.60);
		vec2 a0 = vec2(0.5, 0.0);
		float k = clamp(dot(uv - a0, e - a0) / dot(e - a0, e - a0), 0.0, 1.0);
		float a = smoothstep(0.0045, 0.0025, distance(uv, mix(a0, e, k)));
		if (a > o.a) {
			o = vec4(0.18, 1.0, 0.0, a);
		}
	}
	COLOR = o;
}
