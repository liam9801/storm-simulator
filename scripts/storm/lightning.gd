extends Node3D
## Turns scheduled discharges into light, channels and thunder.

signal struck(kind: String, distance_m: float, bearing_deg: float)
signal thunder_arrived(distance_m: float, gain: float)

const Met := preload("res://scripts/storm/meteorology.gd")
const BoltBuilder := preload("res://scripts/storm/bolt_builder.gd")
const ThunderSynth := preload("res://scripts/storm/thunder_synth.gd")
const Ground := preload("res://scripts/world/ground.gd")

const THUNDER_RANGE := 16000.0

var state: Node
var sky: Node3D
var listener: Node3D
var audio_enabled := true
var captured_time := -1.0 ## >= 0 freezes flashes at that age, for captures

var _rng := RandomNumberGenerator.new()
var _active: Array[Dictionary] = []
var _pending: Array[Dictionary] = [] ## thunder in flight
var _tasks: Array[Dictionary] = []
var _next_id := 1


func setup(p_state: Node, p_sky: Node3D, p_listener: Node3D) -> void:
	state = p_state
	sky = p_sky
	listener = p_listener
	_rng.randomize()
	state.flash_scheduled.connect(spawn)


func seed_random(v: int) -> void:
	_rng.seed = v


func spawn(kind: String, pos_km: Vector3) -> void:
	var c: Dictionary = state.current
	var base_m := float(c["storm_base"]) * 1000.0
	var ear := listener.global_position
	var flash := {
		"id": _next_id, "kind": kind, "age": 0.0, "center": pos_km, "strokes": [], "mesh": null,
		"life": 1.0, "leader": 0.0, "drift": Vector3.ZERO, "scale": 1.0, "ground": 1.0,
	}
	_next_id += 1
	var channels: Array[BoltBuilder.Channel] = []
	var fade_from := 0.0
	var fade_to := 0.0

	match kind:
		"cg":
			var x := pos_km.x * 1000.0
			var z := pos_km.z * 1000.0
			var ground := Vector3(x, Ground.height(x, z), z)
			var top_h := base_m + 420.0
			var top := ground + Vector3(_rng.randf_range(-0.55, 0.55) * top_h, top_h, _rng.randf_range(-0.55, 0.55) * top_h)
			channels = BoltBuilder.ground_flash(_rng, top, ground)
			fade_from = base_m + 260.0
			fade_to = base_m - 140.0
			flash["center"] = Vector3((top.x + ground.x) * 0.0005, base_m * 0.0011, (top.z + ground.z) * 0.0005)
			flash["leader"] = 0.055
			flash["strokes"] = _strokes(_rng.randi_range(2, 5), 0.055, 0.045, 0.125)
			flash["scale"] = _rng.randf_range(0.75, 1.25)
		"crawler":
			var origin := pos_km * 1000.0
			var heading := (Vector3(ear.x, origin.y, ear.z) - origin)
			heading.y = 0.0
			if heading.length() < 500.0:
				heading = Vector3(_rng.randfn(), 0, _rng.randfn())
			channels = BoltBuilder.crawler(_rng, origin, heading.normalized(), _rng.randf_range(6000.0, 11000.0))
			flash["growth"] = _rng.randf_range(0.5, 0.9)
			flash["strokes"] = _strokes(3, float(flash["growth"]), 0.05, 0.14)
			flash["scale"] = 0.65
			flash["ground"] = 0.5
			flash["drift"] = heading.normalized() * 6.0
		_:
			var n := _rng.randi_range(3, 8)
			flash["strokes"] = _strokes(n, 0.0, 0.03, 0.16)
			flash["scale"] = _rng.randf_range(0.45, 1.2)
			flash["ground"] = 0.45
			flash["drift"] = Vector3(_rng.randfn(), _rng.randfn() * 0.3, _rng.randfn()) * 2.2

	var last: Dictionary = flash["strokes"][-1]
	flash["life"] = float(last["t"]) + 0.55

	if not channels.is_empty():
		var origin := channels[0].points[-1]
		var mi := MeshInstance3D.new()
		mi.mesh = BoltBuilder.build_mesh(channels, fade_from, fade_to, origin)
		mi.position = origin
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.extra_cull_margin = 200.0
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://shaders/lightning.gdshader")
		mat.set_shader_parameter("core_width", 1.15 if kind == "cg" else 3.2)
		mat.set_shader_parameter("energy", 0.0)
		mi.material_override = mat
		add_child(mi)
		flash["mesh"] = mi
	_active.append(flash)

	var near := _nearest_distance(channels, pos_km, ear)
	var to := Vector2(pos_km.x * 1000.0 - ear.x, pos_km.z * 1000.0 - ear.z)
	struck.emit(kind, near, Met.vector_to_bearing(to))
	if audio_enabled and near < THUNDER_RANGE:
		_queue_thunder(kind, channels, pos_km, ear)


func _strokes(count: int, first: float, gap_min: float, gap_max: float) -> Array:
	var out := []
	var t := first
	for i in count:
		out.append({"t": t, "a": 1.0 if i == 0 else _rng.randf_range(0.35, 0.95), "tau": _rng.randf_range(0.020, 0.055)})
		t += _rng.randf_range(gap_min, gap_max)
	return out


func _nearest_distance(channels: Array[BoltBuilder.Channel], pos_km: Vector3, ear: Vector3) -> float:
	if channels.is_empty():
		return (pos_km * 1000.0).distance_to(ear)
	var best := INF
	for p in channels[0].points:
		best = minf(best, p.distance_to(ear))
	return best


# --- light -----------------------------------------------------------------------

func _process(delta: float) -> void:
	if state == null or state.paused:
		return
	step(delta)


func step(delta: float) -> void:
	var extinction: float = sky.haze_sigma * 0.45
	for i in range(_active.size() - 1, -1, -1):
		var f: Dictionary = _active[i]
		f["age"] = captured_time if captured_time >= 0.0 else float(f["age"]) + delta
		var age: float = f["age"]
		if age > float(f["life"]):
			sky.clear_flash(f["id"])
			if f["mesh"]:
				f["mesh"].queue_free()
			_active.remove_at(i)
			continue
		var e := _envelope(f, age)
		var pos: Vector3 = f["center"] + f["drift"] * age
		var body := e * float(f["scale"])
		var glow_e := body
		if f["kind"] == "crawler":
			var g := clampf(age / float(f["growth"]), 0.0, 1.0)
			glow_e = maxf(body, 0.35 * float(f["scale"]) * (0.7 + 0.3 * sin(age * 90.0)) * (1.0 - smoothstep(1.0, 1.5, age / float(f["growth"]))) * (0.3 + g))
		sky.set_flash(f["id"], pos, glow_e, body * float(f["ground"]))
		if f["mesh"]:
			var mat: ShaderMaterial = f["mesh"].material_override
			mat.set_shader_parameter("extinction", extinction)
			mat.set_shader_parameter("energy", e * 42.0 * float(f["scale"]))
			if f["kind"] == "crawler":
				var g := age / float(f["growth"])
				mat.set_shader_parameter("progress", g * 1.15)
				mat.set_shader_parameter("leader", 3.0 * maxf(0.0, 1.0 - maxf(g - 1.0, 0.0) * 1.6))
				mat.set_shader_parameter("front", 16.0 * float(g < 1.1))
			else:
				var lead: float = f["leader"]
				var g := clampf(age / maxf(lead, 0.001), 0.0, 1.0)
				mat.set_shader_parameter("progress", g * 1.18)
				mat.set_shader_parameter("leader", 0.9 * (1.0 - g) + 0.35 * e)
				mat.set_shader_parameter("front", 6.0 * float(age < lead))

	_poll_tasks()
	for i in range(_pending.size() - 1, -1, -1):
		var p: Dictionary = _pending[i]
		if state.clock >= float(p["at"]):
			_pending.remove_at(i)
			_play(p)


func _envelope(f: Dictionary, age: float) -> float:
	var e := 0.0
	for s: Dictionary in f["strokes"]:
		var t := age - float(s["t"])
		if t >= 0.0:
			var rise := minf(t / 0.004, 1.0)
			e += float(s["a"]) * rise * (exp(-t / float(s["tau"])) + 0.10 * exp(-t / 0.16))
	return minf(e, 1.5)


# --- sound -------------------------------------------------------------------------

func _queue_thunder(kind: String, channels: Array[BoltBuilder.Channel], pos_km: Vector3, ear: Vector3) -> void:
	var pts := PackedVector3Array()
	if channels.is_empty():
		# Intra-cloud discharges are mostly horizontal and several km long.
		var a := pos_km * 1000.0
		var dir := Vector3(_rng.randfn(), _rng.randfn() * 0.25, _rng.randfn()).normalized()
		pts = BoltBuilder.fractal_path(_rng, a - dir * 1400.0, a + dir * 1400.0, 7, 0.12)
	else:
		for c in channels:
			if c.trunk or c.width > 0.22:
				pts.append_array(c.points)
	if kind == "cg":
		# Most of a ground flash runs unseen through the cloud. That part is
		# what rolls on after the first crack.
		var top := channels[0].points[0]
		var run := Vector3(_rng.randfn(), _rng.randfn() * 0.15, _rng.randfn()).normalized() * _rng.randf_range(1500.0, 4500.0)
		pts.append_array(BoltBuilder.fractal_path(_rng, top, top + run, 6, 0.12))
	var out := {}
	var speed := Met.speed_of_sound(state.temperature())
	var seed_value := _rng.randi()
	var muffled := kind != "cg"
	var id := WorkerThreadPool.add_task(func() -> void: out["result"] = ThunderSynth.render(pts, ear, speed, seed_value, muffled))
	_tasks.append({"id": id, "out": out, "born": state.clock, "dir": (pos_km * 1000.0 - ear).normalized()})


func _poll_tasks() -> void:
	for i in range(_tasks.size() - 1, -1, -1):
		var t: Dictionary = _tasks[i]
		if WorkerThreadPool.is_task_completed(t["id"]):
			WorkerThreadPool.wait_for_task_completion(t["id"])
			_tasks.remove_at(i)
			var r: Dictionary = t["out"].get("result", {})
			if not r.is_empty():
				r["at"] = float(t["born"]) + float(r["delay"])
				r["dir"] = t["dir"]
				_pending.append(r)


func _play(p: Dictionary) -> void:
	thunder_arrived.emit(p["distance"], p["gain"])
	var pl := AudioStreamPlayer3D.new()
	pl.stream = p["stream"]
	pl.bus = &"Thunder"
	pl.volume_db = linear_to_db(p["gain"])
	pl.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
	pl.panning_strength = 0.7
	add_child(pl)
	pl.global_position = listener.global_position + p["dir"] * 40.0
	pl.finished.connect(pl.queue_free)
	pl.play()


## Seconds until the next thunder in flight reaches the listener, or -1.
func next_thunder_in() -> float:
	var best := -1.0
	for p in _pending:
		var dt := float(p["at"]) - float(state.clock)
		if best < 0.0 or dt < best:
			best = dt
	return best


func _exit_tree() -> void:
	for t in _tasks:
		WorkerThreadPool.wait_for_task_completion(t["id"])
