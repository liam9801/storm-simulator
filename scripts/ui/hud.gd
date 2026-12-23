extends CanvasLayer
## Instruments, scenario bar and the conditions panel. Built in code so the
## sliders always match the parameter table in storm_presets.gd.

signal strike_requested
signal quality_chosen(level: int)
signal volume_changed(value: float)
signal lens_toggled(on: bool)
signal passage_requested
signal scenario_requested(name: String)
signal touch_action(id: String)

const Met := preload("res://scripts/storm/meteorology.gd")
const Presets := preload("res://scripts/storm/storm_presets.gd")
const Compass := preload("res://scripts/ui/compass.gd")
const TouchControls := preload("res://scripts/ui/touch_controls.gd")

const INK := Color(0.95, 0.96, 0.96)
const MUTED := Color(0.95, 0.96, 0.96, 0.66)
const ACCENT := Color(1.0, 0.74, 0.34)
const PANEL := Color(0.035, 0.045, 0.052, 0.80)

var state: Node
var chaser: Node3D
var lightning: Node3D
## Finger-sized controls and no keyboard hints. Set before setup().
var touch_mode := false
var touch: Control
var _instruments: PanelContainer
var _rows := {} # readout name -> [name label, value label]

var _root := Control.new()
var _panel: PanelContainer
var _scroll: ScrollContainer
var _column: VBoxContainer
var _bar: HFlowContainer
var _toast: Label
var _title := Label.new()
var _note := Label.new()
var _wind := Label.new()
var _gust := Label.new()
var _strike := Label.new()
var _values := {}
var _sliders := {}
var _slider_text := {}
var _chips := {}
var _passage: Button
var _progress: ProgressBar
var _compass: Control
var _help: Label
var _quality: OptionButton
var _tick := 0.0
var _title_age := 0.0
var _last_strike := {}
var _syncing := false


func setup(p_state: Node, p_chaser: Node3D, p_lightning: Node3D, quality: int, volume: float) -> void:
	state = p_state
	chaser = p_chaser
	lightning = p_lightning
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = _theme()
	add_child(_root)
	_build_title()
	_build_instruments()
	_build_scenarios()
	_build_panel(quality, volume)
	if touch_mode:
		_build_touch()
	_root.resized.connect(_fit)
	_fit()
	state.scenario_changed.connect(_on_scenario)
	lightning.struck.connect(_on_struck)
	lightning.thunder_arrived.connect(func(_d: float, _g: float) -> void: _last_strike["heard"] = true)
	_on_scenario(state.scenario)


func toggle_panel() -> void:
	_panel.visible = not _panel.visible


func panel_open() -> bool:
	return _panel.visible and _root.visible


func show_quality(level: int) -> void:
	_quality.selected = level


func toggle_hidden() -> void:
	_root.visible = not _root.visible
	if touch_mode and not _root.visible:
		_toast.modulate.a = 1.0
		var t := create_tween()
		t.tween_interval(2.2)
		t.tween_property(_toast, "modulate:a", 0.0, 0.8)


func is_hidden() -> bool:
	return not _root.visible


## Areas where a finger belongs to a button or slider, not to the camera.
func control_rects() -> Array[Rect2]:
	var out: Array[Rect2] = []
	if not _root.visible:
		return out
	if _quality.get_popup().visible:
		return [Rect2(Vector2.ZERO, _root.size)]
	for b: Control in _bar.get_children():
		out.append(b.get_global_rect().grow(4.0))
	if _panel.visible:
		out.append(_panel.get_global_rect())
	return out


# --- construction ----------------------------------------------------------------

func _button_box(color: Color) -> StyleBoxFlat:
	var s := _box(color, 5, 9)
	if touch_mode:
		s.content_margin_top = 14
		s.content_margin_bottom = 14
		s.content_margin_left = 11
		s.content_margin_right = 11
	return s


func _box(color: Color, radius := 6, pad := 14) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(pad)
	return s


func _theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = 18 if touch_mode else 16
	t.set_color("font_color", "Label", INK)
	t.set_stylebox("panel", "PanelContainer", _box(PANEL))
	for kind: String in ["Button", "OptionButton", "CheckButton"]:
		t.set_stylebox("normal", kind, _button_box(Color(0.035, 0.045, 0.052, 0.72)))
		t.set_stylebox("hover", kind, _button_box(Color(0.14, 0.17, 0.19, 0.85)))
		t.set_stylebox("pressed", kind, _button_box(Color(0.92, 0.93, 0.93, 0.94)))
		t.set_stylebox("hover_pressed", kind, _button_box(Color(1, 1, 1, 0.96)))
		var focus := _button_box(Color(0, 0, 0, 0))
		focus.border_color = ACCENT
		focus.set_border_width_all(2)
		t.set_stylebox("focus", kind, focus)
		t.set_color("font_color", kind, INK)
		t.set_color("font_hover_color", kind, INK)
		t.set_color("font_pressed_color", kind, Color(0.05, 0.06, 0.07))
		t.set_color("font_hover_pressed_color", kind, Color(0.05, 0.06, 0.07))
	# Switches carry their own state, so their row stays plain.
	for box: String in ["normal", "hover", "pressed", "hover_pressed"]:
		t.set_stylebox(box, "CheckButton", _box(Color(0, 0, 0, 0), 5, 4))
	t.set_color("font_pressed_color", "CheckButton", INK)
	t.set_color("font_hover_pressed_color", "CheckButton", INK)
	var groove := _box(Color(1, 1, 1, 0.20), 2, 0)
	groove.content_margin_top = 2
	groove.content_margin_bottom = 2
	var fill := _box(ACCENT, 2, 0)
	fill.content_margin_top = 2
	fill.content_margin_bottom = 2
	t.set_stylebox("slider", "HSlider", groove)
	t.set_stylebox("grabber_area", "HSlider", fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", fill)
	var knob := _disc(34 if touch_mode else 18)
	for icon: String in ["grabber", "grabber_highlight", "grabber_disabled"]:
		t.set_icon(icon, "HSlider", knob)
	if touch_mode:
		t.set_constant("v_separation", "PopupMenu", 20)
		t.set_font_size("font_size", "PopupMenu", 19)
	t.set_stylebox("background", "ProgressBar", _box(Color(1, 1, 1, 0.16), 1, 0))
	t.set_stylebox("fill", "ProgressBar", _box(ACCENT, 1, 0))
	return t


func _disc(px: int) -> ImageTexture:
	var img := Image.create_empty(px, px, false, Image.FORMAT_RGBA8)
	var c := (px - 1) * 0.5
	for y in px:
		for x in px:
			var d := Vector2(x - c, y - c).length()
			img.set_pixel(x, y, Color(INK, clampf(c - d, 0.0, 1.0)))
	return ImageTexture.create_from_image(img)


func _shadowed(l: Label, font_size: int, color := INK) -> Label:
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.55))
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", 1)
	l.add_theme_constant_override("shadow_outline_size", 6)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _build_title() -> void:
	var box := VBoxContainer.new()
	box.position = Vector2(32, 26)
	box.add_theme_constant_override("separation", 0)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(box)
	box.add_child(_shadowed(_title, 30))
	box.add_child(_shadowed(_note, 17, Color(INK, 0.88)))
	if touch_mode:
		_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_note.custom_minimum_size.x = 330

	_compass = Compass.new()
	_compass.accent = ACCENT
	_compass.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_compass.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_compass.offset_left = -210
	_compass.offset_right = 210
	_compass.offset_top = 24
	_compass.offset_bottom = 76
	_root.add_child(_compass)


func _build_instruments() -> void:
	var panel := PanelContainer.new()
	_instruments = panel
	if touch_mode:
		# The lower left belongs to the walking thumb.
		panel.position = Vector2(32, 122)
	else:
		panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
		panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
		panel.offset_left = 32
		panel.offset_bottom = -92
		panel.offset_top = -92
	panel.custom_minimum_size.x = 292
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	panel.add_child(col)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	col.add_child(row)
	_wind.add_theme_font_size_override("font_size", 40)
	_wind.custom_minimum_size.x = 74
	_wind.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(_wind)
	_gust.add_theme_font_size_override("font_size", 15)
	_gust.add_theme_color_override("font_color", MUTED)
	_gust.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_gust)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 2)
	col.add_child(grid)
	for item: String in ["Rain", "Visibility", "Temperature", "Humidity", "Pressure", "Lightning", "Tornado"]:
		var name_label := Label.new()
		name_label.text = item
		name_label.add_theme_color_override("font_color", MUTED)
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(name_label)
		var v := Label.new()
		v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		v.custom_minimum_size.x = 120
		grid.add_child(v)
		_values[item] = v
		_rows[item] = [name_label, v]

	_strike.add_theme_color_override("font_color", ACCENT)
	_strike.custom_minimum_size.y = 24
	col.add_child(_strike)


func _build_scenarios() -> void:
	var bar := HFlowContainer.new()
	_bar = bar
	bar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bar.offset_left = 32
	bar.offset_right = -32
	bar.offset_top = -30
	bar.offset_bottom = -30
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_theme_constant_override("h_separation", 6)
	bar.add_theme_constant_override("v_separation", 6)
	if touch_mode:
		bar.alignment = FlowContainer.ALIGNMENT_CENTER
	_root.add_child(bar)
	for i in Presets.ORDER.size():
		var key: String = Presets.ORDER[i]
		var b := Button.new()
		var title: String = Presets.PRESETS[key]["title"]
		b.text = title if touch_mode else "%d  %s" % [i + 1, title]
		b.toggle_mode = true
		if touch_mode:
			b.add_theme_font_size_override("font_size", 17)
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(func() -> void: scenario_requested.emit(key))
		bar.add_child(b)
		_chips[key] = b
	_passage = Button.new()
	_passage.text = "Play full storm" if touch_mode else "P  Play full storm"
	_passage.toggle_mode = true
	if touch_mode:
		_passage.add_theme_font_size_override("font_size", 17)
	_passage.focus_mode = Control.FOCUS_NONE
	_passage.pressed.connect(func() -> void: passage_requested.emit())
	bar.add_child(_passage)

	_progress = ProgressBar.new()
	_progress.show_percentage = false
	_progress.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_progress.offset_top = -4
	_progress.visible = false
	_progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_progress)

	_help = _shadowed(Label.new(), 15, Color(INK, 0.88))
	_help.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	if touch_mode:
		_help.text = "Drag to look    Pinch to zoom"
		_help.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
		_help.grow_horizontal = Control.GROW_DIRECTION_BOTH
		_help.offset_top = -126
		_help.offset_bottom = -100
	else:
		_help.text = "Click to look around    WASD walk    F fly    Tab conditions    Space strike    H hide"
		_help.offset_left = 344
		_help.offset_top = -118
		_help.offset_bottom = -92
	_root.add_child(_help)


func _build_panel(quality: int, volume: float) -> void:
	_panel = PanelContainer.new()
	_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	# Beside the action pads, so the pad that opened it can close it.
	_panel.offset_right = -152 if touch_mode else -32
	_panel.offset_top = 30
	_panel.custom_minimum_size.x = 380 if touch_mode else 356
	_root.add_child(_panel)
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 5)
	_panel.add_child(outer)
	var head := Label.new()
	head.text = "Conditions"
	head.add_theme_font_size_override("font_size", 20)
	outer.add_child(head)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(_scroll)
	var inset := MarginContainer.new()
	inset.add_theme_constant_override("margin_right", 14)
	inset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(inset)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 5)
	inset.add_child(col)
	_column = col

	for key: String in Presets.PARAMS:
		var p: Array = Presets.PARAMS[key]
		if String(p[4]).is_empty():
			continue
		var row := HBoxContainer.new()
		var l := Label.new()
		l.text = p[4]
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(l)
		var v := Label.new()
		v.add_theme_color_override("font_color", MUTED)
		row.add_child(v)
		col.add_child(row)
		var s := HSlider.new()
		s.min_value = p[1]
		s.max_value = p[2]
		s.step = p[3]
		s.custom_minimum_size.y = 38 if touch_mode else 20
		s.value_changed.connect(_on_slider.bind(key))
		col.add_child(s)
		_sliders[key] = s
		_slider_text[key] = v

	col.add_child(HSeparator.new())
	var q_row := HBoxContainer.new()
	var ql := Label.new()
	ql.text = "Quality"
	ql.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	q_row.add_child(ql)
	var q := OptionButton.new()
	_quality = q
	for n: String in ["Low", "Medium", "High", "Ultra"]:
		q.add_item(n)
	q.selected = quality
	q.item_selected.connect(func(i: int) -> void: quality_chosen.emit(i))
	q_row.add_child(q)
	col.add_child(q_row)

	var v_row := HBoxContainer.new()
	var vl := Label.new()
	vl.text = "Volume"
	vl.custom_minimum_size.x = 100
	v_row.add_child(vl)
	var vs := HSlider.new()
	vs.max_value = 1.0
	vs.step = 0.01
	vs.custom_minimum_size.y = 38 if touch_mode else 20
	vs.value = volume
	vs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vs.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	vs.value_changed.connect(func(x: float) -> void: volume_changed.emit(x))
	v_row.add_child(vs)
	col.add_child(v_row)

	var lens := CheckButton.new()
	lens.text = "Rain on lens"
	lens.button_pressed = true
	lens.toggled.connect(func(on: bool) -> void: lens_toggled.emit(on))
	col.add_child(lens)

	var strike := Button.new()
	strike.text = "Trigger ground strike"
	strike.add_theme_stylebox_override("normal", _box(Color(1, 1, 1, 0.12), 5, 9))
	strike.add_theme_stylebox_override("hover", _box(Color(1, 1, 1, 0.22), 5, 9))
	strike.pressed.connect(func() -> void: strike_requested.emit())
	col.add_child(strike)
	_panel.visible = false


func _build_touch() -> void:
	touch = TouchControls.new()
	touch.chaser = chaser
	touch.blocked = control_rects
	touch.action.connect(func(id: String) -> void: touch_action.emit(id))
	_root.add_child(touch)
	_toast = _shadowed(Label.new(), 19)
	_toast.text = "Tap to bring the controls back"
	_toast.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_toast.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_toast.offset_top = -90
	_toast.offset_bottom = -60
	_toast.modulate.a = 0.0
	add_child(_toast)


## Keeps the panel on screen and the pads clear of the scenario bar, which
## wraps to a second row in narrow windows.
func _fit() -> void:
	_avoid_notch()
	await get_tree().process_frame # the bar wraps during layout
	var bar := _bar.size.y + 30.0
	var room := _root.size.y - _panel.offset_top - bar - 76.0
	_scroll.custom_minimum_size.y = minf(_column.get_combined_minimum_size().y + 4.0, room)
	_panel.reset_size()
	if touch:
		_help.offset_top = -bar - 34.0
		_help.offset_bottom = -bar - 8.0
		touch.bottom_inset = bar + 16.0
		touch.queue_redraw()
		_fit_instruments()


## Drops the least urgent readouts until the panel clears the walk stick, for
## small tablets and split-screen windows.
func _fit_instruments() -> void:
	var space: float = touch.stick_top() - _instruments.position.y - 12.0
	for item: String in _rows:
		for label: Label in _rows[item]:
			label.visible = true
	for item: String in ["Pressure", "Humidity", "Temperature", "Tornado", "Visibility", "Lightning", "Rain"]:
		if _instruments.get_combined_minimum_size().y <= space:
			break
		for label: Label in _rows[item]:
			label.visible = false
	_instruments.reset_size()


## Rounded corners, camera housings and the home indicator.
func _avoid_notch() -> void:
	if not OS.has_feature("mobile"):
		return
	var window := get_window()
	var safe := Rect2(DisplayServer.get_display_safe_area())
	if safe.size.x < 1.0 or safe.size.y < 1.0:
		return
	var unit := float(window.size.x) / maxf(get_viewport().get_visible_rect().size.x, 1.0)
	var far := Vector2(window.size) - safe.end
	_root.offset_left = clampf(safe.position.x / unit - 20.0, 0.0, 80.0)
	_root.offset_right = -clampf(far.x / unit - 20.0, 0.0, 80.0)
	_root.offset_top = clampf(safe.position.y / unit - 16.0, 0.0, 60.0)


# --- live updates ------------------------------------------------------------------

func _on_slider(v: float, key: String) -> void:
	_label_slider(key, v)
	if not _syncing:
		state.set_target(key, v)


func _label_slider(key: String, v: float) -> void:
	var p: Array = Presets.PARAMS[key]
	var text := ""
	if key == "hour":
		var m := int(roundf(v * 60.0)) % 1440
		text = "%02d:%02d" % [m / 60, m % 60]
	elif key == "wind":
		text = "%d km/h" % roundi(v * 3.6)
	elif String(p[5]).is_empty() and p[2] <= 1.0:
		text = "%d%%" % roundi(v * 100.0)
	else:
		text = ("%.1f %s" if p[3] < 1.0 else "%.0f %s") % [v, p[5]]
	_slider_text[key].text = text.strip_edges()


func _sync_sliders() -> void:
	_syncing = true
	for key: String in _sliders:
		_sliders[key].value = state.target[key]
		_label_slider(key, _sliders[key].value)
	_syncing = false


func _on_scenario(name: String) -> void:
	_title.text = Presets.PRESETS[name]["title"]
	_note.text = Presets.PRESETS[name]["note"]
	_title_age = 0.0
	for key: String in _chips:
		_chips[key].set_pressed_no_signal(key == name)
	_sync_sliders()


func _on_struck(kind: String, distance: float, _bearing: float) -> void:
	if kind == "cg":
		_last_strike = {"at": state.clock, "distance": distance, "heard": false}


func _process(delta: float) -> void:
	if state == null or not _root.visible:
		return
	_title_age += delta
	var fade := smoothstep(9.0, 7.0, _title_age)
	_title.modulate.a = fade
	_note.modulate.a = fade
	_help.modulate.a = smoothstep(16.0, 13.0, _title_age) if state.clock < 60.0 else 0.0
	_compass.heading = chaser.bearing()
	_compass.wind_from = Met.vector_to_bearing(-state.wind_dir)
	_compass.storm = Met.vector_to_bearing(state.storm_center)
	_compass.queue_redraw()
	_passage.set_pressed_no_signal(state.passage_active)
	if touch:
		touch.set_active("fly", chaser.flying)
		touch.set_active("pause", state.paused)
		touch.set_active("panel", _panel.visible)
	_progress.visible = state.passage_active
	if state.passage_active:
		_progress.max_value = state.passage_length()
		_progress.value = state.passage_time
		if _panel.visible:
			_sync_sliders()

	# Readouts settle at 4 Hz so the digits stay legible.
	_tick -= delta
	if _tick > 0.0:
		return
	_tick = 0.25
	_wind.text = "%d" % roundi(state.wind_speed * 3.6)
	_gust.text = "km/h from %s\ngusting %d" % [Met.compass_name(_compass.wind_from), roundi(state.peak_gust * 3.6)]
	_values["Rain"].text = "%d mm/h" % roundi(state.rain_rate) if state.rain_rate >= 0.5 else "none"
	var vis: float = state.visibility_km()
	_values["Visibility"].text = "%.1f km" % vis if vis < 10.0 else "%d km" % roundi(vis)
	_values["Temperature"].text = "%.1f °C" % state.temperature()
	_values["Humidity"].text = "%d%%" % roundi(Met.relative_humidity(state.temperature(), state.dew_point()))
	_values["Pressure"].text = "%.1f hPa" % state.pressure()
	_values["Lightning"].text = "%d /min" % state.flashes_per_minute()
	var tor: float = state.value("tornado")
	_values["Tornado"].text = "none" if tor < 0.05 else "EF%d, %.1f km" % [Met.ef_rating(Met.tornado_peak_wind(tor)), state.storm_center.length()]
	_strike.text = _strike_text()


func _strike_text() -> String:
	if _last_strike.is_empty() or state.clock - float(_last_strike["at"]) > 45.0:
		return ""
	var d: float = _last_strike["distance"]
	var where := "%d m" % roundi(d) if d < 1000.0 else "%.1f km" % (d * 0.001)
	if _last_strike["heard"]:
		return "Strike %s away" % where
	var eta: float = lightning.next_thunder_in()
	if eta > 0.4:
		return "Strike %s away, thunder in %d s" % [where, ceili(eta)]
	return "Strike %s away" % where
