extends RefCounted
## CPU twin of shaders/include/terrain_height.gdshaderinc; change both together.
## The landscape is an analytic function, so walking, prop placement and the GPU
## mesh agree without any collision data.

const ROAD_HALF := 3.6


static func road_z(x: float) -> float:
	return 26.0 * sin(x * 0.0011) + 7.0 * sin(x * 0.0031 + 0.6) - 3.95


static func raw(x: float, z: float) -> float:
	var h := 5.5 * sin(x * 0.0021 + 1.3 * sin(z * 0.0013 + 0.7) + 0.4)
	h += 4.2 * sin(z * 0.0027 + 1.1 * sin(x * 0.0017) + 2.1)
	h += 1.5 * sin(x * 0.0071 + z * 0.0049 + 1.7 + 0.8 * sin(z * 0.0061))
	h += 0.55 * sin(-x * 0.0123 + z * 0.0151 + 0.3)
	h += 0.16 * sin(x * 0.041 + z * 0.027 + 1.9)
	h += 0.10 * sin(-x * 0.037 + z * 0.069 + 4.4)
	var r := sqrt(x * x + z * z)
	h += smoothstep(2600.0, 8200.0, r) * (46.0 + 34.0 * sin(atan2(z, x) * 7.0 + 1.0) + 17.0 * sin(atan2(z, x) * 19.0))
	return h


static func height(x: float, z: float) -> float:
	var rz := road_z(x)
	var d := absf(z - rz)
	var road := raw(x, rz) + 0.30
	var h := lerpf(road, raw(x, z), smoothstep(6.0, 22.0, d))
	var t := (d - 8.2) / 1.9
	h -= 0.62 * exp(-t * t)
	h += 0.07 * (1.0 - smoothstep(0.0, ROAD_HALF, d))
	return h


static func road_distance(x: float, z: float) -> float:
	return absf(z - road_z(x))
