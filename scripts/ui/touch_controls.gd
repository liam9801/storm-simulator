extends Control
## Touch input for tablets and phones: a floating walk stick on the left, drag
## to look anywhere else, pinch to zoom, and a column of action pads.
##
## Fingers are tracked here rather than through Button nodes, because the engine
## only turns the first finger into a mouse. This way a thumb can keep walking
## while another finger fires a strike.

signal action(id: String)

const STICK := 74.0
const PAD := Vector2(108, 58)
const GAP := 10.0
const TAP_TIME := 0.28
const TAP_MOVE := 14.0

const INK := Color(0.95, 0.96, 0.96)
const PANEL := Color(0.035, 0.045, 0.052, 0.72)

## Rectangles that belong to ordinary controls: Callable() -> Array[Rect2].
var blocked: Callable
var chaser: Node3D
## Shown while true. Look, walk and zoom keep working when hidden.
var pads_visible := true:
	set(v):
		pads_visible = v
		queue_redraw()
## Space to keep clear at the bottom for the scenario bar.
var bottom_inset := 96.0
var side_inset := 28.0

var _pads: Array[Dictionary] = [
	{"id": "strike", "text": "Strike"},
	{"id": "panel", "text": "Weather"},
	{"id": "fly", "text": "Fly"},
	{"id": "pause", "text": "Pause"},
	{"id": "hide", "text": "Hide"},
]
var _on := {}
var _fingers := {}
var _stick_finger := -1
var _stick_base := Vector2.ZERO
var _stick_knob := Vector2.ZERO
var _used_stick := false


## Touch-first devices. Laptops with a touchscreen switch over on first touch.
static func is_touch_device() -> bool:
	return OS.has_feature("mobile") or OS.has_feature("web_ios") or OS.has_feature("web_android")


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


## Lights a pad that stands for a mode, such as flying.
func set_active(id: String, on: bool) -> void:
	if _on.get(id, false) != on:
		_on[id] = on
		queue_redraw()


func pad_rect(index: int) -> Rect2:
	var n := _pads.size()
	var y := size.y - bottom_inset - float(n - index) * (PAD.y + GAP)
	return Rect2(Vector2(size.x - side_inset - PAD.x, y), PAD)


func _pad_at(at: Vector2) -> int:
	if pads_visible:
		for i in _pads.size():
			if pad_rect(i).grow(GAP * 0.5).has_point(at):
				return i
	return -1


func _stick_zone() -> Rect2:
	return Rect2(0.0, size.y * 0.38, size.x * 0.36, size.y * 0.62)


func _rest() -> Vector2:
	return Vector2(side_inset + STICK + 22.0, size.y - bottom_inset - STICK - 18.0)


## Highest point of the resting stick and its label.
func stick_top() -> float:
	return _rest().y - STICK - 34.0


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			_press(event.index, event.position)
		else:
			_release(event.index, event.position, event.canceled)
	elif event is InputEventScreenDrag:
		_drag(event.index, event.position, event.relative)


func _press(index: int, at: Vector2) -> void:
	var pad := _pad_at(at)
	if pad >= 0:
		_fingers[index] = {"role": "pad", "pad": pad}
		queue_redraw()
		return
	if blocked.is_valid():
		for r: Rect2 in blocked.call():
			if r.has_point(at):
				return
	if _stick_finger < 0 and _stick_zone().has_point(at):
		_stick_finger = index
		_stick_base = at
		_stick_knob = at
		_used_stick = true
		_fingers[index] = {"role": "stick"}
		queue_redraw()
		return
	_fingers[index] = {"role": "look", "at": at, "from": at, "since": Time.get_ticks_msec()}


func _release(index: int, at: Vector2, canceled: bool) -> void:
	if not _fingers.has(index):
		return
	var f: Dictionary = _fingers[index]
	_fingers.erase(index)
	match f["role"]:
		"stick":
			_stick_finger = -1
			chaser.move_input = Vector2.ZERO
			chaser.move_fast = false
		"pad":
			if not canceled and _pad_at(at) == f["pad"]:
				action.emit(_pads[f["pad"]]["id"])
		"look":
			var held: float = (Time.get_ticks_msec() - int(f["since"])) * 0.001
			if not canceled and held < TAP_TIME and at.distance_to(f["from"]) < TAP_MOVE:
				action.emit("tap")
	queue_redraw()


func _drag(index: int, at: Vector2, relative: Vector2) -> void:
	if not _fingers.has(index):
		return
	var f: Dictionary = _fingers[index]
	if f["role"] == "stick":
		var v := at - _stick_base
		# The base trails a thumb that runs off its edge, so reversing is instant.
		if v.length() > STICK * 1.5:
			_stick_base = at - v.limit_length(STICK * 1.5)
			v = at - _stick_base
		_stick_knob = _stick_base + v.limit_length(STICK)
		var push := v.length() / STICK
		chaser.move_input = v.normalized() * smoothstep(0.12, 0.95, push)
		chaser.move_fast = push > 1.3
		queue_redraw()
	elif f["role"] == "look":
		var other := _other_look(index)
		if other >= 0:
			var o: Vector2 = _fingers[other]["at"]
			var before := maxf(o.distance_to(f["at"]), 20.0)
			var after := maxf(o.distance_to(at), 20.0)
			chaser.zoom_by(before / after)
			relative *= 0.5
		f["at"] = at
		chaser.look_by(relative / maxf(size.y, 1.0))


func _other_look(index: int) -> int:
	for i: int in _fingers:
		if i != index and _fingers[i]["role"] == "look":
			return i
	return -1


## Lets go of everything, for when the app loses focus mid-gesture.
func reset() -> void:
	_fingers.clear()
	_stick_finger = -1
	if chaser:
		chaser.move_input = Vector2.ZERO
		chaser.move_fast = false
	queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		reset()


func _draw() -> void:
	var held := _stick_finger >= 0
	if held or pads_visible:
		var base := _stick_base if held else _rest()
		var knob := _stick_knob if held else base
		var a := 0.62 if held else 0.34
		draw_circle(base, STICK, Color(0.0, 0.0, 0.0, 0.20))
		draw_arc(base, STICK, 0.0, TAU, 64, Color(INK, a), 2.0, true)
		if held and chaser.move_fast:
			draw_arc(base, STICK * 1.12, 0.0, TAU, 64, Color(1.0, 0.74, 0.34, 0.85), 3.0, true)
		draw_circle(knob, STICK * 0.42, Color(INK, a * 0.8), true, -1.0, true)
		if not _used_stick:
			_text(Rect2(base - Vector2(STICK, STICK * 1.55), Vector2(STICK * 2.0, 24.0)), "Walk", 17, Color(INK, 0.9))
	if not pads_visible:
		return
	for i in _pads.size():
		var p := _pads[i]
		var r := pad_rect(i)
		var down := false
		for k: int in _fingers:
			down = down or (_fingers[k]["role"] == "pad" and _fingers[k]["pad"] == i)
		var on: bool = _on.get(p["id"], false)
		var box := StyleBoxFlat.new()
		box.bg_color = Color(INK, 0.94) if on else (Color(0.30, 0.34, 0.37, 0.90) if down else PANEL)
		box.set_corner_radius_all(9)
		draw_style_box(box, r)
		_text(r, p["text"], 19, Color(0.05, 0.06, 0.07) if on else INK)


func _text(r: Rect2, text: String, font_size: int, color: Color) -> void:
	var font := get_theme_default_font()
	var y := r.position.y + r.size.y * 0.5 + (font.get_ascent(font_size) - font.get_descent(font_size)) * 0.5
	draw_string(font, Vector2(r.position.x, y), text, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, font_size, color)
