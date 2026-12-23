extends Node3D
## Terrain surface and grass. The terrain is a single warped grid that follows
## the viewer; grass is instanced in tiles that wrap around them.

const Ground := preload("res://scripts/world/ground.gd")

const EXTENT := 11000.0
const SNAP := 0.4

var _terrain: MeshInstance3D
var _layers: Array[Dictionary] = []


func setup(flat: Texture2D, grid: int, grass_density: float) -> void:
	_terrain = MeshInstance3D.new()
	_terrain.mesh = _build_grid(grid)
	_terrain.custom_aabb = AABB(Vector3(-EXTENT, -60, -EXTENT), Vector3(EXTENT, 100, EXTENT) * 2.0)
	_terrain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/terrain.gdshader")
	mat.set_shader_parameter("flat_noise", flat)
	_terrain.material_override = mat
	add_child(_terrain)

	if grass_density > 0.0:
		#          tile  radius blades segs  height width per m2         fade
		_add_layer(flat, 7.0, 2, 10, 4, 0.40, 0.0042, 40.0 * grass_density, 11.0, 17.0, true)
		_add_layer(flat, 18.0, 2, 8, 2, 0.40, 0.0095, 9.0 * grass_density, 30.0, 44.0, false)
		_add_layer(flat, 48.0, 3, 9, 1, 0.40, 0.026, 1.7 * grass_density, 100.0, 165.0, false)


## Fraction of the grass to draw. Tufts are stored in random order, so any
## prefix of them is evenly spread.
func set_density(fraction: float) -> void:
	for layer in _layers:
		var mm: MultiMesh = layer["nodes"][0].multimesh
		mm.visible_instance_count = int(mm.instance_count * clampf(fraction, 0.0, 1.0))


func update_view(viewer: Vector3) -> void:
	_terrain.position = Vector3(snappedf(viewer.x, SNAP), 0.0, snappedf(viewer.z, SNAP))
	for layer in _layers:
		var tile: float = layer["tile"]
		var center := Vector2i(int(floor(viewer.x / tile)), int(floor(viewer.z / tile)))
		if center == layer["center"]:
			continue
		layer["center"] = center
		var r: int = layer["radius"]
		var i := 0
		for z in range(-r, r + 1):
			for x in range(-r, r + 1):
				var c := center + Vector2i(x, z)
				var node: MultiMeshInstance3D = layer["nodes"][i]
				i += 1
				var pos := Vector3((c.x + 0.5) * tile, 0.0, (c.y + 0.5) * tile)
				pos.y = Ground.height(pos.x, pos.z)
				# Quarter turns hide the repetition of the shared tile.
				var turn := posmod(c.x * 7 + c.y * 13 + c.x * c.y * 5, 4)
				node.transform = Transform3D(Basis(Vector3.UP, turn * PI * 0.5), pos)


func _build_grid(n: int) -> ArrayMesh:
	var verts := PackedVector3Array()
	verts.resize((n + 1) * (n + 1))
	var line := PackedFloat32Array()
	for i in n + 1:
		var u := (float(i) / n) * 2.0 - 1.0
		var near := SNAP * n * 0.5 * u
		line.append(near + signf(u) * pow(absf(u), 4.6) * (EXTENT - absf(near)))
	for z in n + 1:
		for x in n + 1:
			verts[z * (n + 1) + x] = Vector3(line[x], 0.0, line[z])
	var index := PackedInt32Array()
	index.resize(n * n * 6)
	var k := 0
	for z in n:
		for x in n:
			var a := z * (n + 1) + x
			var b := a + n + 1
			index[k] = a
			index[k + 1] = a + 1
			index[k + 2] = b
			index[k + 3] = a + 1
			index[k + 4] = b + 1
			index[k + 5] = b
			k += 6
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_INDEX] = index
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _add_layer(flat: Texture2D, tile: float, radius: int, blades: int, segments: int, height: float, width: float, per_m2: float, fade_a: float, fade_b: float, shadows: bool) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(tile)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _build_tuft(rng, blades, segments, height, width)
	var count := int(per_m2 * tile * tile)
	mm.instance_count = count
	for i in count:
		var pos := Vector3(rng.randf() - 0.5, 0.0, rng.randf() - 0.5) * tile
		var s := rng.randf_range(0.7, 1.3)
		var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(0.8, 1.25), s))
		mm.set_instance_transform(i, Transform3D(b, pos))
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/grass.gdshader")
	mat.set_shader_parameter("flat_noise", flat)
	mat.set_shader_parameter("fade_start", fade_a)
	mat.set_shader_parameter("fade_end", fade_b)
	var nodes: Array[MultiMeshInstance3D] = []
	for i in (radius * 2 + 1) * (radius * 2 + 1):
		var node := MultiMeshInstance3D.new()
		node.multimesh = mm
		node.material_override = mat
		node.custom_aabb = AABB(Vector3(-tile * 0.5 - 1.0, -4.0, -tile * 0.5 - 1.0), Vector3(tile + 2.0, 9.0, tile + 2.0))
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)
		nodes.append(node)
	_layers.append({"tile": tile, "radius": radius, "nodes": nodes, "center": Vector2i(1 << 20, 0)})


## A tuft of tapering blades. COLOR = random triple, UV.y = height fraction.
func _build_tuft(rng: RandomNumberGenerator, blades: int, segments: int, height: float, width: float) -> ArrayMesh:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var uv := PackedVector2Array()
	var col := PackedColorArray()
	var idx := PackedInt32Array()
	var spread := width * 16.0 + 0.05
	for b in blades:
		var a := rng.randf() * TAU
		var root := Vector3(cos(a), 0, sin(a)) * spread * sqrt(rng.randf())
		var face := rng.randf() * TAU
		var side := Vector3(cos(face), 0, sin(face))
		var out := Vector3(-side.z, 0, side.x)
		var h := height * rng.randf_range(0.55, 1.15)
		var tint := Color(rng.randf(), rng.randf(), rng.randf())
		var stalk := tint.g > 0.93
		if stalk:
			h *= 1.35
		var lean := rng.randf_range(0.15, 0.85) * h
		var w := width * rng.randf_range(0.7, 1.3) * (0.55 if stalk else 1.0)
		var base := v.size()
		for s in segments + 1:
			var t := float(s) / segments
			var p := root + out * lean * t * t + Vector3.UP * h * t
			var half := w * (1.0 - pow(t, 1.8))
			if stalk and t > 0.7 and s < segments:
				half = w * 1.5
			if s == segments:
				v.append(p)
				n.append(out)
				uv.append(Vector2(0.5, 1.0))
				col.append(tint)
			else:
				for k in 2:
					v.append(p + side * half * (k * 2.0 - 1.0))
					n.append(out)
					uv.append(Vector2(k, t))
					col.append(tint)
		for s in segments:
			var i := base + s * 2
			if s == segments - 1:
				idx.append_array([i, i + 1, i + 2])
			else:
				idx.append_array([i, i + 1, i + 2, i + 1, i + 3, i + 2])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_NORMAL] = n
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_COLOR] = col
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
