extends Node3D
## Owns the sky: atmosphere panorama, volumetric storm panorama, environment,
## sun/moon light and lightning illumination.

const Met := preload("res://scripts/storm/meteorology.gd")
const Atmosphere := preload("res://scripts/sky/atmosphere_model.gd")

const SUN_STRENGTH := 20.0
const FLASH_TINT := Color(0.74, 0.83, 1.0)

var environment := Environment.new()
var sun := DirectionalLight3D.new()
var flash_light := DirectionalLight3D.new()

## Display-referred light levels other systems read each frame.
var ambient_color := Vector3(0.3, 0.3, 0.3)
var ground_sun := Vector3.ONE
var light_dir := Vector3.UP
var darkness := 0.0 ## 0 day .. 1 night
var exposure := 1.0
var haze_sigma := 0.0 ## 1/m at the viewer

var _cloud_vp: SubViewport
var _cloud_mat: ShaderMaterial
var _atmo_vp: SubViewport
var _atmo_mat: ShaderMaterial
var _sky_mat: ShaderMaterial
var _slice := 0
var _slices := 16
var _full_refresh := 0
var _flashes: Array[Dictionary] = []


func setup(volume: Texture3D, cloud_size: Vector2i, march_steps: int, live_reflections := true) -> void:
	_atmo_vp = _make_viewport(Vector2i(256, 128), preload("res://shaders/atmosphere_lut.gdshader"))
	_atmo_mat = _atmo_vp.get_child(0).material
	_atmo_mat.set_shader_parameter("target_size", Vector2(256, 128))

	_cloud_vp = _make_viewport(cloud_size, preload("res://shaders/clouds.gdshader"))
	_cloud_mat = _cloud_vp.get_child(0).material
	_cloud_mat.set_shader_parameter("target_size", Vector2(cloud_size))
	_cloud_mat.set_shader_parameter("march_steps", march_steps)
	_cloud_mat.set_shader_parameter("cloud_noise", volume)

	_sky_mat = ShaderMaterial.new()
	_sky_mat.shader = preload("res://shaders/sky.gdshader")
	_sky_mat.set_shader_parameter("atmosphere_lut", _atmo_vp.get_texture())
	_sky_mat.set_shader_parameter("cloud_buffer", _cloud_vp.get_texture())
	_sky_mat.set_shader_parameter("cloud_size", Vector2(cloud_size))
	_sky_mat.set_shader_parameter("cloud_noise", volume)

	var sky := Sky.new()
	sky.sky_material = _sky_mat
	# Realtime radiance makes puddles and ambient light react to every flash.
	sky.radiance_size = Sky.RADIANCE_SIZE_256 if live_reflections else Sky.RADIANCE_SIZE_128
	sky.process_mode = Sky.PROCESS_MODE_REALTIME if live_reflections else Sky.PROCESS_MODE_QUALITY

	var env := environment
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_white = 6.0
	env.glow_enabled = true
	env.glow_intensity = 0.55
	env.glow_strength = 1.05
	env.glow_bloom = 0.02
	env.glow_hdr_threshold = 1.15
	env.glow_hdr_scale = 1.6
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_aerial_perspective = 0.85
	env.fog_sky_affect = 0.0
	# Froxel fog carries the drifting rain mist; its density comes from a volume.
	env.volumetric_fog_density = 0.0
	env.volumetric_fog_length = 150.0
	env.volumetric_fog_detail_spread = 1.6
	env.volumetric_fog_ambient_inject = 0.85
	env.volumetric_fog_sky_affect = 0.0
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.14
	env.adjustment_saturation = 1.12

	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 260.0
	sun.directional_shadow_split_1 = 0.05
	sun.directional_shadow_split_2 = 0.16
	sun.directional_shadow_split_3 = 0.42
	sun.directional_shadow_blend_splits = true
	sun.shadow_normal_bias = 1.4
	sun.shadow_bias = 0.04
	sun.light_angular_distance = 0.53
	sun.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	add_child(sun)

	flash_light.light_color = FLASH_TINT
	flash_light.light_energy = 0.0
	flash_light.shadow_enabled = true
	flash_light.directional_shadow_max_distance = 160.0
	flash_light.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	flash_light.visible = false
	add_child(flash_light)


func _make_viewport(size: Vector2i, shader: Shader) -> SubViewport:
	var vp := SubViewport.new()
	vp.size = size
	vp.disable_3d = true
	vp.use_hdr_2d = true
	vp.transparent_bg = true
	vp.render_target_clear_mode = SubViewport.CLEAR_MODE_NEVER
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var rect := ColorRect.new()
	rect.size = Vector2(size)
	var mat := ShaderMaterial.new()
	mat.shader = shader
	rect.material = mat
	vp.add_child(rect)
	add_child(vp)
	return vp


## Swaps the panorama resolution while running.
func set_cloud_quality(size: Vector2i, march_steps: int) -> void:
	_cloud_vp.size = size
	_cloud_vp.get_child(0).size = Vector2(size)
	_cloud_mat.set_shader_parameter("target_size", Vector2(size))
	_cloud_mat.set_shader_parameter("march_steps", march_steps)
	_sky_mat.set_shader_parameter("cloud_size", Vector2(size))


## Re-marches the whole panorama on the next frame. Only for stills: on a slow
## GPU one draw of this size can take long enough to trip the driver watchdog.
func refresh_all() -> void:
	_full_refresh = 1


## energy is a 0..1+ envelope sample; pos is the discharge centre in km.
func set_flash(id: int, pos_km: Vector3, energy: float, ground_energy: float) -> void:
	for f in _flashes:
		if f["id"] == id:
			f["pos"] = pos_km
			f["energy"] = energy
			f["ground"] = ground_energy
			return
	_flashes.append({"id": id, "pos": pos_km, "energy": energy, "ground": ground_energy})


func clear_flash(id: int) -> void:
	for i in range(_flashes.size() - 1, -1, -1):
		if _flashes[i]["id"] == id:
			_flashes.remove_at(i)


func update_sky(state: Node, camera_pos: Vector3) -> void:
	var c: Dictionary = state.current
	var cam_km := camera_pos * 0.001
	var turbidity: float = c["turbidity"]

	# --- key light: sun, handing over to the moon after nautical dusk ------------
	var sun_dir: Vector3 = Met.sun_direction(c["hour"])
	var el := rad_to_deg(asin(sun_dir.y))
	var moon_dir := Vector3(-0.42, 0.62, 0.66).normalized()
	var use_moon := el < -7.0
	light_dir = moon_dir if use_moon else sun_dir
	darkness = smoothstep(1.0, -9.0, el)

	# Pre-exposure: keeps the scene near 1.0 whatever the hour, like an iris.
	var overcast: float = maxf(float(c["deck_cover"]) * 0.8, float(c["shelf"]) * 0.65)
	exposure = lerpf(0.27, 0.15, smoothstep(8.0, 45.0, el))
	exposure = lerpf(exposure, 0.75, smoothstep(5.0, -3.0, el))
	exposure = lerpf(exposure, 2.6, smoothstep(-2.0, -7.0, el))
	exposure *= 1.0 + 0.9 * overcast
	var strength := SUN_STRENGTH * exposure
	var tint := Vector3.ONE
	if use_moon:
		strength = 0.30 * smoothstep(-7.0, -10.0, el)
		tint = Vector3(0.62, 0.78, 1.0)

	var light := light_dir
	if light.y < -0.12:
		light.y = -0.12
		light = light.normalized()

	# --- colours -------------------------------------------------------------------
	var t_ground := Atmosphere.transmittance(light, 0.05, turbidity) * tint * strength
	var t_low := Atmosphere.transmittance(light, 1.4, turbidity) * tint * strength
	var t_high := Atmosphere.transmittance(light, 8.0, turbidity) * tint * strength

	var flat := Vector2(light.x, light.z).normalized()
	var side := Vector2(-flat.y, flat.x)
	var high := Vector3.ZERO
	for d: Vector3 in [Vector3(0, 1, 0), Vector3(side.x, 0.9, side.y), Vector3(-flat.x, 0.8, -flat.y), Vector3(flat.x, 1.6, flat.y)]:
		high += Atmosphere.radiance(d.normalized(), light, turbidity) * 0.25
	var low := (Atmosphere.radiance(Vector3(-flat.x, 0.07, -flat.y), light, turbidity)
		+ Atmosphere.radiance(Vector3(side.x, 0.07, side.y), light, turbidity)) * 0.5
	var glow := Atmosphere.radiance(Vector3(flat.x + side.x * 0.7, 0.10, flat.y + side.y * 0.7), light, turbidity)
	high *= tint * strength
	low *= tint * strength
	glow *= tint * strength
	var cover_dim := 1.0 - 0.45 * float(c["deck_cover"])
	ambient_color = (high * 0.45 + low * 0.55) * cover_dim * (1.0 - 0.35 * float(c["shelf"]))
	var night_floor := Vector3(0.0026, 0.0034, 0.0052) * darkness
	ambient_color += night_floor

	var reach: float = float(c["sun_reach"]) * (1.0 - 0.9 * pow(float(c["deck_cover"]), 2.0))
	ground_sun = t_ground / PI * reach

	# --- air: aerosol haze plus rain extinction ----------------------------------
	var clear_sigma := Met.extinction_from_visibility(70.0 / turbidity)
	var rain_sigma := Met.extinction_from_visibility(Met.rain_visibility_km(state.rain_rate)) if state.rain_rate > 0.05 else 0.0
	haze_sigma = (clear_sigma + rain_sigma) * 0.001
	# Rain-filled air is lit from above only, so it is darker than clear haze.
	var haze_color := ambient_color * lerpf(1.0, 0.84, rain_sigma / (rain_sigma + clear_sigma))

	# --- buffers -------------------------------------------------------------------
	_atmo_mat.set_shader_parameter("light_dir", light)
	_atmo_mat.set_shader_parameter("light_strength", strength)
	_atmo_mat.set_shader_parameter("turbidity", turbidity)

	for m: ShaderMaterial in [_cloud_mat, _sky_mat]:
		m.set_shader_parameter("storm_center", state.storm_center)
		m.set_shader_parameter("storm_power", c["storm_power"])
		m.set_shader_parameter("storm_radius", c["storm_radius"])
		m.set_shader_parameter("storm_base", c["storm_base"])
		m.set_shader_parameter("storm_top", c["storm_top"])
		m.set_shader_parameter("storm_rotation", state.storm_rotation)
		m.set_shader_parameter("storm_rise", state.storm_rise)
		m.set_shader_parameter("storm_plates", c["plates"])
		m.set_shader_parameter("storm_wall", c["wall"])
		m.set_shader_parameter("storm_shelf", c["shelf"])
		m.set_shader_parameter("storm_anvil", c["anvil"])
		m.set_shader_parameter("storm_shear", Met.bearing_to_vector(float(c["wind_bearing"]) - 25.0) * 0.65)
		m.set_shader_parameter("deck_cover", c["deck_cover"])
		m.set_shader_parameter("deck_base", c["deck_base"])
		m.set_shader_parameter("deck_thickness", c["deck_thickness"])
		m.set_shader_parameter("deck_drift", state.cloud_drift)
		m.set_shader_parameter("scud", c["scud"])
		m.set_shader_parameter("rain_center", state.rain_center)
		m.set_shader_parameter("rain_radius", c["core_radius"])
		m.set_shader_parameter("rain_sigma", Met.extinction_from_visibility(Met.rain_visibility_km(c["core_rain"])) * 0.55 if c["core_rain"] > 0.5 else 0.0)
		m.set_shader_parameter("rain_slant", state.wind_dir * 0.6)
		m.set_shader_parameter("camera_km", cam_km)
		m.set_shader_parameter("light_dir", light)

	if _full_refresh > 0:
		_cloud_mat.set_shader_parameter("slice", -1)
		_full_refresh -= 1
	else:
		_slice = (_slice + 1) % _slices
		_cloud_mat.set_shader_parameter("slice", _slice)

	var dim := cover_dim * (1.0 - 0.45 * float(c["shelf"]))
	_sky_mat.set_shader_parameter("light_low", t_low * 2.35)
	_sky_mat.set_shader_parameter("light_high", t_high * 2.10)
	_sky_mat.set_shader_parameter("disk_color", t_ground * 14.0)
	# Light filtering down through a wide storm loses the blue of open sky.
	var grey := Vector3.ONE * (high.x * 0.25 + high.y * 0.60 + high.z * 0.15)
	high = high.lerp(grey, 0.65 * float(c["shelf"]))
	_sky_mat.set_shader_parameter("ambient_high", high * 0.62 * (1.0 - 0.62 * float(c["shelf"])) + night_floor)
	_sky_mat.set_shader_parameter("ambient_low", low * 0.40 * dim + night_floor)
	_sky_mat.set_shader_parameter("ambient_glow", glow * 0.45 * dim + night_floor)
	_sky_mat.set_shader_parameter("is_moon", 1.0 if use_moon else 0.0)
	_sky_mat.set_shader_parameter("night", darkness)
	_sky_mat.set_shader_parameter("green_tint", c["green"])
	_sky_mat.set_shader_parameter("haze_per_km", clear_sigma * 0.36)
	_sky_mat.set_shader_parameter("haze_shade", Vector3.ONE * lerpf(1.0, 0.24, minf(overcast * 1.4, 1.0)))
	_sky_mat.set_shader_parameter("rain_sigma_view", rain_sigma)
	_sky_mat.set_shader_parameter("veil_color", haze_color)
	_sky_mat.set_shader_parameter("near_shade", lerpf(0.12, 1.0, float(c["sun_reach"])))
	_sky_mat.set_shader_parameter("rainbow", float(c["rainbow"]) * reach)
	_sky_mat.set_shader_parameter("storm_time_s", state.clock)

	# --- lights --------------------------------------------------------------------
	_aim(sun, light)
	var e := maxf(ground_sun.x, maxf(ground_sun.y, ground_sun.z))
	sun.visible = e > 0.0005
	sun.light_energy = e
	if e > 0.0:
		sun.light_color = Color(ground_sun.x / e, ground_sun.y / e, ground_sun.z / e).linear_to_srgb()

	environment.fog_density = haze_sigma
	environment.fog_light_color = Color(haze_color.x, haze_color.y, haze_color.z).linear_to_srgb()
	environment.fog_light_energy = 1.0

	_apply_flashes(cam_km)

	RenderingServer.global_shader_parameter_set("storm_ambient", Vector4(ambient_color.x, ambient_color.y, ambient_color.z, darkness))
	RenderingServer.global_shader_parameter_set("storm_sun", Vector4(ground_sun.x, ground_sun.y, ground_sun.z, reach))
	RenderingServer.global_shader_parameter_set("storm_sun_dir", Vector4(light.x, light.y, light.z, 0.0))
	RenderingServer.global_shader_parameter_set("storm_haze", Vector4(haze_color.x, haze_color.y, haze_color.z, haze_sigma))


func _apply_flashes(cam_km: Vector3) -> void:
	# Lightning has fixed physical brightness, so the iris decides how much it
	# dominates: a flicker at noon, daylight at midnight.
	var gain := lerpf(0.50, 1.30, darkness)
	var sorted := _flashes.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["energy"] > b["energy"])
	var packed: Array[Vector4] = [Vector4.ZERO, Vector4.ZERO]
	for i in mini(2, sorted.size()):
		var p: Vector3 = sorted[i]["pos"]
		packed[i] = Vector4(p.x, maxf(p.y, 1.6), p.z, float(sorted[i]["energy"]) * gain * 3.4)
	_sky_mat.set_shader_parameter("flash_a", packed[0])
	_sky_mat.set_shader_parameter("flash_b", packed[1])

	var total := 0.0
	var dir := Vector3.UP
	for f in _flashes:
		var to: Vector3 = f["pos"] - cam_km
		var g: float = float(f["ground"]) / (0.25 + to.length_squared() * 0.045) * exp(-to.length() * haze_sigma * 160.0)
		if g > total:
			dir = to.normalized()
		total = maxf(total, g)
	dir.y = maxf(dir.y, 0.12)
	flash_light.visible = total > 0.002
	flash_light.light_energy = total * gain * 0.95
	_aim(flash_light, dir.normalized())
	RenderingServer.global_shader_parameter_set("storm_flash", Vector4(dir.x, dir.y, dir.z, total * gain))


func _aim(light: DirectionalLight3D, towards: Vector3) -> void:
	light.basis = Basis.looking_at(-towards, Vector3.UP if absf(towards.y) < 0.98 else Vector3.RIGHT)
