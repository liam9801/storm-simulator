extends Node3D
## Everything that gives the storm scale: gum trees, power poles and lines,
## fences, guide posts, and a homestead shed with a working windpump.

const Ground := preload("res://scripts/world/ground.gd")
const Kit := preload("res://scripts/world/mesh_kit.gd")
const GumTree := preload("res://scripts/world/gum_tree.gd")

const TIMBER := Color(0.112, 0.101, 0.091, 1.0)
const STEEL := Color(0.42, 0.43, 0.44, 0.0)
const POLE_Z := -12.5
const POLE_GAP := 58.0
const POLE_H := 10.6

var _flat: Texture2D
var _rotor: Node3D
var _head: Node3D
var _spin := 0.0


func setup(flat: Texture2D, leaves: Texture2D, tree_detail: float) -> void:
	_flat = flat
	_build_power_line()
	_build_fences()
	_build_guide_posts()
	_build_homestead(Vector2(118.0, 46.0))
	_build_trees(leaves, tree_detail)


func update_wind(wind_dir: Vector2, wind_speed: float, delta: float) -> void:
	if _rotor == null:
		return
	# Tip speed ratio near 1 for a multi-blade farm windpump, furled in gales.
	var furl := 1.0 - 0.55 * smoothstep(18.0, 30.0, wind_speed)
	_spin = fposmod(_spin + delta * wind_speed / 1.9 * furl, TAU)
	_rotor.rotation.z = _spin
	var yaw := atan2(-wind_dir.x, -wind_dir.y)
	_head.rotation.y = lerp_angle(_head.rotation.y, yaw + (1.0 - furl) * 0.9, 1.0 - exp(-delta * 0.8))


func _prop_material(corrugation := 0.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/prop.gdshader")
	m.set_shader_parameter("flat_noise", _flat)
	m.set_shader_parameter("corrugation", corrugation)
	return m


func _place(mesh: Mesh, xforms: Array[Transform3D], mat: Material, far := 0.0) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.material_override = mat
	if far > 0.0:
		node.visibility_range_end = far
	add_child(node)
	return node


func _ribbon(kit: Dictionary, a: Vector3, b: Vector3, sag: float, radius: float, segments: int) -> void:
	var base: int = kit["v"].size()
	var tangent := (b - a).normalized()
	for i in segments + 1:
		var t := float(i) / segments
		var p := a.lerp(b, t) - Vector3(0, sag * 4.0 * t * (1.0 - t), 0)
		for s: float in [-1.0, 1.0]:
			kit["v"].append(p)
			kit["n"].append(tangent)
			kit["uv"].append(Vector2(s, t))
			kit["uv2"].append(Vector2(sag, radius))
		if i < segments:
			var k := base + i * 2
			kit["i"].append_array([k, k + 1, k + 2, k + 1, k + 3, k + 2])


func _new_ribbons() -> Dictionary:
	return {"v": PackedVector3Array(), "n": PackedVector3Array(), "uv": PackedVector2Array(), "uv2": PackedVector2Array(), "i": PackedInt32Array()}


func _commit_ribbons(kit: Dictionary) -> void:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = kit["v"]
	arrays[Mesh.ARRAY_NORMAL] = kit["n"]
	arrays[Mesh.ARRAY_TEX_UV] = kit["uv"]
	arrays[Mesh.ARRAY_TEX_UV2] = kit["uv2"]
	arrays[Mesh.ARRAY_INDEX] = kit["i"]
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.extra_cull_margin = 4.0
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/wire.gdshader")
	mat.set_shader_parameter("flat_noise", _flat)
	node.material_override = mat
	add_child(node)


func _build_power_line() -> void:
	var kit := Kit.new()
	kit.tube(PackedVector3Array([Vector3(0, -0.6, 0), Vector3(0, 4, 0), Vector3(0, POLE_H, 0)]),
		PackedFloat32Array([0.19, 0.165, 0.125]), 9, PackedColorArray([TIMBER, TIMBER, TIMBER * 1.15]))
	kit.box(Vector3(0, POLE_H - 0.55, 0.12), Vector3(0.10, 0.13, 2.5), TIMBER * 1.1)
	kit.rod(Vector3(0.02, POLE_H - 1.35, 0.10), Vector3(0.02, POLE_H - 0.6, 0.85), 0.018, STEEL)
	kit.rod(Vector3(0.02, POLE_H - 1.35, 0.10), Vector3(0.02, POLE_H - 0.6, -0.65), 0.018, STEEL)
	var glaze := Color(0.20, 0.085, 0.045, 0.6)
	var offsets: Array[Vector3] = [Vector3(0, POLE_H - 0.28, -1.0), Vector3(0, POLE_H + 0.16, 0.0), Vector3(0, POLE_H - 0.28, 1.2)]
	for o in offsets:
		kit.tube(PackedVector3Array([o + Vector3(0, -0.22, 0), o + Vector3(0, -0.12, 0), o + Vector3(0, -0.04, 0), o]),
			PackedFloat32Array([0.022, 0.062, 0.045, 0.03]), 8, PackedColorArray([STEEL, glaze, glaze, glaze]))
	var mesh := kit.commit()

	var xforms: Array[Transform3D] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var ribbons := _new_ribbons()
	var prev := Transform3D()
	for i in range(-26, 27):
		var x := i * POLE_GAP + 21.0
		var z := Ground.road_z(x) + POLE_Z
		var lean := Basis.from_euler(Vector3(rng.randfn() * 0.012, 0.0, rng.randfn() * 0.012))
		var t := Transform3D(lean, Vector3(x, Ground.height(x, z), z))
		if not xforms.is_empty():
			for o in offsets:
				_ribbon(ribbons, prev * o, t * o, 0.95, 0.007, 14)
		xforms.append(t)
		prev = t
	_place(mesh, xforms, _prop_material())
	_commit_ribbons(ribbons)


func _build_fences() -> void:
	var post := Kit.new()
	post.rod(Vector3(0, -0.4, 0), Vector3(0, 1.22, 0), 0.062, TIMBER * 1.25, 7)
	var picket := Kit.new()
	picket.box(Vector3(0, 0.35, 0), Vector3(0.035, 1.6, 0.03), Color(0.045, 0.050, 0.045, 0.4))
	var posts: Array[Transform3D] = []
	var pickets: Array[Transform3D] = []
	var ribbons := _new_ribbons()
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for side: float in [-1.0, 1.0]:
		var prev := Vector3.INF
		for i in range(-90, 91):
			var x := i * 4.6 + 1.3
			var z := Ground.road_z(x) + side * 17.5
			var p := Vector3(x, Ground.height(x, z), z)
			var lean := Basis.from_euler(Vector3(rng.randfn() * 0.03, rng.randf() * TAU, rng.randfn() * 0.03))
			if i % 4 == 0:
				posts.append(Transform3D(lean, p))
			else:
				pickets.append(Transform3D(lean, p))
			if prev != Vector3.INF:
				for h: float in [0.32, 0.60, 0.86, 1.10]:
					_ribbon(ribbons, prev + Vector3(0, h, 0), p + Vector3(0, h, 0), 0.012, 0.0019, 2)
			prev = p
	_place(post.commit(), posts, _prop_material(), 380.0)
	_place(picket.commit(), pickets, _prop_material(), 260.0)
	_commit_ribbons(ribbons)


func _build_guide_posts() -> void:
	var kit := Kit.new()
	var white := Color(0.72, 0.72, 0.70, 0.95)
	kit.box(Vector3(0, 0.45, 0), Vector3(0.018, 1.1, 0.095), white)
	kit.box(Vector3(-0.012, 0.86, 0), Vector3(0.006, 0.09, 0.06), Color(0.55, 0.03, 0.02, 0.3))
	kit.box(Vector3(0.012, 0.86, 0), Vector3(0.006, 0.09, 0.06), Color(0.80, 0.80, 0.78, 0.3))
	var xf: Array[Transform3D] = []
	for side: float in [-1.0, 1.0]:
		for i in range(-14, 15):
			var x := i * 60.0 + 24.0
			var z := Ground.road_z(x) + side * 5.35
			var b := Basis.from_euler(Vector3(0.0, 0.0 if side > 0.0 else PI, 0.02 * sin(i * 3.7)))
			xf.append(Transform3D(b, Vector3(x, Ground.height(x, z), z)))
	_place(kit.commit(), xf, _prop_material(), 700.0)


func _build_homestead(at: Vector2) -> void:
	var y := Ground.height(at.x, at.y)
	var root := Node3D.new()
	root.position = Vector3(at.x, y, at.y)
	add_child(root)

	# Windpump: lattice tower, geared head, 18-blade rotor and tail vane.
	var tower := Kit.new()
	var top_h := 9.2
	var steel := Color(0.36, 0.37, 0.38, 0.0)
	for q in 4:
		var a := PI * 0.25 + q * PI * 0.5
		var b := a + PI * 0.5
		var foot := Vector3(cos(a), 0, sin(a)) * 1.55
		var head := Vector3(cos(a), 0, sin(a)) * 0.16 + Vector3(0, top_h, 0)
		var foot2 := Vector3(cos(b), 0, sin(b)) * 1.55
		var head2 := Vector3(cos(b), 0, sin(b)) * 0.16 + Vector3(0, top_h, 0)
		tower.rod(foot - Vector3(0, 0.3, 0), head, 0.032, steel, 4)
		for s in 5:
			var t0 := s / 5.0
			var t1 := (s + 1) / 5.0
			tower.rod(foot.lerp(head, t1), foot2.lerp(head2, t1), 0.016, steel, 4)
			tower.rod(foot.lerp(head, t0), foot2.lerp(head2, t1), 0.011, steel, 3)
	tower.rod(Vector3(0, 0, 0), Vector3(0, top_h, 0), 0.02, steel, 4)
	# Tank stand and tank.
	var galv := Color(0.40, 0.42, 0.43, 0.0)
	tower.tube(PackedVector3Array([Vector3(6, -0.2, 2), Vector3(6, 2.5, 2), Vector3(6, 2.52, 2), Vector3(6, 2.95, 2)]),
		PackedFloat32Array([2.3, 2.3, 2.36, 0.05]), 28, PackedColorArray([galv, galv, galv, galv]))
	var tm := MeshInstance3D.new()
	tm.mesh = tower.commit()
	tm.material_override = _prop_material(0.0)
	root.add_child(tm)

	_head = Node3D.new()
	_head.position = Vector3(0, top_h + 0.25, 0)
	root.add_child(_head)
	var tail := Kit.new()
	tail.rod(Vector3(0, 0, 0.3), Vector3(0, 0.05, -2.5), 0.025, steel, 5)
	tail.quad(Vector3(0, 0.62, -3.6), Vector3(0, 0.40, -2.1), Vector3(0, -0.40, -2.1), Vector3(0, -0.62, -3.6), Color(0.46, 0.46, 0.44, 0.1))
	tail.quad(Vector3(0.01, 0.40, -2.1), Vector3(0.01, 0.62, -3.6), Vector3(0.01, -0.62, -3.6), Vector3(0.01, -0.40, -2.1), Color(0.46, 0.46, 0.44, 0.1))
	tail.box(Vector3(0, 0, 0.12), Vector3(0.22, 0.3, 0.4), steel)
	var hm := MeshInstance3D.new()
	hm.mesh = tail.commit()
	hm.material_override = tm.material_override
	_head.add_child(hm)
	_rotor = Node3D.new()
	_rotor.position = Vector3(0, 0, 0.42)
	_head.add_child(_rotor)
	var blades := Kit.new()
	for i in 18:
		var a := TAU * i / 18.0
		var r := Vector3(cos(a), sin(a), 0)
		var t := Vector3(-sin(a), cos(a), 0)
		var w0 := t * 0.09 + Vector3(0, 0, 0.05)
		var w1 := t * 0.21 + Vector3(0, 0, 0.10)
		var c := Color(0.50, 0.51, 0.51, 0.1)
		blades.quad(r * 0.62 - w0, r * 1.85 - w1, r * 1.85 + w1, r * 0.62 + w0, c)
		blades.quad(r * 0.62 + w0, r * 1.85 + w1, r * 1.85 - w1, r * 0.62 - w0, c)
		var b := TAU * (i + 1) / 18.0
		var r2 := Vector3(cos(b), sin(b), 0)
		blades.rod(r * 1.45, r2 * 1.45, 0.010, steel, 3)
		blades.rod(r * 0.75, r2 * 0.75, 0.010, steel, 3)
		if i % 3 == 0:
			blades.rod(Vector3.ZERO, r * 1.8, 0.014, steel, 3)
	var rm := MeshInstance3D.new()
	rm.mesh = blades.commit()
	rm.material_override = tm.material_override
	_rotor.add_child(rm)

	# Corrugated machinery shed.
	var shed := Kit.new()
	var o := Vector3(17, 0, 9)
	var sx := 6.5
	var sz := 4.2
	var eh := 3.6
	var rh := 5.2
	var wall := Color(0.38, 0.39, 0.38, 0.0)
	var roof := Color(0.43, 0.42, 0.40, 0.0)
	var a0 := o + Vector3(-sx, -0.5, -sz)
	var b0 := o + Vector3(sx, -0.5, -sz)
	var c0 := o + Vector3(sx, -0.5, sz)
	var d0 := o + Vector3(-sx, -0.5, sz)
	var up := Vector3(0, eh + 0.5, 0)
	shed.quad(b0, a0, a0 + up, b0 + up, wall)
	shed.quad(d0, c0, c0 + up, d0 + up, wall)
	shed.quad(c0, b0, b0 + up, c0 + up, wall)
	shed.quad(a0, d0, d0 + up, a0 + up, Color(0.02, 0.02, 0.022, 0.8))
	var r0 := o + Vector3(-sx - 0.4, rh, 0)
	var r1 := o + Vector3(sx + 0.4, rh, 0)
	var ov := 0.35
	shed.quad(o + Vector3(sx + 0.4, eh - 0.1, -sz - ov), o + Vector3(-sx - 0.4, eh - 0.1, -sz - ov), r0, r1, roof)
	shed.quad(o + Vector3(-sx - 0.4, eh - 0.1, sz + ov), o + Vector3(sx + 0.4, eh - 0.1, sz + ov), r1, r0, roof)
	shed.quad(o + Vector3(sx, eh, sz), o + Vector3(sx, eh, -sz), o + Vector3(sx, rh, 0), o + Vector3(sx, rh, 0), wall)
	shed.quad(o + Vector3(-sx, eh, -sz), o + Vector3(-sx, eh, sz), o + Vector3(-sx, rh, 0), o + Vector3(-sx, rh, 0), wall)
	var sm := MeshInstance3D.new()
	sm.mesh = shed.commit()
	var mat := _prop_material(60.0)
	sm.material_override = mat
	root.add_child(sm)


func _build_trees(leaves: Texture2D, detail: float) -> void:
	var bark := ShaderMaterial.new()
	bark.shader = preload("res://shaders/bark.gdshader")
	bark.set_shader_parameter("flat_noise", _flat)
	var leaf := ShaderMaterial.new()
	leaf.shader = preload("res://shaders/leaves.gdshader")
	leaf.set_shader_parameter("flat_noise", _flat)
	leaf.set_shader_parameter("leaf_tex", leaves)

	var rng := RandomNumberGenerator.new()
	rng.seed = 2024
	var near_sets: Array = [[], [], [], []]
	var far_sets: Array = [[], [], []]
	# Verge and fence-line trees within a few hundred metres of the start.
	for i in 46:
		var x := rng.randf_range(-520.0, 520.0)
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		var z := Ground.road_z(x) + side * rng.randf_range(21.0, 95.0)
		if Vector2(x, z).distance_to(Vector2(125.0, 50.0)) < 24.0 or absf(x) < 16.0:
			continue
		near_sets[rng.randi() % 4].append(_tree_xform(rng, x, z))
	# Paddock clumps and ridge-line woodland.
	for c in 130:
		var a := rng.randf() * TAU
		var r := lerpf(420.0, 4200.0, pow(rng.randf(), 1.25))
		var center := Vector2(cos(a), sin(a)) * r
		for k in rng.randi_range(2, 11):
			var p := center + Vector2(rng.randfn() * 2.2, rng.randfn()) * rng.randf_range(10.0, 26.0)
			if Ground.road_distance(p.x, p.y) < 24.0:
				continue
			far_sets[rng.randi() % 3].append(_tree_xform(rng, p.x, p.y))

	for i in near_sets.size():
		var mesh := GumTree.build(100 + i * 7, 13.0, detail)
		mesh.surface_set_material(0, bark)
		mesh.surface_set_material(1, leaf)
		_place_trees(mesh, near_sets[i], true)
	for i in far_sets.size():
		var mesh := GumTree.build(300 + i * 5, 13.0, 0.3)
		mesh.surface_set_material(0, bark)
		mesh.surface_set_material(1, leaf)
		_place_trees(mesh, far_sets[i], false)


func _tree_xform(rng: RandomNumberGenerator, x: float, z: float) -> Transform3D:
	var s := rng.randf_range(0.62, 1.28)
	var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(0.9, 1.12), s))
	return Transform3D(b, Vector3(x, Ground.height(x, z), z))


func _place_trees(mesh: Mesh, set_in: Array, shadows: bool) -> void:
	if set_in.is_empty():
		return
	var typed: Array[Transform3D] = []
	typed.assign(set_in)
	var node := _place(mesh, typed, null)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.extra_cull_margin = 5.0
