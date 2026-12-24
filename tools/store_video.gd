extends "res://tools/store_shots.gd"
## Films one shot of the App Store video. tools/store_video.py runs this for
## every shot, joins them and lays the music under them; run that instead.
##
## The real game plays inside a picture twice the size of the video, and a
## camera looks at it, so close-ups stay sharp. Each frame is saved, and the
## game's own sound to files, in the game's time, however long a frame takes
## to draw: the sound with --write-movie, whose own pictures are the wrong size.
##
##   godot --path . --fixed-fps 30 --write-movie <folder>/sound.png --script res://tools/store_video.gd \
##       -- --fresh --safe-area 55,0,30,0 phone <shot> <seconds> <folder>

const StoreSound = preload("res://tools/store_sound.gd")
const Widgets = preload("res://game/widgets.gd")
const Pen = preload("res://game/pen.gd")
const S = preload("res://game/sprites.gd")
const FONT := preload("res://fonts/Nunito-ExtraBold.ttf")

const FPS := 30.0
## The canvas the game lays itself out on; see _fit_canvas in game/game.gd.
const CANVAS := Vector2(390, 844)
const SHARP := 2

## Each shot's words: `line` in white, `loud` in yellow, `note` small below.
const WORDS := {
	"iron": {"line": "Your tunnels", "loud": "are their roads"},
	"ice": {"line": "You draw it.", "loud": "The bots dig it."},
	"hollow": {"line": "Every core", "loud": "hides a boss", "note": "Hollow comes with the full game"},
	"lava": {"line": "Careful", "loud": "where you dig", "note": "Lava comes with the full game"},
	"tide": {"line": "Mine deep", "loud": "before it floods", "note": "Tide comes with the full game"},
	"hive": {"line": "Dig too loud", "loud": "and they wake", "note": "Hive comes with the full game"},
	"liftoff": {"line": "Grab the ore.", "loud": "Get out alive."},
	"home": {"line": "Iron and Ice are free.", "note": "Four more rocks and the daily rock come with\na one-time in-app purchase"},
}

var _shot := ""
var _secs := 2.4
var _t := 0.0
var _size := Vector2.ZERO
var _view: SubViewport
var _out_view: SubViewport
var _screen: Node2D
var _words := Node2D.new()
## What the camera looks at, in pixels of the game's picture; where on the
## video that sits, 0 to 1; and how close it is.
var _focus := Vector2.ZERO
var _seat := Vector2(0.5, 0.45)
var _zoom := 1.0
var _each := func() -> void: pass


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var words: Array[String] = []
	for i in args.size():
		if not args[i].begins_with("--") and (i == 0 or args[i - 1] != "--safe-area"):
			words.append(args[i])
	_pad = words[0] == "pad"
	_shot = words[1]
	_secs = float(words[2])
	_out = words[3]
	Storage._root = "user://store_video_%s_%s" % [words[0], _shot]
	seed(hash(_shot))
	_size = Vector2(1200, 1600) if _pad else Vector2(886, 1920)
	_film()


func _film() -> void:
	await _frames(1)
	_out_view = SubViewport.new()
	_out_view.size = Vector2i(_size)
	_out_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_out_view.msaa_2d = Viewport.MSAA_4X
	root.add_child(_out_view)
	if _shot == "flight":
		await _space()
	else:
		await _cast()
		await call("_play_" + _shot)
	_out_view.add_child(_words)
	_words.draw.connect(_draw_words)
	if _game != null and _shot != "land":
		_each.call()
		await _frames(3)
	# What came before was setting up; the sound is cut to start from here.
	print("start %d" % Engine.get_process_frames())
	var saving: Array[int] = []
	for i in roundi(_secs * FPS):
		_t = i / FPS
		_each.call()
		_place()
		_words.queue_redraw()
		if _game != null:
			_game.sound.clock = int(_t * 1000.0) + 1000000
		await RenderingServer.frame_post_draw
		var picture := _out_view.get_texture().get_image()
		saving.append(WorkerThreadPool.add_task(func() -> void:
			picture.convert(Image.FORMAT_RGB8)
			picture.save_png("%s/%04d.png" % [_out, i])))
		await process_frame
	for task in saving:
		WorkerThreadPool.wait_for_task_completion(task)
	quit()


## Puts the game in its picture, with a player who is well along.
func _cast() -> void:
	_view = SubViewport.new()
	_view.size = Vector2i(_size) * SHARP
	var k := minf(_size.x / CANVAS.x, _size.y / CANVAS.y)
	_view.size_2d_override = Vector2i((_size / k).round())
	_view.size_2d_override_stretch = true
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_view)
	_screen = Node2D.new()
	_screen.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_screen.draw.connect(func() -> void: _screen.draw_texture(_view.get_texture(), Vector2.ZERO))
	_out_view.add_child(_screen)
	_game = load("res://main.tscn").instantiate()
	_view.add_child(_game)
	await _frames(1)
	var old: Node = _game.sound
	_game.sound = StoreSound.new()
	_game.add_child(_game.sound)
	old.queue_free()
	_game.settings.music = false
	_game._apply_settings()
	_player(_game.meta)
	for tip in ["plan", "device"]:
		_game.hints[tip] = true
	_focus = Vector2(_view.size) / 2.0
	await _frames(4)


func _place() -> void:
	if _screen == null:
		return
	var k := _zoom / SHARP
	var at := _size * _seat - _focus * k
	at = at.clamp(_size - _size * _zoom, Vector2.ZERO)
	_screen.transform = Transform2D(0.0, Vector2(k, k), 0.0, at)
	_screen.queue_redraw()


## Where a point on the rock, in tiles, is in the game's picture.
func _on_rock(tile: Vector2) -> Vector2:
	var b: Control = _game.board
	return b.get_global_transform_with_canvas().origin * b.dpr + b.origin + tile * b.tile_px


## Leaves the status strip and the tray out of a close-up, which would only
## show slices of them. They keep their place in the layout.
func _no_hud() -> void:
	for part: Control in [_game._strip_box, _game._tray, _game._says]:
		RenderingServer.canvas_item_set_visible(part.get_canvas_item(), false)


static func _ease(from: float, to: float, x: float) -> float:
	return smoothstep(from, to, x)


## Drifts closer to a point on the rock through the whole shot.
func _drift(tile: Vector2, from: float, to: float, seat := Vector2(0.5, 0.42)) -> void:
	_seat = seat
	_no_hud()
	_each = func() -> void:
		_focus = _on_rock(tile)
		_zoom = lerpf(from, to, _t / _secs)


# ------------------------------------------------------------------ the words

func _draw_words() -> void:
	var say: Dictionary = WORDS.get(_shot, {})
	if say.is_empty():
		return
	var last := _secs - 0.25
	var on := minf(_ease(0.12, 0.4, _t), 1.0 - (0.0 if _shot == "home" else _ease(last - 0.2, last + 0.05, _t)))
	# The last one covers the buttons.
	var last_one := _shot == "home"
	var top := _size.y * (0.60 if last_one else 0.66)
	var low := _size.y * (0.735 if last_one else 0.84)
	var dark := Color(0.03, 0.02, 0.08)
	var deep := Color(dark, 1.0 if last_one else 0.9)
	_words.draw_polygon(PackedVector2Array([Vector2(0, top), Vector2(_size.x, top), Vector2(_size.x, low), Vector2(0, low)]),
		PackedColorArray([Color(dark, 0.0), Color(dark, 0.0), deep, deep]))
	_words.draw_rect(Rect2(0, low, _size.x, _size.y - low), deep)
	var px := int(_size.x * (0.082 if _pad else 0.115))
	for words: String in [say.line, say.get("loud", "")]:
		var wide := FONT.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		px = mini(px, int(px * _size.x * 0.88 / maxf(wide, 1.0)))
	var rise := (1.0 - on) * _size.y * 0.012
	var y := _size.y * 0.85 + rise
	_line(say.line, y, px, Color("#f4efff"), on)
	if say.has("loud"):
		y += px * 1.08
		_line(say.loud, y, px, Color("#ffd23f"), on)
	if say.has("note"):
		var small := int(_size.x * (0.027 if _pad else 0.036))
		y += px * 0.45
		for part: String in String(say.note).split("\n"):
			y += small * 1.3
			_line(part, y, small, Color("#d5cdf0"), on)


func _line(words: String, base: float, px: int, color: Color, on: float) -> void:
	var wide := FONT.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var at := Vector2((_size.x - wide) / 2.0, base)
	_words.draw_string_outline(FONT, at + Vector2(0, px * 0.05), words, HORIZONTAL_ALIGNMENT_LEFT, -1, px, int(px * 0.16), Color(Pen.OUTLINE, on))
	_words.draw_string(FONT, at, words, HORIZONTAL_ALIGNMENT_LEFT, -1, px, Color(color, on))


# ---------------------------------------------------------------- the opening

## The rig on its way between rocks, its gun folded away.
func _space() -> void:
	var sky := Widgets.Starfield.new()
	var ship := Node2D.new()
	# The sky is tipped and drawn wide, so stars stream past on a slant.
	var tip := 0.42
	var wide := _size.length() * 1.05
	var tipped := Node2D.new()
	tipped.position = _size / 2.0
	tipped.rotation = tip
	_out_view.add_child(tipped)
	sky.set_anchors_preset(Control.PRESET_TOP_LEFT)
	sky.size = Vector2(wide, wide)
	sky.position = -sky.size / 2.0
	tipped.add_child(sky)
	var rocks := Node2D.new()
	rocks.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	tipped.add_child(rocks)
	tipped.add_child(ship)
	var sound := StoreSound.new()
	root.add_child(sound)
	await _frames(2)
	var pics: Array = []
	for id: String in ["ice", "hollow", "lava"]:
		pics.append(Widgets.RockPicture.of(Widgets.RockPicture.SAMPLE, id).texture)
	var unit := minf(_size.x / 8.6, _size.y / 15.0)
	var pen := Pen.new()
	pen.font = FONT
	var puffs: Array = []
	var ride := func() -> Vector2:
		# Climbing gently on a weave, then away over the top.
		var y := lerpf(_size.y * 0.16, _size.y * 0.02, _ease(0.0, _secs - 0.95, _t))
		y -= _size.y * 1.1 * pow(clampf((_t - (_secs - 0.95)) / 0.95, 0.0, 1.0), 2.4)
		return Vector2(sin(_t * 1.9) * unit * 0.45, y)
	var dice := RandomNumberGenerator.new()
	dice.seed = 11
	var streaks: Array = []
	for i in 70:
		streaks.append([dice.randf_range(-0.75, 0.75) * _size.x * 1.4, dice.randf() * 1.5 * _size.y, dice.randf_range(0.25, 1.0)])
	ship.draw.connect(func() -> void:
		var at: Vector2 = ride.call()
		# Dust going by, the nearer the longer and the faster.
		var rush := _t + 1.2 * pow(clampf((_t - (_secs - 0.95)) / 0.95, 0.0, 1.0), 2.0)
		for bit: Array in streaks:
			var near: float = bit[2]
			var fall := fposmod(float(bit[1]) + rush * near * _size.y * 0.95, 1.5 * _size.y) - 0.75 * _size.y
			var from := Vector2(bit[0], fall)
			ship.draw_line(from, from - Vector2(0, _size.y * 0.05 * near), Color(0.81, 0.84, 1.0, 0.10 + 0.32 * near), unit * 0.045 * near, true)
		pen.begin(ship, Vector2.ZERO, 1.0)
		for puff: Array in puffs:
			var age := (_t - float(puff[2])) / 0.9
			if age < 1.0:
				var spot: Vector2 = puff[0] + Vector2(puff[1], unit * 9.0) * (_t - float(puff[2]))
				Pen.disc_on(ship, spot, unit * lerpf(0.13, 0.42, age), Color(Color("#ffd23f").lerp(Color("#8d7fb0"), minf(1.0, age * 2.0)), 0.30 * (1.0 - age)))
		pen.begin(ship, at, unit)
		S.rig(pen, 0.0, 2.0, {"t": _t, "hull_frac": 1.0, "gun_flash": 0.0, "gun_angle": 0.0, "gun": false,
			"thrust": 1.25, "lift": 0.0, "alarm": false, "kind": "prospector",
			"tilt": 0.07 * cos(_t * 1.9), "look": Vector2(0.75 * sin(_t * 2.6 + 0.6), -0.55), "sparkle": true}))
	rocks.draw.connect(func() -> void:
		# Rocks drifting by, nearer ones faster.
		for i in pics.size():
			var tex: Texture2D = pics[i]
			var far := [0.5, 0.75, 1.15][i] as float
			var x := [-0.36, 0.40, -0.30][i] as float
			var y := [-0.30, -0.62, -1.15][i] as float
			var spot := Vector2(x * _size.x * 1.25, (y + 0.42 * far * _t) * _size.y)
			var big := Vector2(tex.get_size()) * unit * 0.021 * far
			rocks.draw_set_transform(spot, -tip + [0.5, -0.4, 0.2][i] + _t * 0.12, Vector2.ONE)
			rocks.draw_texture_rect(tex, Rect2(-big / 2.0, big), false, Color(0.62, 0.6, 0.78).lerp(Color.WHITE, far - 0.4))
		rocks.draw_set_transform(Vector2.ZERO))
	# A second of trail behind it already.
	for n in range(-30, 0):
		for bell: float in [-0.8, 0.8]:
			_t = n / FPS
			for m in 3:
				puffs.append([ride.call() + Vector2(bell + randf_range(-0.12, 0.12), 2.3 + randf() * 0.35) * unit, randf_range(-0.9, 0.9) * unit, _t - m / FPS / 3.0])
	_t = 0.0
	var started := [false]
	_each = func() -> void:
		if not started[0]:
			started[0] = true
			sound.cue("engine")
		sky.scroll = 200.0 + _t * _size.y * 1.6 + _size.y * pow(clampf((_t - (_secs - 0.95)) / 0.95, 0.0, 1.0), 3.0)
		var from: Vector2 = ride.call()
		for bell: float in [-0.8, 0.8]:
			for n in 3:
				puffs.append([from + Vector2(bell + randf_range(-0.12, 0.12), 2.3 + randf() * 0.35) * unit, randf_range(-0.9, 0.9) * unit, _t - n / FPS / 3.0])
		ship.queue_redraw()
		rocks.queue_redraw()


## Down onto the rock; a caw; and the drill bot goes to work.
func _play_land() -> void:
	var w := World.new(6, "iron")
	_game.world = w
	_game._home.visible = false
	_game._begin(false)
	var b: Control = _game.board
	b.gun_out = 0.0
	_game._land()
	_no_hud()
	await _frames(3)
	b.landing = 0.0
	var ex := w.entrance % C.W + 0.5
	var ey := float(w.entrance / C.W)
	var down := [0.0, 0, ey]
	_each = func() -> void:
		if b.landing < 0.0:
			down[0] += 1.0 / FPS
		var since: float = down[0]
		b.gun_out = _ease(1.55, 1.85, since)
		if since > 0.45 and down[1] == 0:
			down[1] = 1
			_game.sound.cue("caw2")
			b.rig_call(0.68, 2)
		if since > 1.5 and down[1] == 1:
			down[1] = 2
			var shaft: Array[int] = []
			for n in range(0, 22):
				shaft.append(w.entrance + n * C.W)
			w.apply({"k": "plan", "tiles": shaft})
			_game.speed = 2
		if since > 2.4:
			# Its long dig, run fast.
			_game.speed = 5
		# Close on the rig for its caw, then down after the drill bot.
		var near := _ease(-0.6, 0.6, since) if since > 0.0 else 0.0
		down[2] = lerpf(down[2], float(w.drill().tile / C.W) + 1.5, 0.1)
		var follow := _ease(1.6, 3.0, since)
		_focus = _on_rock(Vector2(ex, lerpf(ey - 1.0, maxf(down[2], ey), follow)))
		_seat = Vector2(0.5, 0.5)
		_zoom = lerpf(1.35, 2.7, near) + 0.3 * follow


# --------------------------------------------------------------- on the rocks

func _play_iron() -> void:
	_fly("iron", 6, "loop", _at(6880))
	await _frames(12)
	_drift(_fight() + Vector2(0, 5), 1.7, 2.1)


## A finger draws a tunnel; the drill bot sets off along it.
func _play_ice() -> void:
	var w := _fly("ice", 2, "comb", _at(1500))
	await _frames(8)
	# From where the drill bot is, so it sets off as the line is done.
	var ex := w.drill().tile % C.W
	var ey := w.drill().tile / C.W
	w.plan.clear()
	var way: Array[Vector2] = [Vector2(ex, ey), Vector2(ex, ey + 5), Vector2(ex + 6, ey + 5), Vector2(ex + 6, ey + 9)]
	var b: Control = _game.board
	_seat = Vector2(0.5, 0.42)
	_each = func() -> void:
		var run := _ease(0.0, _secs - 1.2, _t) * 15.0
		var tip := way[0]
		for i in way.size() - 1:
			var leg := way[i].distance_to(way[i + 1])
			tip = way[i].lerp(way[i + 1], clampf(run / leg, 0.0, 1.0))
			if run <= leg:
				break
			run -= leg
		if _t < _secs - 1.1:
			if b.stroke.is_empty():
				b.stroke = [int(way[0].y) * C.W + int(way[0].x)] as Array[int]
			_game._extend_stroke(roundi(tip.x), roundi(tip.y))
			var at := tip + Vector2(0.5, 0.5)
			b.loupe = {"tile": at, "at": (b.origin + at * b.tile_px) / b.dpr}
		elif not b.stroke.is_empty():
			w.apply({"k": "plan", "tiles": b.stroke.duplicate()})
			b.stroke = [] as Array[int]
			b.loupe = null
		if _t > _secs - 1.0:
			# The digging, run fast.
			for n in 3:
				w.tick_once()
		_focus = _on_rock(Vector2(ex, ey))
		_zoom = 1.0


func _play_hollow() -> void:
	_fly("hollow", 2, "comb", func(w: World) -> bool:
		return w.enemies.any(func(e: World.Enemy) -> bool: return e.def.boss and e.tile / C.W < 36), {"hazard": 2})
	await _frames(12)
	_drift(_boss(), 1.9, 2.5)


func _play_lava() -> void:
	_fly("lava", 1, "loop", _at(12960), {"hazard": 2})
	await _frames(12)
	_drift(_hot(), 1.7, 2.1)


func _play_tide() -> void:
	# To just before a surge: found on a first run, then flown again.
	var last := [C.H, 0]
	_fly("tide", 2, "comb", func(w: World) -> bool:
		var surged: bool = w.tick > 5000 and int(last[0]) - w.tide_row >= 2
		last[0] = w.tide_row
		last[1] = w.tick
		return surged, {"hazard": 2})
	print("surge at ", last[1], " row ", last[0])
	var w := _fly("tide", 2, "comb", _at(int(last[1]) - 40), {"hazard": 2})
	await _frames(12)
	_drift(Vector2(C.W * 0.5, w.tide_row - 3.0), 1.45, 1.75)


func _play_hive() -> void:
	_fly("hive", 2, "comb", func(w: World) -> bool:
		_game.world = w
		return w.tick > 5000 and w.tick % 10 == 0 and w.enemies.filter(func(e: World.Enemy) -> bool: return _spot(e).distance_to(_nest()) < 5.0).size() >= 9)
	await _frames(12)
	_drift(_nest(), 1.9, 2.4)


## The last seconds of the count, and away.
func _play_liftoff() -> void:
	var w := _fly("iron", 4, "loop", _at(7640))
	w.apply({"k": "liftoff"})
	while w.liftoff > int(_secs * 0.45 * C.TPS) + 12:
		w.tick_once()
	w.events.clear()
	await _frames(12)
	_seat = Vector2(0.5, 0.40)
	var pad := Vector2(w.entrance % C.W + 0.5, float(w.entrance / C.W) - 1.0)
	_each = func() -> void:
		var b: Control = _game.board
		_focus = _on_rock(pad + Vector2(0, b.cam - b.rise()))
		_zoom = lerpf(1.0, 1.28, _ease(_secs * 0.45, _secs, _t))


## The home screen: the name, and the rig with one last word.
func _play_home() -> void:
	_game._show_home()
	await _frames(8)
	_seat = Vector2(0.5, 0.0)
	_focus = Vector2(_view.size.x / 2.0, 0.0)
	var art: Control = _game._home_art
	_each = func() -> void:
		_zoom = 1.0
		if _t < 0.4:
			art._next_at = art._time + 0.1
			art._since_caw = 9
