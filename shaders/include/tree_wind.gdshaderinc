// Shared by bark and leaves so they never separate. COLOR.r is flexibility,
// COLOR.g a per-branch phase. Requires wind.gdshaderinc.

vec3 tree_sway(vec3 world, vec3 root, float flex, float phase) {
	float h = max(world.y - root.y, 0.0);
	float g = wind_bend(root.xz);
	float speed = storm_wind.z;
	vec3 dir = vec3(storm_wind.x, 0.0, storm_wind.y);
	vec3 cross_dir = vec3(-dir.z, 0.0, dir.x);
	float seed = hash12(floor(root.xz));
	// Trunk: a damped cantilever that rocks around its loaded position.
	float rock = sin(storm_time * (1.1 + seed * 0.4) + seed * 20.0) * 0.30 + sin(storm_time * 2.3 + seed * 9.0) * 0.14;
	float bend = g * (0.75 + rock * 0.6) * h * h * 0.0105;
	// Branches: faster, more independent, streaming downwind.
	float amp = flex * (0.10 + 0.75 * g);
	float s1 = sin(storm_time * (1.9 + phase * 1.7) + phase * 43.0);
	float s2 = sin(storm_time * (3.7 + phase * 2.6) + phase * 17.0 + h);
	vec3 o = dir * (bend + amp * (0.75 * g + 0.30 * s1 * (0.3 + g)));
	o += cross_dir * amp * 0.34 * s2;
	o.y -= (bend * bend * 0.10 + amp * g * 0.35) - amp * 0.18 * s2;
	return world + o;
}
