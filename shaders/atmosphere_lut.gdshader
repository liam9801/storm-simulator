shader_type canvas_item;
render_mode unshaded, blend_disabled;

// Clear-sky radiance panorama for the current sun (or moon) position.

#include "include/common.gdshaderinc"
#include "include/atmosphere.gdshaderinc"

uniform vec2 target_size = vec2(256.0, 128.0);
uniform vec3 light_dir = vec3(0.0, 0.2, 1.0);
uniform float light_strength = 20.0;
uniform float turbidity = 2.0;

void fragment() {
	vec3 rd = dome_uv_to_dir(FRAGCOORD.xy / target_size);
	COLOR = vec4(atmosphere(rd, light_dir, turbidity) * light_strength, 1.0);
}
