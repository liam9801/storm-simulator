shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Weathered timber, galvanised steel and paint. COLOR.rgb is albedo (linear),
// COLOR.a selects metal (0) through timber (1).

#include "include/common.gdshaderinc"
#include "include/globals.gdshaderinc"
uniform sampler2D flat_noise : repeat_enable, filter_linear_mipmap;
uniform float corrugation = 0.0;
varying vec3 v_local;

void vertex() {
	v_local = VERTEX;
}

void fragment() {
	float wood = COLOR.a;
	vec2 q = vec2(v_local.x + v_local.z, v_local.y);
	float grain = texture(flat_noise, vec2(q.x * 1.9, q.y * 0.11)).g;
	float blot = texture(flat_noise, q * 0.31).r;
	vec3 c = COLOR.rgb * mix(mix(0.86, 1.10, blot), mix(0.55, 1.30, grain), wood);
	// Rust creeps up steel from the ground and along the laps.
	float rust = (1.0 - wood) * smoothstep(0.56, 0.74, blot) * 0.65 * step(0.01, corrugation);
	c = mix(c, vec3(0.20, 0.085, 0.035), rust);
	float wet = storm_wet.x;
	ALBEDO = c * mix(1.0, mix(0.86, 0.5, wood), wet);
	METALLIC = (1.0 - wood) * 0.55 * (1.0 - rust);
	ROUGHNESS = mix(mix(0.46, 0.86, max(wood, rust)), 0.26, wet * 0.75);
	if (corrugation > 0.0) {
		vec3 along = normalize(cross(NORMAL, (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz) + 1e-4);
		NORMAL = normalize(NORMAL + along * cos(UV.x * corrugation * SS_TAU) * 0.42 * smoothstep(0.45, 0.12, fwidth(UV.x * corrugation)));
	}
}
