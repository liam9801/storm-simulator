extends Control
## Heading tape with the wind arrow and the storm cell marked on it.

var heading := 0.0
var wind_from := 0.0
var storm := 0.0
var accent := Color.WHITE

const HALF_SPAN := 65.0
const NAMES := {0: "N", 45: "NE", 90: "E", 135: "SE", 180: "S", 225: "SW", 270: "W", 315: "NW"}


func _draw() -> void:
	var font := get_theme_default_font()
	var w := size.x
	for b in range(0, 360, 5):
		var d := wrapf(b - heading, -180.0, 180.0)
		if absf(d) > HALF_SPAN:
			continue
		var x := w * (0.5 + 0.5 * d / HALF_SPAN)
		var a := 1.0 - pow(absf(d) / HALF_SPAN, 3.0)
		var major := NAMES.has(b)
		var h := 9.0 if major else (6.0 if b % 15 == 0 else 3.0)
		draw_line(Vector2(x, 0), Vector2(x, h), Color(1, 1, 1, a * (0.9 if major else 0.45)), 1.0, true)
		if major:
			var text: String = NAMES[b]
			var tw := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
			draw_string(font, Vector2(x - tw * 0.5, 26), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(1, 1, 1, a * 0.9))
	_marker(storm, accent, "storm", font)
	_marker(wind_from, Color(0.75, 0.86, 0.95), "wind", font)
	draw_line(Vector2(w * 0.5, -5), Vector2(w * 0.5, 12), Color.WHITE, 2.0, true)


func _marker(bearing: float, color: Color, text: String, font: Font) -> void:
	var d := wrapf(bearing - heading, -180.0, 180.0)
	var x := size.x * (0.5 + 0.5 * clampf(d / HALF_SPAN, -1.0, 1.0))
	draw_colored_polygon(PackedVector2Array([Vector2(x - 5, 34), Vector2(x + 5, 34), Vector2(x, 29)]), color)
	var tw := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
	draw_string(font, Vector2(clampf(x - tw * 0.5, 0.0, size.x - tw), 47), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, color)
