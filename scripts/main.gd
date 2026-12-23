extends Node3D
## Boots the simulator and wires the systems together each frame.

const NoiseBaker := preload("res://scripts/sky/noise_baker.gd")
const Met := preload("res://scripts/storm/meteorology.gd")
const Presets := preload("res://scripts/storm/storm_presets.gd")
const Ambience := preload("res://scripts/audio/ambience.gd")
const Hud := preload("res://scripts/ui/hud.gd")
const TouchControls := preload("res://scripts/ui/touch_controls.gd")

const SETTINGS := "user://settings.cfg"

## Cloud panorama size and march length dominate the cost. `pixels` caps the
## 3D resolution in megapixels; anything above it is upscaled, because tablet
## screens pack in twice the pixels of a desktop monitor.
const QUALITY: Array[Dictionary] = [
	{"clouds": Vector2i(1536, 480), "steps": 140, "pixels": 1.0, "grass": 0.35, "drops": 0.45, "mist": false, "msaa": Viewport.MSAA_DISABLED},
	{"clouds": Vector2i(2048, 640), "steps": 170, "pixels": 1.7, "grass": 0.60, "drops": 0.70, "mist": false, "msaa": Viewport.MSAA_2X},
	{"clouds": Vector2i(3072, 960), "steps": 210, "pixels": 3.0, "grass": 1.0, "drops": 1.0, "mist": true, "msaa": Viewport.MSAA_2X},
	{"clouds": Vector2i(4096, 1280), "steps": 260, "pixels": 9.0, "grass": 1.0, "drops": 1.0, "mist": true, "msaa": Viewport.MSAA_4X},
]

@onready var state: Node = $StormState
@onready var sky: Node3D = $SkySystem
@onready var chaser: Node3D = $Chaser
@onready var landscape: Node3D = $Landscape
@onready var roadside: Node3D = $Roadside
@onready var precipitation: Node3D = $Precipitation
@onready var tornado: MeshInstance3D = $Tornado
@onready var lightning: Node3D = $Lightning

var hud: CanvasLayer
var ambience: Node

var _ready_to_run := false
var _level := 0
var _auto_quality := false
var _slow_time := 0.0
var _args := {}
var _touch := false
var _settings := ConfigFile.new()
var _lens := ColorRect.new()
var _lens_wet := 0.0
var _lens_on := true
var _curtain := ColorRect.new()
var _curtain_text := Label.new()
var _fade: Tween
var _cut_id := 0


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		_args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	var capturing := _args.has("capture")
	_settings.load(SETTINGS)
	_touch = TouchControls.is_touch_device() or _args.has("touch")
	get_window().size_changed.connect(_fit_window)
	_fit_window()
	if TouchControls.is_touch_device():
		Engine.max_fps = 60 # weather needs no more, and tablets run cooler
	lightning.thunder_arrived.connect(_on_thunder)
	var level := clampi(int(_args.get("quality", _settings.get_value("video", "quality", _default_quality()))), 0, QUALITY.size() - 1)

	_build_overlays()
	state.paused = true
	var baker := NoiseBaker.new()
	add_child(baker)
	await baker.bake()

	var q: Dictionary = QUALITY[level]
	var clouds: Vector2i = q["clouds"]
	if _args.has("cw"):
		clouds = Vector2i(int(_args["cw"]), int(_args.get("ch", "640")))
	sky.setup(baker.volume, clouds, q["steps"], not _args.has("fast"))
	landscape.setup(baker.flat, int(_args.get("grid", "360")), float(_args.get("grass", "1.0")))
	roadside.setup(baker.flat, baker.leaves, 1.0)
	precipitation.setup(baker.flat, baker.volume)
	tornado.setup(baker.volume, 64)
	lightning.setup(state, sky, chaser.camera)
	if _args.has("fast"):
		sky.environment.volumetric_fog_enabled = _args.has("mist")
	else:
		_apply_quality(level, false)
	baker.queue_free()

	if not capturing or _args.has("ui"):
		_build_interface(level)
	_ready_to_run = true
	if capturing:
		_capture()
		return
	if DisplayServer.get_name() != "headless" or _args.has("audio"):
		ambience = Ambience.new()
		add_child(ambience)
		ambience.setup()
		ambience.set_master(float(_settings.get_value("audio", "volume", 0.9)))
	else:
		lightning.audio_enabled = false
	state.paused = false
	_auto_quality = not _args.has("quality") and not _settings.has_section_key("video", "quality")
	select_scenario(String(_args.get("scenario", "supercell")))


## A starting point from the graphics chip. _watch_frame_rate() corrects it.
func _default_quality() -> int:
	if TouchControls.is_touch_device():
		return tablet_quality(RenderingServer.get_video_adapter_name())
	var discrete := RenderingServer.get_video_adapter_type() == RenderingDevice.DEVICE_TYPE_DISCRETE_GPU
	return 2 if discrete else 1


## "Apple M4 GPU" is laptop class; "Apple A14 GPU" and most Android chips are not.
static func tablet_quality(adapter: String) -> int:
	var at := adapter.find("Apple M")
	if at < 0:
		return 0
	return 2 if adapter.substr(at + 7).to_int() >= 3 else 1


func _build_overlays() -> void:
	var lens_layer := CanvasLayer.new()
	lens_layer.layer = 1
	add_child(lens_layer)
	_lens.set_anchors_preset(Control.PRESET_FULL_RECT)
	_lens.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/lens.gdshader")
	_lens.material = mat
	lens_layer.add_child(_lens)

	# Black while the noise volumes and shaders are prepared.
	var top := CanvasLayer.new()
	top.layer = 50
	add_child(top)
	_curtain.color = Color(0.02, 0.025, 0.03)
	_curtain.set_anchors_preset(Control.PRESET_FULL_RECT)
	_curtain.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(_curtain)
	_curtain_text.text = "Preparing the storm"
	_curtain_text.add_theme_font_size_override("font_size", 22)
	_curtain_text.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_curtain_text.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_curtain.add_child(_curtain_text)
	if _args.has("capture"):
		_curtain.visible = false


func _build_interface(level: int) -> void:
	hud = Hud.new()
	hud.layer = 10
	hud.touch_mode = _touch
	add_child(hud)
	hud.setup(state, chaser, lightning, level, float(_settings.get_value("audio", "volume", 0.9)))
	hud.scenario_requested.connect(select_scenario)
	hud.passage_requested.connect(toggle_passage)
	hud.strike_requested.connect(strike)
	hud.quality_chosen.connect(_on_quality_chosen)
	hud.volume_changed.connect(_set_volume)
	hud.lens_toggled.connect(func(on: bool) -> void: _lens_on = on)
	hud.touch_action.connect(_on_touch_action)


func _on_touch_action(id: String) -> void:
	match id:
		"strike":
			strike()
		"panel":
			hud.toggle_panel()
		"fly":
			chaser.flying = not chaser.flying
		"pause":
			state.paused = not state.paused
		"hide":
			hud.toggle_hidden()
		"tap":
			if hud.is_hidden():
				hud.toggle_hidden()


## A laptop with a touchscreen gets the touch layout the first time it is used.
func _switch_to_touch() -> void:
	_touch = true
	_fit_window()
	hud.queue_free()
	_build_interface(_level)


## On touch devices one interface unit is close to one point, so buttons keep
## a comfortable size on every screen.
func _fit_window() -> void:
	var w := get_window()
	var factor := 1.0
	if _touch:
		var base := minf(w.size.x / 1600.0, w.size.y / 900.0)
		factor = clampf(0.97 * DisplayServer.screen_get_scale() / maxf(base, 0.1), 1.15, 1.7)
		if _args.has("touch"):
			factor = 1.3
	if not is_equal_approx(w.content_scale_factor, factor):
		w.content_scale_factor = factor
	if _ready_to_run and not _args.has("fast"):
		_fit_resolution()


func _on_quality_chosen(level: int) -> void:
	_auto_quality = false
	_settings.set_value("video", "quality", level)
	_settings.save(SETTINGS)
	_apply_quality(level, true)


## Until a quality is chosen by hand, step down when the frame rate is poor.
func _watch_frame_rate(delta: float) -> void:
	if not _auto_quality or _level == 0:
		return
	_slow_time = _slow_time + delta if Engine.get_frames_per_second() < (48.0 if _touch else 40.0) else 0.0
	if _slow_time > 5.0:
		_slow_time = 0.0
		_apply_quality(_level - 1, true)
		hud.show_quality(_level)


func _apply_quality(level: int, resize_clouds: bool) -> void:
	_level = level
	var q: Dictionary = QUALITY[level]
	if resize_clouds:
		sky.set_cloud_quality(q["clouds"], q["steps"])
	sky.environment.volumetric_fog_enabled = q["mist"] and RenderingServer.get_current_rendering_method() == "forward_plus"
	landscape.set_density(q["grass"])
	precipitation.set_amount(q["drops"])
	get_viewport().msaa_3d = q["msaa"]
	_fit_resolution()


## Share of the screen's resolution that keeps the 3D view within a budget in
## megapixels. Tablets have far more pixels than their GPUs can march clouds for.
static func render_scale(screen: Vector2i, megapixels: float) -> float:
	return clampf(sqrt(megapixels * 1e6 / maxf(float(screen.x) * screen.y, 1.0)), 0.4, 1.0)


func _fit_resolution() -> void:
	var vp := get_viewport()
	# The window's own size: the viewport texture reports interface units.
	vp.scaling_3d_scale = render_scale(get_window().size, float(QUALITY[_level]["pixels"]))
	# Pick a sharpening upscaler where one exists; the Mobile renderer has
	# none of its own outside Apple hardware.
	var device := RenderingServer.get_rendering_device()
	if device and device.has_feature(RenderingDevice.SUPPORTS_METALFX_SPATIAL):
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_METALFX_SPATIAL
	elif RenderingServer.get_current_rendering_method() == "forward_plus":
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR


func _set_volume(v: float) -> void:
	if ambience:
		ambience.set_master(v)
	_settings.set_value("audio", "volume", v)
	_settings.save(SETTINGS)


# --- actions ---------------------------------------------------------------------

## Cuts to a scenario and points the camera at the interesting part of it.
func select_scenario(scenario: String) -> void:
	_cut(func() -> void:
		state.apply_scenario(scenario, true)
		chaser.turn_to(Presets.PRESETS[scenario]["look"], true))


func toggle_passage() -> void:
	if state.passage_active:
		state.apply_scenario(state.scenario)
	else:
		_cut(func() -> void:
			state.start_passage()
			chaser.turn_to(Vector2(262.0, 12.0), true))


## Dips to black around a sudden change of weather, which gives the interleaved
## cloud panorama time for one complete pass before it is seen again.
func _cut(change: Callable) -> void:
	_cut_id += 1
	var id := _cut_id
	if _fade:
		_fade.kill()
	_curtain.visible = true
	_fade = create_tween()
	_fade.tween_property(_curtain, "modulate:a", 1.0, 0.35 * (1.0 - _curtain.modulate.a) + 0.01)
	await _fade.finished
	if id != _cut_id:
		return
	change.call()
	for i in 18:
		await get_tree().process_frame
	if id != _cut_id:
		return
	_curtain_text.visible = false
	_fade = create_tween()
	_fade.tween_property(_curtain, "modulate:a", 0.0, 0.8)
	_fade.tween_callback(_curtain.hide)


## A ground flash in the middle distance, ahead of the camera.
func strike() -> void:
	var bearing: float = chaser.bearing() + randf_range(-20.0, 20.0)
	var at := Met.bearing_to_vector(bearing) * randf_range(0.7, 3.2)
	at += Vector2(chaser.position.x, chaser.position.z) * 0.001
	state.trigger_flash("cg", Vector3(at.x, 0.0, at.y))


func _on_thunder(_distance: float, gain: float) -> void:
	var hit := clampf((gain - 0.6) * 0.9, 0.0, 1.2)
	chaser.add_shake(hit)
	if ambience:
		ambience.duck(clampf(gain * 0.6, 0.0, 1.0))


func _unhandled_input(event: InputEvent) -> void:
	if not _ready_to_run or hud == null:
		return
	if event is InputEventScreenTouch and not _touch:
		_switch_to_touch()
		return
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		return # a finger, already handled as touch
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		return
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	var key: int = event.physical_keycode
	if key >= KEY_1 and key < KEY_1 + Presets.ORDER.size():
		select_scenario(Presets.ORDER[key - KEY_1])
		return
	match key:
		KEY_ESCAPE:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		KEY_TAB:
			hud.toggle_panel()
			if hud.panel_open():
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		KEY_H:
			hud.toggle_hidden()
		KEY_F:
			chaser.flying = not chaser.flying
		KEY_P:
			toggle_passage()
		KEY_SPACE:
			strike()
		KEY_K:
			state.paused = not state.paused
		KEY_F11:
			var full := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if full else DisplayServer.WINDOW_MODE_FULLSCREEN)
		KEY_F12:
			var path := "user://storm_%d.png" % Time.get_unix_time_from_system()
			get_viewport().get_texture().get_image().save_png(path)
			print("Saved ", ProjectSettings.globalize_path(path))
		_:
			return
	get_viewport().set_input_as_handled()


# --- frame -------------------------------------------------------------------------

func _process(delta: float) -> void:
	if not _ready_to_run:
		return
	var dt := 0.0 if state.paused else delta
	var eye: Vector3 = chaser.camera.global_position
	_publish_globals(eye)
	sky.update_sky(state, eye)
	landscape.update_view(eye)
	roadside.update_wind(state.wind_dir, state.wind_speed, dt)
	precipitation.update_view(eye, state.rain_rate, state.value("hail"), state.wind_speed)
	tornado.update_vortex(state, dt)
	chaser.wind_force = clampf((state.wind_speed - 9.0) / 28.0, 0.0, 1.0)
	_update_lens(dt)
	_watch_frame_rate(delta)
	if ambience:
		ambience.update_mix(state, delta)


func _update_lens(delta: float) -> void:
	# Drops land when the camera faces into the rain and dry off slowly.
	var forward: Vector3 = -chaser.camera.global_basis.z
	var into := 0.5 - 0.5 * Vector2(forward.x, forward.z).dot(state.wind_dir) * clampf(state.wind_speed / 14.0, 0.0, 1.0)
	var goal := clampf(state.rain_rate / 80.0, 0.0, 1.0) * lerpf(0.30, 1.0, into) if _lens_on else 0.0
	_lens_wet = lerpf(_lens_wet, goal, 1.0 - exp(-delta * (0.9 if goal > _lens_wet else 0.12)))
	if not _lens_on:
		_lens_wet = 0.0
	var mat: ShaderMaterial = _lens.material
	mat.set_shader_parameter("wetness", _lens_wet)
	mat.set_shader_parameter("time", fposmod(state.clock, 3600.0))
	mat.set_shader_parameter("darkness", sky.darkness)


func _publish_globals(eye: Vector3) -> void:
	var rs := RenderingServer
	rs.global_shader_parameter_set("storm_time", fposmod(state.clock, 3600.0))
	rs.global_shader_parameter_set("storm_wind", Vector4(state.wind_dir.x, state.wind_dir.y, state.wind_speed, state.value("gust")))
	rs.global_shader_parameter_set("storm_wind_travel", Vector4(state.wind_travel.x, state.wind_travel.y, 0, 0))
	rs.global_shader_parameter_set("storm_wet", Vector4(state.wetness, clampf(state.rain_rate / 110.0, 0.0, 1.0), state.puddles, state.value("hail")))
	# Wrapped at 8 box lengths, which every rain layer divides evenly.
	var r: Vector3 = state.rain_travel
	rs.global_shader_parameter_set("storm_rain_travel", Vector4(fposmod(r.x, 384.0), fposmod(r.y, 192.0), fposmod(r.z, 384.0), fposmod(-r.y, 4096.0)))
	rs.global_shader_parameter_set("storm_rain_velocity", Vector4(state.fall_velocity.x, state.fall_velocity.y, state.fall_velocity.z, 0))
	rs.global_shader_parameter_set("storm_viewer", Vector4(eye.x, eye.y, eye.z, 0))


# --- stills ------------------------------------------------------------------------

## Renders scenarios to PNG and quits:
##   godot --path . -- --capture=supercell,night --out=C:/captures --set=hour:18.2
func _capture() -> void:
	chaser.steady = true
	lightning.audio_enabled = false
	state.flash_scheduled.disconnect(lightning.spawn)
	for item: String in String(_args["capture"]).split(","):
		state.apply_scenario(item, true)
		for kv: String in String(_args.get("set", "")).split(",", false):
			state.set_target(kv.get_slice(":", 0), kv.get_slice(":", 1).to_float())
		state.advance(30.0)
		_lens_wet = clampf(state.rain_rate / 80.0, 0.0, 1.0)
		var look: Vector2 = Presets.PRESETS[item]["look"]
		if _args.has("look"):
			var l := String(_args["look"])
			look = Vector2(l.get_slice(":", 0).to_float(), l.get_slice(":", 1).to_float())
		chaser.turn_to(look, true)
		sky.refresh_all()
		if _args.has("flash"):
			_freeze_flash(String(_args["flash"]))
		for i in int(_args.get("frames", "3")):
			await RenderingServer.frame_post_draw
		var out: String = _args.get("out", "user://")
		var file := item + String(_args.get("tag", "")) + ".png"
		get_viewport().get_texture().get_image().save_png(out.path_join(file))
		print("captured ", item)
	get_tree().quit()


## --flash=kind:bearing:distance_km:age_s holds one discharge for a still.
func _freeze_flash(spec: String) -> void:
	var f := spec.split(":")
	var at := Met.bearing_to_vector(f[1].to_float()) * f[2].to_float()
	lightning.seed_random(int(_args.get("seed", "4")))
	lightning.captured_time = f[3].to_float()
	lightning.spawn(f[0], Vector3(at.x, 0.0 if f[0] == "cg" else 5.0, at.y))
	lightning.step(0.0)
