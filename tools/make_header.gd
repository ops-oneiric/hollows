extends SceneTree
## Renders the App Store header, Apple's "universal creative asset": the rig
## flying through a field of stars past the six rocks, over the game's name.
## 5244 x 2950, no alpha. Needs a renderer, so not --headless:
##
##   xvfb-run -a godot --path . --rendering-driver opengl3 --script res://tools/make_header.gd -- <out.png> [plain]
##
## `plain` leaves the name off. The App Store crops this one picture wide for
## the page and narrower for search, so all that matters is inside SAFE; the
## rest may be cut off or have the page's own words over it.

const S = preload("res://game/sprites.gd")
const Pen = preload("res://game/pen.gd")
const Content = preload("res://sim/content.gd")
const FONT := preload("res://fonts/Nunito-ExtraBold.ttf")

const SIZE := Vector2(5244, 2950)
const SAFE := Rect2(1921, 660, 1402, 962)
const TOP := Color("#0c0e22")
const MID := Color("#171338")
const LOW := Color("#2a1846")
## The six rocks: id, middle, radius, turn, and how far off (0 near, 1 far).
const ROCKS := [
	["hive", Vector2(1330, 560), 150.0, 0.5, 0.55],
	["tide", Vector2(4560, 1390), 250.0, -0.4, 0.3],
	["hollow", Vector2(3790, 540), 205.0, 0.9, 0.4],
	["ice", Vector2(720, 1290), 330.0, -0.25, 0.15],
	["lava", Vector2(4080, 2330), 470.0, 0.35, 0.0],
	["iron", Vector2(1290, 2440), 590.0, -0.15, 0.0],
]


class Canvas extends Node2D:
	var plain := false
	var pen := Pen.new()
	var dice := RandomNumberGenerator.new()

	func _draw() -> void:
		pen.font = FONT
		dice.seed = 29
		_sky()
		_trail()
		for r: Array in ROCKS:
			_rock(r[0], r[1], r[2], r[3], r[4])
		if not plain:
			_name()
		_rig()

	func _sky() -> void:
		var w := SIZE.x
		var h := SIZE.y
		draw_polygon(PackedVector2Array([Vector2.ZERO, Vector2(w, 0), Vector2(w, h * 0.6), Vector2(0, h * 0.6)]), PackedColorArray([TOP, TOP, MID, MID]))
		draw_polygon(PackedVector2Array([Vector2(0, h * 0.6), Vector2(w, h * 0.6), Vector2(w, h), Vector2(0, h)]), PackedColorArray([MID, MID, LOW, LOW]))
		# Far clouds, faint: violet across the middle, warm behind the rig.
		for cloud: Array in [[Vector2(1200, 900), 1500.0, Color("#4a2f8c"), 0.26], [Vector2(4200, 1500), 1700.0, Color("#3b2a80"), 0.28],
				[Vector2(3500, 300), 1100.0, Color("#1f4a86"), 0.20], [Vector2(2622, 1150), 1250.0, Color("#8a4a5c"), 0.34]]:
			_glow(cloud[0], cloud[1], Color(cloud[2], cloud[3]))
		# Stars: a haze of faint ones, thicker along a band, then bright ones.
		for i in 2600:
			var at := Vector2(dice.randf() * w, dice.randf() * h)
			if i % 2 == 0:
				var along := dice.randf() * 1.2 - 0.1
				at = Vector2(along * w, h * (0.85 - 0.75 * along) + dice.randfn(0.0, 1.0) * h * 0.13)
			var color := Color("#ffe9c4") if i % 4 == 0 else Color("#cfd6ff")
			color.a = dice.randf_range(0.2, 0.8)
			Pen.disc_on(self, at, dice.randf_range(2.5, 5.0) if i % 9 else dice.randf_range(7.0, 11.0), color)
		# The planet, in front of all but the glints.
		Pen.disc_on(self, Vector2(3130, 520), 430, Color("#241b47"))
		Pen.disc_on(self, Vector2(3165, 492), 372, Color("#2d2256"))
		Pen.disc_on(self, Vector2(3205, 460), 290, Color("#352966"))
		for g: Array in [[620, 420, 60], [1840, 330, 48], [2360, 480, 34], [3560, 1010, 44], [4830, 640, 70], [4700, 2050, 46], [330, 2030, 54],
				[2050, 2250, 50], [2950, 2620, 60], [3380, 1790, 34], [1500, 1180, 42], [2700, 190, 40], [4300, 200, 36], [160, 900, 34], [3260, 2130, 40]]:
			_glint(Vector2(g[0], g[1]), g[2])

	func _glow(at: Vector2, r: float, color: Color) -> void:
		var ramp := Gradient.new()
		ramp.offsets = PackedFloat32Array([0.0, 0.25, 0.5, 0.75, 1.0])
		ramp.colors = PackedColorArray([color, Color(color, color.a * 0.72), Color(color, color.a * 0.34), Color(color, color.a * 0.08), Color(color, 0.0)])
		var tex := GradientTexture2D.new()
		tex.gradient = ramp
		tex.fill = GradientTexture2D.FILL_RADIAL
		tex.fill_from = Vector2(0.5, 0.5)
		tex.fill_to = Vector2(1.0, 0.5)
		tex.width = 512
		tex.height = 512
		_kept.append(tex)
		draw_texture_rect(tex, Rect2(at - Vector2(r, r), Vector2(r, r) * 2.0), false)

	var _kept: Array = []

	func _glint(at: Vector2, r: float) -> void:
		var c := Color("#fff3d6")
		_glow(at, r * 1.5, Color(c, 0.22))
		for a: float in [0.0, PI * 0.5]:
			var d := Vector2.from_angle(a) * r
			var n := Vector2(-d.y, d.x) * 0.11
			draw_colored_polygon(PackedVector2Array([at - d, at + n, at + d, at - n]), c)
		Pen.disc_on(self, at, r * 0.2, Color.WHITE)

	## A lumpy rock in its own colors, a little ore showing, fainter if far off.
	func _rock(id: String, at: Vector2, r: float, turn: float, far: float) -> void:
		var look: Dictionary = Content.asteroid(id).palette
		var shade := func(c: Variant) -> Color: return Color(c).lerp(Color("#1a1640"), far * 0.62)
		var seed_at := float(hash(id) % 100)
		var lumpy := func(a: float) -> float:
			return 1.0 + 0.07 * sin(a * 2.0 + seed_at) + 0.045 * sin(a * 5.0 + seed_at * 2.0) + 0.02 * sin(a * 11.0 + seed_at * 3.0)
		var shape := func(grow: float) -> PackedVector2Array:
			var out := PackedVector2Array()
			for i in 140:
				var a := i / 140.0 * TAU
				out.append(at + (Vector2(cos(a) * 0.80, sin(a)) * r * lumpy.call(a) * grow).rotated(turn))
			return out
		draw_colored_polygon(shape.call(1.035 + 5.0 / r), Pen.OUTLINE)
		draw_colored_polygon(shape.call(1.0), shade.call(look.rim))
		draw_colored_polygon(shape.call(0.955), shade.call(look.regolith))
		draw_colored_polygon(shape.call(0.86), shade.call(look.rock))
		var bits := RandomNumberGenerator.new()
		bits.seed = hash(id)
		for i in 26:
			var spot := at + (Vector2.from_angle(bits.randf() * TAU) * sqrt(bits.randf()) * Vector2(0.58, 0.72) * r).rotated(turn)
			Pen.disc_on(self, spot, r * bits.randf_range(0.03, 0.10), shade.call(look.rockAlt) if i % 3 else shade.call(look.hard))
		# Its tunnel, lit from inside.
		var path := PackedVector2Array()
		for p: Vector2 in [Vector2(0.05, 0.17 - lumpy.call(-PI * 0.5)), Vector2(0.05, -0.35), Vector2(-0.3, -0.35), Vector2(-0.3, 0.12), Vector2(0.22, 0.12), Vector2(0.22, 0.45)]:
			path.append(at + (p * Vector2(0.9, 1.0) * r).rotated(turn))
		for layer: Array in [[0.24, shade.call(look.rock).lerp(shade.call(look.glow), 0.10)], [0.17, shade.call(look.rock).lerp(shade.call(look.glow), 0.30)],
				[0.115, shade.call(look.tunnel)]]:
			draw_polyline(path, layer[1], layer[0] * r, true)
			for p in path:
				Pen.disc_on(self, p, layer[0] * r * 0.5, layer[1])
		if look.has("lava") or look.has("water"):
			var pool: Color = shade.call(look.get("lava", look.get("water")))
			_glow(path[5], r * 0.42, Color(pool, 0.6))
			Pen.disc_on(self, path[5], r * 0.13, pool)
		pen.begin(self, at, r * 0.16)
		pen.alpha = 1.0 - far * 0.45
		# Ore, clear of the tunnel.
		var ore := [Vector2(-0.36, -0.55), Vector2(0.44, -0.42), Vector2(0.46, 0.0), Vector2(-0.42, 0.45), Vector2(-0.05, 0.62), Vector2(0.02, -0.08)]
		for i in ore.size():
			var g: Vector2 = (ore[i] / 0.16).rotated(turn)
			S.ore_gem(pen, g.x, g.y, 1 + i % 3, 0.40, 0.0)
		# Somebody is at work on the two nearest.
		if far == 0.0:
			var end := (path[5] - at) / (r * 0.16)
			var top := (path[2] - at) / (r * 0.16)
			if id == "iron":
				pen.push()
				pen.move(end.x, end.y)
				pen.zoom(1.15)
				S.drill_bot(pen, 0, 0, 0.0, 1.0, true, 0.3)
				pen.pop()
				pen.push()
				pen.move(top.x + 0.2, top.y)
				S.hauler(pen, 0, 0, 1.0, [1, 2, 3] as Array[int], 0.2)
				pen.pop()
			else:
				_sleeper("crawler", path[3], path[4], at, r)
		pen.alpha = 1.0

	func _sleeper(id: String, from: Vector2, to: Vector2, at: Vector2, r: float) -> void:
		var def := Content.enemy(id)
		var a := (from - at) / (r * 0.16)
		var b := (to - at) / (r * 0.16)
		var dir := (b - a).normalized()
		pen.push()
		pen.move(a.lerp(b, 0.75).x, a.lerp(b, 0.75).y)
		pen.zoom(1.3)
		var pts := PackedVector2Array()
		for i in def.segments:
			pts.append(-dir * i * def.size * 0.42)
		S.enemy(pen, def, pts, dir, 0.4, 0.0, false, false)
		pen.pop()

	const UNIT := 124.0
	const TILT := 0.20
	## Between the rig's feet.
	const FEET := Vector2(2640, 1235)

	func _rig() -> void:
		var pose := {"t": 0.0, "hull_frac": 1.0, "gun_flash": 0.0, "gun_angle": 0.0, "gun": false, "thrust": 1.0, "lift": 0.0,
			"alarm": false, "kind": "prospector", "sparkle": true, "look": Vector2(0.1, -0.5), "smile": 1.0, "paint": ""}
		pen.begin(self, FEET, UNIT)
		pen.turn(TILT)
		S.rig(pen, 0.0, 0.0, pose)

	## Two ribbons of exhaust, curving away behind the name.
	func _trail() -> void:
		for side: float in [-0.8, 0.8]:
			var from := FEET + (Vector2(side, -0.1) * UNIT).rotated(TILT)
			var back := Vector2(0, 1).rotated(TILT)
			for n in 420:
				var u := n / 420.0
				var bend := Vector2(-1500.0 * u * u, 0.0)
				var spot := from + back * 1500.0 * u + bend + Vector2(dice.randfn(0, 1), dice.randfn(0, 1)) * (10.0 + 80.0 * u)
				var color := Color("#ffb84a").lerp(Color("#ff7f3c"), minf(1.0, u * 4.0)).lerp(Color("#8d7fb0"), clampf(u * 2.2 - 0.25, 0.0, 1.0))
				Pen.disc_on(self, spot, (20.0 + 85.0 * u) * dice.randf_range(0.6, 1.1), Color(color, (0.24 + 0.4 * maxf(0.0, 1.0 - u * 5.0)) * pow(1.0 - u, 1.4)))

	func _name() -> void:
		var words := "DRILLBOT"
		var px := 100
		px = int(px * (SAFE.size.x - 60.0) / FONT.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x)
		var wide := FONT.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		var at := Vector2(SAFE.get_center().x - wide / 2.0, SAFE.end.y - 48.0)
		# As on the home screen: ink round it, and an orange edge below.
		var edge := int(px * 12 / 54.0)
		var drop := Vector2(0, px * 5 / 54.0)
		_glow(SAFE.get_center() + Vector2(0, 330), 1000, Color(TOP, 0.55))
		draw_string_outline(FONT, at + drop, words, HORIZONTAL_ALIGNMENT_LEFT, -1, px, int(edge * 1.55), Color("#170d12"))
		draw_string_outline(FONT, at + drop, words, HORIZONTAL_ALIGNMENT_LEFT, -1, px, edge, Color("#ff9a3c"))
		draw_string(FONT, at + drop, words, HORIZONTAL_ALIGNMENT_LEFT, -1, px, Color("#ff9a3c"))
		draw_string_outline(FONT, at, words, HORIZONTAL_ALIGNMENT_LEFT, -1, px, edge, Color("#170d12"))
		draw_string(FONT, at, words, HORIZONTAL_ALIGNMENT_LEFT, -1, px, Color("#ffd23f"))


func _initialize() -> void:
	_make(OS.get_cmdline_user_args())


func _make(args: PackedStringArray) -> void:
	var view := SubViewport.new()
	# Drawn at twice the size and halved, which smooths every edge.
	view.size = Vector2i(SIZE) * 2
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var canvas := Canvas.new()
	canvas.scale = Vector2(2, 2)
	canvas.plain = args.has("plain")
	view.add_child(canvas)
	root.add_child(view)
	for n in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	var picture := view.get_texture().get_image()
	picture.resize(int(SIZE.x), int(SIZE.y), Image.INTERPOLATE_BILINEAR)
	picture.convert(Image.FORMAT_RGB8)
	picture.save_png(args[0])
	print("saved ", args[0], " ", picture.get_size())
	quit()
