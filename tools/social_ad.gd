extends "res://tools/store_video.gd"
## Films one shot of the Instagram ad, as store_video.gd does for the App
## Store's. tools/social_ad.py runs this for every shot; run that instead.
##
## The space and end shots are drawn here with the game's own sprites; the
## rest is the real game. Instagram lays its own words and buttons over the
## top 270 and the bottom 670 of the 1920 rows, so all that must be read is
## between them.
##
##   ... --script res://tools/social_ad.gd -- --fresh ad <shot> <seconds> <folder> [every]
##
## `every` saves only each so many frames, for a quick look.

const S = preload("res://game/sprites.gd")
const Widgets = preload("res://game/widgets.gd")

const YELLOW := Color("#ffd23f")
const PALE := Color("#f4efff")
const BEAT := 0.6
## The hero. The Mole is the rig with two drill bots to send.
const HERO := "mole"

const SAY := {
	"ice": ["You draw it.", "The bots dig it."],
	"iron": ["Your tunnels", "are their roads"],
	"lava": ["Careful", "where you dig"],
	"hollow": ["Every core", "hides a boss"],
	"liftoff": ["Grab the ore.", "Get out alive."],
}

## The cast, a page of credits at a time: the heading, when it comes on, and
## for each player the sprite, its name, what it does and where it stands.
const PAGES := [
	["STARRING", 2.4, [["rig", "DrillBot", "caws", 0.5, 700.0], ["drill", "Drill bot", "drills", 0.27, 1105.0], ["hauler", "Hauler", "hauls", 0.73, 1105.0]]],
	["WITH THE SLEEPERS", 4.8, [["crawler", "Crawler", "crawls", 0.27, 690.0], ["spitter", "Spitter", "spits", 0.73, 690.0],
		["shellback", "Shellback", "shrugs it off", 0.27, 1105.0], ["screecher", "Screecher", "screeches", 0.73, 1105.0]]],
	["AND THEIR BOSSES", 7.2, [["bore_worm", "Bore worm", "bores", 0.2, 690.0], ["matriarch", "Matriarch", "broods", 0.5, 690.0], ["rime_queen", "Rime queen", "chills", 0.8, 690.0],
		["cinder_mother", "Cinder mother", "burns", 0.29, 1105.0], ["undertow", "Undertow", "drowns", 0.71, 1105.0]]],
]
## Everyone off; the name again, and the rig's last word.
const CURTAIN := 9.6
const LAST := 10.8

var _every := 1
var _pen := Pen.new()
var _sound: Node
var _art := Node2D.new()
var _done := {}


func _initialize() -> void:
	var words: Array[String] = []
	var args := OS.get_cmdline_user_args()
	for i in args.size():
		if not args[i].begins_with("--") and (i == 0 or args[i - 1] != "--safe-area"):
			words.append(args[i])
	_shot = words[1]
	_secs = float(words[2])
	_out = words[3]
	if words.size() > 4:
		_every = int(words[4])
	Storage._root = "user://social_ad_%s" % _shot
	seed(hash(_shot))
	_size = Vector2(1080, 1920)
	_pen.font = FONT
	_film()


func _film() -> void:
	await _frames(1)
	_out_view = SubViewport.new()
	_out_view.size = Vector2i(_size)
	_out_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_out_view.msaa_2d = Viewport.MSAA_4X
	root.add_child(_out_view)
	Content.ensure()
	if _shot in ["space", "cast"]:
		_sound = StoreSound.new()
		root.add_child(_sound)
	else:
		await _cast()
	await call("_play_" + _shot)
	_out_view.add_child(_words)
	_words.draw.connect(_draw_words)
	if _game != null and _shot != "land":
		_each.call()
		await _frames(3)
	print("start %d" % Engine.get_process_frames())
	for i in roundi(_secs * FPS):
		_t = i / FPS
		_each.call()
		_place()
		_words.queue_redraw()
		_art.queue_redraw()
		var voice: Node = _game.sound if _game != null else _sound
		voice.clock = int(_t * 1000.0) + 1000000
		var keep := i % _every == 0
		for v: SubViewport in [_out_view, _view]:
			if v != null:
				v.render_target_update_mode = SubViewport.UPDATE_ALWAYS if keep else SubViewport.UPDATE_DISABLED
		await RenderingServer.frame_post_draw
		if keep:
			var picture := _out_view.get_texture().get_image()
			picture.convert(Image.FORMAT_RGB8)
			picture.save_png("%s/%04d.png" % [_out, i])
		await process_frame
	quit()


## True once, the first time the shot is past `at`.
func _once(id: String, at: float) -> bool:
	if _t < at or _done.has(id):
		return false
	_done[id] = true
	return true


# ------------------------------------------------------------------ the words

func _draw_words() -> void:
	match _shot:
		"space":
			_caption("This is DrillBot.", "", 0.25, 2.0)
			_caption("", "It loves rocks.", 3.75, 5.15)
			_shout("CAW!", Vector2(235, 905), -0.22, 3.02)
			_shout("CAW!", Vector2(850, 860), 0.2, 3.40)
		"land":
			_caption("Send in", "the drill bots", 1.6, _secs - 0.2)
		_:
			if SAY.has(_shot):
				_caption(SAY[_shot][0], SAY[_shot][1], 0.12, _secs - 0.2)


## Two lines near the top, white then yellow, over a shade.
func _caption(line: String, loud: String, from: float, to: float) -> void:
	var on := minf(_ease(from, from + 0.22, _t), 1.0 - _ease(to - 0.18, to, _t))
	if on <= 0.0:
		return
	var dark := Color(0.03, 0.02, 0.08)
	if _game != null:
		var deep := Color(dark, 0.86 * on)
		_words.draw_rect(Rect2(0, 0, _size.x, 420), deep)
		_words.draw_polygon(PackedVector2Array([Vector2(0, 420), Vector2(_size.x, 420), Vector2(_size.x, 720), Vector2(0, 720)]),
			PackedColorArray([deep, deep, Color(dark, 0.0), Color(dark, 0.0)]))
	elif loud != "":
		# The field is busy behind these.
		for half: Array in [[190.0, 350.0], [510.0, 350.0]]:
			_words.draw_polygon(PackedVector2Array([Vector2(0, half[0]), Vector2(_size.x, half[0]), Vector2(_size.x, half[1]), Vector2(0, half[1])]),
				PackedColorArray([Color(dark, 0.0), Color(dark, 0.0), Color(dark, 0.7 * on), Color(dark, 0.7 * on)]))
	var px := 124
	for words: String in [line, loud]:
		var wide := FONT.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		px = mini(px, int(px * 930.0 / maxf(wide, 1.0)))
	var y := 385.0 + (1.0 - on) * 26.0
	if line != "":
		_line(line, y, px, PALE, on)
	if loud != "":
		_line(loud, y + (px * 1.08 if line != "" else 0.0), px, YELLOW, on)


## A word that jumps out of the rig, and shakes.
func _shout(words: String, at: Vector2, turn: float, from: float) -> void:
	var age := _t - from
	if age < 0.0 or age > 0.75:
		return
	var big := _pop(age / 0.22) * (1.0 + 0.04 * sin(age * 60.0))
	var on := 1.0 - _ease(0.55, 0.75, age)
	_words.draw_set_transform(at, turn, Vector2(big, big))
	var px := 128
	var wide := FONT.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	_words.draw_string_outline(FONT, Vector2(-wide / 2.0, 44), words, HORIZONTAL_ALIGNMENT_LEFT, -1, px, 34, Color(Pen.OUTLINE, on))
	_words.draw_string(FONT, Vector2(-wide / 2.0, 44), words, HORIZONTAL_ALIGNMENT_LEFT, -1, px, Color(YELLOW, on))
	_words.draw_set_transform(Vector2.ZERO)


## From nothing to full size with a little overshoot.
static func _pop(u: float) -> float:
	if u <= 0.0:
		return 0.0
	if u >= 1.0:
		return 1.0
	var v := u - 1.0
	return 1.0 + 2.7 * v * v * v + 1.7 * v * v


# ------------------------------------------------------------------- in space

## A lumpy rock in its own colors, as in the App Store header, but untouched.
class Rock extends Node2D:
	const R := 400.0
	const MID := Vector2(450, 450)
	var id := ""
	var pen := Pen.new()

	func _draw() -> void:
		var look: Dictionary = Content.asteroid(id).palette
		var from := float(hash(id) % 100)
		for layer: Array in [[1.05, Pen.OUTLINE], [1.0, Color(look.rim)], [0.955, Color(look.regolith)], [0.86, Color(look.rock)]]:
			var ring := PackedVector2Array()
			for i in 140:
				var a := i / 140.0 * TAU
				var lump := 1.0 + 0.07 * sin(a * 2.0 + from) + 0.045 * sin(a * 5.0 + from * 2.0) + 0.02 * sin(a * 11.0 + from * 3.0)
				ring.append(MID + Vector2(cos(a) * 0.80, sin(a)) * R * lump * float(layer[0]))
			draw_colored_polygon(ring, layer[1])
		var bits := RandomNumberGenerator.new()
		bits.seed = hash(id)
		for i in 34:
			var spot := MID + Vector2.from_angle(bits.randf() * TAU) * sqrt(bits.randf()) * Vector2(0.58, 0.72) * R
			Pen.disc_on(self, spot, R * bits.randf_range(0.03, 0.11), Color(look.rockAlt) if i % 3 else Color(look.hard))
		if look.has("lava") or look.has("water"):
			var pool := Color(look.get("lava", look.get("water")))
			for spot: Array in [[Vector2(70, 110), 52.0], [Vector2(-120, -60), 34.0], [Vector2(20, -210), 24.0]]:
				Pen.disc_on(self, MID + spot[0], spot[1] * 1.5, Color(pool, 0.3))
				Pen.disc_on(self, MID + spot[0], spot[1], pool)
		pen.begin(self, MID, R * 0.16)
		var ore := [Vector2(-0.36, -0.52), Vector2(0.40, -0.42), Vector2(0.44, 0.05), Vector2(-0.42, 0.40), Vector2(-0.05, 0.62), Vector2(0.02, -0.12), Vector2(-0.30, 0.02)]
		for i in ore.size():
			S.ore_gem(pen, ore[i].x / 0.16, ore[i].y / 0.16, 1 + i % 3, 0.42, 0.0)


func _rock_pictures() -> Dictionary:
	var out := {}
	var views: Array = []
	for a in Content.asteroids:
		var view := SubViewport.new()
		view.size = Vector2i(900, 900)
		view.transparent_bg = true
		view.msaa_2d = Viewport.MSAA_4X
		view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		var rock := Rock.new()
		rock.id = a.id
		rock.pen.font = FONT
		view.add_child(rock)
		root.add_child(view)
		views.append([a.id, view])
	await _frames(3)
	await RenderingServer.frame_post_draw
	for v: Array in views:
		var image: Image = v[1].get_texture().get_image()
		image.generate_mipmaps()
		out[v[0]] = ImageTexture.create_from_image(image)
		v[1].queue_free()
	return out


## Where the ad's rig is and how it feels, from the moment it is cruising to
## the moment it goes for the rock.
const SPOTS := 2.05    # it sees the field
const CAWS := 3.0
const GOES := 4.2      # and it is off
## The rock it wants, in the field's own measure: right, down, away.
const WANTS := Vector3(1.0, -2.3, 12.0)


func _play_space() -> void:
	var sky := Widgets.Starfield.new()
	sky.set_anchors_preset(Control.PRESET_TOP_LEFT)
	sky.size = _size
	_out_view.add_child(sky)
	_art.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_out_view.add_child(_art)
	var pics: Dictionary = await _rock_pictures()
	var dice := RandomNumberGenerator.new()
	dice.seed = 5
	# The six rocks where they show well, then a crowd of small ones.
	var field: Array = [
		["iron", WANTS, 1.75, 0.0, 0.0], ["ice", Vector3(-3.5, -3.6, 13.0), 1.45, 0.5, 0.10], ["lava", Vector3(5.6, -6.6, 15.0), 1.7, -0.4, -0.08],
		["hollow", Vector3(-6.2, -8.0, 17.0), 1.6, 0.8, 0.07], ["tide", Vector3(-0.9, -9.6, 18.0), 1.5, -0.2, -0.09], ["hive", Vector3(6.0, -1.2, 20.0), 1.4, 0.3, 0.06],
	]
	var ids := pics.keys()
	for i in 46:
		var z := dice.randf_range(11.0, 34.0)
		field.append([ids[i % ids.size()], Vector3(dice.randf_range(-0.62, 0.62) * z, dice.randf_range(-0.74, 0.02) * z, z), dice.randf_range(0.14, 0.5), dice.randf() * TAU, dice.randf_range(-0.5, 0.5)])
	field.sort_custom(func(a: Array, b: Array) -> bool: return a[1].z > b[1].z)
	var streaks: Array = []
	for i in 34:
		streaks.append([dice.randf() * _size.x, dice.randf(), dice.randf_range(0.3, 1.0)])
	var puffs: Array = []

	# The camera: level at first, then up to the field, then in after the rig.
	var eye := func(t: float) -> Vector3:
		var seen := _ease(SPOTS - 0.35, SPOTS + 0.75, t)
		var gone := pow(clampf((t - GOES - 0.1) / 2.0, 0.0, 1.0), 2.0)
		var at := Vector3(0.0, lerpf(26.0, 0.0, seen) - 0.12 * t, 0.0)
		return at.lerp(Vector3(WANTS.x, WANTS.y - 3.29, WANTS.z - 2.24), gone)
	var see := func(p: Vector3, t: float) -> Vector3:
		var c: Vector3 = eye.call(t)
		var k := 1150.0 / maxf(0.05, p.z - c.z)
		return Vector3(540.0 + (p.x - c.x) * k, 900.0 + (p.y - c.y) * k, k)
	# The rig: x, y of its feet, and pixels to its unit.
	var ship := func(t: float) -> Vector3:
		var calm := 1.0 - _ease(SPOTS, SPOTS + 0.5, t)
		var home := Vector3(540.0 + sin(t * 2.0) * 60.0 * calm, 1230.0 + sin(t * 3.1) * 14.0 + 60.0 * _ease(SPOTS, SPOTS + 0.35, t), 138.0)
		# A dip before the leap.
		home.y += 46.0 * _ease(GOES - 0.28, GOES - 0.02, t) * (1.0 - _ease(GOES, GOES + 0.15, t))
		var go := clampf((t - GOES) / 1.7, 0.0, 1.0)
		if go <= 0.0:
			return home
		var top: Vector3 = see.call(WANTS + Vector3(0.0, -3.17, 0.0), t)
		var u := _ease(0.0, 1.0, go)
		var bow := Vector2(-250.0, 0.0) * sin(u * PI)
		return Vector3(lerpf(home.x, top.x, u) + bow.x, lerpf(home.y, top.y, u), lerpf(home.z, 25.0, pow(u, 0.6)))
	var pose := func(t: float) -> Dictionary:
		var out := {"t": t, "hull_frac": 1.0, "gun_flash": 0.0, "gun_angle": 0.0, "gun": false, "lift": 0.0, "alarm": false, "kind": HERO, "paint": "",
			"sparkle": true, "thrust": 1.2, "tilt": 0.09 * cos(t * 2.0), "look": Vector2(0.9 * sin(t * 2.4), -0.1)}
		if t >= SPOTS:
			var jolt := t - SPOTS
			out.thrust = lerpf(1.2, 0.45, _ease(0.0, 0.3, jolt))
			out.tilt = 0.16 * exp(-jolt * 5.0) * cos(jolt * 18.0)
			out.squat = -0.22 * exp(-jolt * 5.0) * cos(jolt * 16.0)
			# Up at the field, then along it.
			out.look = Vector2(0.0, -1.3) if jolt < 0.35 else Vector2(0.9 * sin((jolt - 0.35) * 7.0), -1.2)
		var gape := 0.0
		for k in 2:
			var f := (t - CAWS - k * 0.38) / 0.32
			if f > 0.0 and f < 1.0:
				gape = maxf(gape, sin(f * PI))
		if t >= CAWS - 0.2 and t < CAWS + 0.8:
			out.squat = 0.3 * _ease(CAWS - 0.2, CAWS, t) * (1.0 - minf(1.0, gape * 3.0)) - 0.25 * gape
			out.caw = gape
			out.squint = 0.5 * gape
			out.tilt = 0.06 * sin(t * 40.0) * gape
			out.look = Vector2(0.0, -0.7)
		if t >= CAWS + 0.75:
			# Pleased with itself.
			var glee := t - CAWS - 0.75
			out.smile = _ease(0.0, 0.12, glee)
			out.tilt = 0.13 * sin(glee * 15.0) * (1.0 - _ease(0.3, 0.5, glee))
			out.look = Vector2(0.5, -1.2)
		if t >= GOES - 0.28:
			out.squat = 0.5 * _ease(GOES - 0.28, GOES - 0.04, t) * (1.0 - _ease(GOES, GOES + 0.12, t))
			out.thrust = 0.45 + 1.4 * _ease(GOES - 0.05, GOES + 0.1, t) * (1.0 - 0.5 * _ease(GOES + 0.6, GOES + 1.1, t))
			out.tilt = 0.55 * sin(clampf((t - GOES) / 1.6, 0.0, 1.0) * PI * 2.0) * -0.7
		return out

	var trail := func(t: float) -> void:
		var at: Vector3 = ship.call(t)
		var how: Dictionary = pose.call(t)
		for bell: float in [-0.8, 0.8]:
			for m in 2:
				var off := (Vector2(bell + randf_range(-0.12, 0.12), 0.1 + randf() * 0.3) * at.z).rotated(how.tilt)
				puffs.append([Vector2(at.x, at.y) + off, Vector2(randf_range(-0.7, 0.7), 5.5 * how.thrust) * at.z, t - m / FPS / 2.0, at.z])
	for n in range(-30, 0):
		trail.call(n / FPS)

	_art.draw.connect(func() -> void:
		# Dust going by; quick while it cruises, still while it stares.
		var rush := minf(_t, SPOTS) * 1.15 + 0.35 * _ease(SPOTS, SPOTS + 0.7, _t) + 1.6 * pow(clampf((_t - GOES) / 1.9, 0.0, 1.0), 2.0)
		var pace := 1.0 - _ease(SPOTS, SPOTS + 0.6, _t) + 1.3 * _ease(GOES, GOES + 0.4, _t)
		for bit: Array in streaks:
			var near: float = bit[2]
			var y := fposmod(float(bit[1]) + rush * near, 1.15) * _size.y - 130.0
			_art.draw_line(Vector2(bit[0], y), Vector2(bit[0], y - 8.0 - 110.0 * near * pace), Color(0.81, 0.84, 1.0, (0.05 + 0.2 * near) * minf(1.0, 0.25 + pace)), 5.0 * near, true)
		for r: Array in field:
			var p: Vector3 = see.call(r[1], _t)
			if r[1].z - (eye.call(_t) as Vector3).z < 0.4:
				continue
			var big: float = r[2] * p.z * 900.0 / 400.0
			if p.y < -big or p.y > _size.y + big or p.x < -big or p.x > _size.x + big:
				continue
			var far := clampf((r[1].z - 11.0) / 24.0, 0.0, 1.0)
			_art.draw_set_transform(Vector2(p.x, p.y), r[3] + r[4] * _t, Vector2.ONE)
			_art.draw_texture_rect(pics[r[0]], Rect2(-big / 2.0, -big / 2.0, big, big), false, Color.WHITE.lerp(Color("#574f86"), far * 0.8))
		_art.draw_set_transform(Vector2.ZERO)
		for puff: Array in puffs:
			var age := (_t - float(puff[2])) / 0.7
			if age >= 0.0 and age < 1.0:
				var spot: Vector2 = puff[0] + puff[1] * (_t - float(puff[2]))
				Pen.disc_on(_art, spot, float(puff[3]) * lerpf(0.13, 0.42, age), Color(YELLOW.lerp(Color("#8d7fb0"), minf(1.0, age * 2.0)), 0.30 * (1.0 - age)))
		var at: Vector3 = ship.call(_t)
		_pen.begin(_art, Vector2(at.x, at.y), at.z)
		S.rig(_pen, 0.0, 0.0, pose.call(_t))
		# "!" as it sees them.
		var since := _t - SPOTS - 0.05
		if since > 0.0 and since < 0.7:
			var big := _pop(since / 0.2)
			_art.draw_set_transform(Vector2(at.x - 250.0, at.y - 560.0), -0.14, Vector2(big, big))
			var on := 1.0 - _ease(0.55, 0.7, since)
			_art.draw_string_outline(FONT, Vector2(-32, 60), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 210, 44, Color(Pen.OUTLINE, on))
			_art.draw_string(FONT, Vector2(-32, 60), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 210, Color(YELLOW, on))
			_art.draw_set_transform(Vector2.ZERO))
	_each = func() -> void:
		if _once("engine", 0.0) or _once("off", GOES):
			_sound.cue("engine")
		if _once("spot", SPOTS + 0.05):
			_sound.hush("engine")
			_sound.cue("ding")
		if _once("caw", CAWS):
			_sound.cue("caw2")
		sky.scroll = 260.0 + 330.0 * minf(_t, SPOTS) + 200.0 * _ease(SPOTS, SPOTS + 0.7, _t)
		trail.call(_t)


# ------------------------------------------------------------------- the rock

## Down onto Iron, and both drill bots go to work.
func _play_land() -> void:
	var w := World.new(6, "iron", HERO)
	_game.world = w
	_game._home.visible = false
	_game._begin(false)
	var b: Control = _game.board
	_game._land()
	_no_hud()
	# The approach left off with a second to go.
	await _frames(42)
	var ex := w.entrance % C.W
	var ey := w.entrance / C.W
	var down := [0.0]
	_each = func() -> void:
		if b.landing < 0.0:
			down[0] += 1.0 / FPS
		var since: float = down[0]
		if since > 0.35 and not _done.has("plan"):
			_done["plan"] = true
			# A shaft that forks, one way for each of them.
			var ways: Array[int] = []
			for n in range(0, 3):
				ways.append(w.entrance + n * C.W)
			for side: int in [-1, 1]:
				for n in range(1, 4):
					ways.append(w.entrance + 2 * C.W + side * n)
				for n in range(1, 9):
					ways.append(w.entrance + (2 + n) * C.W + side * 3)
			w.apply({"k": "plan", "tiles": ways})
			_dig_fast()
		var near := _ease(0.0, 0.7, since) if since > 0.0 else 0.0
		var follow := _ease(1.0, 3.6, since)
		# The rig stays in sight under the words.
		_focus = _on_rock(Vector2(ex + 0.5, ey + 1.2 * follow))
		_seat = Vector2(0.5, 0.49)
		_zoom = lerpf(1.7, 3.5, near) + 0.15 * follow


func _drift(tile: Vector2, from: float, to: float, _where := Vector2.ZERO) -> void:
	super._drift(tile, from, to, Vector2(0.5, 0.47))


func _play_iron() -> void:
	_fly("iron", 6, "loop", _at(6880))
	await _frames(12)
	# From the rig down the road they are coming up.
	var gate := Vector2(_game.world.entrance % C.W + 0.5, _game.world.entrance / C.W)
	_drift(gate + Vector2(-2.0, 0), 2.7, 3.1)
	_seat = Vector2(0.5, 0.46)


func _play_ice() -> void:
	await super._play_ice()
	_no_hud()
	var inner := _each
	var w: World = _game.world
	var spot := Vector2(w.drill().tile % C.W + 3.5, w.drill().tile / C.W + 4.0)
	_each = func() -> void:
		inner.call()
		_seat = Vector2(0.5, 0.64)
		_focus = _on_rock(spot)
		_zoom = 1.9


## The end of the count, and away, with a good look at it going.
func _play_liftoff() -> void:
	var w := _fly("iron", 4, "loop", _at(7640), {}, 5, HERO)
	w.apply({"k": "liftoff"})
	while w.liftoff > 16:
		w.tick_once()
	w.events.clear()
	await _frames(12)
	_no_hud()
	_seat = Vector2(0.5, 0.5)
	var pad := Vector2(w.entrance % C.W + 0.5, float(w.entrance / C.W) - 1.0)
	_each = func() -> void:
		var b: Control = _game.board
		_focus = _on_rock(pad + Vector2(0, b.cam - b.rise()))
		_zoom = lerpf(1.75, 1.6, _ease(0.2, 1.2, _t))


# -------------------------------------------------------------------- the end

func _name_card(at: Vector2, px: int) -> void:
	var words := "DRILLBOT"
	var wide := FONT.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	at.x -= wide / 2.0
	var edge := int(px * 12 / 54.0)
	var drop := Vector2(0, px * 5 / 54.0)
	_art.draw_string_outline(FONT, at + drop, words, HORIZONTAL_ALIGNMENT_LEFT, -1, px, int(edge * 1.55), Pen.OUTLINE)
	_art.draw_string_outline(FONT, at + drop, words, HORIZONTAL_ALIGNMENT_LEFT, -1, px, edge, S.ORANGE)
	_art.draw_string(FONT, at + drop, words, HORIZONTAL_ALIGNMENT_LEFT, -1, px, S.ORANGE)
	_art.draw_string_outline(FONT, at, words, HORIZONTAL_ALIGNMENT_LEFT, -1, px, edge, Pen.OUTLINE)
	_art.draw_string(FONT, at, words, HORIZONTAL_ALIGNMENT_LEFT, -1, px, YELLOW)


func _word(words: String, at: Vector2, px: int, color: Color) -> void:
	var wide := FONT.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	at.x -= wide / 2.0
	_art.draw_string_outline(FONT, at, words, HORIZONTAL_ALIGNMENT_LEFT, -1, px, int(px * 0.3), Color(Pen.OUTLINE, color.a))
	_art.draw_string(FONT, at, words, HORIZONTAL_ALIGNMENT_LEFT, -1, px, color)


func _play_cast() -> void:
	var sky := Widgets.Starfield.new()
	sky.set_anchors_preset(Control.PRESET_TOP_LEFT)
	sky.size = _size
	_out_view.add_child(sky)
	_out_view.add_child(_art)
	_art.draw.connect(_draw_cast)
	await _frames(2)
	_each = func() -> void:
		sky.scroll = 40.0 + _t * 14.0
		if _once("title", 0.0) or _once("again", CURTAIN):
			_sound.cue("touchdown")
		var n := 0
		for page: Array in PAGES:
			for i in page[2].size():
				n += 1
				if _once(page[2][i][0], page[1] + i * 0.3):
					_sound.cue("tally", "", 0.8 + 0.04 * n)
		if _once("caw", LAST):
			_sound.cue("caw2")


func _draw_cast() -> void:
	_rock_edge(_ease(CURTAIN - 0.15, CURTAIN + 0.45, _t))
	# The name comes down with a thump.
	var off := _ease(2.2, 2.4, _t)
	if off < 1.0:
		var thump := lerpf(0.7, 1.0, _pop(_t / 0.25))
		_art.draw_set_transform(Vector2(540 - 1100 * off, 760), 0.0, Vector2(thump, thump))
		_name_card(Vector2(0, 60), 196)
		var tag := _ease(0.45, 0.65, _t)
		_word("Dig deep. Defend. Lift off.", Vector2(0, 190), 66, Color(PALE, tag))
		_art.draw_set_transform(Vector2.ZERO)
	for page: Array in PAGES:
		var since: float = _t - page[1]
		if since < -0.1 or since > 2.4:
			continue
		var gone := -1100.0 * _ease(2.2, 2.4, since)
		_word(page[0], Vector2(540 + gone, 350), 50, Color("#d5cdf0", _ease(-0.1, 0.1, since)))
		# The players, then their names, clear of the row below.
		for layer in 2:
			for i in page[2].size():
				var who: Array = page[2][i]
				var age: float = since - i * 0.3
				if age <= 0.0:
					continue
				var foot := Vector2(1080.0 * float(who[3]) + gone, who[4])
				if layer == 0:
					_player_on(who[0], foot, _pop(age / 0.28))
					continue
				var on := _ease(0.05, 0.2, age)
				var px: int = 46 if page[2].size() == 5 else 58
				_word(who[1], foot + Vector2(0, 62), px, Color(YELLOW, on))
				_word(who[2], foot + Vector2(0, 62 + px * 1.0), int(px * 0.85), Color(PALE, on))
	var last := _t - CURTAIN
	if last > 0.0:
		var gape := _gape(LAST)
		_pen.begin(_art, Vector2(540, 1004 - 700.0 * (1.0 - _ease(0.0, 0.3, last))), 104.0)
		S.rig(_pen, 0.0, 0.0, _hero(gape))
		var thump := lerpf(0.7, 1.0, _pop(last / 0.25))
		_art.draw_set_transform(Vector2(540, 400), 0.0, Vector2(thump, thump))
		_name_card(Vector2(0, 60), 190)
		_art.draw_set_transform(Vector2.ZERO)
		var on := _ease(0.4, 0.65, last)
		_word("On iPhone and iPad", Vector2(540, 1118), 66, Color(PALE, on))
		_word("Iron and Ice are free. Four more rocks and the daily", Vector2(540, 1182), 34, Color("#d5cdf0", on))
		_word("rock come with a one-time in-app purchase.", Vector2(540, 1226), 34, Color("#d5cdf0", on))


## The top of a rock, risen into the bottom of the picture.
func _rock_edge(up: float) -> void:
	if up <= 0.0:
		return
	var look: Dictionary = Content.asteroid("iron").palette
	var mid := Vector2(540, 1000 + 1500 + 1000.0 * (1.0 - up))
	for layer: Array in [[1512.0, Pen.OUTLINE], [1500.0, Color(look.rim)], [1474.0, Color(look.regolith)], [1400.0, Color(look.rock)]]:
		var ring := PackedVector2Array()
		for i in 400:
			var a := i / 400.0 * TAU
			ring.append(mid + Vector2.from_angle(a) * (float(layer[0]) + 7.0 * sin(a * 60.0) + 5.0 * sin(a * 97.0 + 1.0) - 12.0))
		_art.draw_colored_polygon(ring, layer[1])
	var dice := RandomNumberGenerator.new()
	dice.seed = 3
	for i in 60:
		var spot := mid + Vector2.from_angle(-PI / 2.0 + dice.randf_range(-0.4, 0.4)) * dice.randf_range(620.0, 1360.0)
		Pen.disc_on(_art, spot, dice.randf_range(12.0, 40.0), Color(look.rockAlt) if i % 3 else Color(look.hard))
	_pen.begin(_art, mid, 70.0)
	for g: Array in [[-5.2, -16.4, 2], [5.4, -16.0, 1], [-2.6, -14.2, 3], [3.1, -13.4, 2], [-5.8, -12.0, 1], [6.0, -11.4, 3], [0.4, -11.6, 1]]:
		S.ore_gem(_pen, g[0], g[1], g[2], 0.42, _t)


func _gape(at: float) -> float:
	var out := 0.0
	for k in 2:
		var f := (_t - at - k * 0.38) / 0.32
		if f > 0.0 and f < 1.0:
			out = maxf(out, sin(f * PI))
	return out


## The rig at ease, swaying to the music.
func _hero(gape: float) -> Dictionary:
	var sway := sin(_t / BEAT * PI)
	return {"t": _t, "hull_frac": 1.0, "gun_flash": 0.0, "gun_angle": 0.0, "gun": false, "thrust": 0.0, "lift": 0.0, "alarm": false,
		"kind": HERO, "paint": "", "sparkle": true, "smile": 1.0, "caw": gape, "squint": 0.5 * gape, "tilt": 0.05 * sin(_t * 40.0) * gape + 0.05 * sway,
		"squat": 0.16 * absf(sway) - 0.15 * gape, "look": Vector2(0.6 * sway, 0.0)}


## One of the cast, standing on `foot`, bobbing to the music.
func _player_on(id: String, foot: Vector2, big: float) -> void:
	var bob := absf(sin(_t / BEAT * PI)) * 10.0
	match id:
		"rig":
			_pen.begin(_art, foot, 72.0 * big)
			S.rig(_pen, 0.0, 0.0, _hero(0.0))
		"drill":
			_pen.begin(_art, foot - Vector2(0, 95.0 + bob), 210.0 * big)
			S.drill_bot(_pen, 0, 0, 1.0, 0.0, true, _t)
		"hauler":
			_pen.begin(_art, foot - Vector2(0, 82.0 + bob), 210.0 * big)
			S.hauler(_pen, 0, 0, -1.0, [1, 2, 3] as Array[int], _t)
		_:
			var def := Content.enemy(id)
			var pts := PackedVector2Array()
			for i in mini(def.segments, 7):
				pts.append(Vector2(sin(i * 0.9) * 0.16 * def.size * minf(1.0, i), i * def.size * 0.36))
			var tall: float = pts[pts.size() - 1].y + def.size
			var k := minf(235.0 / tall, (112.0 if id == "screecher" else 140.0) / def.size) * big
			_pen.begin(_art, foot - Vector2(0, (tall - def.size * 0.5) * k + bob), k)
			S.enemy(_pen, def, pts, Vector2(0, -1), _t + foot.x * 0.01, 0.0, false, false)
