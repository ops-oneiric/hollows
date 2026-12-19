extends RefCounted
## Small hand-drawn controls for the status strip and the tray.

const Pen = preload("res://game/pen.gd")
const S = preload("res://game/sprites.gd")
const Rng = preload("res://sim/rng.gd")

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


## A flat icon with the house outline: "hull", "ore", "amber", "power", "pause" or "dot".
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
			"pause":
				var bar := Vector2(size.x * 0.24, size.y * 0.68)
				for x: float in [0.22, 0.54]:
					var r := Rect2(Vector2(size.x * x, (size.y - bar.y) / 2.0), bar)
					draw_rect(r, Color("#f4efff"))
					draw_rect(r, INK, false, 1.5, true)
				return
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


## A small picture of an asteroid on offer: its outline and outer layers only,
## as a prospector would see it from orbit. Nothing inside is shown.
class AsteroidThumb extends Control:
	const C = preload("res://sim/consts.gd")
	var tiles: PackedByteArray
	var top := 0
	var bottom := 0
	var palette := {}

	func _init(p_tiles: PackedByteArray, p_top: int, p_bottom: int, p_palette: Dictionary, px: float = 56.0) -> void:
		tiles = p_tiles
		top = p_top
		bottom = p_bottom
		palette = p_palette
		custom_minimum_size = Vector2(px, px * 1.25)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var rows := bottom - top + 1
		var k := minf(size.x / C.W, size.y / rows)
		var ox := (size.x - C.W * k) / 2.0
		var oy := (size.y - rows * k) / 2.0
		var rim: Color = palette.rim
		for i in C.N:
			var t := tiles[i]
			if t == C.VOID:
				continue
			draw_rect(Rect2(ox + (i % C.W) * k - k * 0.3, oy + (i / C.W - top) * k - k * 0.3, k * 1.6, k * 1.6), rim)
		for i in C.N:
			var t := tiles[i]
			if t == C.VOID:
				continue
			var color: Color = palette.regolith if t == C.REGOLITH else palette.rock
			draw_rect(Rect2(ox + (i % C.W) * k, oy + (i / C.W - top) * k, k + 0.5, k + 0.5), color)


## Space behind everything, edge to edge: under the notch, the Dynamic Island
## and the home indicator too. Drawn in screen pixels so stars stay crisp.
class Starfield extends Control:
	const TOP := Color("#0c0e22")
	const MID := Color("#141230")
	const LOW := Color("#1c1430")

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_preset(Control.PRESET_FULL_RECT)

	func _ready() -> void:
		resized.connect(queue_redraw)

	static func _hash2(x: int, y: int) -> int:
		var h := Rng.imul(x, 374761393) ^ Rng.imul(y, 668265263)
		h = Rng.imul(h ^ (h >> 13), 1274126177)
		return h ^ (h >> 16)

	func _draw() -> void:
		var dpr := maxf(0.01, get_viewport().get_stretch_transform().get_scale().x)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE / dpr)
		var w := size.x * dpr
		var h := size.y * dpr
		draw_polygon(
			PackedVector2Array([Vector2(0, 0), Vector2(w, 0), Vector2(w, h * 0.6), Vector2(0, h * 0.6)]),
			PackedColorArray([TOP, TOP, MID, MID]))
		draw_polygon(
			PackedVector2Array([Vector2(0, h * 0.6), Vector2(w, h * 0.6), Vector2(w, h), Vector2(0, h)]),
			PackedColorArray([MID, MID, LOW, LOW]))
		# A far-off planet, low enough to clear the status strip, and a field of stars.
		var s := minf(w, h * 0.5)
		var planet := Vector2(w * 0.94, h * 0.17)
		draw_circle(planet, s * 0.2, Color("#231a44"), true, -1.0, true)
		draw_circle(planet + Vector2(s * 0.03, -s * 0.02), s * 0.17, Color("#2c2152"), true, -1.0, true)
		var count := int(w * h / (dpr * dpr) / 1900.0)
		for i in count:
			var r := _hash2(i, 77) & 0x3FFFFFFF
			var at := Vector2((r % 1000) / 1000.0 * w, ((r >> 10) % 1000) / 1000.0 * h)
			var color := Color("#ffe9c4") if i % 5 == 0 else Color("#cfd6ff")
			color.a = 0.25 + ((r >> 20) % 60) / 100.0
			draw_circle(at, (1.6 if i % 17 == 0 else 0.8) * dpr, color, true, -1.0, true)
