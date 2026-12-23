extends Node
## Mixes the synthesised beds from the live weather state.

const Bank := preload("res://scripts/audio/sound_bank.gd")

var _players := {}
var _wind_filter: AudioEffectBandPassFilter
var _howl_filter: AudioEffectBandPassFilter
var _roar_filter: AudioEffectLowPassFilter
var _task := -1
var _built := {}
var _master := 1.0
var _noise := FastNoiseLite.new()
var _duck := 0.0


func setup() -> void:
	_noise.frequency = 1.0
	_add_bus(&"Thunder")
	var tv := AudioServer.get_bus_index(&"Thunder")
	var rev := AudioEffectReverb.new()
	rev.room_size = 0.95
	rev.damping = 0.75
	rev.wet = 0.22
	rev.dry = 0.9
	rev.predelay_msec = 140.0
	AudioServer.add_bus_effect(tv, rev)
	_add_bus(&"Rain")
	_add_bus(&"Wind")
	_wind_filter = AudioEffectBandPassFilter.new()
	_wind_filter.cutoff_hz = 220.0
	_wind_filter.resonance = 0.25
	AudioServer.add_bus_effect(AudioServer.get_bus_index(&"Wind"), _wind_filter)
	_add_bus(&"Howl")
	_howl_filter = AudioEffectBandPassFilter.new()
	_howl_filter.cutoff_hz = 480.0
	_howl_filter.resonance = 0.93
	AudioServer.add_bus_effect(AudioServer.get_bus_index(&"Howl"), _howl_filter)
	_add_bus(&"Roar")
	_roar_filter = AudioEffectLowPassFilter.new()
	_roar_filter.cutoff_hz = 130.0
	_roar_filter.resonance = 0.4
	AudioServer.add_bus_effect(AudioServer.get_bus_index(&"Roar"), _roar_filter)
	var limiter := AudioEffectHardLimiter.new()
	limiter.ceiling_db = -0.8
	AudioServer.add_bus_effect(0, limiter)
	_task = WorkerThreadPool.add_task(_build)


func _add_bus(bus_name: StringName) -> void:
	if AudioServer.get_bus_index(bus_name) >= 0:
		return
	AudioServer.add_bus()
	AudioServer.set_bus_name(AudioServer.bus_count - 1, bus_name)
	AudioServer.set_bus_send(AudioServer.bus_count - 1, &"Master")


func _build() -> void:
	_built = {
		"rain_hiss": Bank.noise_bed(5.0, 900.0, 7800.0, 1),
		"rain_body": Bank.noise_bed(6.1, 90.0, 1500.0, 2),
		"rain_drops": Bank.impacts(5.3, 340.0, 900.0, 5200.0, 3.2, 3),
		"hail": Bank.impacts(4.7, 120.0, 700.0, 3400.0, 5.5, 4),
		"wind": Bank.noise_bed(7.3, 30.0, 1900.0, 5),
		"howl": Bank.noise_bed(6.7, 60.0, 2600.0, 6),
		"grass": Bank.noise_bed(5.9, 1900.0, 6200.0, 7),
		"roar": Bank.noise_bed(8.3, 18.0, 260.0, 8, 2),
	}


func set_master(v: float) -> void:
	_master = v
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(v, 0.0001)))


## Close thunder momentarily masks everything else.
func duck(amount: float) -> void:
	_duck = maxf(_duck, amount)


func update_mix(state: Node, delta: float) -> void:
	if _players.is_empty():
		if _task < 0 or not WorkerThreadPool.is_task_completed(_task):
			return
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		var buses := {"rain_hiss": &"Rain", "rain_body": &"Rain", "rain_drops": &"Rain", "hail": &"Rain", "grass": &"Rain", "wind": &"Wind", "howl": &"Howl", "roar": &"Roar"}
		for key: String in _built:
			var p := AudioStreamPlayer.new()
			p.stream = _built[key]
			p.bus = buses[key]
			p.volume_db = -80.0
			add_child(p)
			p.play()
			_players[key] = p

	_duck = maxf(_duck - delta * 0.7, 0.0)
	var t: float = state.clock
	var r := clampf(state.rain_rate / 120.0, 0.0, 1.3)
	var u: float = state.wind_speed
	var g: float = state.gust_level
	var gale := clampf(u / 32.0, 0.0, 1.4)
	var under := 1.0 - _duck * 0.45

	_level("rain_drops", smoothstep(0.0, 0.10, r) * (0.42 - 0.22 * clampf(r, 0.0, 1.0)) * under, delta)
	_level("rain_hiss", pow(r, 0.75) * 0.34 * (0.8 + 0.4 * g) * under, delta)
	_level("rain_body", pow(r, 1.2) * 0.50 * (0.7 + 0.5 * g) * under, delta)
	_level("hail", float(state.value("hail")) * 0.75 * under, delta)
	_level("grass", smoothstep(2.0, 16.0, u) * (0.05 + 0.13 * g * g) * under, delta)
	_level("wind", (0.05 + 0.85 * pow(gale, 1.35)) * (0.55 + 0.75 * g) * under, delta)
	_level("howl", smoothstep(9.0, 27.0, u) * (0.12 + 0.75 * g * g) * under, delta)

	# Pitch follows gust speed, as vortex shedding does.
	_wind_filter.cutoff_hz = 120.0 + 16.0 * u + 260.0 * g * gale
	_howl_filter.cutoff_hz = clampf(230.0 + 15.0 * u + 170.0 * g + 60.0 * _noise.get_noise_1d(t * 0.8), 150.0, 1600.0)

	var d: float = state.storm_center.length()
	var near := clampf(1.7 / (0.6 + d * d * 0.32), 0.0, 1.0)
	var throb := 0.82 + 0.18 * sin(t * 5.3) * sin(t * 2.1 + 1.0)
	_level("roar", smoothstep(0.05, 0.6, state.value("tornado")) * near * 1.1 * throb, delta)
	_roar_filter.cutoff_hz = 90.0 + 190.0 * near


func _level(key: String, linear: float, delta: float) -> void:
	var p: AudioStreamPlayer = _players[key]
	var now := db_to_linear(p.volume_db)
	p.volume_db = linear_to_db(maxf(lerpf(now, linear, 1.0 - exp(-delta * 5.0)), 0.00005))


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
