extends RefCounted
## Small procedural geometry helper that accumulates one surface.

var v := PackedVector3Array()
var n := PackedVector3Array()
var uv := PackedVector2Array()
var col := PackedColorArray()
var idx := PackedInt32Array()


func box(center: Vector3, size: Vector3, color: Color, basis := Basis.IDENTITY) -> void:
	var h := size * 0.5
	for axis in 3:
		for s: float in [-1.0, 1.0]:
			var nn := Vector3.ZERO
			nn[axis] = s
			var a := Vector3.ZERO
			a[(axis + 1) % 3] = 1.0
			var b := nn.cross(a)
			var start := v.size()
			for c: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				v.append(center + basis * ((nn + a * c.x + b * c.y) * h))
				n.append(basis * nn)
				uv.append(c * 0.5 + Vector2(0.5, 0.5))
				col.append(color)
			idx.append_array([start, start + 2, start + 1, start, start + 3, start + 2])


## Tapered tube along a polyline.
func tube(points: PackedVector3Array, radii: PackedFloat32Array, sides: int, colors: PackedColorArray) -> void:
	var start := v.size()
	var up := Vector3.UP if absf((points[1] - points[0]).normalized().y) < 0.95 else Vector3.RIGHT
	var length := 0.0
	for i in points.size():
		var t := (points[mini(i + 1, points.size() - 1)] - points[maxi(i - 1, 0)]).normalized()
		var side := t.cross(up).normalized()
		var fwd := side.cross(t).normalized()
		up = fwd
		if i > 0:
			length += points[i].distance_to(points[i - 1])
		for k in sides + 1:
			var a := TAU * k / sides
			var d := side * cos(a) + fwd * sin(a)
			v.append(points[i] + d * radii[i])
			n.append(d)
			uv.append(Vector2(float(k) / sides, length))
			col.append(colors[i])
	for i in points.size() - 1:
		for k in sides:
			var a := start + i * (sides + 1) + k
			var b := a + sides + 1
			idx.append_array([a, a + 1, b, a + 1, b + 1, b])


func rod(a: Vector3, b: Vector3, radius: float, color: Color, sides := 6) -> void:
	tube(PackedVector3Array([a, b]), PackedFloat32Array([radius, radius]), sides, PackedColorArray([color, color]))


func card(center: Vector3, right: Vector3, up: Vector3, normal: Vector3, color: Color) -> void:
	var s := v.size()
	for c: Vector2 in [Vector2(-1, 1), Vector2(1, 1), Vector2(1, -1), Vector2(-1, -1)]:
		v.append(center + right * c.x + up * c.y)
		n.append(normal)
		uv.append(Vector2(c.x * 0.5 + 0.5, 0.5 - c.y * 0.5))
		col.append(color)
	idx.append_array([s, s + 1, s + 2, s, s + 2, s + 3])


func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color) -> void:
	var nn := (b - a).cross(d - a).normalized()
	var s := v.size()
	for p: Vector3 in [a, b, c, d]:
		v.append(p)
		n.append(nn)
		col.append(color)
	uv.append_array(PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]))
	idx.append_array([s, s + 2, s + 1, s, s + 3, s + 2])


func commit(mesh: ArrayMesh = null) -> ArrayMesh:
	if mesh == null:
		mesh = ArrayMesh.new()
	if v.is_empty():
		return mesh
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_NORMAL] = n
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_COLOR] = col
	arrays[Mesh.ARRAY_INDEX] = idx
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
