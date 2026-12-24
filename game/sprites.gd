extends RefCounted
## Every sprite is drawn by code, in tile units (1 = one grid tile), so the
## same art scales from a small phone to an iPad. The look is flat shapes,
## chunky dark outlines and big eyes: warm orange and yellow for the player's
## equipment, cool green and cyan for sleepers. Friend and foe never share a hue.

const Pen = preload("res://game/pen.gd")
const Content = preload("res://sim/content.gd")
const Paint = preload("res://game/paint.gd")

const OUTLINE := Pen.OUTLINE
const LW := Pen.LW
const ORANGE := Color("#ff9a3c")
const ORANGE_DARK := Color("#d96a1d")
const YELLOW := Color("#ffd23f")
const METAL := Color("#544c66")
const METAL_LIGHT := Color("#cfc8dc")
const AMBER := Color("#ffb300")
const GAS := Color("#b98cff")
const LAVA := Color("#ff6a1a")
const LAVA_HOT := Color("#ffd27a")
const WHITE := Color.WHITE
const RED := Color("#ff5a4d")
const RED_DARK := Color("#7a2a26")
const FLASH := Color("#fff6c9")
const ORE_COLORS: Array[Color] = [Color.BLACK, Color("#dccbbd"), Color("#7b93ff"), Color("#fff3ae")]
const ORE_SHADE: Array[Color] = [Color.BLACK, Color("#8f7a6c"), Color("#3c4fd0"), Color("#ff8ad8")]

# Shapes that never change are built once.
static var _hull := PackedVector2Array()
static var _hull_belly: Array[PackedVector2Array] = []
static var _hull_stripes: Array[PackedVector2Array] = []
static var _hull_shine: Array[PackedVector2Array] = []
static var _door_plate := PackedVector2Array()
static var _door_stripes: Array[PackedVector2Array] = []


static func eye(p: Pen, x: float, y: float, r: float, look_x: float, look_y: float, lid: float = 0.0) -> void:
	p.blob(x, y, r, WHITE, LW * 0.7)
	p.circle(x + look_x * r * 0.4, y + look_y * r * 0.4, r * 0.52, OUTLINE)
	if lid > 0.0:
		# An angry or sleepy eyelid: a filled chord across the top of the eye.
		p.fill(Pen.arc_points(x, y, r * 1.05, PI * (1.05 + lid * 0.2), PI * (1.95 - lid * 0.2), 8), OUTLINE)


# ------------------------------------------------------------------------ ore

## Ore differs by shape as well as color: nugget, diamond, star.
static func ore_gem(p: Pen, x: float, y: float, kind: int, r: float, t: float = 0.0) -> void:
	p.push()
	p.move(x, y)
	if kind == 1:
		p.turn(0.3)
		p.shape(Pen.rrect(-r, -r * 0.8, r * 2.0, r * 1.6, r * 0.45), ORE_COLORS[1], LW * 0.8)
		p.fill(PackedVector2Array([
			Vector2(-r * 0.2, 0), Vector2(r * 0.7, 0), Vector2(r * 0.7, r * 0.35), Vector2(-r * 0.2, r * 0.35),
		]), ORE_SHADE[1], false)
	elif kind == 2:
		p.shape(PackedVector2Array([
			Vector2(0, -r * 1.2), Vector2(r, 0), Vector2(0, r * 1.2), Vector2(-r, 0),
		]), ORE_COLORS[2], LW * 0.8)
		p.fill(PackedVector2Array([Vector2(0, -r * 1.05), Vector2(r * 0.82, 0), Vector2(0, 0)]), Color("#b9c6ff"), false)
	else:
		var pulse := 1.0 + 0.08 * sin(t * 4.0 + x * 3.0)
		var star := PackedVector2Array()
		for i in 10:
			var a := i / 10.0 * TAU - PI / 2.0
			var rad := (r * 0.55 if i % 2 == 1 else r * 1.3) * pulse
			star.append(Vector2(cos(a) * rad, sin(a) * rad))
		p.alpha *= 0.35
		p.fill(star, ORE_SHADE[3], false)
		p.alpha /= 0.35
		p.zoom(0.8)
		p.shape(star, ORE_COLORS[3], LW)
	p.pop()


static func amber_gem(p: Pen, x: float, y: float, r: float) -> void:
	p.push()
	p.move(x, y)
	p.shape(PackedVector2Array([
		Vector2(-r * 0.6, -r), Vector2(r * 0.6, -r), Vector2(r, 0), Vector2(0, r * 1.1), Vector2(-r, 0),
	]), AMBER)
	p.fill(PackedVector2Array([
		Vector2(-r * 0.45, -r * 0.85), Vector2(r * 0.45, -r * 0.85), Vector2(0, -r * 0.25),
	]), Color("#ffe08a"), false)
	p.pop()


# ----------------------------------------------------------------------- bots

static func drill_bot(p: Pen, x: float, y: float, dir_x: float, dir_y: float, digging: bool, t: float) -> void:
	p.push()
	var shake := 0.04 if digging else 0.0
	p.move(x + sin(t * 60.0) * shake, y + cos(t * 47.0) * shake)
	p.push()
	p.turn(atan2(dir_y, dir_x))
	# Treads.
	p.shape(Pen.rrect(-0.34, -0.42, 0.62, 0.2, 0.08), METAL, LW * 0.7)
	p.shape(Pen.rrect(-0.34, 0.22, 0.62, 0.2, 0.08), METAL, LW * 0.7)
	# Drill bit: a striped cone that spins while digging.
	var cone := PackedVector2Array([Vector2(0.2, -0.26), Vector2(0.78, 0), Vector2(0.2, 0.26)])
	p.fill(cone, METAL_LIGHT, false)
	var spin := fmod(t * 9.0, 0.2) if digging else 0.0
	for j in range(-1, 5):
		var stripe := PackedVector2Array([Vector2(0.14 + j * 0.2 + spin, -0.3), Vector2(0.3 + j * 0.2 + spin, 0.3)])
		for part in Geometry2D.intersect_polyline_with_polygon(stripe, cone):
			p.path(part, METAL, 0.07)
	p.path(cone, OUTLINE, LW, true)
	p.pop()
	# Body.
	p.blob(0, 0, 0.36, ORANGE)
	p.arc(-0.06, -0.1, 0.2, PI, PI * 1.7, Color("#ffd3a1"), 0.07)
	var ex := dir_x * 0.1
	var ey := dir_y * 0.1
	eye(p, -0.14 + ex, -0.04 + ey, 0.13, dir_x, dir_y)
	eye(p, 0.14 + ex, -0.04 + ey, 0.13, dir_x, dir_y)
	p.pop()


static func hauler(p: Pen, x: float, y: float, dir_x: float, cargo: Array[int], t: float) -> void:
	p.push()
	p.move(x, y + sin(t * 12.0 + x) * 0.015)
	var face := -1.0 if dir_x < 0.0 else 1.0
	# Wheels.
	p.blob(-0.22, 0.26, 0.13, METAL, LW * 0.7)
	p.blob(0.22, 0.26, 0.13, METAL, LW * 0.7)
	# Cargo sits in the hopper.
	for i in mini(cargo.size(), 8):
		ore_gem(p, -0.2 + (i % 4) * 0.13, -0.3 - (i / 4) * 0.14, cargo[i], 0.11, t)
	p.shape(Pen.rrect(-0.4, -0.22, 0.8, 0.46, 0.14), YELLOW)
	p.rect(-0.3, -0.16, 0.6, 0.07, Color("#fff1a8"))
	eye(p, face * 0.2, 0.02, 0.11, face, 0)
	eye(p, face * -0.02, 0.02, 0.11, face, 0)
	p.pop()


# ------------------------------------------------------------------------ rig

## Each rig's hull paint: body, belly band, stripes. Friend colors all:
## oranges, ochre and violet, never a sleeper's green or cyan.
const RIG_PAINT := {
	"prospector": [ORANGE, ORANGE_DARK, YELLOW],
	"mole": [Color("#d9693f"), Color("#9c4426"), Color("#ffb36b")],
	"bastion": [Color("#d4ac3a"), Color("#8f6f1d"), Color("#4a3a22")],
	"ghost": [Color("#cbbcff"), Color("#9a87e0"), Color("#f4f0ff")],
}


static func _build_hull() -> void:
	_hull = PackedVector2Array([Vector2(-1.5, -1.2), Vector2(-1.75, -2.2)])
	_hull.append_array(Pen.curve(Vector2(-1.75, -2.2), Vector2(-1.7, -3.5), Vector2(0, -3.55), 10))
	_hull.append_array(Pen.curve(Vector2(0, -3.55), Vector2(1.7, -3.5), Vector2(1.75, -2.2), 10))
	_hull.append(Vector2(1.5, -1.2))
	var band := PackedVector2Array([Vector2(-2, -1.75), Vector2(2, -1.75), Vector2(2, -1.15), Vector2(-2, -1.15)])
	_hull_belly = Geometry2D.intersect_polygons(_hull, band)
	for j in range(-5, 6):
		var stripe := PackedVector2Array([
			Vector2(j * 0.5, -1.72), Vector2(j * 0.5 + 0.25, -1.72), Vector2(j * 0.5 + 0.05, -1.4), Vector2(j * 0.5 - 0.2, -1.4),
		])
		_hull_stripes.append_array(Geometry2D.intersect_polygons(_hull, stripe))
	_hull_shine = Geometry2D.intersect_polygons(_hull, Pen.ellipse(-0.7, -3.0, 0.7, 0.28, -0.4))


## The lander. (x, y) is the top center of the entrance tile.
## `pose` holds t, hull_frac, gun_flash, gun_angle, thrust, lift and alarm.
## The rig. Besides the run's own pose keys, the home screen's idle antics
## use optional ones: `squat` (0..1, the body sinks and the knees bend; a
## little below 0 stretches up), `tilt` (radians, the body leans), `scratch`
## (0..1, how far one leg is raised to scratch the hull), `leg` (-1 or 1,
## which one), `rub` (the scratching stroke, -1..1), `look` (pupil offset,
## -1..1 each way), `squint` (0..1) and `caw` (0..1, mid-squawk). `kind` is
## the rig's id: each has its own paint and fittings. The app icon also uses
## `smile` (0..1, a grin under the eye), `wave` (0..1, leg `leg` raised high
## and waving), `wag` (-1..1, the waving stroke), `sparkle` (a glint in
## the eye), `pad` (a foot on the gun, so it stands like a third leg) and
## `gun` (false leaves the gun off); `gun_out` (0..1) folds it out from the hull. `paint` is a paint job's id, "" for the
## rig's own colors; without it the rig wears the player's pick.
static func rig(p: Pen, x: float, y: float, pose: Dictionary) -> void:
	if _hull.is_empty():
		_build_hull()
	var t: float = pose.t
	var thrust: float = pose.thrust
	var squat := float(pose.get("squat", 0.0))
	var tilt := float(pose.get("tilt", 0.0))
	var scratch := float(pose.get("scratch", 0.0))
	var leg := int(pose.get("leg", 1))
	var rub := float(pose.get("rub", 0.0))
	var caw := float(pose.get("caw", 0.0))
	var wave := float(pose.get("wave", 0.0))
	var wag := float(pose.get("wag", 0.0))
	var kind := String(pose.get("kind", "prospector"))
	var coat := Paint.look(String(pose.get("paint", Paint.worn)))
	var paint: Array = coat.get("hull", RIG_PAINT.get(kind, RIG_PAINT.prospector))
	p.push()
	p.move(x + (sin(t * 70.0) * 0.03 * thrust if thrust > 0.0 else 0.0), y - pose.lift)
	# The body hangs from the hips; it sinks and leans about a point just
	# above the feet.
	var drop := squat * 0.55
	var body := Transform2D(tilt, Vector2(0, -0.6)) * Transform2D(0.0, Vector2(0, 0.6 + drop))
	# Legs and feet. A leg raised to scratch is drawn over the hull instead.
	for s: float in [-1.0, 1.0]:
		if (scratch <= 0.0 and wave <= 0.0) or int(s) != leg:
			_rig_leg(p, body, s, 0.0, 0.0)
	p.push()
	p.move(0, -0.6)
	p.turn(tilt)
	p.move(0, 0.6 + drop)
	# Thruster bells and flame.
	for s: float in [-0.8, 0.8]:
		if thrust > 0.0:
			var length := (0.7 + sin(t * 40.0 + s) * 0.2) * thrust
			var outer := PackedVector2Array([Vector2(s - 0.22, -0.9)])
			outer.append_array(Pen.curve(Vector2(s - 0.22, -0.9), Vector2(s, -0.9 + length * 2.2), Vector2(s + 0.22, -0.9)))
			p.fill(outer, YELLOW)
			var inner := PackedVector2Array([Vector2(s - 0.12, -0.9)])
			inner.append_array(Pen.curve(Vector2(s - 0.12, -0.9), Vector2(s, -0.9 + length * 1.3), Vector2(s + 0.12, -0.9)))
			p.fill(inner, WHITE)
		p.shape(PackedVector2Array([
			Vector2(s - 0.2, -1.25), Vector2(s + 0.2, -1.25), Vector2(s + 0.32, -0.88), Vector2(s - 0.32, -0.88),
		]), METAL)
	# Gun under the hull, pointing into the shaft: a heavy twin gun on the
	# Bastion, none at all on the Ghost.
	if kind != "ghost" and pose.get("gun", true):
		p.push()
		# Folded away, it is up behind the hull.
		p.move(0, -1.05 - 1.0 * (1.0 - float(pose.get("gun_out", 1.0))))
		p.turn(pose.gun_angle)
		if kind == "bastion":
			for s: float in [-1.0, 1.0]:
				p.shape(Pen.rrect(s * 0.15 - 0.1, 0, 0.2, 1.0, 0.07), METAL_LIGHT)
			p.shape(Pen.rrect(-0.3, -0.05, 0.6, 0.3, 0.08), METAL)
		else:
			p.shape(Pen.rrect(-0.13, 0, 0.26, 0.85, 0.08), METAL_LIGHT)
			if pose.get("pad", false):
				# The icon stands it on a landing pad like the feet.
				p.shape(Pen.rrect(-0.42, 0.85, 0.84, 0.22, 0.1), METAL)
		if pose.gun_flash > 0.0:
			p.circle(0, 1.05, 0.3 * pose.gun_flash, FLASH)
		p.pop()
	if kind == "mole":
		# A spare drill on each flank, like the drill bots' own bits.
		for s: float in [-1.0, 1.0]:
			var cone := PackedVector2Array([Vector2(s * 1.45, -2.6), Vector2(s * 2.85, -2.0), Vector2(s * 1.45, -1.4)])
			p.fill(cone, METAL_LIGHT, false)
			for j in 4:
				var cx := s * (1.85 + j * 0.24)
				var half := 0.6 * (1.0 - (absf(cx) - 1.45) / 1.4)
				p.line(cx, -2.0 - half, cx + s * 0.12, -2.0 + half, METAL, 0.08, false)
			p.path(cone, OUTLINE, LW, true)
	if kind == "ghost":
		# A faint haze round it.
		p.circle(0, -2.3, 2.5, Color(paint[0], 0.1))
		p.alpha = 0.82
	# Hull, with a belly stripe and a highlight.
	p.fill(_hull, paint[0], false)
	if String(coat.get("pattern", "")) != "":
		for mark: Array in Paint.marks(coat.pattern, _hull):
			p.fill(mark[0], paint[2] if mark[1] else coat.ink, false)
	for part in _hull_belly:
		p.fill(part, paint[1], false)
	for part in _hull_stripes:
		p.fill(part, paint[2], false)
	for part in _hull_shine:
		p.fill(part, Color(1, 1, 1, 0.22), false)
	p.alpha = 1.0
	p.path(_hull, OUTLINE, 0.13, true)
	if kind == "bastion":
		# Armor plates bolted over the flanks, and rivets along the belly.
		for s: float in [-1.0, 1.0]:
			p.shape(Pen.rrect(s * 1.62 - 0.3, -3.05, 0.6, 1.45, 0.14), METAL)
			for j in 3:
				p.circle(s * 1.62, -2.8 + j * 0.47, 0.08, METAL_LIGHT)
		for j in range(-3, 4):
			p.circle(j * 0.38, -1.3, 0.06, METAL_LIGHT)
	# The assistant's window: one big eye that watches the tunnels.
	var blink := 0.9 if sin(t * 0.9) > 0.985 else 0.0
	blink = maxf(blink, float(pose.get("squint", 0.0)) * 0.75)
	var alarm: bool = pose.alarm
	var look: Vector2 = pose.get("look", Vector2.ZERO)
	p.blob(0, -2.45, 0.62, RED if alarm else Color("#2b2440"), 0.12)
	p.fill(Pen.ellipse(0, -2.45, 0.4, 0.4 * (1.0 - blink)), Color("#ffe0dc") if alarm else Color("#ffe9a3"))
	p.circle(look.x * 0.17, -2.36 + look.y * 0.12, 0.17 * (1.0 - blink), OUTLINE)
	if pose.get("sparkle", false) and blink < 0.5:
		p.circle(look.x * 0.17 + 0.07, -2.44 + look.y * 0.12, 0.06, WHITE)
	var smile := float(pose.get("smile", 0.0))
	if smile > 0.0 and caw <= 0.0:
		# An open grin on the belly band, under the eye, with a tongue.
		var r := 0.34 * smile
		var grin := Pen.arc_points(0, -1.74, r, 0.0, PI, 14)
		p.fill(grin, OUTLINE)
		p.fill(Pen.ellipse(0, -1.74 + r * 0.78, r * 0.55, r * 0.26), Color("#ff7a7a"), false)
		p.path(grin, OUTLINE, 0.08, true)
	if caw > 0.0:
		# A squawk: a beak under the eye, the lower half dropping open.
		var gape := caw * 0.55
		p.shape(PackedVector2Array([Vector2(-0.5, -1.92), Vector2(0.5, -1.92), Vector2(0.0, -1.5 + gape)]), ORANGE_DARK, 0.09)
		p.fill(PackedVector2Array([Vector2(-0.3, -1.86), Vector2(0.3, -1.86), Vector2(0.0, -1.62 + gape * 0.85)]), OUTLINE)
		p.shape(PackedVector2Array([Vector2(-0.55, -2.0), Vector2(0.55, -2.0), Vector2(0.0, -1.55)]), YELLOW, 0.09)
	# Antenna with a blinking light; it whips about while the rig squawks.
	var whip := sin(t * 38.0) * 0.35 * caw
	var tip := Vector2(1.35 + whip, -4.25 - caw * 0.15)
	p.line(1.0, -3.3, tip.x, tip.y, OUTLINE, 0.09)
	var lit := sin(t * (30.0 if caw > 0.0 else 5.0)) > 0.0
	p.blob(tip.x + 0.02, tip.y - 0.05, 0.15 + caw * 0.05, RED if lit else RED_DARK, 0.07)
	# Damage: scorch marks as the hull drops.
	var scorch := Color(0.09, 0.05, 0.07, 0.55)
	if pose.hull_frac < 0.6:
		p.circle(-1.05, -1.95, 0.22, scorch)
	if pose.hull_frac < 0.3:
		p.circle(1.0, -2.7, 0.3, scorch)
	p.pop()
	if scratch > 0.0:
		_rig_leg(p, body, float(leg), scratch, rub)
	elif wave > 0.0:
		_rig_leg(p, body, float(leg), 0.0, 0.0, wave, wag)
	p.pop()


## One of the rig's legs, from its hip on the body to its foot. A bent leg
## kinks its knee outward to keep its length. A raised one reaches up and
## round to rub the hull's flank.
static func _rig_leg(p: Pen, body: Transform2D, s: float, raised: float, rub: float, wave: float = 0.0, wag: float = 0.0) -> void:
	var reach := Vector2(1.0, 1.08).length()
	var hip := body * Vector2(s * 1.1, -1.2)
	var foot := Vector2(s * 2.1, -0.12)
	if raised > 0.0:
		var itch := body * Vector2(s * 1.45, -2.3 + rub * 0.3)
		foot = foot.lerp(itch, raised)
	if wave > 0.0:
		# Up and out past the flank, the foot held up like a hand.
		var high := body * Vector2(s * (2.5 + wag * 0.12), -3.1)
		foot = foot.lerp(high, wave)
		raised = wave * (0.85 + wag * 0.2)
	var d := foot - hip
	var bend := sqrt(maxf(0.0, reach * reach - d.length_squared())) * 0.5
	var out := Vector2(-d.y, d.x).normalized() * (bend * -s if d.y > 0.0 else bend * s * 1.6)
	var knee := (hip + foot) * 0.5 + out
	for pass_n in 2:
		var color := OUTLINE if pass_n == 0 else METAL_LIGHT
		var width := 0.3 if pass_n == 0 else 0.14
		p.line(hip.x, hip.y, knee.x, knee.y, color, width)
		p.line(knee.x, knee.y, foot.x, foot.y, color, width)
	if bend > 0.05:
		p.blob(knee.x, knee.y, 0.13, METAL, 0.06)
	p.push()
	p.move(foot.x, foot.y)
	p.turn(-s * raised * 1.9)
	p.shape(Pen.rrect(-0.42, -0.08, 0.84, 0.22, 0.1), METAL)
	p.pop()


## The rig's escape pod, in the rig's paint: a small capsule with one window and a flame.
static func pod(p: Pen, x: float, y: float, t: float, burning: bool) -> void:
	var paint: Array = Paint.look(Paint.worn).get("hull", RIG_PAINT.prospector)
	p.push()
	p.move(x, y)
	if burning:
		var length := 0.9 + sin(t * 40.0) * 0.2
		var flame := PackedVector2Array([Vector2(-0.3, 0.75)])
		flame.append_array(Pen.curve(Vector2(-0.3, 0.75), Vector2(0, 0.75 + length * 2.0), Vector2(0.3, 0.75)))
		p.fill(flame, YELLOW)
		var core := PackedVector2Array([Vector2(-0.15, 0.75)])
		core.append_array(Pen.curve(Vector2(-0.15, 0.75), Vector2(0, 0.75 + length * 1.1), Vector2(0.15, 0.75)))
		p.fill(core, WHITE)
	for s: float in [-1.0, 1.0]:
		p.shape(PackedVector2Array([Vector2(s * 0.45, 0.1), Vector2(s * 0.85, 0.8), Vector2(s * 0.4, 0.7)]), paint[1])
	p.shape(Pen.rrect(-0.55, -1.0, 1.1, 1.8, 0.5), paint[0])
	p.fill(Pen.rrect(-0.55, 0.25, 1.1, 0.22, 0.05), paint[2], false)
	p.blob(0, -0.35, 0.28, Color("#ffe9a3"), 0.09)
	p.circle(0.06, -0.33, 0.11, OUTLINE)
	p.pop()


# -------------------------------------------------------------------- devices

static func sentry(p: Pen, x: float, y: float, angle: float, flash: float) -> void:
	p.push()
	p.move(x, y)
	p.blob(0, 0, 0.4, METAL)
	p.turn(angle)
	p.shape(Pen.rrect(0.05, -0.11, 0.58, 0.22, 0.06), METAL_LIGHT)
	if flash > 0.0:
		p.circle(0.78, 0, 0.26 * flash, FLASH)
	p.blob(0, 0, 0.25, ORANGE)
	p.blob(0, 0, 0.09, YELLOW, 0.05)
	p.pop()


static func coil(p: Pen, x: float, y: float, t: float, flash: float) -> void:
	p.push()
	p.move(x, y)
	p.blob(0, 0, 0.4, METAL)
	p.arc(0, 0, 0.26, t * 2.0, t * 2.0 + PI * 1.4, ORANGE, 0.09)
	p.blob(0, 0, 0.15 + flash * 0.08, WHITE if flash > 0.0 else YELLOW, 0.06)
	p.pop()


static func door(p: Pen, x: float, y: float, hp_frac: float) -> void:
	if _door_plate.is_empty():
		_door_plate = Pen.rrect(-0.5, -0.5, 1, 1, 0.14)
		for j in range(-3, 4):
			var stripe := PackedVector2Array([
				Vector2(j * 0.36, -0.5), Vector2(j * 0.36 + 0.18, -0.5), Vector2(j * 0.36 - 0.32, 0.5), Vector2(j * 0.36 - 0.5, 0.5),
			])
			_door_stripes.append_array(Geometry2D.intersect_polygons(_door_plate, stripe))
	p.push()
	p.move(x, y)
	p.fill(_door_plate, YELLOW, false)
	for part in _door_stripes:
		p.fill(part, OUTLINE, false)
	p.path(_door_plate, OUTLINE, 0.11, true)
	p.shape(Pen.rrect(-0.22, -0.22, 0.44, 0.44, 0.1), METAL, 0.06)
	if hp_frac < 0.66:
		p.path(PackedVector2Array([Vector2(-0.4, -0.3), Vector2(-0.1, -0.05), Vector2(-0.3, 0.2)]), OUTLINE, 0.06)
		if hp_frac < 0.33:
			p.path(PackedVector2Array([Vector2(0.42, 0.35), Vector2(0.15, 0.1), Vector2(0.35, -0.2)]), OUTLINE, 0.06)
	p.pop()


static func foam(p: Pen, x: float, y: float, t: float) -> void:
	p.push()
	p.move(x, y)
	p.blob(0, 0, 0.36, METAL)
	p.blob(0, 0, 0.22, ORANGE, 0.06)
	for j in 5:
		var a := t * 1.5 + j * TAU / 5.0
		var r := 0.3 + 0.1 * sin(t * 3.0 + j)
		p.circle(cos(a) * r, sin(a) * r, 0.08, Color("#fff7e6"))
	p.pop()


static func charge(p: Pen, x: float, y: float, t: float, frac: float) -> void:
	p.push()
	p.move(x, y)
	p.shape(Pen.rrect(-0.3, -0.34, 0.6, 0.68, 0.12), Color("#e8502f"))
	p.rect(-0.26, -0.08, 0.52, 0.16, YELLOW)
	var fast := 4.0 + frac * 22.0
	p.blob(0, -0.36, 0.1, WHITE if sin(t * fast) > 0.0 else RED_DARK, 0.05)
	p.pop()


## A squat burner with a nozzle pointing down its lane. `heat` glows it up.
static func flame(p: Pen, x: float, y: float, angle: float, heat: float) -> void:
	p.push()
	p.move(x, y)
	p.shape(Pen.rrect(-0.38, -0.38, 0.76, 0.76, 0.16), METAL)
	p.turn(angle)
	p.shape(PackedVector2Array([
		Vector2(0.1, -0.16), Vector2(0.5, -0.24), Vector2(0.5, 0.24), Vector2(0.1, 0.16),
	]), METAL_LIGHT, LW * 0.7)
	p.pop()
	p.blob(x, y, 0.2, RED.lerp(YELLOW, heat), 0.06)
	p.circle(x, y, 0.08, FLASH if heat > 0.0 else ORANGE)


## A stake with a light on top. Lit, it blinks fast and throws rings.
static func decoy(p: Pen, x: float, y: float, t: float, lit: float) -> void:
	p.push()
	p.move(x, y)
	p.shape(PackedVector2Array([
		Vector2(-0.28, 0.4), Vector2(0.28, 0.4), Vector2(0.1, -0.12), Vector2(-0.1, -0.12),
	]), METAL)
	var on := lit > 0.0 and sin(t * 14.0) > 0.0
	p.blob(0, -0.22, 0.2, FLASH if on else (YELLOW if lit > 0.0 else ORANGE_DARK), 0.06)
	if lit > 0.0:
		var f := fmod(t * 1.6, 1.0)
		p.alpha *= 1.0 - f
		p.ring(0, -0.22, 0.25 + f * 0.6, YELLOW, 0.06)
		p.alpha /= maxf(0.001, 1.0 - f)
	p.pop()


## A round pad with a cross; it pulses when it mends something.
static func repair(p: Pen, x: float, y: float, flash: float) -> void:
	p.push()
	p.move(x, y)
	p.blob(0, 0, 0.4, METAL)
	p.blob(0, 0, 0.27, ORANGE, 0.06)
	var c := WHITE if flash > 0.0 else Color("#fff1d6")
	p.rect(-0.07, -0.18, 0.14, 0.36, c)
	p.rect(-0.18, -0.07, 0.36, 0.14, c)
	p.pop()


## Small icons for the tray, drawn with the same sprites as the game.
static func device_icon(p: Pen, id: String, t: float) -> void:
	match id:
		"sentry":
			sentry(p, 0, 0, -0.6, 0)
		"coil":
			coil(p, 0, 0, t, 0)
		"door":
			door(p, 0, 0, 1)
		"foam":
			foam(p, 0, 0, t)
		"flame":
			flame(p, 0, 0, -0.6, 0.4)
		"decoy":
			decoy(p, 0, 0.05, t, 0.0)
		"repair":
			repair(p, 0, 0, 0)
		_:
			charge(p, 0, 0.05, 0, 0)


# -------------------------------------------------------------------- enemies

## `pts` runs head first, then one point per body segment.
## `asleep`: a brood guard still waiting in its nest. `boring`: a borer at the
## rock face, drilling (a bore worm too).
static func enemy(p: Pen, def: Content.EnemyDef, pts: PackedVector2Array, dir: Vector2, t: float, attack: float, hurt: bool, slowed: bool,
		asleep: bool = false, boring: bool = false) -> void:
	var id := def.id
	var r := def.size * 0.5
	var head := pts[0]
	var perp := Vector2(-dir.y, dir.x)
	var body := WHITE if hurt else def.body
	var accent := def.accent

	# Soft glow: sleepers give off their own light.
	p.circle(head.x, head.y, r * 2.1, Color(def.body, 0.16))

	if id == "screecher":
		for j in 2:
			var f := fmod(t * 1.5 + j * 0.5, 1.0)
			p.ring(head.x, head.y, r * (1.2 + f * 2.0), Color(accent, 1.0 - f), 0.05)

	# Tail to head, so the head draws on top.
	var count := pts.size()
	var worm := id == "bore_worm"
	var eel := id == "undertow"
	for j in range(count - 1, 0, -1):
		var s := pts[j]
		var wob := sin(t * 9.0 + j * 1.3) * r * 0.12
		if eel:
			# No legs: a long body that whips side to side and tapers to a
			# finned tail, with a pale fin down its back.
			var u := float(j) / count
			var c := s + perp * (sin(t * 7.0 - j * 0.9) * r * (0.12 + u * 0.35))
			var sr := r * (0.85 - u * 0.6)
			if j == count - 1:
				var back := (s - pts[j - 1]).normalized() if pts[j - 1] != s else -dir
				var side := Vector2(-back.y, back.x)
				p.shape(PackedVector2Array([c, c + back * (r * 1.1) + side * (r * 0.55), c + back * (r * 0.7), c + back * (r * 1.1) - side * (r * 0.55)]), accent, LW * 0.7)
			p.blob(c.x, c.y, sr, body)
			p.circle(c.x, c.y, sr * 0.35, Color(accent, 0.5))
			continue
		if worm:
			# No legs: a fat ringed body that tapers late, pulsing as it goes.
			var sr := r * (0.9 - float(j) / count * 0.3) * (1.0 + sin(t * 6.0 - j * 0.9) * 0.06)
			var c := s + perp * wob
			p.blob(c.x, c.y, sr, body if j % 2 == 0 else body.darkened(0.18))
			var back := (pts[j - 1] - s).normalized() if pts[j - 1] != s else dir
			var side := Vector2(-back.y, back.x)
			var a := c + side * (sr * 0.8) + back * (sr * 0.15)
			var b := c - side * (sr * 0.8) + back * (sr * 0.15)
			p.line(a.x, a.y, b.x, b.y, Color(accent, 0.55), LW * 0.6, false)
			continue
		var sr := r * (0.92 - float(j) / count * 0.45)
		# Little legs.
		var kick := dir * (sin(t * 16.0 + j * 2.0) * sr * 0.5)
		var a0 := s + perp * sr
		var a1 := s + perp * (sr + r * 0.4) + kick
		var b0 := s - perp * sr
		var b1 := s - perp * (sr + r * 0.4) - kick
		p.line(a0.x, a0.y, a1.x, a1.y, OUTLINE, LW * 0.8, false)
		p.line(b0.x, b0.y, b1.x, b1.y, OUTLINE, LW * 0.8, false)
		p.blob(s.x + perp.x * wob, s.y + perp.y * wob, sr, body)

	var h := head + dir * (attack * r * 0.5)
	var facing := atan2(dir.y, dir.x)

	if id == "matriarch":
		# A crown of spines.
		for j in range(-2, 3):
			var a := facing + PI + j * 0.45
			p.shape(PackedVector2Array([
				h + Vector2.from_angle(a - 0.2) * r * 0.8,
				h + Vector2.from_angle(a) * r * 1.55,
				h + Vector2.from_angle(a + 0.2) * r * 0.8,
			]), accent, LW * 0.8)
	if id == "rime_queen":
		# Frost glittering round her as she goes.
		for j in 5:
			var g := h + Vector2.from_angle(t * 1.3 + j * TAU / 5.0) * (r * (1.6 + 0.25 * sin(t * 2.0 + j)))
			p.circle(g.x, g.y, r * 0.07 * (1.2 + sin(t * 7.0 + j * 2.1)), Color(1.0, 1.0, 1.0, 0.85))
	if id == "cinder_mother":
		# Embers rising off her as she goes.
		for j in 6:
			var f := fmod(t * 0.7 + j / 6.0, 1.0)
			var g := h + perp * (r * 0.9 * sin(j * 2.4 + t)) + Vector2(0.0, -r * (0.4 + f * 1.8))
			p.circle(g.x, g.y, r * 0.08 * (1.0 - f * 0.6), Color("#ffb04a", 1.0 - f))
	if id == "borer":
		# A spinning cone of a snout, ahead of the head.
		var spin := t * (14.0 if boring else 3.0)
		var tip := h + dir * (r * 1.9)
		var base_a := h + dir * (r * 0.55) + perp * (r * 0.62)
		var base_b := h + dir * (r * 0.55) - perp * (r * 0.62)
		p.shape(PackedVector2Array([base_a, tip, base_b]), accent, LW * 0.8)
		for j in 3:
			var f := fmod(spin / TAU + j / 3.0, 1.0)
			var a := base_a.lerp(tip, f)
			var b := base_b.lerp(tip, f)
			p.line(a.x, a.y, b.x, b.y, Color("#b8862f"), LW * 0.6, false)
		if boring:
			for j in 2:
				var g := tip + Vector2.from_angle(t * 11.0 + j * PI) * r * 0.5
				p.circle(g.x, g.y, r * 0.12, Color(accent, 0.8))
	if worm:
		# A ring of grinding teeth round the front, turning fast at the rock.
		var spin := t * (9.0 if boring else 1.5)
		for j in 7:
			var a := facing + (j - 3) * 0.42 + sin(spin + j) * 0.08
			var base := h + Vector2.from_angle(a) * (r * 0.78)
			var out := Vector2.from_angle(a)
			var side := Vector2(-out.y, out.x) * (r * 0.17)
			var reach := r * (0.55 + 0.12 * sin(spin * 2.0 + j * 1.7))
			p.shape(PackedVector2Array([base + side, base + out * reach, base - side]), accent, LW * 0.7)
		if boring:
			for j in 3:
				var g := h + dir * (r * 1.5) + Vector2.from_angle(t * 10.0 + j * TAU / 3.0) * r * 0.45
				p.circle(g.x, g.y, r * 0.1, Color(accent, 0.8))
	if eel:
		# Swept-back fins behind the head, and barbels trailing off the chin.
		for s: float in [-1.0, 1.0]:
			var root := h - dir * (r * 0.2) + perp * (r * 0.75 * s)
			var flap := sin(t * 6.0 + s) * 0.25
			var tip := root - dir * (r * 1.1) + perp * (r * (0.7 + flap) * s)
			p.shape(PackedVector2Array([root + dir * (r * 0.35), tip, root - dir * (r * 0.35)]), accent, LW * 0.7)
			var chin := h + dir * (r * 0.75) + perp * (r * 0.3 * s)
			var end := chin + dir * (r * 0.5) + perp * (r * (0.6 + 0.15 * sin(t * 4.0 + s)) * s)
			p.line(chin.x, chin.y, end.x, end.y, OUTLINE, LW * 0.9)
			p.line(chin.x, chin.y, end.x, end.y, accent, LW * 0.45, false)
	if id == "brood_guard":
		# Heavy mandibles.
		for s: float in [-1.0, 1.0]:
			var a := h + perp * (r * 0.55 * s) + dir * (r * 0.5)
			var bite := 0.25 if attack > 0.0 else 0.0
			var b := h + perp * (r * (0.2 - bite) * s) + dir * (r * 1.45)
			p.line(a.x, a.y, b.x, b.y, OUTLINE, LW * 2.2)
			p.line(a.x, a.y, b.x, b.y, accent, LW * 1.1)
	if id == "sprinter":
		# Speed streaks.
		for s: float in [-1.0, 1.0]:
			var a := h + perp * (r * 0.7 * s) - dir * r
			var b := h + perp * (r * 0.7 * s) - dir * (r * 2.6)
			p.line(a.x, a.y, b.x, b.y, Color(accent, 0.7), 0.05, false)

	p.blob(h.x, h.y, r, body)

	if id == "rime_queen":
		# A crown of ice crystals over the back of her head, tallest in the
		# middle, so she stands out from her brood.
		for j in range(-3, 4):
			var a := facing + PI + j * 0.36
			var out := Vector2.from_angle(a)
			var side := Vector2(-out.y, out.x) * (r * 0.16)
			var base := h + out * (r * 0.35)
			var tip := h + out * (r * (1.75 - absf(j) * 0.2))
			p.shape(PackedVector2Array([base + side, tip, base - side]), Color("#f2fdff"), LW * 0.7)
			p.line(base.x, base.y, tip.x, tip.y, Color("#8fd0ff"), LW * 0.45, false)
	if id == "cinder_mother":
		# Horns of cooled rock over the back of her head, and glowing seams
		# where her crust has split.
		for j in range(-2, 3):
			var a := facing + PI + j * 0.5
			var out := Vector2.from_angle(a)
			var side := Vector2(-out.y, out.x) * (r * 0.2)
			var base := h + out * (r * 0.4)
			var tip := h + out * (r * (1.6 - absf(j) * 0.18))
			p.shape(PackedVector2Array([base + side, tip, base - side]), Color("#3a1d14"), LW * 0.7)
			p.circle(tip.x, tip.y, r * 0.09, Color("#ffb04a"))
		var glow := 0.7 + 0.3 * sin(t * 5.0)
		for j in 3:
			var a := h + perp * (r * (j - 1) * 0.45) - dir * (r * 0.5)
			var b := a + dir * (r * 0.55) + perp * (r * 0.12 * (j - 1))
			p.line(a.x, a.y, b.x, b.y, Color("#ffe08a", glow), LW * 0.6, false)
	if id == "brood_guard":
		# Plated back, ridged.
		var plate := Pen.arc_points(h.x, h.y, r * 1.08, facing + 1.9, facing + 4.38, 12)
		plate.append_array(Pen.arc_points(h.x, h.y, r * 0.5, facing + 4.38, facing + 1.9, 8))
		p.shape(plate, Color("#0a5e50"))
		for j in 3:
			var a := facing + PI + (j - 1) * 0.6
			p.line(h.x + cos(a) * r * 0.55, h.y + sin(a) * r * 0.55, h.x + cos(a) * r * 1.0, h.y + sin(a) * r * 1.0, accent, LW * 0.7)
	elif id == "shellback":
		# An armored dome over the front.
		var dome := Pen.arc_points(h.x, h.y, r * 1.12, facing - 1.25, facing + 1.25, 10)
		dome.append_array(Pen.arc_points(h.x, h.y, r * 0.55, facing + 1.25, facing - 1.25, 8))
		p.shape(dome, Color("#0f6f66"))
		p.arc(h.x, h.y, r * 0.86, facing - 0.9, facing + 0.9, accent, 0.05)
	elif id == "carrier":
		# A swollen sac with something moving inside.
		for j in 5:
			var a := t * 2.0 + j * 1.3
			p.circle(h.x + cos(a) * r * 0.45, h.y + sin(a * 1.3) * r * 0.45, r * 0.16, Color(accent, 0.75))
	else:
		# Belly highlight.
		p.arc(h.x - r * 0.2, h.y - r * 0.25, r * 0.5, PI, PI * 1.6, accent, LW * 0.8)

	# Face.
	var er := r * (0.5 if id == "swarmling" else 0.36)
	var f := h + dir * (r * 0.3)
	var lid := 0.7 if attack > 0.0 or id == "stalker" or id == "matriarch" or id == "rime_queen" or id == "cinder_mother" or id == "undertow" or id == "brood_guard" or worm else 0.0
	if asleep:
		# Shut eyes: a dark lid with a pale crease, no pupil.
		var side := perp * (r * 0.42)
		for c: Vector2 in [f + side, f - side]:
			p.blob(c.x, c.y, er, body.darkened(0.35))
			p.arc(c.x, c.y - er * 0.2, er * 0.75, PI * 0.15, PI * 0.85, accent, LW * 0.7)
	elif id == "swarmling" or id == "stalker":
		eye(p, f.x, f.y, er * (1.3 if id == "stalker" else 1.0), dir.x, dir.y, lid)
	else:
		var side := perp * (r * 0.42)
		eye(p, f.x + side.x, f.y + side.y, er, dir.x, dir.y, lid)
		eye(p, f.x - side.x, f.y - side.y, er, dir.x, dir.y, lid)
	if id == "gnawer" or id == "matriarch":
		# Teeth.
		for s: float in [-1.0, 1.0]:
			var b := h + dir * (r * 0.85) + perp * (r * 0.3 * s)
			p.shape(PackedVector2Array([
				b + perp * (r * 0.16), b + dir * (r * 0.45), b - perp * (r * 0.16),
			]), WHITE, LW * 0.6)
	if worm:
		# The maw, below the eyes.
		var m := h + dir * (r * 0.62)
		p.blob(m.x, m.y, r * 0.3, Color("#2a1440"), LW * 0.7)
		p.ring(m.x, m.y, r * 0.2, Color(accent, 0.7), LW * 0.5)
	if id == "spitter":
		var m := h + dir * (r * 1.05)
		p.blob(m.x, m.y, r * 0.3, accent, LW * 0.7)
	if id == "rustmite":
		for s: float in [-1.0, 1.0]:
			var a := h + perp * (r * 0.6 * s) + dir * (r * 0.6)
			var b := h + perp * (r * 0.25 * s) + dir * (r * 1.5)
			p.line(a.x, a.y, b.x, b.y, OUTLINE, LW)
	if asleep:
		# Z's above a sleeping guard.
		for j in 2:
			var zf := fmod(t * 0.5 + j * 0.5, 1.0)
			var z := h + Vector2(r * (0.6 + zf * 0.4), -r * (1.0 + zf * 1.4))
			var zs := r * (0.22 + zf * 0.12)
			var col := Color(accent, 1.0 - zf)
			p.line(z.x - zs, z.y - zs, z.x + zs, z.y - zs, col, LW * 0.6, false)
			p.line(z.x + zs, z.y - zs, z.x - zs, z.y + zs, col, LW * 0.6, false)
			p.line(z.x - zs, z.y + zs, z.x + zs, z.y + zs, col, LW * 0.6, false)
	if slowed:
		for j in 3:
			p.circle(h.x + cos(j * 2.1 + t) * r * 0.8, h.y + sin(j * 2.1 + t) * r * 0.8, r * 0.22, Color(1.0, 0.97, 0.9, 0.8))


## A sleeping nest: a pod of eggs that breathes, with one eye half open.
static func nest_pod(p: Pen, x: float, y: float, t: float, core: bool, stirring: bool, scale: float = 1.0) -> void:
	p.push()
	p.move(x, y)
	p.zoom(scale * (1.0 + sin(t * (9.0 if stirring else 1.6)) * (0.06 if stirring else 0.03)))
	p.circle(0, 0, 2.0, Color(0.25, 0.88, 0.63, 0.22))
	p.blob(0, 0, 1.38, Color("#12332f"), 0.12)
	var eggs := 7 if core else 5
	for j in eggs:
		var a := float(j) / eggs * TAU + 0.4
		var glow := 0.5 + 0.5 * sin(t * 2.0 + j * 1.7)
		p.blob(cos(a) * 0.78, sin(a) * 0.78, 0.3, Color("#5ff0c0") if glow > 0.5 else Color("#2fb894"), 0.07)
	p.blob(0, 0, 0.46, Color("#b4ffe6") if core else Color("#7ce8d8"), 0.08)
	eye(p, 0, 0, 0.3, 0, 0.4, 0.0 if stirring else 1.6)
	p.pop()
