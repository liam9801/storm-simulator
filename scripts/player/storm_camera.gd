extends Node3D
## First-person storm chaser: walks the analytic terrain or flies, with
## hand-held sway, wind buffeting and thunder shake.

const Ground := preload("res://scripts/world/ground.gd")
const EYE := 1.68

@export var walk_speed := 2.4
@export var fly_speed := 38.0
@export var mouse_sensitivity := 0.0021

var camera := Camera3D.new()
var flying := false
var steady := false ## disables sway, used for captures
var yaw := 0.0
var pitch := 0.0
var wind_force := 0.0 ## 0..1 set by main
var move_input := Vector2.ZERO ## touch stick: x right, y back
var move_fast := false

var _velocity := Vector3.ZERO
var _shake := 0.0
var _time := 0.0
var _bob := 0.0
var _noise := FastNoiseLite.new()
var _target_fov := 56.0
var _turn: Tween


func _ready() -> void:
	camera.fov = 56.0
	camera.near = 0.06
	camera.far = 14000.0
	add_child(camera)
	_noise.frequency = 1.0
	position = Vector3(0.0, 0.0, 1.2)
	position.y = Ground.height(position.x, position.z) + EYE


func look_at_bearing(bearing_deg: float, pitch_deg: float) -> void:
	yaw = deg_to_rad(-bearing_deg)
	pitch = deg_to_rad(pitch_deg)


## Swings round to a bearing and pitch (degrees), or cuts straight there.
func turn_to(look: Vector2, instant: bool) -> void:
	if _turn:
		_turn.kill()
	if instant:
		look_at_bearing(look.x, look.y)
		return
	var goal := yaw + wrapf(deg_to_rad(-look.x) - yaw, -PI, PI)
	_turn = create_tween().set_parallel().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_turn.tween_property(self, "yaw", goal, 1.8)
	_turn.tween_property(self, "pitch", deg_to_rad(look.y), 1.8)


func bearing() -> float:
	return fposmod(-rad_to_deg(yaw), 360.0)


## Turns by a drag given as a fraction of the screen height.
func look_by(drag: Vector2) -> void:
	if _turn:
		_turn.kill()
	var gain := deg_to_rad(camera.fov) * 1.7
	yaw -= drag.x * gain
	pitch = clampf(pitch - drag.y * gain, -1.45, 1.5)


func zoom_by(factor: float) -> void:
	_target_fov = clampf(_target_fov * factor, 14.0, 92.0)


func add_shake(amount: float) -> void:
	_shake = minf(_shake + amount, 1.6)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		if _turn:
			_turn.kill()
		var zoom := camera.fov / 56.0
		yaw -= event.relative.x * mouse_sensitivity * zoom
		pitch = clampf(pitch - event.relative.y * mouse_sensitivity * zoom, -1.45, 1.5)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_target_fov = maxf(_target_fov - 5.0, 14.0)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_target_fov = minf(_target_fov + 5.0, 92.0)


func _process(delta: float) -> void:
	_time += delta
	var typing := get_viewport().gui_get_focus_owner() is LineEdit
	var wish := Vector3.ZERO
	if not typing:
		wish.x = float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A))
		wish.z = float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))
		if flying:
			wish.y = float(Input.is_physical_key_pressed(KEY_E)) - float(Input.is_physical_key_pressed(KEY_Q))
	wish += Vector3(move_input.x, 0.0, move_input.y)
	var fast := move_fast or Input.is_physical_key_pressed(KEY_SHIFT)
	var look := Basis.from_euler(Vector3(pitch if flying else 0.0, yaw, 0.0))
	var speed := (fly_speed if flying else walk_speed) * (3.0 if fast else 1.0)
	var goal := look * wish.limit_length(1.0) * speed
	_velocity = _velocity.lerp(goal, 1.0 - exp(-delta * (4.0 if flying else 9.0)))
	position += _velocity * delta

	var floor_y := Ground.height(position.x, position.z) + EYE
	if flying:
		position.y = clampf(position.y, floor_y - 0.9, 900.0)
	else:
		position.y = lerpf(position.y, floor_y, 1.0 - exp(-delta * 14.0))
		_bob += Vector2(_velocity.x, _velocity.z).length() * delta

	rotation = Vector3(pitch, yaw, 0.0)
	camera.fov = lerpf(camera.fov, _target_fov, 1.0 - exp(-delta * 8.0))
	_shake = maxf(_shake - delta * 0.9, 0.0)

	if steady:
		camera.transform = Transform3D.IDENTITY
		return
	# Breathing sway, wind buffeting, then thunder.
	var buffet := wind_force * wind_force
	var sway := Vector3(_noise.get_noise_2d(_time * 0.45, 0.0), _noise.get_noise_2d(_time * 0.38, 9.0), _noise.get_noise_2d(_time * 0.33, 21.0)) * 0.006
	sway += Vector3(_noise.get_noise_2d(_time * 5.0, 33.0), _noise.get_noise_2d(_time * 4.4, 47.0), _noise.get_noise_2d(_time * 3.9, 58.0)) * 0.018 * buffet
	var s2 := _shake * _shake
	sway += Vector3(_noise.get_noise_2d(_time * 21.0, 70.0), _noise.get_noise_2d(_time * 23.0, 80.0), _noise.get_noise_2d(_time * 19.0, 90.0)) * 0.016 * s2
	camera.rotation = sway
	camera.position = Vector3(sin(_bob * 2.3) * 0.012, absf(sin(_bob * 2.3)) * 0.022, 0.0) if not flying else Vector3.ZERO
