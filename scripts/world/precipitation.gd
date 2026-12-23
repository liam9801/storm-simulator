extends Node3D
## Rain, splashes, hail and airborne debris around the viewer. All motion
## happens in the vertex shaders; this node only sizes the instance pools.

const STREAKS := preload("res://shaders/rain_streaks.gdshader")
const HUGE := AABB(Vector3(-1e5, -1e4, -1e5), Vector3(2e5, 2e4, 2e5))

var _pools: Array[Dictionary] = []
var _curtains: Array[MeshInstance3D] = []


func setup(flat: Texture2D, volume: Texture3D) -> void:
	var quad := _quad()
	var near := _pool(quad, 5000, STREAKS, "rain")
	near.set_shader_parameter("box", Vector3(12, 12, 12))
	near.set_shader_parameter("opacity", 0.42)
	near.set_shader_parameter("drop_width", 0.0013)
	var mid := _pool(quad, 26000, STREAKS, "rain")
	mid.set_shader_parameter("box", Vector3(48, 24, 48))
	mid.set_shader_parameter("opacity", 0.34)
	mid.set_shader_parameter("drop_width", 0.0024)
	var splash := _pool(quad, 4200, preload("res://shaders/rain_splash.gdshader"), "rain")
	splash.set_shader_parameter("area", 17.0)

	var stone := SphereMesh.new()
	stone.radius = 1.0
	stone.height = 2.0
	stone.radial_segments = 7
	stone.rings = 4
	_pool(stone, 5200, preload("res://shaders/hail.gdshader"), "hail")
	_pool(quad, 900, preload("res://shaders/debris.gdshader"), "wind")

	for r: float in [30.0, 75.0, 190.0]:
		var cyl := CylinderMesh.new()
		cyl.top_radius = r
		cyl.bottom_radius = r
		cyl.height = r * 1.7
		cyl.radial_segments = 48
		cyl.rings = 1
		cyl.cap_top = false
		cyl.cap_bottom = false
		var node := MeshInstance3D.new()
		node.mesh = cyl
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://shaders/rain_curtain.gdshader")
		mat.set_shader_parameter("flat_noise", flat)
		mat.set_shader_parameter("radius", r)
		mat.set_shader_parameter("opacity", 0.30)
		node.material_override = mat
		node.sorting_offset = -r
		add_child(node)
		_curtains.append(node)

	# Only drawn when the environment has volumetric fog enabled.
	var vol := FogVolume.new()
	vol.shape = RenderingServer.FOG_VOLUME_SHAPE_WORLD
	var fm := ShaderMaterial.new()
	fm.shader = preload("res://shaders/rain_mist.gdshader")
	fm.set_shader_parameter("cloud_noise", volume)
	vol.material = fm
	add_child(vol)


## Fraction of the particles to draw, for the quality setting.
func set_amount(fraction: float) -> void:
	for p in _pools:
		var mm: MultiMesh = p["node"].multimesh
		mm.visible_instance_count = int(mm.instance_count * clampf(fraction, 0.0, 1.0))


func update_view(viewer: Vector3, rain_rate: float, hail: float, wind: float) -> void:
	for p in _pools:
		var node: MultiMeshInstance3D = p["node"]
		match p["kind"]:
			"rain": node.visible = rain_rate > 0.1
			"hail": node.visible = hail > 0.01
			"wind": node.visible = wind > 11.5
	for c in _curtains:
		c.position = viewer
		c.visible = rain_rate > 1.0


func _pool(mesh: Mesh, count: int, shader: Shader, kind: String) -> ShaderMaterial:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = maxi(count, 1)
	for i in mm.instance_count:
		mm.set_instance_transform(i, Transform3D.IDENTITY)
	mm.custom_aabb = HUGE
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.custom_aabb = HUGE
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := ShaderMaterial.new()
	mat.shader = shader
	node.material_override = mat
	add_child(node)
	_pools.append({"node": node, "kind": kind})
	return mat


func _quad() -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-0.5, -0.5, 0), Vector3(0.5, -0.5, 0), Vector3(-0.5, 0.5, 0), Vector3(0.5, 0.5, 0)])
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.BACK, Vector3.BACK, Vector3.BACK, Vector3.BACK])
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 1)])
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 1, 3, 2])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
