extends RefCounted
## Grows eucalypt meshes: surface 0 is bark, surface 1 is foliage cards.

const Kit := preload("res://scripts/world/mesh_kit.gd")

var _rng := RandomNumberGenerator.new()
var _bark: Kit
var _leaf: Kit
var _detail := 1.0
var _tips: Array[Dictionary] = []


static func build(seed_value: int, height: float, detail: float) -> ArrayMesh:
	var t := new()
	t._rng.seed = seed_value
	t._bark = Kit.new()
	t._leaf = Kit.new()
	t._detail = detail
	t._grow(Vector3(0, -0.4, 0), Vector3(t._rng.randf_range(-0.12, 0.12), 1, t._rng.randf_range(-0.12, 0.12)).normalized(), height * 0.46, height * 0.026, 0, 0.0, t._rng.randf())
	t._foliage(height)
	var mesh: ArrayMesh = t._bark.commit()
	return t._leaf.commit(mesh)


func _grow(from: Vector3, dir: Vector3, length: float, radius: float, depth: int, flex: float, phase: float) -> void:
	var segs := 5 if depth == 0 else 3
	if _detail < 0.5:
		segs = 2
	var pts := PackedVector3Array()
	var radii := PackedFloat32Array()
	var cols := PackedColorArray()
	var p := from
	var d := dir
	var end_r := radius * (0.62 if depth < 3 else 0.35)
	for i in segs + 1:
		var t := float(i) / segs
		pts.append(p)
		var flare := 1.0 + (0.55 * exp(-t * 9.0) if depth == 0 else 0.0)
		radii.append(lerpf(radius, end_r, t) * flare)
		cols.append(Color(lerpf(flex, flex + 0.22 * float(depth > 0) + 0.02, t), phase, lerpf(1.0, 0.72, minf(depth * 0.3, 1.0))))
		if i < segs:
			var wander := Vector3(_rng.randfn(), _rng.randfn() * 0.5, _rng.randfn()) * (0.10 if depth == 0 else 0.20)
			# Limbs sag outwards then turn up to the light.
			d = (d + wander + Vector3.UP * (0.10 if depth > 0 else 0.03)).normalized()
			p += d * length / segs
	var sides := 7 if depth == 0 else (5 if depth < 3 else 3)
	if _detail < 0.5:
		sides = 4 if depth == 0 else 3
	if _detail >= 0.5 or depth < 3:
		_bark.tube(pts, radii, sides, cols)

	var max_depth := 4 if _detail >= 0.5 else 3
	if depth >= max_depth - 1:
		_tips.append({"p": p, "d": d, "flex": flex + 0.25, "phase": phase, "r": length})
	if depth >= max_depth:
		return
	var kids := _rng.randi_range(2, 3) + (1 if depth == 0 else 0)
	var twist := _rng.randf() * TAU
	for k in kids:
		var a := twist + TAU * k / kids + _rng.randf_range(-0.4, 0.4)
		var spread := _rng.randf_range(0.42, 0.95) if depth > 0 else _rng.randf_range(0.35, 0.85)
		var side := d.cross(Vector3(0.3, 0.1, 0.9)).normalized().rotated(d, a)
		var nd := (d + side * spread).normalized()
		var at := p if k < 2 else pts[segs - 1]
		_grow(at, nd, length * _rng.randf_range(0.52, 0.74), end_r * _rng.randf_range(0.62, 0.86), depth + 1, flex + 0.16, _rng.randf())


func _foliage(height: float) -> void:
	var center := Vector3.ZERO
	for t in _tips:
		center += t["p"]
	center /= maxi(_tips.size(), 1)
	var fine := _detail >= 0.5
	var card := height * (0.047 if fine else 0.095)
	for t in _tips:
		# Gums carry their leaves in separate clusters with sky between them,
		# and no two clusters are equally full.
		var fullness := _rng.randf_range(0.55, 1.25)
		var per_tip := int((15 if fine else 6) * fullness)
		var spread := height * (0.045 if fine else 0.046) * sqrt(fullness)
		for i in per_tip:
			var off := Vector3(_rng.randfn(), _rng.randfn() * 0.62, _rng.randfn()) * spread
			var c: Vector3 = t["p"] + off
			var out := (c - center) / (height * 0.36)
			# Spherical normals make the canopy shade as soft clumps.
			var normal := (out.normalized() * 0.55 + Vector3(0, 0.45, 0) + off.normalized() * 0.75).normalized()
			var a := _rng.randf() * TAU
			var right := Vector3(cos(a), _rng.randf_range(-0.25, 0.25), sin(a)).normalized()
			var up := (Vector3.UP + Vector3(_rng.randfn(), 0, _rng.randfn()) * 0.28).normalized()
			var s := card * _rng.randf_range(0.75, 1.35)
			# Dark towards the heart of the crown and under each cluster.
			var depth_shade := clampf(0.36 + 0.50 * out.length() + 0.14 * out.y + 0.16 * off.y / spread, 0.26, 1.0)
			_leaf.card(c - up * s * 0.55, right * s, up * s, normal, Color(t["flex"], fposmod(float(t["phase"]) + i * 0.137, 1.0), depth_shade))
