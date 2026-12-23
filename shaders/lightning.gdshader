shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never, shadows_disabled, fog_disabled, world_vertex_coords;

// A plasma channel: a white-hot core inside a blue-violet sheath, never
// thinner than about a pixel so distant bolts do not alias away.

uniform float energy = 0.0;     // return stroke current
uniform float leader = 0.0;     // stepped leader brightness
uniform float progress = 1.2;   // how far the channel has grown
uniform float front = 0.0;      // brightness of the growing tip
uniform float core_width = 1.1; // metres
uniform float extinction = 0.0; // 1/m

varying float v_side;
varying float v_u;
varying float v_glow;
varying float v_trunk;
varying float v_dist;

void vertex() {
	vec3 t = normalize(NORMAL);
	vec3 to_cam = CAMERA_POSITION_WORLD - VERTEX;
	v_dist = length(to_cam);
	vec3 side = normalize(cross(t, to_cam / max(v_dist, 0.01)) + 1e-5);
	float px = v_dist * 2.0 / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y);
	float w = max(core_width * UV.y * 3.2, px * mix(1.25, 1.9, UV2.y));
	VERTEX += side * UV.x * w;
	v_side = UV.x;
	v_u = UV2.x;
	v_trunk = UV2.y;
	v_glow = COLOR.r;
}

void fragment() {
	float d = abs(v_side);
	float core = exp(-d * d * 22.0);
	float sheath = exp(-d * d * 4.5) * (1.0 - d);
	float grown = smoothstep(progress, progress - 0.02, v_u);
	float tip = exp(-abs(v_u - progress) * 26.0) * front;
	// Branches light with the first stroke, then only the trunk re-strikes.
	float current = energy * mix(0.55, 1.0, v_trunk) + leader + tip;
	vec3 c = vec3(1.0, 0.98, 1.0) * core + vec3(0.42, 0.50, 1.0) * sheath * 0.55;
	ALBEDO = c * v_glow * current * grown * exp(-v_dist * extinction);
}
