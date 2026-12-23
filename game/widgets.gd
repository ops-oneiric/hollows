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


## The flat icons' outlines on a 20-unit square, with their fill colors.
const SHAPES := {
	"ore": [[10, 2, 18, 10, 10, 18, 2, 10], "#7b93ff"],
	"amber": [[6, 3, 14, 3, 18, 10, 10, 18, 2, 10], "#ffb300"],
	"power": [[11, 1, 4, 11, 9, 11, 8, 19, 16, 8, 11, 8], "#ffd23f"],
	"hull": [[10, 2, 17, 5, 17, 10, 16, 13.5, 13.5, 16.5, 10, 18, 6.5, 16.5, 4, 13.5, 3, 10, 3, 5], "#ff9a3c"],
}
static var _textures := {}


## An icon as a texture, for text that carries icons inline (rich text and
## button icons). Drawn once at 48 px with the same outline as `Icon`.
static func icon_texture(kind: String) -> Texture2D:
	if _textures.has(kind):
		return _textures[kind]
	var shape: Array = SHAPES.get(kind, SHAPES.ore)
	var px := 48
	var k := px / 20.0
	var pts := PackedVector2Array()
	var raw: Array = shape[0]
	for i in range(0, raw.size(), 2):
		pts.append(Vector2(raw[i], raw[i + 1]) * k)
	var fill := Color(String(shape[1]))
	var img := Image.create(px, px, false, Image.FORMAT_RGBA8)
	for y in px:
		for x in px:
			var q := Vector2(x + 0.5, y + 0.5)
			var d := INF
			for i in pts.size():
				var c := Geometry2D.get_closest_point_to_segment(q, pts[i], pts[(i + 1) % pts.size()])
				d = minf(d, q.distance_to(c))
			var ink := clampf(k + 0.5 - d, 0.0, 1.0)
			if Geometry2D.is_point_in_polygon(q, pts):
				img.set_pixel(x, y, fill.lerp(INK, ink))
			else:
				img.set_pixel(x, y, Color(INK, ink))
	var tex := ImageTexture.create_from_image(img)
	_textures[kind] = tex
	return tex


## A flat icon with the house outline: "hull", "ore", "amber", "power", "pause",
## "gear", "help", "cup", "medal", "nest", "dot", or a tick box: "box" (empty) or "check".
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
			"gear":
				# Eight teeth round a ring, with a hole.
				var c := size / 2.0
				var teeth := PackedVector2Array()
				for i in 32:
					var a := float(i) / 32.0 * TAU + PI / 16.0
					var r := size.x * (0.46 if (i / 2) % 2 == 0 else 0.34)
					teeth.append(c + Vector2(cos(a), sin(a)) * r)
				draw_colored_polygon(teeth, Color("#f4efff"))
				teeth.append(teeth[0])
				draw_polyline(teeth, INK, maxf(1.5, 1.6 * k), true)
				draw_circle(c, size.x * 0.14, INK, true, -1.0, true)
				return
			"help":
				var c := size / 2.0
				draw_circle(c, size.x * 0.46, Color("#f4efff"), true, -1.0, true)
				draw_circle(c, size.x * 0.46, INK, false, maxf(1.5, 1.6 * k), true)
				var font := get_theme_default_font()
				var px := int(size.y * 0.72)
				var w := font.get_string_size("?", HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
				draw_string(font, Vector2(c.x - w / 2.0, c.y + px * 0.36), "?", HORIZONTAL_ALIGNMENT_LEFT, -1, px, INK)
				return
			"nest":
				# A sleeping pod: a dark shell ringed with eggs, a pale heart.
				var c := size / 2.0
				draw_circle(c, size.x * 0.46, Color("#12332f"), true, -1.0, true)
				draw_circle(c, size.x * 0.46, INK, false, maxf(1.5, 1.6 * k), true)
				for j in 5:
					var a := float(j) / 5.0 * TAU - PI / 2.0
					draw_circle(c + Vector2(cos(a), sin(a)) * size.x * 0.27, size.x * 0.1, Color("#5ff0c0"), true, -1.0, true)
				draw_circle(c, size.x * 0.13, Color("#b4ffe6"), true, -1.0, true)
				return
			"cup":
				# A trophy: two handles, a bowl, a stem and a foot.
				var line := maxf(1.5, 1.6 * k)
				for side: float in [-1.0, 1.0]:
					var ear := Vector2(10.0 + side * 6.0, 6.5) * k
					draw_arc(ear, 2.6 * k, 0.0, TAU, 20, INK, 1.6 * k + line * 1.6, true)
					draw_arc(ear, 2.6 * k, 0.0, TAU, 20, Color("#ffd23f"), 1.6 * k, true)
				var cup := PackedVector2Array([
					Vector2(4.5, 2.5), Vector2(15.5, 2.5), Vector2(15, 7.5), Vector2(13.5, 10.5), Vector2(11.2, 12),
					Vector2(11.2, 14.5), Vector2(14.5, 15.5), Vector2(14.5, 18), Vector2(5.5, 18), Vector2(5.5, 15.5),
					Vector2(8.8, 14.5), Vector2(8.8, 12), Vector2(6.5, 10.5), Vector2(5, 7.5),
				])
				cup = Transform2D(0.0, Vector2(k, k), 0.0, Vector2.ZERO) * cup
				draw_colored_polygon(cup, Color("#ffd23f"))
				cup.append(cup[0])
				draw_polyline(cup, INK, line, true)
				return
			"medal":
				# A gold disc on two ribbon tails, with a star.
				var line := maxf(1.5, 1.6 * k)
				for side: float in [-1.0, 1.0]:
					var tail := PackedVector2Array([Vector2(10 + side * 1.0, 10), Vector2(10 + side * 5.5, 10),
						Vector2(10 + side * 6.5, 18.5), Vector2(10 + side * 4.0, 16.8), Vector2(10 + side * 2.0, 18.5)])
					tail = Transform2D(0.0, Vector2(k, k), 0.0, Vector2.ZERO) * tail
					draw_colored_polygon(tail, Color("#ff7a3c"))
					tail.append(tail[0])
					draw_polyline(tail, INK, line, true)
				var c := Vector2(10, 7.8) * k
				draw_circle(c, 6.4 * k, Color("#ffd23f"), true, -1.0, true)
				draw_circle(c, 6.4 * k, INK, false, line, true)
				var star := PackedVector2Array()
				for i in 10:
					star.append(c + Vector2.from_angle(-PI / 2.0 + i * PI / 5.0) * k * (3.9 if i % 2 == 0 else 1.7))
				draw_colored_polygon(star, INK)
				return
			"box", "check":
				var r := Rect2(size * 0.08, size * 0.84)
				var on := kind == "check"
				draw_rect(r, Color("#ffd23f") if on else Color(1, 1, 1, 0.06))
				draw_rect(r, INK if on else Color("#f4efff"), false, maxf(1.5, 2.0 * k), true)
				if on:
					var tick := PackedVector2Array([Vector2(5, 10.5), Vector2(8.5, 14), Vector2(15, 6.5)])
					draw_polyline(Transform2D(0.0, Vector2(k, k), 0.0, Vector2.ZERO) * tick, INK, maxf(2.0, 2.6 * k), true)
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


## A rig, drawn with the same sprite the game uses, standing in the box.
class RigIcon extends Control:
	var kind := ""
	## A paint job's id to show it in, "" for its own colors; null for the
	## player's pick.
	var paint: Variant = null
	var _pen := Pen.new()

	func _init(p_kind: String, px: float = 34.0, p_paint: Variant = null) -> void:
		kind = p_kind
		paint = p_paint
		custom_minimum_size = Vector2(px, px)
		size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		_pen.begin(self, Vector2(size.x / 2.0, size.y * 0.97), size.y / 5.2)
		var pose := {
			"t": 0.0, "hull_frac": 1.0, "gun_flash": 0.0, "gun_angle": 0.0,
			"thrust": 0.0, "lift": 0.0, "alarm": false, "kind": kind,
		}
		if paint != null:
			pose.paint = String(paint)
		S.rig(_pen, 0.0, 0.0, pose)


## A rock's small picture and its worth, worked out once per rock: digging one
## out of its seed takes a few milliseconds, and drawing it tile by tile adds
## thousands of shapes to every frame it is on show.
class RockPicture extends RefCounted:
	const C = preload("res://sim/consts.gd")
	const Gen = preload("res://sim/gen.gd")
	const Content = preload("res://sim/content.gd")
	## Pixels a tile. A thumbnail shows a tile about two pixels wide.
	const PX := 4
	## The rim shows this many pixels past the rock.
	const RIM := 1
	## The rock the workshop and other lists show for each kind.
	const SAMPLE := 7

	static var _made := {}

	var texture: ImageTexture
	var ore_value := 0
	var rows := 1

	static func _key(seed_value: int, id: String, mods: Array) -> String:
		return "%d/%s/%s" % [seed_value, id, ",".join(mods)]

	static func made(seed_value: int, id: String, mods: Array = []) -> bool:
		return _made.has(_key(seed_value, id, mods))

	static func of(seed_value: int, id: String, mods: Array = []) -> RockPicture:
		var key := _key(seed_value, id, mods)
		if not _made.has(key):
			var pic := new()
			pic._make(seed_value, Content.rock(id, mods))
			_made[key] = pic
		return _made[key]

	## Drops every picture but the samples, when a new hand of rocks is made.
	static func forget() -> void:
		for key: String in _made.keys():
			if not key.begins_with("%d/" % SAMPLE):
				_made.erase(key)

	func _make(seed_value: int, def: Content.AsteroidDef) -> void:
		var rock := Gen.generate(seed_value, def)
		var tiles := rock.tiles
		var pal := def.palette
		ore_value = rock.ore_value
		rows = rock.bottom - rock.top + 1
		var img := Image.create_empty(C.W * PX + 2 * RIM, rows * PX + 2 * RIM, false, Image.FORMAT_RGBA8)
		# Clear pixels take the rim's color, so its edge does not darken.
		var rim := Color(pal.rim)
		img.fill(Color(rim, 0.0))
		for i in C.N:
			if tiles[i] != C.VOID:
				img.fill_rect(Rect2i((i % C.W) * PX, (i / C.W - rock.top) * PX, PX + 2 * RIM, PX + 2 * RIM), rim)
		# A Tide rock shows its water creeping up the lowest quarter.
		var line: int = rock.bottom - rows / 4 if pal.has("water") else C.H
		for i in C.N:
			var t := tiles[i]
			if t == C.VOID:
				continue
			var color := Color(pal.regolith if t == C.REGOLITH else pal.rock)
			if i / C.W >= line:
				color = color.lerp(Color(pal.water), 0.75)
			img.fill_rect(Rect2i((i % C.W) * PX + RIM, (i / C.W - rock.top) * PX + RIM, PX, PX), color)
		img.generate_mipmaps()
		texture = ImageTexture.create_from_image(img)


## A small picture of an asteroid on offer: its outline and outer layers only,
## as a prospector would see it from orbit. Nothing inside is shown.
class AsteroidThumb extends Control:
	const C = preload("res://sim/consts.gd")
	var pic: RockPicture

	func _init(p_pic: RockPicture, px: float = 56.0) -> void:
		pic = p_pic
		custom_minimum_size = Vector2(px, px * 1.25)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS

	func _draw() -> void:
		var k := minf(size.x / C.W, size.y / pic.rows)
		var shown := pic.texture.get_size() * k / RockPicture.PX
		draw_texture_rect(pic.texture, Rect2((size - shown) / 2.0, shown), false)


## An on/off switch: a pill with a knob that sits right and shows a tick when
## on, left and empty when off, so the state reads without its colour.
class Switch extends Control:
	const ON := Color("#5ff0c0")
	const OFF := Color("#3a3466")
	var on := false:
		set(v):
			if v != on:
				on = v
				queue_redraw()

	func _init(p_on: bool) -> void:
		on = p_on
		custom_minimum_size = Vector2(44, 26)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var h := size.y
		var r := h / 2.0
		var track := ON if on else OFF
		draw_circle(Vector2(r, r), r, track, true, -1.0, true)
		draw_circle(Vector2(size.x - r, r), r, track, true, -1.0, true)
		draw_rect(Rect2(r, 0, size.x - h, h), track)
		var knob := Vector2(size.x - r if on else r, r)
		draw_circle(knob, r - 3.0, Color("#f4efff"), true, -1.0, true)
		if on:
			var k := (r - 3.0) / 10.0
			draw_polyline(PackedVector2Array([
				knob + Vector2(-5, 0) * k, knob + Vector2(-1.5, 3.5) * k, knob + Vector2(5, -4) * k,
			]), INK, 2.2, true)


## Space behind everything, edge to edge: under the notch, the Dynamic Island
## and the home indicator too. Drawn in screen pixels so stars stay crisp.
class Starfield extends Control:
	const TOP := Color("#0c0e22")
	const MID := Color("#141230")
	const LOW := Color("#1c1430")

	## How far the camera has climbed, in interface units. Stars drift down
	## at a fraction of it, nearer ones faster; the planet sinks out of sight.
	var scroll := 0.0:
		set(v):
			if v != scroll:
				scroll = v
				queue_redraw()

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
		var up := scroll * dpr
		# Out past the rock the sky darkens toward deep space.
		var deep := clampf(up / (h * 2.0), 0.0, 1.0) * 0.6
		if deep > 0.0:
			draw_rect(Rect2(0, 0, w, h), Color(0.02, 0.02, 0.06, deep))
		var planet := Vector2(w * 0.94, h * 0.17 + up * 0.25)
		if planet.y - s * 0.2 < h:
			Pen.disc_on(self, planet, s * 0.2, Color("#231a44"))
			Pen.disc_on(self, planet + Vector2(s * 0.03, -s * 0.02), s * 0.17, Color("#2c2152"))
		var count := int(w * h / (dpr * dpr) / 1900.0)
		for i in count:
			var r := _hash2(i, 77) & 0x3FFFFFFF
			var depth := 0.1 + ((r >> 26) & 7) / 7.0 * 0.3
			var at := Vector2((r % 1000) / 1000.0 * w, fposmod(((r >> 10) % 1000) / 1000.0 * h + up * depth, h))
			var color := Color("#ffe9c4") if i % 5 == 0 else Color("#cfd6ff")
			color.a = 0.25 + ((r >> 20) % 60) / 100.0
			Pen.disc_on(self, at, (1.6 if i % 17 == 0 else 0.8) * dpr, color)
