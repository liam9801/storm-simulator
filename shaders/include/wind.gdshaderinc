// A gust field that rolls across the landscape. Everything that bends in the
// wind samples the same field, so a gust front visibly crosses the paddock.
// Requires globals.gdshaderinc and a `flat_noise` sampler.

float gust_at(vec2 p) {
	vec2 q = p - storm_wind_travel.xy;
	vec2 dir = storm_wind.xy;
	// Gust fronts are wider than they are deep.
	vec2 r = vec2(dot(q, dir) * 1.0, dot(q, vec2(-dir.y, dir.x)) * 0.55);
	float a = textureLod(flat_noise, r * 0.0052, 0.0).r;
	float b = textureLod(flat_noise, r * 0.0230 + 0.37, 0.0).r;
	return smoothstep(0.30, 0.74, a * 0.64 + b * 0.36);
}

// Steady lean plus gust response, 0 calm .. about 1.35 flattened.
float wind_bend(vec2 p) {
	float u = storm_wind.z;
	float mean_bend = 1.0 - exp(-u * 0.055);
	return mean_bend * mix(0.45, 1.35, gust_at(p) * mix(0.55, 1.0, storm_wind.w));
}
