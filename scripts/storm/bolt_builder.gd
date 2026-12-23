extends RefCounted
## Grows branching lightning channels and turns them into ribbon meshes.
## Points are world metres. Every segment stores how far along the channel it
## sits so the shader can animate the leader and the current wave.


class Channel:
	var points := PackedVector3Array()
	var start_u := 0.0 ## position along the parent flash, 0..1
	var end_u := 1.0
	var width := 1.0
	var glow := 1.0
	var trunk := false


## Fractal path between two points (midpoint displacement).
static func fractal_path(rng: RandomNumberGenerator, a: Vector3, b: Vector3, levels: int, rough: float) -> PackedVector3Array:
	var pts := PackedVector3Array([a, b])
	var amp := a.distance_to(b) * rough
	for l in levels:
		var next := PackedVector3Array()
		next.resize(pts.size() * 2 - 1)
		for i in pts.size() - 1:
			var p := pts[i]
			var q := pts[i + 1]
			var axis := (q - p).normalized()
			var off := Vector3(rng.randfn(), rng.randfn(), rng.randfn()) * amp
			off -= axis * off.dot(axis)
			next[i * 2] = p
			next[i * 2 + 1] = (p + q) * 0.5 + off
		next[-1] = pts[-1]
		pts = next
		amp *= 0.54
	return pts


static func ground_flash(rng: RandomNumberGenerator, top: Vector3, ground: Vector3) -> Array[Channel]:
	var out: Array[Channel] = []
	var trunk := Channel.new()
	trunk.points = fractal_path(rng, top, ground, 7, 0.105)
	trunk.width = 1.0
	trunk.trunk = true
	out.append(trunk)
	var n := trunk.points.size()
	var length := top.distance_to(ground)
	for i in rng.randi_range(7, 14):
		# Branches fork downwards and thin out towards the ground.
		var idx := int(pow(rng.randf(), 1.25) * (n - 12)) + 4
		_branch(rng, out, trunk, idx, length * rng.randf_range(0.12, 0.42), 0.34, 2, Vector3.DOWN)
	return out


static func crawler(rng: RandomNumberGenerator, origin: Vector3, heading: Vector3, reach: float) -> Array[Channel]:
	var out: Array[Channel] = []
	for arm in rng.randi_range(3, 5):
		var dir := heading.rotated(Vector3.UP, rng.randf_range(-1.0, 1.0)).normalized()
		var end := origin + dir * reach * rng.randf_range(0.55, 1.0) + Vector3(0, rng.randf_range(-250.0, 150.0), 0)
		var c := Channel.new()
		c.points = fractal_path(rng, origin, end, 7, 0.10)
		c.width = 0.8
		c.trunk = true
		out.append(c)
		for i in rng.randi_range(8, 14):
			var idx := int(rng.randf() * (c.points.size() - 14)) + 6
			_branch(rng, out, c, idx, reach * rng.randf_range(0.07, 0.26), 0.45, 2, dir * 0.4)
	return out


static func _branch(rng: RandomNumberGenerator, out: Array[Channel], parent: Channel, idx: int, length: float, width: float, depth: int, bias: Vector3) -> void:
	var from := parent.points[idx]
	var along := (parent.points[mini(idx + 6, parent.points.size() - 1)] - from).normalized()
	var spread := Vector3(rng.randfn(), rng.randfn() * 0.35, rng.randfn()).normalized()
	var dir := (along * 0.55 + spread * 0.85 + bias * 0.45).normalized()
	var c := Channel.new()
	c.points = fractal_path(rng, from, from + dir * length, 5 if depth > 1 else 4, 0.12)
	var u := lerpf(parent.start_u, parent.end_u, float(idx) / (parent.points.size() - 1))
	c.start_u = u
	c.end_u = minf(u + 0.35, 1.15)
	c.width = width * rng.randf_range(0.6, 1.1)
	c.glow = parent.glow * rng.randf_range(0.18, 0.42)
	out.append(c)
	if depth > 0:
		for i in rng.randi_range(1, 3):
			var k := int(rng.randf() * (c.points.size() - 6)) + 3
			_branch(rng, out, c, k, length * rng.randf_range(0.25, 0.55), width * 0.6, depth - 1, bias)


## Camera-facing ribbons. NORMAL carries the segment tangent.
static func build_mesh(channels: Array[Channel], fade_from: float, fade_to: float, origin: Vector3) -> ArrayMesh:
	var verts := PackedVector3Array()
	var tangents := PackedVector3Array()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var colors := PackedColorArray()
	var index := PackedInt32Array()
	for c in channels:
		var n := c.points.size()
		var base := verts.size()
		for i in n:
			var p := c.points[i]
			var t := (c.points[mini(i + 1, n - 1)] - c.points[maxi(i - 1, 0)]).normalized()
			var k := float(i) / (n - 1)
			var taper := 1.0 if c.trunk else lerpf(1.0, 0.25, k)
			# Channels dissolve into the cloud they come from.
			var fade := 1.0
			if fade_from > fade_to:
				fade = 1.0 - smoothstep(fade_to, fade_from, p.y)
			for side in 2:
				verts.append(p - origin)
				tangents.append(t)
				uv.append(Vector2(side * 2.0 - 1.0, c.width * taper))
				uv2.append(Vector2(lerpf(c.start_u, c.end_u, k), 1.0 if c.trunk else 0.0))
				colors.append(Color(c.glow * taper * fade, 0, 0, 1))
			if i < n - 1:
				var v := base + i * 2
				index.append_array([v, v + 1, v + 2, v + 1, v + 3, v + 2])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = tangents
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_TEX_UV2] = uv2
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = index
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_FLAG_USE_DYNAMIC_UPDATE)
	return mesh
