// Pasture colour shared by the terrain and the grass standing on it, so blades
// melt into the ground with distance. Requires a `flat_noise` sampler.

vec3 pasture_color(vec2 p) {
	float a = textureLod(flat_noise, p * 0.0017, 0.0).r;
	float b = textureLod(flat_noise, p * 0.0115 + 0.21, 0.0).r;
	float c = textureLod(flat_noise, p * 0.071 + 0.63, 0.0).g;
	float dry = smoothstep(0.36, 0.66, a * 0.50 + b * 0.36 + c * 0.14);
	vec3 green = mix(vec3(0.062, 0.098, 0.022), vec3(0.105, 0.128, 0.036), c);
	vec3 straw = mix(vec3(0.225, 0.178, 0.078), vec3(0.330, 0.262, 0.124), c);
	return mix(green, straw, dry * 0.80);
}
