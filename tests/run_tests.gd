extends SceneTree
## Headless checks for everything that does not need a GPU:
##   godot --headless --path . --script res://tests/run_tests.gd

const Met := preload("res://scripts/storm/meteorology.gd")
const Presets := preload("res://scripts/storm/storm_presets.gd")
const StormState := preload("res://scripts/storm/storm_state.gd")
const BoltBuilder := preload("res://scripts/storm/bolt_builder.gd")
const ThunderSynth := preload("res://scripts/storm/thunder_synth.gd")
const SoundBank := preload("res://scripts/audio/sound_bank.gd")
const Ground := preload("res://scripts/world/ground.gd")
const GumTree := preload("res://scripts/world/gum_tree.gd")
const Main := preload("res://scripts/main.gd")

var _checks := 0
var _failures := 0


func _initialize() -> void:
	for test: Callable in [_sun, _rain, _bearings, _tornado, _presets, _slider_ranges, _scenario_blend,
			_passage, _wetness, _flash_rate, _bolts, _thunder, _loops, _terrain, _trees, _resolution, _tablet_tiers]:
		var before := _failures
		test.call()
		print("%s  %s" % ["ok  " if _failures == before else "FAIL", test.get_method().trim_prefix("_")])
	print("%d checks, %d failures" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		printerr("  failed: ", what)


func _near(a: float, b: float, tolerance: float, what: String) -> void:
	_check(absf(a - b) <= tolerance, "%s: got %.4f, expected %.4f" % [what, a, b])


func _new_state() -> Node:
	var s := StormState.new()
	s._ready()
	s.seed_random(7)
	return s


func _sun() -> void:
	var noon := Met.sun_direction(12.0)
	_check(noon.y > 0.98, "December noon sun is almost overhead at 28 S")
	var evening := Met.sun_direction(18.0)
	_check(evening.x < -0.8, "evening sun is in the west")
	_check(evening.z > 0.0, "summer sunset is south of west")
	_check(Met.sun_direction(6.0).x > 0.8, "morning sun is in the east")
	_check(Met.sun_direction(23.0).y < 0.0, "sun is down at night")


func _rain() -> void:
	# Gunn and Kinzer measured about 4.0 m/s at 1 mm and 9.1 m/s at 5 mm.
	_near(Met.drop_terminal_velocity(1.0), 4.0, 0.3, "1 mm drop")
	_near(Met.drop_terminal_velocity(5.0), 9.1, 0.3, "5 mm drop")
	var last := INF
	for r: float in [1.0, 10.0, 50.0, 100.0]:
		var v := Met.rain_visibility_km(r)
		_check(v < last, "visibility falls as rain increases")
		last = v
	_near(Met.speed_of_sound(20.0), 343.2, 0.5, "speed of sound")
	_near(Met.relative_humidity(25.0, 25.0), 100.0, 0.01, "saturated air")


func _bearings() -> void:
	for b in range(0, 360, 15):
		_near(Met.vector_to_bearing(Met.bearing_to_vector(b)), b, 0.01, "bearing round trip")
	_check(Met.compass_name(359.0) == "N" and Met.compass_name(91.0) == "E", "compass names")


func _tornado() -> void:
	_check(Met.ef_rating(30.0) == 0 and Met.ef_rating(95.0) == 5, "EF scale limits")


func _presets() -> void:
	_check(Presets.ORDER.size() == Presets.PRESETS.size(), "every preset is reachable")
	for preset: String in Presets.ORDER:
		var values: Dictionary = Presets.PRESETS[preset]["values"]
		for key: String in values:
			_check(Presets.PARAMS.has(key), "%s.%s is a known parameter" % [preset, key])
		var d := Presets.resolve(preset)
		for key: String in d:
			var p: Array = Presets.PARAMS[key]
			_check(d[key] >= p[1] and d[key] <= p[2], "%s.%s is in range" % [preset, key])


func _slider_ranges() -> void:
	for key: String in Presets.PARAMS:
		var p: Array = Presets.PARAMS[key]
		_check(p.size() == 6 and p[1] < p[2] and p[3] > 0.0, "%s is well formed" % key)


func _scenario_blend() -> void:
	var s := _new_state()
	s.apply_scenario("shelf")
	for i in 600:
		s.advance(0.02)
	_near(s.value("shelf"), 1.0, 0.001, "scenario change converges")
	_near(s.storm_center.length(), Presets.resolve("shelf")["storm_distance"], 0.01, "storm reaches its distance")
	s.free()


func _passage() -> void:
	var s := _new_state()
	var seen: Array[String] = []
	s.scenario_changed.connect(func(n: String) -> void:
		if n not in seen:
			seen.append(n))
	s.start_passage()
	var max_step := 0.0
	var last: Vector2 = s.storm_center
	var steps := 0
	while s.passage_active and steps < 40000:
		s.advance(0.05)
		steps += 1
		max_step = maxf(max_step, s.storm_center.distance_to(last))
		last = s.storm_center
		if is_nan(s.wind_speed) or is_nan(s.rain_rate):
			_check(false, "simulation stays finite")
			break
	_check(not s.passage_active, "passage finishes")
	_check(max_step < 0.05, "storm never jumps (largest step %.3f km)" % max_step)
	for need: String in ["supercell", "tornado", "shelf", "core", "clearing"]:
		_check(need in seen, "passage visits " + need)
	s.free()


func _wetness() -> void:
	var s := _new_state()
	s.apply_scenario("supercell", true)
	s.wetness = 0.0
	s.set_target("rain", 100.0)
	for i in 600:
		s.advance(0.05)
	_check(s.wetness > 0.95, "heavy rain soaks the road")
	_check(s.puddles > 0.5, "heavy rain fills puddles")
	s.set_target("rain", 0.0)
	for i in 6000:
		s.advance(0.05)
	_check(s.wetness < 0.5, "the road dries afterwards")
	s.free()


func _flash_rate() -> void:
	var s := _new_state()
	s.apply_scenario("night", true)
	var count := [0]
	s.flash_scheduled.connect(func(_k: String, _p: Vector3) -> void: count[0] += 1)
	for i in 12000:
		s.advance(0.05)
	var expected := 10.0 * float(Presets.resolve("night")["lightning"])
	_near(count[0], expected, expected * 0.15, "flash count over ten minutes")
	s.free()


func _bolts() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var top := Vector3(300, 1400, -2000)
	var ground := Vector3(0, 0, -2000)
	var channels := BoltBuilder.ground_flash(rng, top, ground)
	_check(channels[0].points[0] == top and channels[0].points[-1] == ground, "trunk joins cloud to ground")
	_check(channels.size() > 8, "the channel branches")
	var mesh := BoltBuilder.build_mesh(channels, 1300.0, 900.0, ground)
	_check(mesh.get_surface_count() == 1, "bolt mesh builds")


func _thunder() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var ear := Vector3(0, 1.7, 0)
	var results := []
	for d: float in [400.0, 5000.0]:
		var pts := BoltBuilder.fractal_path(rng, Vector3(d, 1500, 0), Vector3(d, 0, 0), 7, 0.1)
		results.append(ThunderSynth.render(pts, ear, 340.0, 1, false))
	_near(results[0]["delay"], results[0]["distance"] / 340.0, 0.001, "sound travels at 340 m/s")
	_check(results[0]["delay"] < 1.4 and results[1]["delay"] > 13.0, "distant thunder arrives later")
	_check(results[0]["gain"] > results[1]["gain"] * 3.0, "distant thunder is quieter")
	_check(_brightness(results[0]["stream"]) > _brightness(results[1]["stream"]) * 2.0, "distance removes the highs")


## Mean sample-to-sample change relative to level: a crude spectral centroid.
func _brightness(w: AudioStreamWAV) -> float:
	var diff := 0.0
	var level := 1.0
	var last := 0.0
	for i in w.data.size() / 2:
		var v := float(w.data.decode_s16(i * 2))
		diff += absf(v - last)
		level += absf(v)
		last = v
	return diff / level


func _loops() -> void:
	var bed := SoundBank.noise_bed(1.0, 90.0, 1500.0, 2)
	_check(bed.loop_mode == AudioStreamWAV.LOOP_FORWARD, "beds loop")
	var n := bed.data.size() / 2
	var first := bed.data.decode_s16(0)
	var last := bed.data.decode_s16((n - 1) * 2)
	var biggest := 0
	for i in range(1, n):
		biggest = maxi(biggest, absi(bed.data.decode_s16(i * 2) - bed.data.decode_s16(i * 2 - 2)))
	_check(absi(first - last) <= biggest, "no click at the loop point")
	_check(SoundBank.impacts(0.5, 200.0, 900.0, 5000.0, 3.0, 1).data.size() > 0, "impacts render")


func _terrain() -> void:
	for x in range(-400, 401, 50):
		var z := Ground.road_z(x)
		_near(Ground.road_distance(x, z), 0.0, 0.001, "road centre")
		var slope := absf(Ground.height(x + 1.0, Ground.road_z(x + 1.0)) - Ground.height(x, z))
		_check(slope < 0.08, "road grade stays drivable at x=%d" % x)


func _trees() -> void:
	var mesh := GumTree.build(1, 13.0, 0.5)
	_check(mesh.get_surface_count() == 2, "tree has bark and foliage")
	var top := mesh.get_aabb().end.y
	_check(top > 7.0 and top < 20.0, "tree height is plausible (%.1f m)" % top)


func _resolution() -> void:
	for screen: Vector2i in [Vector2i(2732, 2048), Vector2i(2360, 1640), Vector2i(2160, 1620), Vector2i(3840, 2160)]:
		for q: Dictionary in Main.QUALITY:
			var budget: float = q["pixels"]
			var scale := Main.render_scale(screen, budget)
			var drawn := screen.x * screen.y * scale * scale / 1e6
			_check(scale >= 0.4 and scale <= 1.0, "%s: scale %.2f is usable" % [screen, scale])
			_check(drawn <= budget * 1.001 or scale == 0.4, "%s: %.2f MP exceeds %.1f" % [screen, drawn, budget])
			_check(drawn >= budget * 0.999 or scale == 1.0, "%s: %.2f MP wastes a budget of %.1f" % [screen, drawn, budget])
	_near(Main.render_scale(Vector2i(1280, 720), 1.0), 1.0, 0.0, "small windows are drawn in full")


func _tablet_tiers() -> void:
	for case: Array in [["Apple A14 GPU", 0], ["Apple M1 GPU", 1], ["Apple M2", 1], ["Apple M4 GPU", 2], ["Apple M10 GPU", 2], ["Mali-G78", 0], ["", 0]]:
		_check(Main.tablet_quality(case[0]) == case[1], "starting quality for '%s'" % case[0])
