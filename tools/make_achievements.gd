extends SceneTree
## Renders the pictures App Store Connect asks for with each Game Center
## achievement and leaderboard, drawn with the game's own sprites: 1024 x
## 1024, square, with no alpha channel. Game Center shows them in a circle,
## so everything that matters sits inside one. Needs a renderer, so not
## --headless:
##
##   godot --path . --rendering-driver opengl3 --script res://tools/make_achievements.gd
##       -- [folder]
##
## The folder defaults to docs/site/game-center. Files are named after the
## last part of each ID in data/center.json.

const S = preload("res://game/sprites.gd")
const Pen = preload("res://game/pen.gd")
const Content = preload("res://sim/content.gd")
const Center = preload("res://game/center.gd")

const SIZE := 1024
## Each picture's middle colour; the edges are the icon's night sky.
const GLOW := {
	"first_liftoff": "#3b2f86", "first_core": "#1c6b5a", "matriarch": "#1c6b5a", "rime_queen": "#2f7fa8",
	"bore_worm": "#8a2f62", "cinder_mother": "#9a3d1e", "undertow": "#1f5a9a", "hazard_five": "#8f2436",
	"big_haul": "#3a4bb0", "daily_week": "#8a6414", "daily": "#8a6414", "best": "#3a4bb0",
}
const EDGE := Color("#0f0d26")


class Canvas extends Control:
	var what := ""
	var pen := Pen.new()

	func _draw() -> void:
		var w := float(SIZE)
		var mid := Vector2(w, w) / 2.0
		draw_rect(Rect2(0, 0, w, w), EDGE)
		var glow := Color(String(GLOW[what]))
		for i in 40:
			draw_circle(mid, w * 0.52 * (1.0 - i / 40.0), EDGE.lerp(glow, (i + 1) / 40.0), true, -1.0, true)
		for i in 14:
			var a := i * 2.4
			_glint(mid + Vector2(cos(a), sin(a)) * w * (0.3 + 0.13 * float(i * 7 % 5) / 4.0), 12.0 + (i * 5 % 4) * 7.0)
		match what:
			"first_liftoff":
				_rig(mid + Vector2(0, w * 0.17), 128.0, {"look": Vector2(0.0, -0.6), "smile": 1.0, "tilt": 0.12, "thrust": 1.0})
			"first_core":
				pen.begin(self, mid + Vector2(0, w * 0.0), 265.0)
				S.nest_pod(pen, 0.0, 0.0, 0.4, true, true)
			"hazard_five":
				_rig(mid + Vector2(0, w * 0.1), 100.0, {"look": Vector2(0.0, 0.1), "alarm": true})
				for i in 5:
					_mark(mid + Vector2((i - 2) * 112.0, w * 0.27), 46.0)
			"big_haul", "best":
				var many := what == "big_haul"
				pen.begin(self, mid + Vector2(0, w * (0.05 if many else 0.0)), 100.0)
				if many:
					for g: Array in [[-1.7, 1.2, 1, 1.0], [1.7, 1.2, 1, 1.0], [-1.0, -0.4, 2, 1.1], [1.0, -0.4, 2, 1.1], [0.0, 1.3, 2, 1.2], [0.0, -1.7, 3, 1.25]]:
						S.ore_gem(pen, g[0], g[1], g[2], g[3], 0.3)
				else:
					S.ore_gem(pen, 0.0, 0.0, 3, 2.7, 0.3)
			"daily_week":
				# Seven days, all ticked, with today's rock on top.
				_rock(mid + Vector2(0, -w * 0.12), 190.0)
				for i in 7:
					_tick(mid + Vector2((i - 3) * 98.0, w * 0.2 + absf(i - 3) * -8.0), 40.0)
			"daily":
				_rock(mid, 300.0)
			_:
				_boss(mid, what)

	func _rig(at: Vector2, k: float, extra: Dictionary) -> void:
		pen.begin(self, at, k)
		var pose := {
			"t": 0.0, "hull_frac": 1.0, "gun_flash": 0.0, "gun_angle": 0.0, "thrust": 0.0, "lift": 0.0,
			"alarm": false, "kind": "prospector", "sparkle": true,
		}
		pose.merge(extra, true)
		S.rig(pen, 0.0, 0.0, pose)

	## A boss in an S across the middle, head up and to the right.
	func _boss(mid: Vector2, id: String) -> void:
		var def := Content.enemy(id)
		var pts := PackedVector2Array()
		var n: int = def.segments
		for i in n:
			var f := float(i) / maxf(1.0, n - 1)
			pts.append(Vector2(lerpf(1.05, -1.35, f), -0.55 + 1.15 * f + sin(f * TAU) * 0.7))
		pen.begin(self, mid, 175.0)
		S.enemy(pen, def, pts, Vector2(0.9, -0.35).normalized(), 0.3, 0.0, false, false, false, false)

	## A lumpy little world.
	func _rock(at: Vector2, r: float) -> void:
		var pts := PackedVector2Array()
		for i in 28:
			var a := i / 28.0 * TAU
			pts.append(at + Vector2(cos(a), sin(a)) * r * (1.0 + 0.07 * sin(a * 3.0 + 0.6) + 0.04 * sin(a * 7.0)))
		draw_colored_polygon(pts, Color("#6a4b40"))
		for c: Array in [[-0.4, -0.35, 0.22], [0.35, 0.1, 0.28], [-0.2, 0.5, 0.17], [0.42, -0.5, 0.13]]:
			draw_circle(at + Vector2(c[0], c[1]) * r, r * float(c[2]), Color("#3d2b31"), true, -1.0, true)
		pts.append(pts[0])
		draw_polyline(pts, Pen.OUTLINE, r * 0.09, true)
		pen.begin(self, at, r / 2.6)
		S.ore_gem(pen, -0.35, 0.15, 2, 0.95, 0.3)

	func _tick(at: Vector2, r: float) -> void:
		draw_circle(at, r, Color("#ffd23f"), true, -1.0, true)
		draw_circle(at, r, Pen.OUTLINE, false, 10.0, true)
		draw_polyline(PackedVector2Array([at + Vector2(-0.45, 0.02) * r, at + Vector2(-0.1, 0.38) * r, at + Vector2(0.48, -0.32) * r]), Pen.OUTLINE, 13.0, true)

	## A warning triangle, one for each hazard level.
	func _mark(at: Vector2, r: float) -> void:
		var tri := PackedVector2Array([at + Vector2(0, -r), at + Vector2(r, r * 0.8), at + Vector2(-r, r * 0.8)])
		draw_colored_polygon(tri, Color("#ff9a3c"))
		tri.append(tri[0])
		tri.append(tri[1])
		draw_polyline(tri, Pen.OUTLINE, 11.0, true)
		draw_line(at + Vector2(0, -r * 0.35), at + Vector2(0, r * 0.25), Pen.OUTLINE, 11.0, true)
		draw_circle(at + Vector2(0, r * 0.53), 6.5, Pen.OUTLINE, true, -1.0, true)

	func _glint(at: Vector2, r: float) -> void:
		for a: float in [0.0, PI * 0.5]:
			var d := Vector2(cos(a), sin(a)) * r
			var side := Vector2(-d.y, d.x) * 0.14
			draw_colored_polygon(PackedVector2Array([at - d, at + side, at + d, at - side]), Color("#fff3d6", 0.8))


var _jobs: Array = []
var _frames := 0


func _initialize() -> void:
	Content.ensure()
	var args := OS.get_cmdline_user_args()
	var dir := args[0] if args.size() > 0 else "res://docs/site/game-center"
	DirAccess.make_dir_recursive_absolute(dir)
	var ids: Array[String] = [String(Center.data().daily), String(Center.data().best)]
	for a: Dictionary in Center.data().achievements:
		ids.append(String(a.id))
	for id in ids:
		var name := id.get_slice(".", id.get_slice_count(".") - 1)
		var vp := SubViewport.new()
		vp.size = Vector2i(SIZE, SIZE)
		vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		var canvas := Canvas.new()
		canvas.what = name
		canvas.size = Vector2(SIZE, SIZE)
		vp.add_child(canvas)
		root.add_child(vp)
		_jobs.append([vp, "%s/%s.png" % [dir, name]])


func _process(_dt: float) -> bool:
	_frames += 1
	if _frames < 3:
		return false
	for job: Array in _jobs:
		var img: Image = job[0].get_texture().get_image()
		img.convert(Image.FORMAT_RGB8)
		img.save_png(job[1])
		print(job[1])
	return true
