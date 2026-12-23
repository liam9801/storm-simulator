extends MeshInstance3D
## Places the ray-marched vortex under the wall cloud and spins it.

const Ground := preload("res://scripts/world/ground.gd")

var _mat: ShaderMaterial
var _spin := 0.0


func setup(volume: Texture3D, steps: int) -> void:
	var box := BoxMesh.new()
	box.size = Vector3(1500, 1500, 1500)
	mesh = box
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sorting_offset = -2000.0
	_mat = ShaderMaterial.new()
	_mat.shader = preload("res://shaders/tornado.gdshader")
	_mat.set_shader_parameter("cloud_noise", volume)
	_mat.set_shader_parameter("steps", steps)
	material_override = _mat


func update_vortex(state: Node, delta: float) -> void:
	var s: float = state.value("tornado")
	visible = s > 0.02
	if not visible:
		return
	# Tangential wind over core radius gives the angular speed.
	_spin = fposmod(_spin + delta * lerpf(1.5, 0.75, s), TAU)
	var p: Vector2 = state.storm_center * 1000.0
	var y := Ground.height(p.x, p.y)
	position = Vector3(p.x, y + 600.0, p.y)
	var c: Dictionary = state.current
	# Overlap the wall cloud a little so the join is hidden inside it.
	var top: float = (float(c["storm_base"]) - 0.52 * float(c["wall"])) * 1000.0 + 130.0 - y
	_mat.set_shader_parameter("base_pos", Vector3(p.x, y, p.y))
	_mat.set_shader_parameter("top", maxf(top, 200.0))
	_mat.set_shader_parameter("strength", s)
	_mat.set_shader_parameter("spin", _spin)
	_mat.set_shader_parameter("lean", -state.wind_dir * 0.16)
