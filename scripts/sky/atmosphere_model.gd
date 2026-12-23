extends RefCounted
## CPU twin of shaders/include/atmosphere.gdshaderinc. Gives scene lights and
## cloud ambient the same colours as the rendered sky.

const R0 := 6360.0
const R1 := 6460.0
const RAY := Vector3(5.802, 13.558, 33.1) * 1e-3
const MIE := 3.996e-3
const OZONE := Vector3(0.650, 1.881, 0.085) * 1e-3


static func _exit(p: Vector3, d: Vector3) -> float:
	var b := p.dot(d)
	var c := p.length_squared() - R1 * R1
	var disc := b * b - c
	return 0.0 if disc < 0.0 else -b + sqrt(disc)


static func _density(h: float) -> Vector3:
	return Vector3(exp(-h / 8.0), exp(-h / 1.2), maxf(0.0, 1.0 - absf(h - 25.0) / 15.0))


static func _extinct(od: Vector3, turbidity: float) -> Vector3:
	var e := RAY * od.x + Vector3.ONE * (MIE * 1.11 * turbidity * od.y) + OZONE * od.z
	return Vector3(exp(-e.x), exp(-e.y), exp(-e.z))


static func _depth(p: Vector3, d: Vector3, steps: int) -> Vector3:
	var len := _exit(p, d)
	var od := Vector3.ZERO
	var prev := 0.0
	for i in steps:
		var k := float(i + 1) / steps
		var s := len * k * k
		od += _density(maxf((p + d * (prev + s) * 0.5).length() - R0, 0.0)) * (s - prev)
		prev = s
	return od


## Fraction of light surviving the trip from space to an observer at h km.
static func transmittance(light: Vector3, h: float, turbidity: float) -> Vector3:
	var p := Vector3(0.0, R0 + h, 0.0)
	var horizon := smoothstep(-0.05 - 0.018 * sqrt(h), 0.012, light.y)
	return _extinct(_depth(p, light, 10), turbidity) * horizon


## Clear-sky radiance for unit light strength.
static func radiance(dir: Vector3, light: Vector3, turbidity: float) -> Vector3:
	var p0 := Vector3(0.0, R0 + 0.05, 0.0)
	dir.y = maxf(dir.y, 0.0015)
	dir = dir.normalized()
	var len := _exit(p0, dir)
	var mu := dir.dot(light)
	var pr := 3.0 / (16.0 * PI) * (1.0 + mu * mu)
	var g := 0.78
	var pm := (1.0 - g * g) / (4.0 * PI * pow(maxf(1.0 + g * g - 2.0 * g * mu, 1e-4), 1.5))
	var od := Vector3.ZERO
	var out := Vector3.ZERO
	var prev := 0.0
	const N := 12
	for i in N:
		var k := float(i + 1) / N
		var s := len * k * k
		var dt := s - prev
		var p := p0 + dir * (prev + s) * 0.5
		prev = s
		var h := maxf(p.length() - R0, 0.0)
		var den := _density(h) * dt
		od += den * 0.5
		var shadow := smoothstep(-0.10, 0.03, p.normalized().dot(light) + sqrt(2.0 * h / R0))
		var tr := _extinct(od + _depth(p, light, 5), turbidity) * shadow
		var tv := _extinct(od, turbidity)
		od += den * 0.5
		var scat := RAY * den.x
		var mie := MIE * turbidity * den.y
		out += tr * scat * pr + tr * (MIE * turbidity * den.y * pm)
		var iso := Vector3(sqrt(tr.x * tv.x), sqrt(tr.y * tv.y), sqrt(tr.z * tv.z)) * 0.055 + tr * 0.03
		out += iso * shadow * (scat + Vector3.ONE * mie)
	return out
