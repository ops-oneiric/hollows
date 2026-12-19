extends RefCounted
## Small hand-drawn controls for the status strip and the tray.

const Pen = preload("res://game/pen.gd")
const S = preload("res://game/sprites.gd")

const INK := Color("#170d12")


## A rounded meter, with optional marks along it (the tremor thresholds).
class Bar extends Control:
	var frac := 1.0:
		set(v):
			v = clampf(v, 0.0, 1.0)
			if not is_equal_approx(v, frac):
				frac = v
				queue_redraw()
	var color := Color("#ff9a3c"):
		set(v):
			if v != color:
				color = v
				queue_redraw()
	## Positions of marks, 0..1.
	var marks: Array[float] = []:
		set(v):
			marks = v
			queue_redraw()
	## How many marks have been passed.
	var done := 0:
		set(v):
			if v != done:
				done = v
				queue_redraw()
	var _back := StyleBoxFlat.new()
	var _front := StyleBoxFlat.new()

	func _init() -> void:
		_back.bg_color = INK
		_back.set_corner_radius_all(8)
		_front.set_corner_radius_all(6)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		draw_style_box(_back, Rect2(Vector2.ZERO, size))
		var inner := Rect2(2, 2, size.x - 4, size.y - 4)
		if frac > 0.0:
			_front.bg_color = color
			draw_style_box(_front, Rect2(inner.position, Vector2(maxf(inner.size.y, inner.size.x * frac), inner.size.y)))
		for i in marks.size():
			var x := inner.position.x + inner.size.x * marks[i]
			var passed := i < done
			draw_rect(Rect2(x - 1.5, -3, 3, size.y + 6), Color("#5ff0c0", 0.35) if passed else Color("#f4efff", 0.9))


## A flat icon with the house outline: "hull", "ore", "amber", "power" or "dot".
class Icon extends Control:
	var kind := "ore"

	func _init(p_kind: String, px: float = 18.0) -> void:
		kind = p_kind
		custom_minimum_size = Vector2(px, px)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var k := size.x / 20.0
		var pts: PackedVector2Array
		var color: Color
		match kind:
			"hull":
				pts = PackedVector2Array([
					Vector2(10, 2), Vector2(17, 5), Vector2(17, 10), Vector2(16, 13.5), Vector2(13.5, 16.5), Vector2(10, 18),
					Vector2(6.5, 16.5), Vector2(4, 13.5), Vector2(3, 10), Vector2(3, 5),
				])
				color = Color("#ff9a3c")
			"amber":
				pts = PackedVector2Array([Vector2(6, 3), Vector2(14, 3), Vector2(18, 10), Vector2(10, 18), Vector2(2, 10)])
				color = Color("#ffb300")
			"power":
				pts = PackedVector2Array([
					Vector2(11, 1), Vector2(4, 11), Vector2(9, 11), Vector2(8, 19), Vector2(16, 8), Vector2(11, 8),
				])
				color = Color("#ffd23f")
			"dot":
				draw_circle(size / 2.0, size.x * 0.32, Color("#ff9a3c"))
				draw_circle(size / 2.0, size.x * 0.32, INK, false, 2.0, true)
				return
			_:
				pts = PackedVector2Array([Vector2(10, 2), Vector2(18, 10), Vector2(10, 18), Vector2(2, 10)])
				color = Color("#7b93ff")
		pts = Transform2D(0.0, Vector2(k, k), 0.0, Vector2.ZERO) * pts
		draw_colored_polygon(pts, color)
		pts.append(pts[0])
		draw_polyline(pts, INK, maxf(1.5, 2.0 * k), true)


## A device drawn with the same sprite the game uses.
class DeviceIcon extends Control:
	var id := ""
	var _pen := Pen.new()

	func _init(p_id: String, px: float = 34.0) -> void:
		id = p_id
		custom_minimum_size = Vector2(px, px)
		size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		_pen.begin(self, size / 2.0, size.x * 0.82)
		S.device_icon(_pen, id, 0.6)
