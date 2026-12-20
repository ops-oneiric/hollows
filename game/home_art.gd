extends Control
## The home screen's picture: the rig parked on an Iron asteroid, with a few
## tunnels already dug. The drill bot chews at a tunnel's end, a hauler runs
## ore up the shaft, and a sentry holds a lane against a sleeper climbing out
## of its nest. Drawn with the game's own sprites, in units of one tile.

const S = preload("res://game/sprites.gd")
const Pen = preload("res://game/pen.gd")
const Content = preload("res://sim/content.gd")

const ROCK := Color("#3d2b31")
const ROCK_ALT := Color("#463236")
const HARD := Color("#2b2233")
const REGOLITH := Color("#6a4b40")
const RIM := Color("#94664f")
const TUNNEL := Color("#8a5830")
const GLOW := Color("#ffc170")

## Where the rock's surface sits, as a fraction of the height.
const SURFACE := 0.42
## The rock's radius in tiles; its center sits this far below the surface.
const RADIUS := 16.0

## Tunnels, as polylines in tiles. x runs from the shaft, y down from the surface.
const TUNNELS := [
	[Vector2(0, 0.3), Vector2(0, 8)],
	[Vector2(0, 3), Vector2(-4, 3), Vector2(-4, 6), Vector2(-7, 6)],
	[Vector2(0, 8), Vector2(5, 8), Vector2(5, 12.4)],
	[Vector2(0, 8), Vector2(-3, 8), Vector2(-3, 11), Vector2(-6, 11)],
]
const GEMS := [
	[3.0, 3.6, 1], [-6.4, 3.8, 2], [2.6, 11.0, 3], [-1.4, 13.0, 2], [7.4, 5.2, 1],
	[-8.0, 9.0, 3], [-5.2, 14.0, 1], [-2.0, 5.6, 1], [7.0, 12.0, 2],
]
const BLOCKS := [[2.0, 5.2], [3.0, 5.2], [6.6, 9.6], [-7.6, 12.6], [-1.6, 9.6], [-6.0, 8.2]]

## Called when the rig squawks, with true for a double caw, so the game can
## play the sound.
var on_caw: Callable

var _pen := Pen.new()
var _time := 0.0
# The rig's idle antics: what it is doing, since when, and what comes next.
var _act := ""
var _act_at := 0.0
var _act_len := 0.0
var _next_at := 1.6
var _leg := 1
var _double := false
var _cawed := false
var _since_caw := 0
var _bag: Array[String] = []

const ACT_LEN := {"squat": 1.8, "adjust": 2.0, "scratch": 2.6, "caw": 1.3}
## When a squawk starts after the caw begins, and how long each burst lasts.
const CAW_START := 0.28
const CAW_GAP := 0.38
const CAW_BURST := 0.3
var _outline := PackedVector2Array()
var _rim := PackedVector2Array()
var _body := PackedVector2Array()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_outline = _lumpy(0.4)
	_rim = _lumpy(0.0)
	_body = _lumpy(-0.45)


func _ready() -> void:
	_pen.font = get_theme_default_font()


func _process(dt: float) -> void:
	if not is_visible_in_tree():
		return
	_time += dt
	_schedule()
	queue_redraw()


## Picks the rig's next bit of business once the last has finished and a
## short pause has passed: a squat, a fidget or a scratch, and every so often
## a caw (sometimes two).
func _schedule() -> void:
	var t := _time
	if _act != "" and t >= _act_at + _act_len:
		_act = ""
		_next_at = t + randf_range(1.6, 3.4)
	if _act == "" and t >= _next_at:
		if _since_caw >= 2 and randf() < 0.55 or _since_caw >= 4:
			_act = "caw"
			_since_caw = 0
			_double = randf() < 0.5
			_cawed = false
		else:
			if _bag.is_empty():
				_bag = ["squat", "adjust", "scratch"]
				_bag.shuffle()
			_act = _bag.pop_back()
			_since_caw += 1
			_leg = 1 if randf() < 0.5 else -1
		_act_at = t
		_act_len = ACT_LEN[_act] + (CAW_GAP if _act == "caw" and _double else 0.0)
	if _act == "caw" and not _cawed and t >= _act_at + CAW_START:
		_cawed = true
		if on_caw.is_valid():
			on_caw.call(_double)


static func _smooth(a: float, b: float, x: float) -> float:
	return smoothstep(a, b, x)


## The rig's pose for the current antic.
func _rig_pose(t: float) -> Dictionary:
	var pose := {
		"t": t, "hull_frac": 1.0, "gun_flash": 0.0, "gun_angle": 0.0,
		"thrust": 0.0, "lift": 0.0, "alarm": false,
	}
	if _act == "":
		return pose
	var u := clampf((t - _act_at) / _act_len, 0.0, 1.0)
	match _act:
		"squat":
			# Down, hold, up, and a little spring at the top.
			var env := _smooth(0.0, 0.22, u) * (1.0 - _smooth(0.68, 0.86, u))
			pose.squat = env - 0.14 * sin(clampf((u - 0.84) / 0.16, 0.0, 1.0) * PI)
			pose.squint = 0.35 * env
			pose.look = Vector2(0.0, 0.7 * env)
		"adjust":
			# A shuffle side to side, settling, eye wandering.
			var fade := 1.0 - u
			pose.tilt = 0.14 * sin(u * TAU * 2.0) * fade
			pose.squat = 0.2 * sin(u * PI) + 0.08 * sin(u * TAU * 4.0) * fade
			pose.look = Vector2(sin(u * TAU * 1.5), -0.3 * sin(u * PI))
		"scratch":
			var raised := _smooth(0.0, 0.18, u) * (1.0 - _smooth(0.82, 1.0, u))
			pose.scratch = raised
			pose.leg = _leg
			pose.rub = sin(t * 26.0)
			pose.tilt = -_leg * 0.13 * raised
			pose.squat = 0.12 * raised
			pose.squint = 0.8 * raised
			pose.look = Vector2(_leg * 0.6, 0.2) * raised
		"caw":
			var gape := _gape(t)
			var windup := _smooth(0.0, CAW_START / _act_len, u) * (1.0 - _smooth(0.85, 1.0, u))
			pose.squat = 0.3 * windup * (1.0 - minf(1.0, gape * 3.0)) - 0.15 * gape
			pose.caw = gape
			pose.tilt = 0.035 * sin(t * 40.0) * gape
			pose.squint = 0.55 * gape
			pose.look = Vector2(0.0, -0.6 * gape)
	return pose


## How wide the rig's beak is open, 0..1, over one or two bursts.
func _gape(t: float) -> float:
	var since := t - _act_at - CAW_START
	var out := 0.0
	for k in (2 if _double else 1):
		var f := (since - k * CAW_GAP) / CAW_BURST
		if f > 0.0 and f < 1.0:
			out = maxf(out, sin(f * PI))
	return out


## The rock's outline, pushed out or in by `grow` tiles. Lumpy, not round.
static func _lumpy(grow: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in 120:
		var a := float(i) / 120.0 * TAU
		var r := RADIUS * (1.0 + 0.02 * sin(a * 5.0 + 1.0) + 0.012 * sin(a * 11.0 + 2.0) + 0.008 * sin(a * 19.0)) + grow
		out.append(Vector2(cos(a) * r, RADIUS + sin(a) * r))
	return out


## Pixels per tile, and where tile (0, 0), the foot of the shaft, is drawn.
func _scale() -> float:
	return minf(size.x / 18.0, size.y / 34.0)


func _draw() -> void:
	var k := _scale()
	var p := _pen
	p.begin(self, Vector2(size.x / 2.0, size.y * SURFACE), k)
	var t := _time

	# The rock: outline, lit rim, body.
	p.fill(_outline, Pen.OUTLINE, false)
	p.fill(_rim, RIM, false)
	p.fill(_body, ROCK, false)
	# Loose regolith near the surface, a few patches of other rock, pebbles.
	for i in 40:
		var h := _hash(i)
		var x := -9.0 + (h % 1000) / 1000.0 * 18.0
		var y := 1.0 + ((h >> 10) % 1000) / 1000.0 * 2.0
		p.circle(x, y + _surface(x), 0.6 + ((h >> 20) % 5) * 0.12, Color(REGOLITH, 0.6))
	for i in 60:
		var h := _hash(i + 100)
		var x := -9.0 + (h % 1000) / 1000.0 * 18.0
		var y := 3.0 + ((h >> 10) % 1000) / 1000.0 * 20.0 + _surface(x)
		p.circle(x, y, 0.7 + ((h >> 20) % 4) * 0.2, ROCK_ALT)
	for i in 90:
		var h := _hash(i + 300)
		var x := -9.0 + (h % 1000) / 1000.0 * 18.0
		var y := 1.4 + ((h >> 10) % 1000) / 1000.0 * 22.0 + _surface(x)
		p.circle(x, y, 0.12 + ((h >> 20) % 3) * 0.06, Color(0, 0, 0, 0.18) if i % 3 else Color(1.0, 0.86, 0.75, 0.12))
	for b: Array in BLOCKS:
		p.cell(b[0] - 0.5, b[1] - 0.5, 1, 1, HARD)
		p.fill(Pen.rrect(b[0] - 0.36, b[1] - 0.36, 0.72, 0.72, 0.16), Color(0.59, 0.55, 0.75, 0.2), false)
	for g: Array in GEMS:
		S.ore_gem(p, g[0], g[1], g[2], 0.34, t)

	# Tunnels: a warm halo, then the floor.
	for pass_n in 3:
		for path: Array in TUNNELS:
			for i in path.size() - 1:
				var a: Vector2 = path[i]
				var b: Vector2 = path[i + 1]
				match pass_n:
					0:
						p.line(a.x, a.y, b.x, b.y, Color(GLOW, 0.14), 2.1)
					1:
						p.line(a.x, a.y, b.x, b.y, Color(GLOW, 0.22), 1.45)
					_:
						p.line(a.x, a.y, b.x, b.y, TUNNEL, 1.0)

	# A nest at the foot of the right-hand lane, and a sleeper climbing out of it.
	S.nest_pod(p, 6.0, 14.2, t, false, true)
	var crawler := Content.enemy("crawler")
	var climb := fmod(t, 4.2) / 4.2
	var cy := 12.6 - climb * 3.6
	var pts := PackedVector2Array()
	for s in crawler.segments:
		pts.append(Vector2(5.0, cy + s * crawler.size * 0.42))
	var hit := fmod(t, 0.45) < 0.08 and climb > 0.15
	p.alpha = clampf(climb * 8.0, 0.0, 1.0) * clampf((1.0 - climb) * 10.0, 0.0, 1.0)
	S.enemy(p, crawler, pts, Vector2(0, -1), t, 0.0, hit, false)
	p.alpha = 1.0

	# The sentry at the top of the lane, firing down it.
	var flash := 1.0 if hit else 0.0
	S.sentry(p, 5.0, 8.0, PI / 2.0 + sin(t * 1.5) * 0.04, flash)
	if hit:
		p.line(5.0, 8.6, 5.0, cy - 0.3, Color(S.YELLOW, 0.9), 0.12)

	# The drill bot at the end of the lower-left tunnel, and its sparks.
	S.drill_bot(p, -6.1, 11.0, -1.0, 0.0, true, t)
	for i in 4:
		var a := t * 9.0 + i * 1.9
		var r := fmod(t * 3.0 + i * 0.27, 1.0)
		p.circle(-6.9 - r * 0.8, 11.0 + sin(a) * r * 0.9, 0.1 * (1.0 - r), Color(RIM, 1.0 - r))

	# A hauler shuttling up and down the shaft; it carries ore on the way up.
	var lap := fmod(t, 6.0) / 3.0
	var going_up := lap < 1.0
	var hy := 7.6 - (lap if going_up else 2.0 - lap) * 6.4
	var cargo: Array[int] = []
	if going_up:
		cargo.append_array([2, 1, 3])
	S.hauler(p, 0.0, hy, 1.0 if going_up else -1.0, cargo, t)

	# The rig, parked on the surface above its shaft, killing time.
	S.rig(p, 0.0, 0.25, _rig_pose(t))
	if _act == "caw":
		_caw_bubble(p, t, k)

	# Darken the bottom so the buttons over it stay readable.
	var top := size.y * 0.6
	draw_set_transform(Vector2.ZERO)
	draw_polygon(
		PackedVector2Array([Vector2(0, top), Vector2(size.x, top), Vector2(size.x, size.y), Vector2(0, size.y)]),
		PackedColorArray([Color(0.03, 0.02, 0.08, 0.0), Color(0.03, 0.02, 0.08, 0.0),
			Color(0.03, 0.02, 0.08, 0.92), Color(0.03, 0.02, 0.08, 0.92)]))


## "CAW!" in a speech bubble off the rig's antenna, popping in with each burst.
func _caw_bubble(p: Pen, t: float, k: float) -> void:
	var since := t - _act_at - CAW_START
	var length := CAW_BURST + (CAW_GAP if _double else 0.0) + 0.35
	if since < 0.0 or since > length:
		return
	var text := "CAW! CAW!" if _double and since >= CAW_GAP else "CAW!"
	var pop := 1.0 + 0.25 * exp(-fmod(since, CAW_GAP) * 14.0)
	var fade := clampf((length - since) / 0.2, 0.0, 1.0)
	p.push()
	p.move(3.1, -5.0)
	p.zoom(pop)
	p.alpha = fade
	var w := 2.2 + text.length() * 0.38
	p.shape(PackedVector2Array([Vector2(-w * 0.5 + 0.3, 0.55), Vector2(-w * 0.5 + 0.9, 0.55), Vector2(-w * 0.5 - 0.35, 1.25)]),
		Color.WHITE, 0.09)
	p.shape(Pen.rrect(-w * 0.5, -0.65, w, 1.3, 0.55), Color.WHITE, 0.1)
	p.fill(Pen.rrect(-w * 0.5 + 0.12, 0.42, w - 0.24, 0.12, 0.06), Color.WHITE, false)
	p.text(0.0, 0.0, text, k * 0.78 * pop, Color("#170d12"))
	p.alpha = 1.0
	p.pop()


## How far below the shaft's foot the surface sits at column x.
static func _surface(x: float) -> float:
	return RADIUS - sqrt(maxf(0.0, RADIUS * RADIUS - x * x))


static func _hash(i: int) -> int:
	var h := (i * 374761393) ^ 0x5bd1e995
	h = ((h ^ (h >> 13)) * 1274126177) & 0x7FFFFFFF
	return h ^ (h >> 16)
