extends RefCounted
## A small drawing helper: canvas-style calls (fills, outlines, a transform
## stack) on top of a CanvasItem's draw_* methods.
##
## Sprites are written in tile units. The pen turns them into screen pixels
## itself instead of scaling the node, so antialiased edges stay about one
## pixel wide however large a tile is drawn.

const OUTLINE := Color("#170d12")
## Default outline width, in tile units.
const LW := 0.09

var ci: CanvasItem
var xf := Transform2D.IDENTITY
## Uniform scale of `xf`: pixels per unit.
var k := 1.0
var alpha := 1.0
var font: Font
var _stack: Array = []


func begin(item: CanvasItem, origin: Vector2, pixels_per_unit: float) -> void:
	ci = item
	xf = Transform2D(0.0, Vector2(pixels_per_unit, pixels_per_unit), 0.0, origin)
	k = pixels_per_unit
	alpha = 1.0
	_stack.clear()


func push() -> void:
	_stack.append(xf)
	_stack.append(k)
	_stack.append(alpha)


func pop() -> void:
	alpha = _stack.pop_back()
	k = _stack.pop_back()
	xf = _stack.pop_back()


func move(x: float, y: float) -> void:
	xf = xf.translated_local(Vector2(x, y))


func turn(angle: float) -> void:
	xf = xf.rotated_local(angle)


func zoom(s: float) -> void:
	xf = xf.scaled_local(Vector2(s, s))
	k *= s


func _c(color: Color) -> Color:
	return color if alpha >= 1.0 else Color(color, color.a * alpha)


func at(x: float, y: float) -> Vector2:
	return xf * Vector2(x, y)


# ------------------------------------------------------------------- shapes

func circle(x: float, y: float, r: float, color: Color) -> void:
	disc_px(xf * Vector2(x, y), r * k, _c(color))


## A filled, antialiased disc at a point in pixels, `r` pixels across.
## Drawn from a baked atlas of discs instead of with draw_circle, which
## builds a 64-sided polygon (192 triangles and two draw calls with its
## antialiased edge) for every circle however small. A disc from the atlas is
## one textured quad, and quads from the same texture batch into one call.
func disc_px(at: Vector2, r: float, color: Color) -> void:
	disc_on(ci, at, r, color)


## The same, on any canvas item.
static func disc_on(ci: CanvasItem, at: Vector2, r: float, color: Color) -> void:
	if r <= 0.0:
		return
	if r * 2.0 > DISC_MAX:
		ci.draw_circle(at, r, color, true, -1.0, true)
		return
	if _disc_tex == null:
		_bake_discs()
	var i: int = _disc_pick[ceili(r * 2.0)]
	var src: Rect2 = _disc_src[i]
	# The atlas disc is the smallest one at least this big; scaling it down
	# by a few percent keeps its edge about a pixel wide.
	var s := r * 2.0 / _disc_d[i]
	var size := src.size * s
	ci.draw_texture_rect_region(_disc_tex, Rect2(at - size * 0.5, size), src, color)


## Disc diameters in the atlas, in pixels: every size to 16, then about 6%
## apart up to DISC_MAX. Larger circles fall back to draw_circle.
const DISC_MAX := 168
static var _disc_tex: ImageTexture
static var _disc_src: Array[Rect2] = []
static var _disc_d: PackedInt32Array
## For each whole diameter up to DISC_MAX, the index of the atlas disc to use.
static var _disc_pick: PackedInt32Array


static func _bake_discs() -> void:
	var sizes := PackedInt32Array()
	for d in range(1, 17):
		sizes.append(d)
	var dd := 16.0
	while dd < DISC_MAX:
		dd = minf(DISC_MAX, ceilf(dd * 1.06))
		sizes.append(int(dd))
	# Shelf packing: each disc gets a cell with a clear pixel on every side, so
	# filtering never reads its neighbor.
	const WIDTH := 1024
	var cells: Array[Rect2i] = []
	var x := 0
	var y := 0
	var row := 0
	for d in sizes:
		var n := d + 4
		if x + n > WIDTH:
			x = 0
			y += row
			row = 0
		cells.append(Rect2i(x, y, n, n))
		x += n
		row = maxi(row, n)
	var atlas := Image.create_empty(WIDTH, y + row, false, Image.FORMAT_RGBA8)
	atlas.fill(Color(1, 1, 1, 0))
	_disc_src.clear()
	for k in sizes.size():
		var d := sizes[k]
		var cell := cells[k]
		var n := cell.size.x
		var data := PackedByteArray()
		data.resize(n * n * 4)
		var r := d * 0.5
		var c := n * 0.5
		var i := 0
		for py in n:
			var dy := py + 0.5 - c
			for px in n:
				var dx := px + 0.5 - c
				data[i] = 255
				data[i + 1] = 255
				data[i + 2] = 255
				data[i + 3] = int(clampf(r - sqrt(dx * dx + dy * dy) + 0.5, 0.0, 1.0) * 255.0 + 0.5)
				i += 4
		atlas.blit_rect(Image.create_from_data(n, n, false, Image.FORMAT_RGBA8, data), Rect2i(0, 0, n, n), cell.position)
		# The quad covers the disc and one clear pixel round it.
		_disc_src.append(Rect2(cell.position.x + 1, cell.position.y + 1, n - 2, n - 2))
	_disc_d = sizes
	_disc_pick = PackedInt32Array()
	_disc_pick.resize(DISC_MAX + 1)
	var j := 0
	for want in DISC_MAX + 1:
		while sizes[j] < want:
			j += 1
		_disc_pick[want] = j
	_disc_tex = ImageTexture.create_from_image(atlas)


func ring(x: float, y: float, r: float, color: Color, w: float) -> void:
	ci.draw_circle(xf * Vector2(x, y), r * k, _c(color), false, maxf(1.0, w * k), true)


## A filled circle with the house outline.
func blob(x: float, y: float, r: float, color: Color, w: float = LW) -> void:
	var p := xf * Vector2(x, y)
	var px := maxf(1.0, w * k)
	var fill := _c(color)
	if fill.a >= 1.0 and alpha >= 1.0:
		# Opaque: an outline-colored disc with the fill inside it looks the
		# same as a ring drawn over a fill, for two quads.
		disc_px(p, r * k + px * 0.5, OUTLINE)
		disc_px(p, maxf(0.0, r * k - px * 0.5), fill)
		return
	ci.draw_circle(p, r * k, fill)
	ci.draw_circle(p, r * k, _c(OUTLINE), false, px, true)


func arc(x: float, y: float, r: float, a0: float, a1: float, color: Color, w: float) -> void:
	var rot := xf.get_rotation()
	var n := clampi(int(r * k * absf(a1 - a0) / 3.0) + 4, 6, 48)
	ci.draw_arc(xf * Vector2(x, y), r * k, a0 + rot, a1 + rot, n, _c(color), maxf(1.0, w * k), true)


func line(x1: float, y1: float, x2: float, y2: float, color: Color, w: float, caps: bool = true) -> void:
	var a := xf * Vector2(x1, y1)
	var b := xf * Vector2(x2, y2)
	var px := maxf(1.0, w * k)
	var c := _c(color)
	ci.draw_line(a, b, c, px, true)
	if caps and px >= 3.0:
		disc_px(a, px * 0.5, c)
		disc_px(b, px * 0.5, c)


## An open or closed line through points given in units.
func path(points: PackedVector2Array, color: Color, w: float, closed: bool = false) -> void:
	if points.size() < 2:
		return
	var pts := xf * points
	if closed:
		pts.append(pts[0])
	ci.draw_polyline(pts, _c(color), maxf(1.0, w * k), true)


## A filled polygon. `soft` adds a thin antialiased edge in the same color.
func fill(points: PackedVector2Array, color: Color, soft: bool = true) -> void:
	if points.size() < 3:
		return
	var pts := xf * points
	var c := _c(color)
	ci.draw_colored_polygon(pts, c)
	if soft:
		pts.append(pts[0])
		ci.draw_polyline(pts, c, 1.0, true)


## A filled polygon with the house outline.
func shape(points: PackedVector2Array, color: Color, w: float = LW) -> void:
	if points.size() < 3:
		return
	var pts := xf * points
	ci.draw_colored_polygon(pts, _c(color))
	pts.append(pts[0])
	ci.draw_polyline(pts, _c(OUTLINE), maxf(1.0, w * k), true)


## An axis-aligned rectangle. Only correct while the pen is not rotated.
func rect(x: float, y: float, w: float, h: float, color: Color) -> void:
	ci.draw_rect(Rect2(xf * Vector2(x, y), Vector2(w, h) * k), _c(color))


## A rectangle with its edges rounded to whole pixels, so neighbors meet with
## no gap and no overlap. Only correct while the pen is not rotated.
func cell(x: float, y: float, w: float, h: float, color: Color) -> void:
	# floor(v + 0.5), not round(): it rounds halves the same way wherever the
	# origin sits, so the terrain's bands, painted with whole-pixel offsets,
	# meet exactly.
	var half := Vector2(0.5, 0.5)
	var a := (xf * Vector2(x, y) + half).floor()
	var b := (xf * Vector2(x + w, y + h) + half).floor()
	ci.draw_rect(Rect2(a, b - a), _c(color))


func text(x: float, y: float, s: String, size_px: float, color: Color, outline_px: float = 0.0) -> void:
	var size := maxi(6, roundi(size_px))
	var width := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var p := xf * Vector2(x, y) + Vector2(-width * 0.5, (font.get_ascent(size) - font.get_descent(size)) * 0.5)
	if outline_px > 0.0:
		ci.draw_string_outline(font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, maxi(1, roundi(outline_px)), _c(OUTLINE))
	ci.draw_string(font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, _c(color))


## A texture centered on a point given in units, `size_px` pixels square.
func image(x: float, y: float, tex: Texture2D, size_px: float) -> void:
	var c := xf * Vector2(x, y)
	ci.draw_texture_rect(tex, Rect2(c - Vector2(size_px, size_px) * 0.5, Vector2(size_px, size_px)), false, Color(1, 1, 1, alpha))


## Dashes along a line through points given in units. `on` and `off` are dash
## and gap lengths; `phase` slides the pattern along the line. All the dashes
## go to the renderer as one batch of square-ended segments: a long route is
## one draw call, not one per dash.
func dashes(points: PackedVector2Array, on: float, off: float, phase: float, color: Color, w: float) -> void:
	var segs := dash_segments(points, on, off, phase)
	if not segs.is_empty():
		ci.draw_multiline(segs, _c(color), maxf(1.0, w * k), true)


## The dash ends of `dashes`, in pixels, two points a dash: draw them as many
## times as needed (an outline under a color) without working them out again.
func dash_segments(points: PackedVector2Array, on: float, off: float, phase: float) -> PackedVector2Array:
	var segs := PackedVector2Array()
	var period := on + off
	var pos := fposmod(phase, period)
	for i in points.size() - 1:
		var a := points[i]
		var b := points[i + 1]
		var length := a.distance_to(b)
		if length <= 0.0:
			continue
		var dir := (b - a) / length
		var d := 0.0
		while d < length:
			var left := period - pos
			if pos < on:
				var run := minf(on - pos, length - d)
				segs.append(xf * (a + dir * d))
				segs.append(xf * (a + dir * (d + run)))
			var advance := minf(left, length - d) if pos >= on else minf(on - pos, length - d)
			d += advance
			pos = fposmod(pos + advance, period)
	return segs


## Segments from `dash_segments`, drawn in one call.
func segments(segs: PackedVector2Array, color: Color, w: float) -> void:
	if not segs.is_empty():
		ci.draw_multiline(segs, _c(color), maxf(1.0, w * k), true)


# ------------------------------------------------------------- point makers

static func rrect(x: float, y: float, w: float, h: float, r: float) -> PackedVector2Array:
	return rrect4(x, y, w, h, r, r, r, r)


## A rectangle with a radius per corner: top-left, top-right, bottom-right,
## bottom-left.
static func rrect4(x: float, y: float, w: float, h: float, tl: float, tr: float, br: float, bl: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	_corner(pts, x + tl, y + tl, tl, PI, x, y)
	_corner(pts, x + w - tr, y + tr, tr, PI * 1.5, x + w, y)
	_corner(pts, x + w - br, y + h - br, br, 0.0, x + w, y + h)
	_corner(pts, x + bl, y + h - bl, bl, PI * 0.5, x, y + h)
	return pts


static func _corner(pts: PackedVector2Array, cx: float, cy: float, r: float, a0: float, sx: float, sy: float) -> void:
	if r <= 0.0:
		pts.append(Vector2(sx, sy))
		return
	for i in 5:
		var a := a0 + PI * 0.5 * i / 4.0
		pts.append(Vector2(cx + cos(a) * r, cy + sin(a) * r))


static func ellipse(x: float, y: float, rx: float, ry: float, rot: float = 0.0, n: int = 20) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n:
		var a := TAU * i / n
		pts.append(Vector2(x, y) + Vector2(cos(a) * rx, sin(a) * ry).rotated(rot))
	return pts


## Points of an arc, for building shapes.
static func arc_points(x: float, y: float, r: float, a0: float, a1: float, n: int = 10) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n + 1:
		var a := lerpf(a0, a1, float(i) / n)
		pts.append(Vector2(x + cos(a) * r, y + sin(a) * r))
	return pts


## Points of a quadratic curve, leaving out the start point.
static func curve(from: Vector2, control: Vector2, to: Vector2, n: int = 8) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(1, n + 1):
		var t := float(i) / n
		pts.append(from.lerp(control, t).lerp(control.lerp(to, t), t))
	return pts
