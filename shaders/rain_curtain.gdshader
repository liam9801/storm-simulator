shader_type spatial;
render_mode unshaded, cull_front, blend_mix, depth_draw_never, shadows_disabled, fog_disabled, world_vertex_coords;

// Sheets of rain beyond the individually drawn drops, on concentric shells.

#include "include/common.gdshaderinc"
#include "include/globals.gdshaderinc"

uniform sampler2D flat_noise : repeat_enable, filter_linear_mipmap;
uniform float radius = 40.0;
uniform float opacity = 0.2;
varying vec3 v_world;

void vertex() {
	v_world = VERTEX;
}

void fragment() {
	vec3 d = v_world - storm_viewer.xyz;
	float around = atan(d.x, -d.z) * radius;
	vec3 v = storm_rain_velocity.xyz;
	vec3 tangent = normalize(vec3(-d.z, 0.0, d.x));
	float slant = dot(v, tangent) / max(-v.y, 1.0);
	float y = d.y;
	float x = around + y * slant;
	float fall = storm_rain_travel.w;
	float fine = texture(flat_noise, vec2(x * 0.55, (y + fall) * 0.022)).g;
	float mid = texture(flat_noise, vec2(x * 0.16 + 0.4, (y + fall * 0.9) * 0.012)).g;
	// Squalls: broad bands drifting with the wind.
	float band = texture(flat_noise, vec2((around - storm_wind_travel.x * 0.6) * 0.006, storm_time * 0.015 + radius)).r;
	float s = smoothstep(0.42, 0.86, fine * 0.6 + mid * 0.4) * (0.45 + 1.1 * smoothstep(0.35, 0.7, band));
	float edge = smoothstep(0.62, 0.15, abs(normalize(d).y));
	vec3 rd = normalize(d);
	float fwd = pow(max(dot(rd, storm_sun_dir.xyz), 0.0), 8.0);
	vec3 light = storm_ambient.rgb * 1.25 + storm_sun.rgb * (0.10 + fwd * 1.6)
		+ vec3(0.72, 0.82, 1.0) * storm_flash.w * (0.30 + 0.6 * pow(max(dot(rd, storm_flash.xyz), 0.0), 3.0));
	ALBEDO = light;
	ALPHA = clamp(s * edge * opacity * smoothstep(0.02, 0.8, storm_wet.y), 0.0, 1.0);
}
