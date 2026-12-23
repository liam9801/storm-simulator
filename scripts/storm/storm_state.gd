extends Node
## The weather simulation. Owns every meteorological quantity, eases between
## scenarios, integrates wind and rotation, and schedules lightning.

signal flash_scheduled(kind: String, position_km: Vector3)
signal scenario_changed(name: String)

const Met := preload("res://scripts/storm/meteorology.gd")
const Presets := preload("res://scripts/storm/storm_presets.gd")

## Keys describing positions are blended as vectors, not as angles.
const POLAR_KEYS: Array[String] = ["storm_bearing", "storm_distance"]
const PASSAGE_OVERRIDES := {
	"supercell": {"storm_bearing": 262.0, "storm_distance": 11.0, "hour": 15.6, "core_bearing": 330.0, "wind_bearing": 262.0},
	"tornado": {"storm_bearing": 258.0, "storm_distance": 3.6, "hour": 16.0, "core_bearing": 330.0, "wind_bearing": 262.0},
	"shelf": {"hour": 16.4},
	"core": {"hour": 16.8, "wind_bearing": 85.0},
	"clearing": {"hour": 17.9},
}

var target: Dictionary = Presets.defaults()
var current: Dictionary = Presets.defaults()
var scenario := "supercell"
var paused := false
var time_scale := 1.0

var clock := 0.0
var passage_active := false
var passage_time := 0.0

# Derived state, refreshed every step.
var storm_center := Vector2.ZERO ## km, world XZ
var rain_center := Vector2.ZERO ## km, world XZ
var storm_rotation := 0.0
var storm_rise := 0.0 ## km climbed by the convective towers
var wind_dir := Vector2.RIGHT ## unit vector the air moves towards
var wind_speed := 0.0 ## m/s, gusts included
var gust_level := 0.0 ## 0..1
var peak_gust := 0.0
var wind_travel := Vector2.ZERO ## metres
var cloud_drift := Vector2.ZERO ## km
var rain_rate := 0.0 ## mm/h now, with squall variability
var fall_velocity := Vector3(0, -8, 0)
var rain_travel := Vector3.ZERO
var wetness := 0.0
var puddles := 0.0
var strikes: Array[float] = [] ## times of recent flashes

var _noise := FastNoiseLite.new()
var _rng := RandomNumberGenerator.new()
var _next_flash := 2.0
var _center_target := Vector2.ZERO
var _blend_rate := 1.2


func _ready() -> void:
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 1.0
	_noise.fractal_octaves = 3
	_rng.randomize()
	apply_scenario(scenario, true)


func seed_random(value: int) -> void:
	_rng.seed = value
	_noise.seed = value


func value(key: String) -> float:
	return current[key]


func set_target(key: String, v: float) -> void:
	target[key] = v
	if key in POLAR_KEYS:
		_center_target = _polar_center(target)


func apply_scenario(name: String, instant := false) -> void:
	scenario = name
	passage_active = false
	target = Presets.resolve(name)
	_center_target = _polar_center(target)
	_blend_rate = 1.2
	if instant:
		current = target.duplicate()
		storm_center = _center_target
		# A rainbow means the rain has only just moved on.
		var soaked: bool = target["rain"] > 0.5 or target["rainbow"] > 0.1
		wetness = 1.0 if soaked else 0.12
		puddles = (1.0 if target["rain"] > 0.5 else 0.6) if soaked else 0.0
		_derive(0.0)
	scenario_changed.emit(name)


func start_passage() -> void:
	apply_scenario("supercell")
	passage_active = true
	passage_time = 0.0
	_update_passage()
	current = target.duplicate()
	storm_center = _center_target
	wetness = 0.0
	puddles = 0.0


func passage_length() -> float:
	return Presets.PASSAGE[-1][0]


func _process(delta: float) -> void:
	if not paused:
		advance(minf(delta, 0.1) * time_scale)


func advance(dt: float) -> void:
	clock += dt
	if passage_active:
		passage_time += dt
		_update_passage()
	var k := 1.0 - exp(-dt * _blend_rate)
	for key: String in current:
		current[key] = lerpf(current[key], target[key], k)
	storm_center = storm_center.lerp(_center_target, k)
	_derive(dt)
	_schedule_lightning(dt)


func _polar_center(d: Dictionary) -> Vector2:
	return Met.bearing_to_vector(d["storm_bearing"]) * float(d["storm_distance"])


func _passage_values(name: String) -> Dictionary:
	var d := Presets.resolve(name)
	d.merge(PASSAGE_OVERRIDES.get(name, {}), true)
	return d


func _update_passage() -> void:
	var frames := Presets.PASSAGE
	var i := 0
	while i < frames.size() - 2 and passage_time > float(frames[i + 1][0]):
		i += 1
	var a: Array = frames[i]
	var b: Array = frames[i + 1]
	var t := smoothstep(float(a[0]), float(b[0]), passage_time)
	var va := _passage_values(a[1])
	var vb := _passage_values(b[1])
	for key: String in va:
		target[key] = lerpf(va[key], vb[key], t)
	_center_target = _polar_center(va).lerp(_polar_center(vb), t)
	var name: String = b[1] if t > 0.5 else a[1]
	if name != scenario:
		scenario = name
		scenario_changed.emit(name)
	if passage_time >= passage_length():
		passage_active = false


func _derive(dt: float) -> void:
	rain_center = storm_center + Met.bearing_to_vector(current["core_bearing"]) * float(current["core_offset"])

	# Mesocyclone rotation: about 25 m/s tangential wind at the updraft edge.
	var omega := 0.025 / maxf(float(current["storm_radius"]), 1.5)
	storm_rise += dt * 0.007 * float(current["storm_power"])
	storm_rotation += dt * omega * (1.0 + 1.5 * float(current["tornado"])) * (1.0 - 0.85 * float(current["shelf"]))

	# Turbulent wind: slow squalls with faster gusts riding on them.
	var g: float = current["gust"]
	var slow := _noise.get_noise_2d(clock * 0.045, 3.1)
	var mid := _noise.get_noise_2d(clock * 0.21, 17.7)
	var fast := _noise.get_noise_2d(clock * 0.9, 41.3)
	var gusting := slow * 0.55 + mid * 0.7 + fast * 0.25
	gust_level = clampf(0.5 + gusting * 1.3, 0.0, 1.0)
	wind_speed = maxf(float(current["wind"]) * (1.0 + g * gusting * 1.15), 0.0)
	peak_gust = maxf(wind_speed, lerpf(peak_gust, wind_speed, 1.0 - exp(-dt * 0.05)))
	var bearing: float = float(current["wind_bearing"]) + g * 24.0 * _noise.get_noise_2d(clock * 0.07, 71.0)
	wind_dir = Met.bearing_to_vector(bearing)
	wind_travel += wind_dir * (wind_speed * 0.8 + 1.5) * dt
	cloud_drift -= Met.bearing_to_vector(current["wind_bearing"]) * dt * (0.006 + 0.0007 * float(current["wind"]))

	# Rain arrives in sheets.
	var sheet := _noise.get_noise_2d(clock * 0.16, 90.0)
	rain_rate = maxf(float(current["rain"]) * (1.0 + 0.45 * sheet), 0.0)
	var drop := Met.median_drop_diameter(rain_rate)
	fall_velocity = Vector3(wind_dir.x * wind_speed * 0.85, -Met.drop_terminal_velocity(drop), wind_dir.y * wind_speed * 0.85)
	rain_travel += fall_velocity * dt

	# Surface water balance: wets in seconds, drains over minutes.
	var wet_in := clampf(rain_rate / 12.0, 0.0, 1.0)
	wetness = clampf(wetness + dt * (wet_in * 0.12 - 0.0025 * (1.0 - wet_in)), 0.0, 1.0)
	puddles = clampf(puddles + dt * (clampf(rain_rate / 60.0, 0.0, 1.0) * 0.05 - 0.0018), 0.0, 1.0)


func _schedule_lightning(dt: float) -> void:
	while strikes.size() > 0 and strikes[0] < clock - 60.0:
		strikes.pop_front()
	var rate: float = float(current["lightning"]) * float(current["storm_power"])
	if rate < 0.2:
		return
	_next_flash -= dt * rate / 60.0
	if _next_flash <= 0.0:
		# Exponential inter-arrival times: a Poisson process.
		_next_flash = -log(maxf(_rng.randf(), 1e-4))
		trigger_flash()


## Fires a discharge now. Leave kind empty to follow the storm's CG ratio.
func trigger_flash(kind := "", at_km := Vector3.INF) -> void:
	if kind.is_empty():
		var roll := _rng.randf()
		if roll < float(current["cg_ratio"]):
			kind = "cg"
		elif roll > 0.86 and float(current["anvil"]) > 10.0:
			kind = "crawler"
		else:
			kind = "ic"
	strikes.append(clock)
	flash_scheduled.emit(kind, at_km if at_km != Vector3.INF else _flash_position(kind))


func _flash_position(kind: String) -> Vector3:
	var a := _rng.randf() * TAU
	var disc := Vector2(cos(a), sin(a)) * sqrt(_rng.randf())
	var radius: float = current["storm_radius"]
	match kind:
		"cg":
			# Most ground flashes land in or beside the precipitation core.
			var p := rain_center + disc * float(current["core_radius"]) * 1.05
			if _rng.randf() < 0.35:
				p = storm_center + disc * minf(radius, 6.0) * 1.3
			var d := p.length()
			if d < 0.35:
				p = p.normalized() * 0.35 if d > 0.01 else Vector2(0.35, 0.0)
			elif d > 13.0:
				p *= 13.0 / d
			return Vector3(p.x, 0.0, p.y)
		"crawler":
			var q := storm_center.lerp(Vector2.ZERO, _rng.randf_range(0.35, 0.95)) + disc * 2.5
			return Vector3(q.x, float(current["storm_top"]) - 3.6, q.y)
		_:
			var q := storm_center + disc * minf(radius, 7.0) * 0.95
			if float(current["shelf"]) > 0.5:
				q = storm_center - storm_center.normalized() * (radius - _rng.randf_range(0.5, 5.0)) + disc * 5.0
			return Vector3(q.x, _rng.randf_range(1.8, 7.5), q.y)


# --- readouts ----------------------------------------------------------------

func flashes_per_minute() -> int:
	return strikes.size()


func visibility_km() -> float:
	var clear := 60.0 / float(current["turbidity"])
	return minf(clear, Met.rain_visibility_km(rain_rate))


func temperature() -> float:
	return float(current["temperature"]) - 0.4 * gust_level


func dew_point() -> float:
	return minf(float(current["dew_point"]), temperature())


func pressure() -> float:
	# Pressure dips under a tornado cyclone, roughly with inverse distance.
	var d := maxf(storm_center.length(), 0.3)
	return float(current["pressure"]) - 9.0 * float(current["tornado"]) / (1.0 + d * d)
