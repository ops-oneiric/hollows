extends RefCounted
## The rig's paint jobs (data/paints.json): three hull colors, and for most a
## pattern cut to the hull's shape. One paint fits every rig; the fittings
## (drills, armor, haze) still tell the rigs apart.

const Pen = preload("res://game/pen.gd")
const Progress = preload("res://game/progress.gd")

## The paint the player's rigs wear everywhere, or "" for their own colors.
static var worn := ""

## Below this the belly band covers the hull.
const BAND := -1.72
## Where the assistant's eye sits. Patterns are laid out round it.
const EYE := Vector2(0, -2.45)

static var _looks := {}
static var _marks := {}


## A paint's look: {hull: [body, band, stripe], ink, pattern}, or {} for a
## rig's own colors.
static func look(id: String) -> Dictionary:
	if id == "":
		return {}
	if not _looks.has(id):
		var p := Progress.paint(id)
		_looks[id] = {} if p.is_empty() else {
			"hull": [Color(String(p.body)), Color(String(p.band)), Color(String(p.stripe))],
			"ink": Color(String(p.get("ink", p.stripe))),
			"pattern": String(p.get("pattern", "")),
		}
	return _looks[id]


## A pattern's shapes in the hull's own units, cut to its outline: pairs of
## [polygon, second], where `second` shapes take the stripe color instead of
## the ink. Worked out once each.
static func marks(pattern: String, hull: PackedVector2Array) -> Array:
	if not _marks.has(pattern):
		var top := PackedVector2Array([Vector2(-3, -5), Vector2(3, -5), Vector2(3, BAND), Vector2(-3, BAND)])
		var room := Geometry2D.intersect_polygons(hull, top)
		var out := []
		for raw: Array in _draft(pattern):
			for part in room:
				for cut in Geometry2D.intersect_polygons(part, raw[0]):
					out.append([cut, raw[1]])
		_marks[pattern] = out
	return _marks[pattern]


static func _draft(pattern: String) -> Array:
	var out := []
	var ink := func(points: PackedVector2Array) -> void: out.append([points, false])
	var second := func(points: PackedVector2Array) -> void: out.append([points, true])
	match pattern:
		"patches":
			for r: Array in [[-1.5, -3.1, 0.75, 0.6, 0.12], [0.75, -2.35, 0.8, 0.5, -0.1], [0.45, -3.65, 0.7, 0.42, 0.18]]:
				ink.call(Transform2D(r[4], Vector2(r[0], r[1])) * Pen.rrect(0, 0, r[2], r[3], 0.06))
		"slants":
			for j in range(-4, 5):
				var x := j * 0.86
				ink.call(PackedVector2Array([Vector2(x, -3.7), Vector2(x + 0.42, -3.7), Vector2(x - 0.6, BAND), Vector2(x - 1.02, BAND)]))
		"checks":
			for i in 8:
				for j in 5:
					if (i + j) % 2 == 0:
						var at := Vector2(-1.8 + i * 0.45, BAND - (j + 1) * 0.45)
						ink.call(PackedVector2Array([at, at + Vector2(0.45, 0), at + Vector2(0.45, 0.45), at + Vector2(0, 0.45)]))
		"racing":
			for s: float in [-1.0, 1.0]:
				ink.call(_box(s * 0.93, 0.34))
				ink.call(_box(s * 1.28, 0.1))
		"blotches":
			for e: Array in [[-1.2, -2.95, 0.42, 0.34, 0.5], [-0.98, -2.62, 0.26, 0.24, 0.0], [1.25, -2.15, 0.44, 0.33, -0.3],
					[0.5, -3.45, 0.42, 0.24, 0.1], [-1.35, -1.85, 0.34, 0.22, 0.0], [1.35, -3.0, 0.18, 0.15, 0.0]]:
				ink.call(Pen.ellipse(e[0], e[1], e[2], e[3], e[4]))
		"flames":
			for layer in 2:
				var tall := [1.35, 0.7][layer] as float
				var wide := [0.36, 0.2][layer] as float
				for f: Array in [[-1.42, 0.8], [-0.86, 1.05], [-0.3, 0.6], [0.3, 0.6], [0.86, 1.05], [1.42, 0.8]]:
					var x: float = f[0]
					var h: float = tall * f[1]
					var lick := PackedVector2Array([Vector2(x - wide, BAND + 0.1)])
					lick.append_array(Pen.curve(Vector2(x - wide, BAND + 0.1), Vector2(x - wide, BAND - h * 0.55), Vector2(x + 0.1, BAND - h)))
					lick.append_array(Pen.curve(Vector2(x + 0.1, BAND - h), Vector2(x + wide * 0.7, BAND - h * 0.4), Vector2(x + wide, BAND + 0.1)))
					(ink if layer == 0 else second).call(lick)
		"stars":
			for s: Array in [[-1.2, -2.85, 0.26], [1.2, -2.3, 0.28], [0.62, -3.3, 0.16], [-0.6, -3.28, 0.12], [-1.15, -2.1, 0.13], [1.12, -2.95, 0.12]]:
				var star := PackedVector2Array()
				for i in 10:
					star.append(Vector2(s[0], s[1]) + Vector2.from_angle(-PI / 2.0 + i * PI / 5.0) * float(s[2]) * (1.0 if i % 2 == 0 else 0.45))
				ink.call(star)
		"claws":
			for s: float in [-1.0, 1.0]:
				for y: float in [-2.95, -2.45, -1.98]:
					ink.call(PackedVector2Array([Vector2(s * 1.8, y - 0.2), Vector2(s * 1.25, y - 0.08), Vector2(s * 0.82, y + 0.1), Vector2(s * 1.25, y + 0.1), Vector2(s * 1.8, y + 0.1)]))
				ink.call(PackedVector2Array([Vector2(s * 0.3, -3.7), Vector2(s * 0.62, -3.7), Vector2(s * 0.52, -3.0)]))
			ink.call(PackedVector2Array([Vector2(-0.14, -3.7), Vector2(0.14, -3.7), Vector2(0, -3.18)]))
		"diamonds":
			for i in range(-3, 4):
				for j in 4:
					var c := Vector2(i * 0.6 + (0.3 if j % 2 == 1 else 0.0), -1.95 - j * 0.42)
					ink.call(PackedVector2Array([c + Vector2(0, -0.2), c + Vector2(0.15, 0), c + Vector2(0, 0.2), c + Vector2(-0.15, 0)]))
		"plates":
			for y: float in [-2.95, -2.3]:
				ink.call(PackedVector2Array([Vector2(-2, y - 0.035), Vector2(2, y - 0.035), Vector2(2, y + 0.035), Vector2(-2, y + 0.035)]))
			for s: float in [-1.0, 1.0]:
				ink.call(PackedVector2Array([Vector2(s * 0.95 - 0.035, -2.95), Vector2(s * 0.95 + 0.035, -2.95), Vector2(s * 0.95 + 0.035, BAND), Vector2(s * 0.95 - 0.035, BAND)]))
				for at: Vector2 in [Vector2(1.18, -2.72), Vector2(1.44, -2.52), Vector2(1.18, -2.06), Vector2(1.46, -1.94), Vector2(0.62, -3.15)]:
					second.call(Pen.ellipse(at.x * s, at.y, 0.07, 0.07, 0.0, 10))
		"icicles":
			ink.call(PackedVector2Array([Vector2(-2, -3.8), Vector2(2, -3.8), Vector2(2, -3.05), Vector2(-2, -3.05)]))
			for d: Array in [[-1.5, 0.75], [-1.16, 0.4], [-0.86, 0.95], [-0.5, 0.35], [0.0, 0.2], [0.5, 0.4], [0.84, 0.7], [1.15, 1.0], [1.5, 0.5]]:
				ink.call(PackedVector2Array([Vector2(d[0] - 0.19, -3.1), Vector2(d[0] + 0.19, -3.1), Vector2(d[0], -3.1 + d[1])]))
		"rings":
			for r: float in [0.86, 1.16, 1.46]:
				# Three arcs a ring: a closed one would lose its hole when cut.
				for part in 3:
					out.append_array(_ribbon(Pen.arc_points(EYE.x, EYE.y, r, part * TAU / 3.0, (part + 1) * TAU / 3.0, 12), 0.05))
		"cracks":
			for z: Array in [[-1.75, -3.0, -1.4, -2.75, -1.5, -2.4, -1.0, -2.2, -1.1, -1.7], [-1.4, -2.75, -0.95, -2.95, -0.8, -3.6],
					[1.8, -2.75, 1.35, -2.6, 1.25, -2.2, 0.85, -2.05, 0.95, -1.7], [1.35, -2.6, 1.0, -2.95, 1.05, -3.4], [1.25, -2.2, 1.7, -1.95]]:
				var line := PackedVector2Array()
				for i in range(0, z.size(), 2):
					line.append(Vector2(z[i], z[i + 1]))
				out.append_array(_ribbon(line, 0.06))
		"waves":
			for j in 4:
				var line := PackedVector2Array()
				for i in 25:
					var x := -1.9 + i * 3.8 / 24.0
					line.append(Vector2(x, -1.95 - j * 0.42 + sin(x * 5.0 + j * 1.3) * 0.09))
				out.append_array(_ribbon(line, 0.055))
		"cells":
			for i in range(-3, 4):
				for j in 5:
					var c := Vector2(i * 0.52 + (0.26 if j % 2 == 1 else 0.0), -1.85 - j * 0.45)
					var ring := PackedVector2Array()
					for a in 7:
						ring.append(c + Vector2.from_angle(PI / 6.0 + a * PI / 3.0) * 0.29)
					out.append_array(_ribbon(ring.slice(0, 5), 0.03))
		"facets":
			for f: Array in [[-1.8, -2.4, -1.0, -3.2, -0.9, -2.2], [-1.0, -3.2, -0.2, -3.7, 0.1, -3.1], [0.9, -2.3, 1.0, -3.3, 1.8, -2.6],
					[-1.3, -1.7, -0.9, -2.2, -0.6, -1.7], [1.8, -2.6, 1.3, -1.7, 1.8, -1.7]]:
				ink.call(PackedVector2Array([Vector2(f[0], f[1]), Vector2(f[2], f[3]), Vector2(f[4], f[5])]))
	return out


static func _box(x: float, w: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(x - w / 2.0, -3.8), Vector2(x + w / 2.0, -3.8), Vector2(x + w / 2.0, BAND), Vector2(x - w / 2.0, BAND)])


## A line given a width, as polygons.
static func _ribbon(line: PackedVector2Array, half: float) -> Array:
	return Geometry2D.offset_polyline(line, half, Geometry2D.JOIN_MITER, Geometry2D.END_BUTT).map(
		func(p: PackedVector2Array) -> Array: return [p, false])
