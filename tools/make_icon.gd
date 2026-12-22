extends SceneTree
## Renders the App Store icon: the Prospector rig taking off through a field
## of stars, drawn with the game's own sprites. 1024 x 1024, square
## (iOS rounds the corners itself) and with no alpha channel, which App
## Store Connect requires. Needs a renderer, so not --headless:
##
##   godot --path . --rendering-driver opengl3 --script res://tools/make_icon.gd
##       -- [look] [out.png]
##
## `look` is one of LOOKS (default ICON, the one the app ships with); `all`
## writes every look into the folder named by out (default user://icons).

const S = preload("res://game/sprites.gd")
const Pen = preload("res://game/pen.gd")
const Rng = preload("res://sim/rng.gd")

const SIZE := 1024
## The look the app ships with.
const ICON := "fly"
## Each look: the rig's pose keys, plus `fly` (lifted off, thrusters lit).
const LOOKS := {
	"open": {"look": Vector2(0.0, 0.15)},
	"smile": {"look": Vector2(0.0, 0.1), "smile": 1.0, "tilt": -0.06},
	"wave": {"look": Vector2(0.35, 0.05), "smile": 1.0, "wave": 1.0, "leg": 1, "wag": 0.6, "tilt": -0.08},
	"caw": {"look": Vector2(0.0, -0.5), "caw": 0.85, "tilt": 0.05, "pad": true},
	"fly": {"look": Vector2(0.0, -0.6), "smile": 1.0, "fly": true, "tilt": 0.12, "gun": false},
}

const TOP := Color("#0c0e22")
const MID := Color("#171338")
const LOW := Color("#241640")
const ROCK := Color("#3d2b31")
const REGOLITH := Color("#6a4b40")
const RIM := Color("#94664f")


class Canvas extends Control:
	var look: Dictionary
	var pen := Pen.new()

	func _draw() -> void:
		var w := float(SIZE)
		var fly := bool(look.get("fly", false))
		draw_polygon(
			PackedVector2Array([Vector2(0, 0), Vector2(w, 0), Vector2(w, w * 0.62), Vector2(0, w * 0.62)]),
			PackedColorArray([TOP, TOP, MID, MID]))
		draw_polygon(
			PackedVector2Array([Vector2(0, w * 0.62), Vector2(w, w * 0.62), Vector2(w, w), Vector2(0, w)]),
			PackedColorArray([MID, MID, LOW, LOW]))
		# A far-off planet up in the corner.
		# Top left when the rig waves toward the top right.
		var px := 0.16 if look.get("wave", 0.0) > 0.0 else 0.84
		Pen.disc_on(self, Vector2(w * px, w * 0.19), w * 0.1, Color("#2a1f52"))
		Pen.disc_on(self, Vector2(w * (px + 0.015), w * 0.18), w * 0.083, Color("#35286a"))
		# Stars: many faint dots, a few bright ones, and four big glints.
		for i in 150:
			var r := _hash(i) & 0x3FFFFFFF
			var at := Vector2((r % 1000) / 1000.0 * w, ((r >> 10) % 1000) / 1000.0 * w * (1.0 if fly else 0.8))
			var color := Color("#ffe9c4") if i % 4 == 0 else Color("#cfd6ff")
			color.a = 0.35 + ((r >> 20) % 60) / 100.0
			Pen.disc_on(self, at, 7.0 if i % 11 == 0 else 3.5, color)
		for g: Vector3 in [Vector3(0.16, 0.15, 1.0), Vector3(0.9, 0.42, 0.7), Vector3(0.1, 0.55, 0.6), Vector3(0.62, 0.08, 0.55)]:
			_glint(Vector2(g.x * w, g.y * w), g.z * 34.0)
		var k := 172.0
		var feet := Vector2(w * 0.5, w * 0.87)
		if not fly:
			# The rock's curved top, a lit rim, loose regolith.
			pen.begin(self, feet, k)
			var ground := Pen.arc_points(0, 26.0, 26.0, PI * 1.25, PI * 1.75, 48)
			ground.append(Vector2(5, 8))
			ground.append(Vector2(-5, 8))
			pen.fill(ground, Pen.OUTLINE, false)
			var rim := Pen.arc_points(0, 26.08, 25.92, PI * 1.25, PI * 1.75, 48)
			rim.append(Vector2(5, 8))
			rim.append(Vector2(-5, 8))
			pen.fill(rim, RIM, false)
			var body := Pen.arc_points(0, 26.3, 25.95, PI * 1.25, PI * 1.75, 48)
			body.append(Vector2(5, 8))
			body.append(Vector2(-5, 8))
			pen.fill(body, ROCK, false)
			for i in 14:
				var h := _hash(i + 500)
				var x := -3.8 + (h % 1000) / 1000.0 * 7.6
				var y := 0.6 + ((h >> 10) % 1000) / 1000.0 * 1.6 + 26.0 - sqrt(26.0 * 26.0 - x * x)
				pen.circle(x, y, 0.22 + ((h >> 20) % 4) * 0.07, Color(REGOLITH, 0.7))
		else:
			feet.y = w * 0.8
		if look.get("wave", 0.0) > 0.0:
			# Room for the raised leg.
			feet.x -= w * 0.07
		pen.begin(self, feet, k)
		var pose := {
			"t": 0.0, "hull_frac": 1.0, "gun_flash": 0.0, "gun_angle": 0.0,
			"thrust": 1.0 if fly else 0.0, "lift": 0.0, "alarm": false,
			"kind": "prospector", "sparkle": true,
		}
		pose.merge(look, true)
		S.rig(pen, 0.0, 0.0, pose)
		if look.get("wave", 0.0) > 0.0:
			# Motion marks beside the waving foot.
			var s := float(look.get("leg", 1))
			for j in 2:
				var r := 0.55 + j * 0.3
				pen.arc(s * 2.55, -3.55, r, -PI * 0.5 - 0.5, -PI * 0.5 + 0.5, Color(S.YELLOW, 0.85 - j * 0.3), 0.11)

	## A four-point sparkle `r` pixels long.
	func _glint(at: Vector2, r: float) -> void:
		var c := Color("#fff3d6")
		for a: float in [0.0, PI * 0.5]:
			var d := Vector2(cos(a), sin(a)) * r
			var n := Vector2(-d.y, d.x) * 0.12
			draw_colored_polygon(PackedVector2Array([at - d, at + n, at + d, at - n]), c)
		Pen.disc_on(self, at, r * 0.22, Color.WHITE)

	static func _hash(i: int) -> int:
		var h := Rng.imul(i, 374761393) ^ 0x5bd1e995
		h = Rng.imul(h ^ (h >> 13), 1274126177)
		return h ^ (h >> 16)


var _jobs: Array = []
var _frames := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var which := args[0] if args.size() > 0 else ICON
	if which == "all":
		var dir := args[1] if args.size() > 1 else "user://icons"
		DirAccess.make_dir_recursive_absolute(dir)
		for name: String in LOOKS:
			_jobs.append([name, "%s/%s.png" % [dir, name]])
	elif LOOKS.has(which):
		_jobs.append([which, args[1] if args.size() > 1 else "res://art/app_icon.png"])
	else:
		push_error("unknown look %s; one of %s or all" % [which, LOOKS.keys()])
		quit(1)
		return
	for job: Array in _jobs:
		var vp := SubViewport.new()
		vp.size = Vector2i(SIZE, SIZE)
		vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		var canvas := Canvas.new()
		canvas.look = LOOKS[job[0]]
		canvas.size = Vector2(SIZE, SIZE)
		vp.add_child(canvas)
		root.add_child(vp)
		job.append(vp)


func _process(_dt: float) -> bool:
	_frames += 1
	if _frames < 3:
		return false
	for job: Array in _jobs:
		var img: Image = job[2].get_texture().get_image()
		img.convert(Image.FORMAT_RGB8)
		img.save_png(job[1])
		print("%s: %s" % [job[0], job[1]])
	return true
