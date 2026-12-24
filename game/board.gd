extends Control
## Draws a run: the whole asteroid in cross-section, like an ant farm.
##
## Terrain is painted into offscreen textures, one per band of rows, and a
## band is repainted only when something in or near it changed; everything
## that moves is drawn each frame.
## All drawing is done in real screen pixels (the nodes undo the window's
## stretch), so outlines stay crisp on high-density phone screens.

const C = preload("res://sim/consts.gd")
const Content = preload("res://sim/content.gd")
const World = preload("res://sim/world.gd")
const Rng = preload("res://sim/rng.gd")
const Pen = preload("res://game/pen.gd")
const Fx = preload("res://game/fx.gd")
const S = preload("res://game/sprites.gd")

const W := C.W
const H := C.H
const N := C.N
const UNIT := float(C.UNIT)
## Rows above this hold only empty space, so the view starts here.
const VIEW_TOP := 1.4
const VIEW_ROWS := H - VIEW_TOP + 0.6
const CYAN := Color("#5ff0c0")
const SPACE := Color("#0c0e22")

var world: World
## A tunnel being drawn and not yet committed.
var stroke: Array[int] = []
## A magnifier shown above the finger while drawing, because a fingertip
## covers about three tiles. Null, or {tile = Vector2, at = Vector2}: the tile
## point to magnify and the finger position on the board.
var loupe: Variant = null
var selected: int = -1
## Id of the device waiting for a tile, or "".
var armed: String = ""
## The flight off the rock once a run ends: seconds since it began, or -1.
## "rig" flies the whole rig away; "pod" fires the escape pod and leaves the
## wreck behind.
var flight: float = -1.0
var flight_kind := ""
## The rig coming down onto the rock before a run's clock starts: seconds
## since it began, or -1.
var landing: float = -1.0
## Touchdown; `cut` when the player tapped to have it over with.
signal landed(cut: bool)
## How far the camera has risen, in tiles. Everything on the board moves
## down by this much, and the sky behind scrolls more slowly.
var cam: float = 0.0
## Keeps the wake route visible instead of flashing it (accessibility).
var sticky_routes := false

var fx := Fx.new()
## One more frame to be drawn, even if the board is held still.
var _catch_up := false
var time := 0.0
## Screen pixels per tile, the pixel position of tile (0, 0), and screen
## pixels per layout unit.
var tile_px := 10.0
var origin := Vector2.ZERO
var dpr := 1.0

var _pen := Pen.new()
var _root: Node2D
var _terrain_view: Node2D
var _actors: Node2D
var _loupe_mask: Node2D
var _loupe_rock: Node2D
var _loupe_actors: Node2D
var _loupe_rim: Node2D
## The rock is painted in bands of BAND_ROWS rows, each into its own
## offscreen texture covering exactly its own rows of pixels, so digging a
## tile repaints one band (two near a band's edge), not the whole rock.
const BAND_ROWS := 8
## A tile's drawing spills this many rows past it (outlines, halos, corners),
## so a band paints every tile within this many rows of its own.
const BAND_SPILL := 2
const BANDS := (H + BAND_ROWS - 1) / BAND_ROWS
var _bands: Array[SubViewport] = []
var _band_painters: Array[Node2D] = []
## The pixel row where each band starts, and one more where the last ends.
var _band_y := PackedInt32Array()
## The tile rows each band paints, first and last.
var _band_lo := PackedInt32Array()
var _band_hi := PackedInt32Array()
var _band_dirty := PackedByteArray()
## What the terrain showed of each tile when last painted; see `_tile_key`.
var _keys := PackedByteArray()
var _world_seen: World
var _gfx_seen := -1
var _shake := Vector2.ZERO
## Behind a card, or out of sight: nothing moves, and the last picture stays.
## A change to the rock, its size or its colors still repaints it once.
var still := false
## Less motion: the rock never shakes.
var calm := false
## High contrast: plain dark rock, hatched hard rock, bright tunnels, bigger
## ore, and a pale halo under every sleeper.
var contrast := false
## Each row's first and last tile inside the rock, for a Tide rock's water,
## worked out once per rock.
var _spans := PackedInt32Array()
var _spans_for: World


func set_contrast(on: bool) -> void:
	if on == contrast:
		return
	contrast = on
	# Repaint every band of terrain.
	_keys = PackedByteArray()
	_gfx_seen = -1
	queue_redraw()


## The rock's colors, pushed apart when high contrast is on.
func _palette() -> Dictionary:
	var pal: Dictionary = world.asteroid.palette
	if not contrast:
		return pal
	var out := pal.duplicate()
	var rock := Color(pal.rock).darkened(0.45)
	out.rock = rock
	out.rockAlt = rock
	out.hard = Color(pal.hard).lightened(0.32)
	out.regolith = Color(pal.regolith).lightened(0.2)
	out.tunnel = Color(pal.tunnel).lightened(0.3)
	out.glow = Color(pal.glow).lightened(0.4)
	out.rim = Color(pal.rim).lightened(0.25)
	return out
## A hold on a device that will remove it: {"tile", "frac"} while the finger
## stays down, drawn as a ring filling round the device. Empty when none.
var hold_ring := {}
## A path, in tile centers, that a ghost finger traces over and over to show
## how to draw a tunnel. Empty when there is nothing to show.
var demo := PackedVector2Array()
var _trails: Dictionary = {}
var _poses: Array[Dictionary] = []
var _route_until: Dictionary = {}
var _px_size := Vector2.ZERO
## The camera's path for this flight; see `_plan_flight`.
var _plan := {}

## The flight in numbers. The rig sits on its pad with the engines spooling
## for SPOOL seconds, then rises with constant acceleration RISE (tiles per
## second squared).
const SPOOL := 0.7
const RISE := 16.0
## The landing: how long it takes, and how long the legs give afterwards.
const LAND := 2.4
## How far off the screen each starts, in tiles: the rock's surface with what
## stands on it below the bottom, the rig with its flames above the top.
const ROCK_OUT := 3.0
const RIG_OUT := 7.0
const GIVE := 0.5
## Seconds since touchdown.
var _settled := GIVE


func _ready() -> void:
	clip_contents = true
	_pen.font = get_theme_default_font()
	for b in BANDS:
		var vp := SubViewport.new()
		vp.transparent_bg = true
		vp.disable_3d = true
		vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		add_child(vp)
		_bands.append(vp)
		_band_painters.append(_layer(vp, _paint_terrain.bind(b)))
	_band_y.resize(BANDS + 1)
	_band_lo.resize(BANDS)
	_band_hi.resize(BANDS)
	_band_dirty.resize(BANDS)
	_root = Node2D.new()
	add_child(_root)
	_terrain_view = _layer(_root, _paint_terrain_view)
	# The offscreen texture holds color already multiplied by alpha.
	var premult := CanvasItemMaterial.new()
	premult.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
	_terrain_view.material = premult
	_actors = _layer(_root, _paint_actors_layer)
	_loupe_mask = _layer(_root, _paint_loupe_mask)
	_loupe_mask.clip_children = CanvasItem.CLIP_CHILDREN_ONLY
	_loupe_rock = _layer(_loupe_mask, _paint_loupe_rock)
	_loupe_rock.material = premult
	_loupe_actors = _layer(_loupe_mask, _paint_loupe_actors)
	_loupe_rim = _layer(_root, _paint_loupe_rim)
	resized.connect(_layout)
	get_viewport().size_changed.connect(_layout)
	_layout()


func _layer(parent: Node, painter: Callable) -> Node2D:
	var node := Node2D.new()
	parent.add_child(node)
	node.draw.connect(painter)
	return node


func _layout() -> void:
	dpr = maxf(0.01, get_viewport().get_stretch_transform().get_scale().x)
	_root.scale = Vector2.ONE / dpr
	_px_size = (size * dpr).max(Vector2(2, 2))
	tile_px = minf(_px_size.x / W, _px_size.y / VIEW_ROWS)
	origin = Vector2((_px_size.x - W * tile_px) / 2.0, (_px_size.y - VIEW_ROWS * tile_px) / 2.0 - VIEW_TOP * tile_px).round()
	var full := Vector2i(_px_size.ceil())
	_band_y[0] = 0
	_band_y[BANDS] = full.y
	for b in range(1, BANDS):
		_band_y[b] = clampi(roundi(origin.y + b * BAND_ROWS * tile_px), 0, full.y)
	for b in BANDS:
		_bands[b].size = Vector2i(full.x, maxi(1, _band_y[b + 1] - _band_y[b]))
		_band_lo[b] = maxi(0, floori((_band_y[b] - origin.y) / tile_px) - BAND_SPILL)
		_band_hi[b] = mini(H - 1, floori((_band_y[b + 1] - 1 - origin.y) / tile_px) + BAND_SPILL)
	_keys = PackedByteArray()
	_gfx_seen = -1
	# The bands' places and sizes are kept from the last draw, so without this
	# the new picture is stretched over the old places.
	_terrain_view.queue_redraw()
	if landing >= 0.0:
		# The way down is measured from the screen, also behind a card.
		cam = _land_cam()
		_terrain_view.position = Vector2(0.0, cam * tile_px).round()
		_actors.queue_redraw()


## Tile coordinates (fractional) under a point on the board.
func to_tile(at: Vector2) -> Vector2:
	return (at * dpr - origin) / tile_px


func reset() -> void:
	fx = Fx.new()
	stroke = []
	loupe = null
	selected = -1
	armed = ""
	flight = -1.0
	flight_kind = ""
	landing = -1.0
	_settled = GIVE
	cam = 0.0
	_plan = {}
	clip_contents = true
	hold_ring = {}
	demo = PackedVector2Array()
	# Nothing of the last rock's sleepers may outlive it.
	_order = []
	_order_ids = PackedInt32Array()
	_poses.clear()
	_trails.clear()


func _process(dt: float) -> void:
	if world == null:
		return
	if still and not _catch_up and world == _world_seen and world.gfx == _gfx_seen:
		return
	_catch_up = false
	time += dt
	fx.update(dt)
	if world != _world_seen:
		_trails.clear()
		_route_until.clear()
		_keys = PackedByteArray()
		_order_ids = PackedInt32Array()
		_order = []
		_plan_key = 0
	if world != _world_seen or world.gfx != _gfx_seen:
		_world_seen = world
		_gfx_seen = world.gfx
		_find_changes()
		for b in BANDS:
			if _band_dirty[b] != 0:
				_band_dirty[b] = 0
				_band_painters[b].queue_redraw()
				_bands[b].render_target_update_mode = SubViewport.UPDATE_ONCE
	if flight >= 0.0:
		_fly(dt)
	if landing >= 0.0:
		_land(dt)
	else:
		_settled += dt
	var amount := 0.0 if calm else fx.shake * tile_px * 0.35
	_shake = Vector2((randf() - 0.5) * amount, (randf() - 0.5) * amount) if amount > 0.0 else Vector2.ZERO
	# Keep the layers on whole pixels so the baked terrain is not blurred.
	var corner := get_global_transform_with_canvas().origin * dpr
	_root.position = (corner.round() - corner) / dpr
	_terrain_view.position = (_shake + Vector2(0.0, cam * tile_px)).round()
	_update_poses()
	# Sparks fly from every tile being dug.
	for drill in world.bots:
		if drill.drill and drill.alive and drill.dig >= 0 and world.phase == "play" and randf() < 0.5:
			fx.burst(
				drill.dig % W + 0.5 - C.DX[drill.dir] * 0.4, drill.dig / W + 0.5 - C.DY[drill.dir] * 0.4,
				1, world.asteroid.palette.rim, 1.8, 0.07, 0.3)
	_actors.queue_redraw()
	var show_loupe := loupe != null
	_loupe_mask.visible = show_loupe
	_loupe_rim.visible = show_loupe
	if show_loupe:
		_loupe_mask.queue_redraw()
		_loupe_rock.queue_redraw()
		_loupe_actors.queue_redraw()
		_loupe_rim.queue_redraw()


# ----------------------------------------------------------------- noise

static func _hash2(x: int, y: int) -> int:
	var h := Rng.imul(x, 374761393) ^ Rng.imul(y, 668265263)
	h = Rng.imul(h ^ (h >> 13), 1274126177)
	return h ^ (h >> 16)


# -------------------------------------------------------------------- terrain

func _paint_terrain_view() -> void:
	_draw_terrain(_terrain_view)


## Draws the painted bands, one under the other, at their place on the board.
func _draw_terrain(item: CanvasItem) -> void:
	for b in BANDS:
		item.draw_texture(_bands[b].get_texture(), Vector2(0, _band_y[b]))


## Everything the terrain shows of a tile, in one byte.
func _tile_key(i: int) -> int:
	var w := world
	return w.tiles[i] | (16 if w.revealed[i] != 0 else 0) \
		| (32 if w.rig_all[i] < C.INF else 0) | (64 if w.nest_at[i] >= 0 else 0)


## Marks the bands that must be repainted: those near a tile whose key changed
## since the last paint, or every band for a new world or layout.
func _find_changes() -> void:
	var all := _keys.size() != N
	if all:
		_keys.resize(N)
	var lo := H
	var hi := -1
	for i in N:
		var key := _tile_key(i)
		if key != _keys[i]:
			_keys[i] = key
			var y := i / W
			lo = mini(lo, y)
			hi = maxi(hi, y)
	for b in BANDS:
		if all or (hi >= _band_lo[b] and lo <= _band_hi[b]):
			_band_dirty[b] = 1


func _paint_terrain(band: int) -> void:
	var w := world
	if w == null:
		return
	var p := _pen
	var painter := _band_painters[band]
	p.begin(painter, origin - Vector2(0, _band_y[band]), tile_px)
	# This band's rows, and one more on each side for neighbor tests.
	var row0 := _band_lo[band]
	var row1 := _band_hi[band]
	var first := row0 * W
	var last := (row1 + 1) * W
	var near0 := maxi(0, row0 - 1) * W
	var near1 := mini(H, row1 + 2) * W
	var pal := _palette()
	var tiles := w.tiles
	var revealed := w.revealed
	var rock: Color = pal.rock
	var rock_alt: Color = pal.rockAlt
	var hard: Color = pal.hard
	var regolith: Color = pal.regolith
	var glow: Color = pal.glow

	# What the player can see: hidden ore, gas, caverns and nests look like rock.
	var seen := PackedByteArray()
	seen.resize(N)
	for i in range(near0, near1):
		var t := tiles[i]
		seen[i] = t if (t <= C.HARD or revealed[i] != 0) else C.ROCK

	# Silhouette: a chunky dark outline and a lit rim, built from circles so
	# the edge reads as lumpy rock and not as squares. Only tiles on the edge
	# of the rock need one.
	var edge: Array[int] = []
	for i in range(first, last):
		if seen[i] == C.VOID:
			continue
		var x := i % W
		var y := i / W
		var exposed := false
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				if not C.in_bounds(x + dx, y + dy) or seen[(y + dy) * W + x + dx] == C.VOID:
					exposed = true
		if exposed:
			edge.append(i)
	for i in edge:
		p.circle(i % W + 0.5, i / W + 0.5, 1.08, S.OUTLINE)
	for i in edge:
		p.circle(i % W + 0.5, i / W + 0.5, 0.86, pal.rim)

	var bevel := Color(0.59, 0.55, 0.75, 0.2)
	var bevel_lit := Color(0.82, 0.78, 0.94, 0.22)
	var pebble_light := Color(1.0, 0.86, 0.75, 0.14)
	var pebble_dark := Color(0, 0, 0, 0.16)
	var hatch := Color(0.05, 0.03, 0.1, 0.75)
	for i in range(first, last):
		var t := seen[i]
		if t == C.VOID or t == C.OPEN:
			continue
		var x := i % W
		var y := i / W
		var h := _hash2(x, y)
		var color := regolith if t == C.REGOLITH else (hard if t == C.HARD else (rock if h & 1 == 1 else rock_alt))
		if t == C.NEST:
			color = Color("#17322f")
		elif t == C.LAVA:
			color = pal.get("lava", S.LAVA)
		elif t == C.FROST:
			color = pal.get("frost", Color("#cfe4ff"))
		p.cell(x, y, 1, 1, color)
		if t == C.FROST:
			# A tunnel frozen shut: pale ice with a glint and a crack.
			p.fill(Pen.rrect(x + 0.12, y + 0.12, 0.76, 0.76, 0.18), Color(1, 1, 1, 0.35), false)
			p.line(x + 0.25 + (h % 3) * 0.1, y + 0.2, x + 0.55, y + 0.55, Color(0.35, 0.5, 0.75, 0.55), 0.06, false)
			p.line(x + 0.55, y + 0.55, x + 0.45 + (h % 2) * 0.3, y + 0.82, Color(0.35, 0.5, 0.75, 0.55), 0.06, false)
		elif t == C.HARD:
			# Hard rock: a beveled block, clearly not the same stuff as its neighbors.
			p.fill(Pen.rrect(x + 0.14, y + 0.14, 0.72, 0.72, 0.16), bevel, false)
			p.fill(Pen.rrect(x + 0.2, y + 0.2, 0.34, 0.16, 0.08), bevel_lit, false)
			if contrast:
				# A hatch, so hard rock reads by pattern as well as shade.
				p.line(x + 0.18, y + 0.82, x + 0.82, y + 0.18, hatch, 0.08, false)
				p.line(x + 0.18, y + 0.45, x + 0.45, y + 0.18, hatch, 0.07, false)
				p.line(x + 0.55, y + 0.82, x + 0.82, y + 0.55, hatch, 0.07, false)
		elif h % 7 == 0 and not contrast:
			# The odd pebble.
			p.circle(
				x + 0.3 + ((h >> 4) % 5) * 0.1, y + 0.3 + ((h >> 8) % 5) * 0.1, 0.16 + ((h >> 12) % 3) * 0.06,
				pebble_light if t == C.REGOLITH else pebble_dark)

	# Unscanned rock sits a little darker, so the edge of a scan is visible.
	var dim := Color(0.03, 0.02, 0.06, 0.55 if contrast else 0.42)
	for i in range(first, last):
		if tiles[i] != C.VOID and revealed[i] == 0:
			p.cell(i % W, i / W, 1, 1, dim)

	# Tunnels: a warm halo, a floor with rounded bends, and a lit rim.
	var open: Array[int] = []
	var is_open := PackedByteArray()
	is_open.resize(N)
	for i in range(near0, near1):
		if seen[i] == C.OPEN:
			is_open[i] = 1
			if i >= first and i < last:
				open.append(i)
	for pass_n in 2:
		var grow := 0.5 if pass_n == 0 else 0.2
		var halo := Color(glow, 0.12 if pass_n == 0 else 0.2)
		for i in open:
			var x := i % W
			var y := i / W
			var n := y > 0 and is_open[i - W] == 1
			var e := x < W - 1 and is_open[i + 1] == 1
			var s := y < H - 1 and is_open[i + W] == 1
			var wv := x > 0 and is_open[i - 1] == 1
			if not n:
				p.cell(x, y - grow, 1, grow, halo)
			if not s:
				p.cell(x, y + 1, 1, grow, halo)
			if not wv:
				p.cell(x - grow, y, grow, 1, halo)
			if not e:
				p.cell(x + 1, y, grow, 1, halo)
			if not n and not wv:
				_halo_corner(p, x, y, grow, PI, halo)
			if not n and not e:
				_halo_corner(p, x + 1, y, grow, PI * 1.5, halo)
			if not s and not e:
				_halo_corner(p, x + 1, y + 1, grow, 0.0, halo)
			if not s and not wv:
				_halo_corner(p, x, y + 1, grow, PI * 0.5, halo)
	var lit := Color(glow, 0.95)
	var nest_floor := Color("#1f4d47")
	# Caverns not yet joined to the rig are darker than the network.
	var cavern := Color(pal.tunnel).darkened(0.38)
	var bend := 0.4
	for i in open:
		var x := i % W
		var y := i / W
		var n := not (y > 0 and is_open[i - W] == 1)
		var e := not (x < W - 1 and is_open[i + 1] == 1)
		var s := not (y < H - 1 and is_open[i + W] == 1)
		var wv := not (x > 0 and is_open[i - 1] == 1)
		var color: Color = nest_floor if w.nest_at[i] >= 0 else (pal.tunnel if w.rig_all[i] < C.INF else cavern)
		if (n and wv) or (n and e) or (s and e) or (s and wv):
			p.fill(Pen.rrect4(
				x - 0.01, y - 0.01, 1.02, 1.02,
				bend if n and wv else 0.0, bend if n and e else 0.0,
				bend if s and e else 0.0, bend if s and wv else 0.0), color, false)
		else:
			p.cell(x, y, 1, 1, color)
	for i in open:
		var x := i % W
		var y := i / W
		var n := not (y > 0 and is_open[i - W] == 1)
		var e := not (x < W - 1 and is_open[i + 1] == 1)
		var s := not (y < H - 1 and is_open[i + W] == 1)
		var wv := not (x > 0 and is_open[i - 1] == 1)
		var m := 0.05
		# Each wall line stops short where it meets a rounded corner.
		var k := 0.34
		var x0 := x + (k if wv else 0.0)
		var x1 := x + 1 - (k if e else 0.0)
		var y0 := y + (k if n else 0.0)
		var y1 := y + 1 - (k if s else 0.0)
		if n:
			p.line(x0, y + m, x1, y + m, lit, 0.1, false)
		if s:
			p.line(x0, y + 1 - m, x1, y + 1 - m, lit, 0.1, false)
		if wv:
			p.line(x + m, y0, x + m, y1, lit, 0.1, false)
		if e:
			p.line(x + 1 - m, y0, x + 1 - m, y1, lit, 0.1, false)
		# And the corner itself is a lit arc.
		var r := 0.4 - m
		if n and wv:
			p.arc(x + 0.4, y + 0.4, r, PI, PI * 1.5, lit, 0.1)
		if n and e:
			p.arc(x + 0.6, y + 0.4, r, PI * 1.5, TAU, lit, 0.1)
		if s and e:
			p.arc(x + 0.6, y + 0.6, r, 0.0, PI * 0.5, lit, 0.1)
		if s and wv:
			p.arc(x + 0.4, y + 0.6, r, PI * 0.5, PI, lit, 0.1)

	# Things embedded in the rock.
	var socket := Color(0.04, 0.02, 0.05, 0.45)
	for i in range(first, last):
		var t := seen[i]
		if t < C.IRON or t == C.OPEN or t == C.NEST or t == C.FROST or t == C.LAVA:
			continue
		var x := i % W + 0.5
		var y := i / W + 0.5
		if t == C.GAS:
			p.alpha = 0.85
			p.blob(x - 0.12, y + 0.05, 0.25, S.GAS, 0.06)
			p.blob(x + 0.16, y - 0.08, 0.2, Color("#d8c2ff"), 0.06)
			p.alpha = 1.0
		elif t == C.MAGMA:
			# A scanned lava pocket: a glowing seam in the rock.
			p.circle(x, y, 0.47, Color(S.LAVA, 0.25))
			p.blob(x - 0.1, y + 0.06, 0.28, S.LAVA, 0.06)
			p.blob(x + 0.15, y - 0.1, 0.17, S.LAVA_HOT, 0.05)
		elif t == C.AMBER:
			S.amber_gem(p, x, y, 0.36)
		else:
			if contrast:
				p.circle(x, y, 0.47, Color(1, 1, 1, 0.55))
				p.circle(x, y, 0.4, Color("#0c0e22"))
			else:
				p.circle(x, y, 0.46, socket)
			S.ore_gem(p, x, y, C.ore_of_tile(t), 0.33 if contrast else 0.27)


func _halo_corner(p: Pen, x: float, y: float, r: float, a0: float, color: Color) -> void:
	var pts := PackedVector2Array([Vector2(x, y)])
	pts.append_array(Pen.arc_points(x, y, r, a0, a0 + PI * 0.5, 5))
	p.fill(pts, color, false)


# -------------------------------------------------------------------- effects

## Turns a simulation event into particles, rings and labels.
## The rig calling out: when it started (board time), how long, and how many
## times its beak opens.
## How far the rig's gun is folded out, 0 to 1. The App Store video folds it
## away until the rig has landed.
var gun_out := 1.0
var _call_at := -100.0
var _call_len := 1.0
var _call_beats := 1


func rig_call(seconds: float, beats: int) -> void:
	_call_at = time
	_call_len = seconds
	_call_beats = beats


## How wide the rig's beak is open, 0..1.
func _call_gape(t: float) -> float:
	var u := (t - _call_at) / _call_len
	if u < 0.0 or u > 1.0:
		return 0.0
	return absf(sin(u * PI * _call_beats)) * (0.55 + 0.45 * sin(u * PI))


func handle(ev: Dictionary) -> void:
	var w := world
	var pal := w.asteroid.palette
	var tile: int = ev.get("tile", 0)
	var cx := tile % W + 0.5
	var cy := tile / W + 0.5
	match ev.e:
		"dig":
			var hard: bool = ev.was == C.HARD
			fx.burst(cx, cy, 9 if hard else 6, Color("#8d7f9c") if hard else pal.rim, 2.2, 0.13)
			if hard:
				fx.shake = maxf(fx.shake, 0.12)
		"breach":
			fx.burst(cx, cy, 6, CYAN, 2.4, 0.12)
			fx.shake = maxf(fx.shake, 0.1)
		"ore":
			fx.ring(cx, cy, 0.2, 0.8, S.ORE_COLORS[ev.kind], 0.35, 0.08)
		"bank":
			var kind: int = ev.kind
			fx.label(
				w.entrance % W + 0.5 + (randf() - 0.5) * 2.5, w.entrance / W - 3.1,
				"+%d" % C.ORE_VALUE[kind], S.ORE_COLORS[kind], 0.85 + kind * 0.15)
		"eat":
			fx.burst(cx, cy, 5, Color("#dccbbd"), 1.5, 0.08)
		"amber":
			fx.label(cx, cy - 0.6, "+%d" % ev.amount, S.AMBER, 1.0, 1.1, "amber")
			fx.burst(cx, cy, 10, S.AMBER, 3.0, 0.12)
		"wake":
			var n := w.nests[ev.nest]
			var nx := n.center % W + 0.5
			var ny := n.center / W + 0.5
			fx.shake = maxf(fx.shake, 0.8 if ev.breached else 0.5)
			fx.ring(nx, ny, 1.0, 6.0, CYAN, 0.8, 0.2)
			fx.ring(nx, ny, 0.5, 4.0, Color("#bfffe4"), 0.6, 0.12)
			var stages := int(ev.get("stages", 1))
			var word := "BREACHED!" if ev.breached else "AWAKE!"
			if stages > 1:
				word = "STAGE %d OF %d" % [int(ev.stage), stages]
			fx.label(nx, ny - 2.0 - n.tiles.size() / 20, word, Color("#7dffd0"), 1.25, 1.6)
		"connect":
			_route_until[ev.nest] = time + 4.0
		"cleared":
			var n := w.nests[ev.nest]
			var nx := n.center % W + 0.5
			var ny := n.center / W + 0.5
			fx.ring(nx, ny, 0.5, 3.5, S.AMBER, 0.7, 0.16)
			fx.label(nx, ny - 1.6, "Nest cleared", S.AMBER, 1.05, 1.6)
		"rested":
			var n := w.nests[ev.nest]
			var nx := n.center % W + 0.5
			var ny := n.center / W + 0.5
			fx.ring(nx, ny, 0.5, 4.5, S.AMBER, 0.7, 0.16)
			fx.label(nx, ny - 2.4, "Stage %d of %d cleared" % [int(ev.stage), int(ev.stages)], S.AMBER, 1.05, 1.6)
		"shot":
			var from: int = ev.from
			var tx: float = ev.x / UNIT + 0.5
			var ty: float = ev.y / UNIT + 0.5
			var fy := from / W + (1.0 if ev.gun else 0.5)
			fx.tracer(from % W + 0.5, fy, tx, ty, Color("#fff1b0"), 0.11 if ev.gun else 0.13, 0.09)
			fx.burst(tx, ty, 2, S.FLASH, 1.6, 0.07, 0.2)
		"zap":
			var reach: float = ev.range
			fx.ring(cx, cy, 0.3, reach + 0.5, Color("#ffe66b"), 0.25, 0.1)
			for j in 4:
				var a := randf() * TAU
				fx.bolt(cx, cy, cx + cos(a) * reach, cy + sin(a) * reach, Color("#fff8c4"))
		"flame":
			var from: int = ev.from
			var fx0 := from % W + 0.5
			var fy0 := from / W + 0.5
			var dir: int = ev.dir
			var length: int = ev.len
			for j in range(1, length + 1):
				var bx := fx0 + C.DX[dir] * j
				var by := fy0 + C.DY[dir] * j
				fx.burst(bx, by, 4, Color("#ff7a2e") if j % 2 == 0 else Color("#ffd23f"), 1.4, 0.2, 0.45)
			fx.tracer(fx0, fy0, fx0 + C.DX[dir] * length, fy0 + C.DY[dir] * length, Color("#ffb347"), 0.5, 0.3)
		"lure":
			fx.ring(cx, cy, 0.4, 8.5, Color(1.0, 0.85, 0.3, 0.8), 0.9, 0.12)
			fx.label(cx, cy - 1.0, "Lit!", S.YELLOW, 0.9)
		"burnout":
			fx.burst(cx, cy, 8, Color("#8d7f9c"), 1.8, 0.12, 0.7)
		"roused":
			var rx: float = ev.x / UNIT + 0.5
			var ry: float = ev.y / UNIT + 0.5
			fx.shake = maxf(fx.shake, 0.4)
			fx.ring(rx, ry, 0.4, 2.4, Color("#ffe28a"), 0.5, 0.14)
			fx.label(rx, ry - 1.2, "!", Color("#ffe28a"), 1.0)
		"mend":
			var reach: float = ev.range
			fx.ring(cx, cy, 0.3, reach + 0.5, Color("#b8ffb0"), 0.4, 0.07)
		"spit":
			var to: int = ev.to
			var green := Color("#b6ff7a")
			fx.tracer(ev.x / UNIT + 0.5, ev.y / UNIT + 0.5, to % W + 0.5, to / W + 0.5, green, 0.14, 0.18)
			fx.burst(to % W + 0.5, to / W + 0.5, 4, green, 1.5, 0.08, 0.3)
		"die":
			var def := Content.enemy(ev.def)
			var x: float = ev.x / UNIT + 0.5
			var y: float = ev.y / UNIT + 0.5
			fx.burst(x, y, roundi(4 + def.size * 8), def.body, 3.0, def.size * 0.16)
			fx.ring(x, y, def.size * 0.3, def.size * 1.2, def.accent, 0.25, 0.08)
		"hull":
			fx.shake = maxf(fx.shake, 0.3)
			fx.burst(w.entrance % W + 0.5, w.entrance / W - 0.1, 4, S.ORANGE, 3.0, 0.1)
		"gas":
			fx.shake = maxf(fx.shake, 0.7)
			fx.ring(cx, cy, 0.4, 2.6, S.GAS, 0.5, 0.25)
			fx.burst(cx, cy, 22, S.GAS, 5.0, 0.18, 0.7)
			fx.label(cx, cy - 1.2, "GAS!", Color("#d8c2ff"), 1.1)
		"tide":
			var row: int = ev.row
			var mid := (_spans[row * 2] + _spans[row * 2 + 1] + 1) * 0.5 if _spans.size() > row * 2 + 1 else W * 0.5
			var foam: Color = pal.get("foam", Color("#a9d4ff"))
			if ev.surge:
				fx.shake = maxf(fx.shake, 0.35)
				fx.label(mid, row - 1.2, "SURGE!", foam, 1.2, 1.4)
				fx.burst(mid, row + 0.2, 18, foam, 4.0, 0.14, 0.7)
			else:
				fx.burst(mid, row + 0.2, 6, foam, 2.0, 0.1, 0.5)
		"drown":
			var foam: Color = pal.get("foam", Color("#a9d4ff"))
			fx.ring(cx, cy, 0.2, 1.4, foam, 0.5, 0.12)
			fx.burst(cx, cy, 8, foam, 2.0, 0.1, 0.6)
			fx.label(cx, cy - 0.9, "LOST", foam, 0.9, 1.0)
		"lava":
			fx.shake = maxf(fx.shake, 0.9)
			fx.ring(cx, cy, 0.4, 2.8, S.LAVA, 0.5, 0.25)
			fx.burst(cx, cy, 26, S.LAVA, 5.0, 0.18, 0.8)
			fx.label(cx, cy - 1.2, "LAVA!", S.LAVA_HOT, 1.1)
		"melt":
			fx.burst(cx, cy, 6, S.LAVA_HOT, 2.0, 0.1, 0.4)
		"tap":
			# The cinder mother reaching for a pocket: a hot streak from her
			# to it, a moment before it bursts.
			var from := Vector2(ev.from % W + 0.5, ev.from / W + 0.5)
			for j in 6:
				var q := from.lerp(Vector2(cx, cy), (j + 0.5) / 6.0)
				fx.burst(q.x, q.y, 2, S.LAVA_HOT, 1.5, 0.1, 0.5)
			fx.ring(cx, cy, 0.3, 1.6, S.LAVA_HOT, 0.4, 0.14)
		"collapse":
			fx.shake = maxf(fx.shake, 0.9)
			for t: int in ev.tiles:
				fx.burst(t % W + 0.5, t / W + 0.5, 10, pal.rim, 4.0, 0.16, 0.6)
				fx.ring(t % W + 0.5, t / W + 0.5, 0.2, 1.4, Color("#ffd9a8"), 0.4, 0.14)
		"built":
			fx.ring(cx, cy, 0.2, 0.9, S.YELLOW, 0.3, 0.08)
		"fill":
			fx.burst(cx, cy, 10, Color("#d9b98a"), 2.4, 0.13, 0.5)
		"shock":
			var reach: float = ev.range
			var rx := w.entrance % W + 0.5
			var ry := w.entrance / W + 0.5
			fx.shake = maxf(fx.shake, 0.7)
			fx.ring(rx, ry, 0.5, reach + 0.5, Color("#fff1b0"), 0.6, 0.2)
			fx.ring(rx, ry, 0.3, reach * 0.7, S.YELLOW, 0.45, 0.12)
			fx.label(rx, ry - 2.6, "SHOCKWAVE", S.YELLOW, 1.1, 1.2)
		"spark":
			var sx: float = ev.x / UNIT + 0.5
			var sy: float = ev.y / UNIT + 0.5
			fx.burst(sx, sy, 5, Color("#fff8c4"), 1.8, 0.07, 0.25)
			fx.ring(sx, sy, 0.2, 1.3, S.YELLOW, 0.2, 0.07)
		"lull":
			fx.label(w.entrance % W + 0.5, w.entrance / W - 3.2, "Lullaby: the rock sleeps on", Color("#d59cff"), 0.95, 1.8)
		"freeze":
			for t: int in ev.tiles:
				fx.burst(t % W + 0.5, t / W + 0.5, 3, Color("#eaf4ff"), 1.2, 0.1, 0.6)
				if ev.get("rime", false):
					# The queen's trail sealing: a crackle of ice across the tunnel.
					fx.ring(t % W + 0.5, t / W + 0.5, 0.2, 0.9, Color("#bff4ff"), 0.35, 0.07)
		"devlost", "botlost":
			fx.burst(cx, cy, 12, S.ORANGE, 3.5, 0.13)
			fx.ring(cx, cy, 0.3, 1.5, S.YELLOW, 0.4, 0.12)
		"scan":
			var radius: float = ev.radius
			fx.ring(cx, cy, 0.5, radius + 0.5, Color("#9fe7ff"), 0.7, 0.14)
			fx.ring(cx, cy, 0.2, radius * 0.6, Color("#d6f6ff"), 0.5, 0.08)


# ---------------------------------------------------------------------- frame

func _mover(m: World.Mover) -> Vector2:
	var at := Vector2(m.tile % W + 0.5, m.tile / W + 0.5)
	if m.next >= 0:
		at += Vector2(m.next % W - m.tile % W, m.next / W - m.tile / W) * (m.prog / UNIT)
	return at


var _order: Array = []
var _order_ids := PackedInt32Array()
var _plan_key := 0
var _plan_dots := PackedVector2Array()


## Works out where each sleeper's body segments are, from the trail it left.
func _update_poses() -> void:
	var w := world
	_poses.clear()
	var alive := {}
	# Big ones first, so they are not drawn over a swarm.
	# The order is sorted again only when the set of sleepers changes.
	var ids := PackedInt32Array()
	for e: World.Enemy in w.enemies:
		ids.append(e.id)
	if ids != _order_ids:
		_order_ids = ids
		_order = w.enemies.duplicate()
		_order.sort_custom(func(a: World.Enemy, b: World.Enemy) -> bool:
			return a.def.size > b.def.size if a.def.size != b.def.size else a.id < b.id)
	for e: World.Enemy in _order:
		alive[e.id] = true
		var jitter := Vector2(((e.id * 37) % 7 - 3) * 0.045, ((e.id * 53) % 7 - 3) * 0.045)
		var at := _mover(e) + jitter
		var trail: Dictionary = _trails.get(e.id, {})
		if trail.is_empty():
			trail = {"pts": PackedVector2Array(), "hp": e.hp, "hurt": 0.0}
			_trails[e.id] = trail
		var trail_pts: PackedVector2Array = trail.pts
		if trail_pts.is_empty() or absf(trail_pts[0].x - at.x) + absf(trail_pts[0].y - at.y) > 0.04:
			trail_pts.insert(0, at)
			if trail_pts.size() > 80:
				trail_pts.resize(80)
			trail.pts = trail_pts
		if e.hp < trail.hp:
			trail.hurt = time + 0.08
		trail.hp = e.hp

		var def := e.def
		var spacing := def.size * 0.42
		var pts := PackedVector2Array([at])
		var acc := 0.0
		var seg := 1
		for i in range(1, trail_pts.size()):
			if seg >= def.segments:
				break
			acc += trail_pts[i].distance_to(trail_pts[i - 1])
			if acc >= seg * spacing:
				pts.append(trail_pts[i])
				seg += 1
		while pts.size() < def.segments:
			pts.append(pts[pts.size() - 1])
		var age := w.tick - e.acted
		_poses.append({
			"def": def, "pts": pts, "dir": Vector2(C.DX[e.dir], C.DY[e.dir]), "t": time + e.id,
			"attack": 1.0 - age / 8.0 if age < 8 else 0.0, "hurt": trail.hurt > time, "slowed": e.slowed,
			"asleep": def.guard and not e.roused, "boring": (def.bore_ticks > 0 or def.loop_laps > 0) and e.next < 0 and e.tile != w.entrance,
			"at": at, "hp": float(e.hp) / e.hp_max, "stun": e.stun > 0,
		})
	if _trails.size() > alive.size():
		for id: int in _trails.keys():
			if not alive.has(id):
				_trails.erase(id)


## A broken ring round the hidden core's chamber, turning slowly.
func _core_ring(p: Pen, nest: World.Nest, t: float) -> void:
	var reach := sqrt(nest.tiles.size()) / 2.0 + 0.6
	var turn := 0.0 if calm else t * 0.15
	for k in 8:
		var a := turn + k * TAU / 8.0
		p.arc(nest.center % W + 0.5, nest.center / W + 0.5, reach, a, a + TAU / 14.0, Color("#5ff0c0", 0.6), 0.16)


## Follows the rig field downhill from a tile, for the wake-route line.
func _route(from: int) -> Array[int]:
	var dist := world.rig_all
	var out: Array[int] = [from]
	var t := from
	while dist[t] > 0 and dist[t] < C.INF and out.size() < N:
		var best := -1
		for d in 4:
			var n := C.nb(t, d)
			if n >= 0 and dist[n] < dist[t] and (best < 0 or dist[n] < dist[best]):
				best = n
		if best < 0:
			break
		out.append(best)
		t = best
	return out


## A bore worm's route ahead as two lists of lines through tile centers: the
## next WORM_NEAR tiles, then the rest. Worked out again only when the worm moves
## on or its route changes, not every frame.
const WORM_NEAR := 30
var _worm_key := {}
var _worm_lines := {}


func _worm_runs(e: World.Enemy) -> Array:
	var key := [e.tile, e.leg, e.route.size(), e.route[e.route.size() - 1] if not e.route.is_empty() else -1]
	if _worm_key.get(e.id) == key:
		return _worm_lines[e.id]
	var ahead: Array[int] = [e.tile]
	ahead.append_array(world.worm_route(e))
	var cut := mini(ahead.size(), WORM_NEAR + 1)
	var lines := [_runs(ahead.slice(0, cut)), _runs(ahead.slice(cut - 1))]
	_worm_key[e.id] = key
	_worm_lines[e.id] = lines
	return lines


## Splits a list of tiles into unbroken lines through their centers.
static func _runs(tiles: Array[int]) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	var run := PackedVector2Array()
	for i in tiles.size():
		if i > 0 and C.manhattan(tiles[i], tiles[i - 1]) != 1:
			out.append(run)
			run = PackedVector2Array()
		run.append(Vector2(tiles[i] % W + 0.5, tiles[i] / W + 0.5))
	out.append(run)
	return out


## A Tide rock's water: a blue wash over every row under the line, a
## rippling surface with foam, and a faint dashed line on the next row up
## that firms as the water gets ready to rise.
func _paint_tide(p: Pen, t: float) -> void:
	var w := world
	if _spans_for != w:
		_spans_for = w
		_spans.resize(H * 2)
		for y in H:
			var lo := W
			var hi := -1
			for x in W:
				if w.tiles[y * W + x] != C.VOID:
					lo = mini(lo, x)
					hi = maxi(hi, x)
			_spans[y * 2] = lo
			_spans[y * 2 + 1] = hi
	var water: Color = w.asteroid.palette.get("water", Color("#1e63c8"))
	var foam: Color = w.asteroid.palette.get("foam", Color("#a9d4ff"))
	for y in range(w.tide_row, H):
		var lo := _spans[y * 2]
		var hi := _spans[y * 2 + 1]
		if hi >= lo:
			p.cell(lo, y, hi - lo + 1, 1, Color(water, 0.42 if y > w.tide_row else 0.3))
	var sy := w.tide_row
	if sy >= H or _spans[sy * 2 + 1] < _spans[sy * 2]:
		return
	var surface := PackedVector2Array()
	var x0 := float(_spans[sy * 2])
	var x1 := float(_spans[sy * 2 + 1] + 1)
	var x := x0
	while x <= x1 + 0.001:
		surface.append(Vector2(x, sy + 0.1 + 0.07 * sin(t * 2.4 + x * 1.4)))
		x += 0.25
	p.path(surface, Color(foam, 0.85), 0.12)
	for i in 5:
		var f := fmod(t * 0.35 + i * 0.2, 1.0)
		var bx := x0 + fmod(i * 7.3 + floor(t * 0.35 + i * 0.2) * 3.1, maxf(1.0, x1 - x0))
		p.circle(bx, sy + 0.5 - f * 0.4, 0.05 + f * 0.06, Color(foam, 0.7 * (1.0 - f)))
	var up := sy - 1
	if up >= w.tide_cap and _spans[up * 2 + 1] >= _spans[up * 2]:
		var ready := 1.0 - float(w.tide_cd) / maxf(1.0, float(w.asteroid.tide_ticks))
		var line := PackedVector2Array([Vector2(_spans[up * 2], up + 0.5), Vector2(_spans[up * 2 + 1] + 1, up + 0.5)])
		p.dashes(line, 0.35, 0.35, -t * 0.6, Color(foam, 0.15 + 0.35 * ready), 0.08)


func _paint_actors_layer() -> void:
	if world == null:
		return
	_pen.begin(_actors, origin + _shake + Vector2(0.0, cam * tile_px), tile_px)
	_paint_actors(_pen, true)


func _paint_actors(p: Pen, with_labels: bool) -> void:
	var w := world
	var t := time
	if w.tide_row < H:
		_paint_tide(p, t)

	# Molten tunnel: a slow glow, bubbles, and a crust forming as it cools.
	for i in w.hot:
		var x := i % W
		var y := i / W
		var left := float(w.hot_left[i]) / World.LAVA_HOT
		p.alpha = 0.35 + 0.25 * sin(t * 3.0 + i)
		p.cell(x, y, 1, 1, S.LAVA_HOT)
		p.alpha = 1.0
		for j in 2:
			var f := fmod(t * 0.8 + j * 0.5 + (i % 7) * 0.13, 1.0)
			p.circle(x + 0.3 + j * 0.4, y + 0.75 - f * 0.5, 0.07 + f * 0.08, Color(S.LAVA_HOT, 1.0 - f))
		if left < 0.4:
			p.alpha = (0.4 - left) * 2.0
			p.cell(x, y, 1, 1, Color("#2a1a16"))
			p.alpha = 1.0

	# Sleeper routes: where a waking nest is digging, and the road it will take.
	for nest in w.nests:
		var active := nest.state == World.STIRRING
		if nest.state == World.AWAKE:
			active = sticky_routes or _route_until.get(nest.id, 0.0) > t
		if not active:
			continue
		var line: Array[int] = [nest.center]
		for b in w.breaches:
			if b.nest == nest.id:
				line.append_array(b.path.slice(b.at))
				break
		var from := line[line.size() - 1]
		if w.rig_all[from] < C.INF:
			line.append_array(_route(from))
		else:
			for d in 4:
				var n := C.nb(from, d)
				if n >= 0 and w.rig_all[n] < C.INF:
					line.append_array(_route(n))
					break
		p.alpha = 0.5 + 0.3 * sin(t * 8.0)
		for run in _runs(line):
			p.dashes(run, 0.3, 0.45, -t * 3.0, CYAN, 0.22)
		p.alpha = 1.0
	for b in w.breaches:
		if b.nest >= 0 or b.at >= b.path.size():
			continue
		for run in _runs(b.path.slice(b.at)):
			p.dashes(run, 0.3, 0.45, -t * 3.0, CYAN, 0.2)

	# A bore worm's route: every tile it will dig or walk on its way round,
	# brightest where it is going next.
	for e in w.enemies:
		if e.def.loop_laps <= 0 or e.hp <= 0:
			continue
		var runs := _worm_runs(e)
		var pink := Color(e.def.body).lightened(0.25)
		var pulse := 0.85 + 0.15 * sin(t * 6.0)
		# The next stretch in strong dashes over a dark edge, the rest of the
		# way as one faint dotted line: two batches each, however long.
		var near := PackedVector2Array()
		for run: PackedVector2Array in runs[0]:
			near.append_array(p.dash_segments(run, 0.34, 0.4, -t * 2.5))
		var far := PackedVector2Array()
		for run: PackedVector2Array in runs[1]:
			far.append_array(p.dash_segments(run, 0.16, 0.58, -t * 2.5))
		p.alpha = 0.95 * pulse
		p.segments(near, Color("#1a0f24"), 0.3)
		p.segments(near, pink, 0.17)
		p.alpha = 0.4 * pulse
		p.segments(far, pink, 0.15)
		p.alpha = 1.0

	# The plan: a dotted path the drill will dig in order.
	# The dots stand still, so they are worked out once per plan, not per frame.
	if not w.plan.is_empty():
		var key := w.plan.hash()
		if key != _plan_key:
			_plan_key = key
			_plan_dots = PackedVector2Array()
			for run in _runs(w.plan):
				_plan_dots.append_array(_dot_points(run, 0.34, 0.0))
		p.alpha = 0.55
		for at in _plan_dots:
			p.circle(at.x, at.y, 0.06, S.YELLOW)
		for tile in w.plan:
			p.circle(tile % W + 0.5, tile / W + 0.5, 0.13, S.YELLOW)
		p.alpha = 1.0
	# Backfill: tunnel tiles the drill will fill, hatched like rubble.
	for tile in w.fills:
		var fx0 := float(tile % W)
		var fy0 := float(tile / W)
		var rubble := Color("#d9b98a")
		p.alpha = 0.8 + 0.2 * sin(t * 4.0)
		p.path(Pen.rrect(fx0 + 0.1, fy0 + 0.1, 0.8, 0.8, 0.15), rubble, 0.11, true)
		p.line(fx0 + 0.28, fy0 + 0.28, fx0 + 0.72, fy0 + 0.72, rubble, 0.11)
		p.line(fx0 + 0.72, fy0 + 0.28, fx0 + 0.28, fy0 + 0.72, rubble, 0.11)
		p.alpha = 1.0
	# Seismograph: a target on the nest the next tremor mark will wake.
	if w.mods.seismograph != 0 and w.threshold_idx < w.thresholds().size():
		var next := w.next_to_wake()
		if next != null:
			var sx := next.center % W + 0.5
			var sy := next.center / W + 0.5
			var pulse := fmod(t * 0.8, 1.0)
			p.alpha = 0.8
			p.ring(sx, sy, 1.9, CYAN, 0.09)
			p.alpha = 1.0 - pulse
			p.ring(sx, sy, 1.9 + pulse * 1.6, CYAN, 0.07)
			p.alpha = 0.8
			for d in 4:
				p.line(sx + C.DX[d] * 1.5, sy + C.DY[d] * 1.5, sx + C.DX[d] * 2.4, sy + C.DY[d] * 2.4, CYAN, 0.09)
			p.alpha = 1.0
	if not stroke.is_empty():
		var pale := Color("#fff3ae")
		for run in _runs(stroke):
			_dots(p, run, 0.38, -t * 2.0, 0.1, pale)
		var head := stroke[stroke.size() - 1]
		p.circle(head % W + 0.5, head / W + 0.5, 0.3 + sin(t * 10.0) * 0.05, pale)

	# Loose ore waiting for a hauler.
	if w.loose_count > 0:
		var loose := w.loose
		var left := w.loose_count
		for i in N:
			if loose[i] != 0:
				S.ore_gem(p, i % W + 0.5, i / W + 0.55 + sin(t * 3.0 + i) * 0.05, loose[i], 0.24, t)
				left -= 1
				if left <= 0:
					break

	# Sleeping and stirring nests. The core's place shows from the start, as a
	# broken ring, so there is something to dig for; what is in it does not.
	for nest in w.nests:
		if nest.core and nest.state == World.DORMANT and w.revealed[nest.center] == 0:
			_core_ring(p, nest, t)
		if nest.state > World.STIRRING or (nest.state == World.DORMANT and w.revealed[nest.center] == 0):
			continue
		var nx := nest.center % W + 0.5
		var ny := nest.center / W + 0.5
		# A giant chamber (the Hive's core) gets a pod to match.
		S.nest_pod(p, nx, ny, t, nest.core, nest.state == World.STIRRING, 1.0 + (nest.tiles.size() - 9) / 24.0)
		if nest.state == World.DORMANT:
			_zzz(p, nx + 0.9, ny - 1.4, t)

	# Foam fields under everything that walks.
	for d in w.devices:
		if d.def.kind == Content.KIND_SLOW and d.build == 0:
			p.circle(d.tile % W + 0.5, d.tile / W + 0.5, d.def.reach + 0.5, Color(1.0, 0.97, 0.9, 0.08))
	for d in w.devices:
		_paint_device(p, d, t)

	# Each tile being dug, or filled, and how far along it is.
	for drill in w.bots:
		if drill.drill and drill.alive and drill.dig >= 0 and drill.dig_need > 0:
			p.arc(
				drill.dig % W + 0.5, drill.dig / W + 0.5, 0.36,
				-PI / 2.0, -PI / 2.0 + float(drill.dig_prog) / drill.dig_need * TAU, S.YELLOW, 0.14)

	for b in w.bots:
		# The bots come down with the rig.
		if not b.alive or landing >= 0.0:
			continue
		var at := _mover(b)
		if b.drill:
			S.drill_bot(p, at.x, at.y, C.DX[b.dir], C.DY[b.dir], b.dig >= 0, t)
		else:
			S.hauler(p, at.x, at.y, C.DX[b.dir], b.cargo, t)
		if b.hp < b.hp_max:
			_bar(p, at.x, at.y - 0.6, 0.7, float(b.hp) / b.hp_max, S.ORANGE)

	for pose in _poses:
		var def: Content.EnemyDef = pose.def
		if contrast and not pose.asleep:
			var at: Vector2 = pose.at
			p.circle(at.x, at.y, def.size * 0.5 + 0.28, Color(1.0, 0.96, 0.88, 0.5))
		S.enemy(p, def, pose.pts, pose.dir, pose.t, pose.attack, pose.hurt, pose.slowed, pose.asleep, pose.boring)
		if pose.hp < 1.0:
			var at: Vector2 = pose.at
			_bar(p, at.x, at.y - def.size * 0.5 - 0.25, maxf(0.5, def.size), pose.hp, Color("#7dffd0"))
		if pose.stun:
			# Stunned by the shockwave: sparks circling its head.
			var at: Vector2 = pose.at
			for j in 3:
				var a: float = t * 6.0 + j * TAU / 3.0
				p.circle(at.x + cos(a) * def.size * 0.45, at.y - def.size * 0.55 + sin(a) * 0.12, 0.08, S.YELLOW)

	# The rig, on the surface above its shaft.
	var ex := w.entrance % W + 0.5
	var ey := float(w.entrance / W)
	var thrust := 0.0
	if w.liftoff >= 0:
		thrust = 0.3 + 0.7 * (1.0 - float(w.liftoff) / w.mods.lift_ticks)
	elif flight >= 0.0 and flight_kind == "rig":
		thrust = 1.0 + 0.4 * clampf((flight - SPOOL) / 1.5, 0.0, 1.0)
	elif landing >= 0.0:
		thrust = 1.1
	elif _settled < GIVE:
		thrust = maxf(0.0, 0.6 - _settled * 3.0)
	var gun_angle := 0.0
	if w.tick - w.gun_fired < 12:
		gun_angle = atan2(w.gun_aim_y / UNIT + 0.5 - (ey - 1.05), w.gun_aim_x / UNIT + 0.5 - ex) - PI / 2.0
	S.rig(p, ex, ey, {
		"t": t,
		"kind": w.rig_id,
		"hull_frac": float(w.hull) / w.hull_max,
		"gun_flash": 1.0 if w.tick - w.gun_fired < 4 else 0.0,
		"gun_angle": gun_angle,
		"gun_out": gun_out,
		"thrust": thrust,
		"lift": _drop() if landing >= 0.0 else (rise() if flight_kind == "rig" else 0.0),
		"squat": 0.7 * sin(PI * sqrt(clampf(_settled / GIVE, 0.0, 1.0))),
		"look": Vector2(0.0, 0.7) if landing >= 0.0 else Vector2.ZERO,
		"alarm": w.hull * 10 < w.hull_max * 3 and sin(t * 8.0) > 0.0,
		"caw": _call_gape(t),
	})

	if flight_kind == "pod":
		S.pod(p, ex, ey - 2.4 - rise(), t, flight >= 0.0)

	fx.draw(p)

	# Selection and range previews.
	if selected >= 0:
		var def: Content.DeviceDef = null
		if armed != "":
			def = Content.device(armed)
		elif w.device_at[selected] >= 0:
			def = w.devices[w.device_at[selected]].def
		if def != null:
			_range_preview(p, selected, def)
		var g := 0.08 + sin(t * 6.0) * 0.04
		p.path(Pen.rrect(selected % W - g, selected / W - g, 1 + g * 2, 1 + g * 2, 0.25), Color.WHITE, 0.1, true)

	# A hold that will remove a device: a red ring filling clockwise round it.
	if not hold_ring.is_empty():
		var hx := int(hold_ring.tile) % W + 0.5
		var hy := int(hold_ring.tile) / W + 0.5
		var frac := clampf(float(hold_ring.frac), 0.0, 1.0)
		# Sized in screen points, so it reads on a zoomed-out rock too.
		var pt := dpr / tile_px
		var rr := maxf(0.95, 22.0 * pt)
		p.alpha = 0.5
		p.ring(hx, hy, rr, Color("#170d12"), 7.0 * pt)
		p.alpha = 1.0
		var arc := PackedVector2Array()
		var steps := maxi(2, ceili(frac * 32.0))
		for i in steps + 1:
			var a := -PI / 2.0 + TAU * frac * i / steps
			arc.append(Vector2(hx + cos(a) * rr, hy + sin(a) * rr))
		p.path(arc, Color("#ff5a4d"), 5.0 * pt)

	# The ghost finger: presses at the start, draws the path, lifts, rests.
	if demo.size() >= 2:
		var cycle := fmod(t, 2.6)
		var length := 0.0
		for i in demo.size() - 1:
			length += demo[i].distance_to(demo[i + 1])
		var go := clampf((cycle - 0.35) / 1.5, 0.0, 1.0)
		go = go * go * (3.0 - 2.0 * go)
		var fade := clampf((2.4 - cycle) / 0.4, 0.0, 1.0) * clampf(cycle / 0.25, 0.0, 1.0)
		var walked := PackedVector2Array([demo[0]])
		var left := go * length
		var tip := demo[0]
		for i in demo.size() - 1:
			var step := demo[i].distance_to(demo[i + 1])
			if left >= step:
				left -= step
				tip = demo[i + 1]
				walked.append(tip)
				continue
			tip = demo[i].lerp(demo[i + 1], left / step)
			walked.append(tip)
			break
		# Sized in screen points: the guided rock is shown whole, small.
		var pt := dpr / tile_px
		p.alpha = 0.8 * fade
		if walked.size() >= 2:
			p.segments(_pairs(walked), Color("#fff3ae"), 5.0 * pt)
			for q in walked:
				p.circle(q.x, q.y, 2.5 * pt, Color("#fff3ae"))
		if cycle < 0.45:
			p.alpha = (1.0 - cycle / 0.45) * fade
			p.ring(demo[0].x, demo[0].y, (10.0 + cycle * 40.0) * pt, Color.WHITE, 3.0 * pt)
		p.alpha = 0.9 * fade
		p.blob(tip.x + 4.0 * pt, tip.y + 5.0 * pt, 13.0 * pt, Color("#f4efff"), 3.0 * pt)
		p.alpha = 1.0

	if with_labels:
		fx.draw_labels(p, 11.0 * dpr)


## A polyline as the start and end of each of its segments.
static func _pairs(line: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in line.size() - 1:
		out.append(line[i])
		out.append(line[i + 1])
	return out


static func _dots(p: Pen, run: PackedVector2Array, gap: float, phase: float, r: float, color: Color) -> void:
	for at in _dot_points(run, gap, phase):
		p.circle(at.x, at.y, r, color)


## Points every gap along a run of lines, starting phase in.
static func _dot_points(run: PackedVector2Array, gap: float, phase: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var pos := fposmod(phase, gap)
	for i in run.size() - 1:
		var a := run[i]
		var b := run[i + 1]
		var length := a.distance_to(b)
		var d := gap - pos if pos > 0.0 else 0.0
		while d < length:
			out.append(a.lerp(b, d / length))
			d += gap
		pos = fposmod(pos + length, gap)
	return out


func _zzz(p: Pen, x: float, y: float, t: float) -> void:
	for j in 2:
		var f := fmod(t * 0.5 + j * 0.5, 1.0)
		var z := 0.22 + f * 0.2
		var zx := x + f * 0.7
		var zy := y - f * 1.1
		p.alpha = 1.0 - f
		p.path(PackedVector2Array([
			Vector2(zx - z, zy - z), Vector2(zx + z, zy - z), Vector2(zx - z, zy + z), Vector2(zx + z, zy + z),
		]), Color("#7dffd0"), 0.09)
	p.alpha = 1.0


func _bar(p: Pen, x: float, y: float, width: float, frac: float, color: Color) -> void:
	p.rect(x - width / 2.0 - 0.04, y - 0.09, width + 0.08, 0.18, S.OUTLINE)
	p.rect(x - width / 2.0, y - 0.05, width * clampf(frac, 0.0, 1.0), 0.1, color)


func _paint_device(p: Pen, d: World.Device, t: float) -> void:
	var w := world
	var x := d.tile % W + 0.5
	var y := d.tile / W + 0.5
	var building := d.build > 0
	var total := maxi(1, (d.def.build_ticks * w.mods.build_pct) / 100)
	var kind := d.def.kind
	if building and kind != Content.KIND_CHARGE:
		p.alpha = 0.55
	var flash := 1.0 if w.tick - d.fired < 3 else 0.0
	match kind:
		Content.KIND_LANE:
			var angle := PI / 2.0
			if w.tick - d.fired < C.TPS:
				angle = atan2(d.aim_y / UNIT + 0.5 - y, d.aim_x / UNIT + 0.5 - x)
			else:
				var best := 0
				for j in range(1, 4):
					if d.lanes[j] > d.lanes[best]:
						best = j
				angle = atan2(C.DY[best], C.DX[best]) + sin(t * 1.5 + d.id) * 0.15
			S.sentry(p, x, y, angle, flash)
		Content.KIND_AREA:
			S.coil(p, x, y, t, flash)
		Content.KIND_DOOR:
			S.door(p, x, y, float(d.hp) / d.hp_max)
		Content.KIND_SLOW:
			S.foam(p, x, y, t)
		Content.KIND_FLAME:
			var best := 0
			if w.tick - d.fired < C.TPS * 2:
				best = d.aim_x
			else:
				for j in range(1, 4):
					if d.lanes[j] > d.lanes[best]:
						best = j
			var heat := clampf(1.0 - float(w.tick - d.fired) / (C.TPS * 0.6), 0.0, 1.0)
			S.flame(p, x, y, atan2(C.DY[best], C.DX[best]), heat)
		Content.KIND_DECOY:
			S.decoy(p, x, y, t, 1.0 if d.live > 0 else 0.0)
		Content.KIND_REPAIR:
			S.repair(p, x, y, 1.0 if w.tick - d.fired < 6 else 0.0)
		_:
			S.charge(p, x, y, t, 1.0 - float(d.build) / total)
	p.alpha = 1.0
	if building:
		p.arc(
			x, y, 0.52, -PI / 2.0, -PI / 2.0 + (1.0 - float(d.build) / total) * TAU,
			S.RED if kind == Content.KIND_CHARGE else S.YELLOW, 0.1)
	elif d.hp < d.hp_max:
		_bar(p, x, y - 0.62, 0.8, float(d.hp) / d.hp_max, S.YELLOW)


func _range_preview(p: Pen, tile: int, def: Content.DeviceDef) -> void:
	var w := world
	var x := tile % W + 0.5
	var y := tile / W + 0.5
	var wash := Color(1.0, 0.82, 0.25, 0.22)
	match def.kind:
		Content.KIND_LANE, Content.KIND_FLAME:
			var lane := def.reach + (w.mods.sentry_range if def.kind == Content.KIND_LANE else 0)
			if def.kind == Content.KIND_FLAME:
				wash = Color(1.0, 0.45, 0.2, 0.28)
			for d in 4:
				var at := tile
				for j in lane:
					at = C.nb(at, d)
					if at < 0 or w.tiles[at] != C.OPEN:
						break
					if w.device_at[at] >= 0 and w.devices[w.device_at[at]].def.kind == Content.KIND_DOOR:
						break
					p.rect(at % W + 0.1, at / W + 0.1, 0.8, 0.8, wash)
		Content.KIND_AREA, Content.KIND_SLOW, Content.KIND_DECOY, Content.KIND_REPAIR:
			var reach := def.reach + 0.5 + (w.mods.coil_range if def.kind == Content.KIND_AREA else 0)
			p.circle(x, y, reach, wash)
			p.ring(x, y, reach, Color(1.0, 0.82, 0.25, 0.7), 0.07)
		Content.KIND_CHARGE:
			var red := Color(1.0, 0.35, 0.3, 0.3)
			var shown := 0
			p.rect(x - 0.5, y - 0.5, 1, 1, red)
			for d in 4:
				var n := C.nb(tile, d)
				if shown < def.collapse - 1 and n >= 0 and w.tiles[n] == C.OPEN:
					p.rect(n % W, n / W, 1, 1, red)
					shown += 1


# ---------------------------------------------------------------------- loupe

func _loupe_radius() -> float:
	return 46.0 * dpr


func _loupe_center() -> Vector2:
	var r := _loupe_radius()
	var finger: Vector2 = loupe.at * dpr
	var c := finger - Vector2(0, 92.0 * dpr)
	if c.y < r + 6.0:
		# No room above the finger: move the loupe to the side.
		c.y = maxf(r + 6.0, finger.y)
		c.x += (1.0 if c.x < _px_size.x / 2.0 else -1.0) * 100.0 * dpr
	c.x = clampf(c.x, r + 4.0, _px_size.x - r - 4.0)
	return c


func _paint_loupe_mask() -> void:
	if loupe != null:
		_loupe_mask.draw_circle(_loupe_center(), _loupe_radius(), Color.WHITE, true, -1.0, true)


func _paint_loupe_rock() -> void:
	if loupe == null:
		return
	var r := _loupe_radius()
	var c := _loupe_center()
	var src := 6.5 * tile_px
	var focus: Vector2 = origin + loupe.tile * tile_px
	var dest := Rect2(c - Vector2(r, r), Vector2(r, r) * 2.0)
	_loupe_rock.draw_rect(dest, SPACE)
	# The bands, magnified about the focus; the mask clips them to the lens.
	var m := dest.size.x / src
	_loupe_rock.draw_set_transform(dest.position - (focus - Vector2(src, src) / 2.0) * m, 0.0, Vector2(m, m))
	_draw_terrain(_loupe_rock)
	_loupe_rock.draw_set_transform(Vector2.ZERO)


func _paint_loupe_actors() -> void:
	if loupe == null or world == null:
		return
	var zoom := _loupe_radius() * 2.0 / 6.5
	var pen := Pen.new()
	pen.font = _pen.font
	pen.begin(_loupe_actors, _loupe_center() - loupe.tile * zoom, zoom)
	_paint_actors(pen, false)


func _paint_loupe_rim() -> void:
	if loupe == null:
		return
	var c := _loupe_center()
	var r := _loupe_radius()
	_loupe_rim.draw_circle(c, r, S.OUTLINE, false, 5.0 * dpr, true)
	_loupe_rim.draw_circle(c, r, Color.WHITE, false, 2.0 * dpr, true)


# ----------------------------------------------------------------- flight

## Starts the landing: the rig drops in from the top of the screen while the
## rock comes up to meet it. The game holds the run's clock until `landed`.
func start_landing() -> void:
	landing = 0.0
	clip_contents = false
	cam = _land_cam()


## Puts the rig on its pad now.
func land_now(cut: bool = true) -> void:
	if landing < 0.0:
		return
	landing = -1.0
	cam = 0.0
	clip_contents = true
	_settled = 0.0
	var ex := world.entrance % W + 0.5
	var ey := float(world.entrance / W)
	fx.shake = maxf(fx.shake, 0.5)
	for side: float in [-1.0, 1.0]:
		fx.burst(ex + side * 1.7, ey - 0.1, 8, world.asteroid.palette.rim, 3.2, 0.24, 0.7)
	landed.emit(cut)


func _land(dt: float) -> void:
	landing += dt
	if landing >= LAND:
		land_now(false)
		return
	cam = _land_cam()
	var ex := world.entrance % W + 0.5
	var ey := float(world.entrance / W)
	var h := _drop()
	for bell: float in [-0.8, 0.8]:
		fx.burst(ex + bell, ey - 0.2 - h, 1, S.YELLOW, 1.2, 0.18, 0.25)
	if h < 5.0 and randf() < 0.8:
		# The exhaust reaches the ground and blows dust along it.
		var side := -1.0 if randf() < 0.5 else 1.0
		fx.shake = maxf(fx.shake, 0.2)
		fx.burst(ex + side * (0.8 + randf() * 2.2), ey - 0.1, 2, world.asteroid.palette.rim, 2.6, 0.2, 0.6)


## The camera's height during the landing. It starts with all of the rock
## below the screen and eases up to rest.
func _land_cam() -> float:
	var u := clampf(landing / LAND, 0.0, 1.0)
	return _land_from() * (1.0 - u * u * (3.0 - 2.0 * u))


func _land_from() -> float:
	var top_px := -get_global_rect().position.y * dpr
	var screen_px := get_viewport_rect().size.y * dpr
	return maxf(4.0, (top_px + screen_px - origin.y) / tile_px - float(world.entrance / W) + ROCK_OUT)


## How far above its pad the landing rig is, in tiles: from out of sight over
## the top of the screen, slowing all the way down to a firm touch.
func _drop() -> float:
	var top_px := -get_global_rect().position.y * dpr
	var from := _land_from() + float(world.entrance / W) - (top_px - origin.y) / tile_px + RIG_OUT
	var left := 1.0 - clampf(landing / LAND, 0.0, 1.0)
	return from * (0.88 * left * left + 0.12 * left)


## Starts the flight off the rock. The board stops clipping to its own rect so
## the rig can fly up past the status strip, and the rock can sink past the
## tray, which the game fades out meanwhile.
func start_flight(kind: String) -> void:
	flight = 0.0
	flight_kind = kind
	cam = 0.0
	clip_contents = false
	fx.shake = maxf(fx.shake, 0.6)
	_plan_flight()


## Jumps to the end of the flight: the rock out of sight, the camera at rest.
func skip_flight() -> void:
	if flight < 0.0:
		return
	flight = maxf(flight, float(_plan.end) + 0.5)
	cam = _plan.height
	# The game holds the board still from here on; first the rock has to go.
	_catch_up = true


## True once the camera has stopped and the rig has left the screen.
func flight_done() -> bool:
	return flight >= 0.0 and not _plan.is_empty() and flight >= float(_plan.end) and _rig_gone()


## How far the rig (or the pod) has risen above its pad, in tiles.
func rise(at: float = -1.0) -> float:
	var t := flight if at < 0.0 else at
	if t < SPOOL:
		return 0.0
	var s := t - SPOOL
	return 0.5 * RISE * s * s


## Where the camera goes. It follows the rig, easing ahead of it so the rig
## settles a little above the middle of the screen, until it has climbed half
## the height that takes the rock out of frame. Then it slows at a constant
## rate, a parabola in time, and stops exactly when the rock has left the
## bottom of the screen. The rig keeps accelerating and flies out of the top.
func _plan_flight() -> void:
	var top_px := -get_global_rect().position.y * dpr
	var screen_px := get_viewport_rect().size.y * dpr
	var ey := float(world.entrance / W)
	# The rig's middle, about two tiles above its feet, settles at 40% down.
	var lead := maxf(0.0, (top_px + screen_px * 0.4 - origin.y) / tile_px - (ey - 2.0))
	# The rock's highest tile, with room for its outline.
	var rock_top := float(H)
	for i in N:
		if world.tiles[i] != C.VOID:
			rock_top = float(i / W)
			break
	var height := maxf(lead + 4.0, (top_px + screen_px - origin.y) / tile_px - rock_top + 2.0)
	_plan = {"lead": lead, "height": height}
	var switch_at := height * 0.5
	# Find when the follow reaches the switch point, and how fast it moves then.
	var t := SPOOL
	while _follow(t) < switch_at and t < 30.0:
		t += 1.0 / 240.0
	var v := maxf(1.0, (_follow(t + 0.01) - _follow(t - 0.01)) / 0.02)
	var left := height - _follow(t)
	var decel := v * v / (2.0 * left)
	_plan.merge({"t1": t, "c1": _follow(t), "v1": v, "decel": decel, "end": t + v / decel})


## The camera height while it follows the rig.
func _follow(t: float) -> float:
	var ease := clampf((t - SPOOL * 0.5) / 1.4, 0.0, 1.0)
	ease = ease * ease * (3.0 - 2.0 * ease)
	return rise(t) + float(_plan.lead) * ease


func _fly(dt: float) -> void:
	flight += dt
	if flight < float(_plan.t1):
		cam = _follow(flight)
	else:
		var s := minf(flight, float(_plan.end)) - float(_plan.t1)
		cam = float(_plan.c1) + float(_plan.v1) * s - 0.5 * float(_plan.decel) * s * s
	var ex := world.entrance % W + 0.5
	var ey := float(world.entrance / W)
	var h := rise()
	if flight < SPOOL + 0.6:
		# Rumble on the pad, and dust thrown off the surface.
		fx.shake = maxf(fx.shake, 0.35)
		if randf() < 0.7:
			var side := -1.0 if randf() < 0.5 else 1.0
			fx.burst(ex + side * (1.6 + randf() * 2.0), ey - 0.1, 2, world.asteroid.palette.rim, 2.6, 0.22, 0.7)
	if _rig_gone():
		return
	if flight_kind == "rig":
		# Exhaust from both engines, trailing below the rig.
		for bell: float in [-0.8, 0.8]:
			fx.burst(ex + bell, ey - 0.4 - h, 1, S.YELLOW, 1.2, 0.2, 0.35)
			if randf() < 0.6:
				fx.burst(ex + bell, ey + 0.2 - h, 1, Color(0.75, 0.7, 0.85, 0.5), 0.8, 0.35, 0.9)
	else:
		fx.burst(ex, ey - 1.7 - h, 1, S.YELLOW, 1.0, 0.15, 0.3)


func _rig_gone() -> bool:
	if _plan.is_empty():
		return false
	var top_px := -get_global_rect().position.y * dpr
	# The rig's antenna is about 4.5 tiles above its feet; the pod is smaller.
	var tip := float(world.entrance / W) - (4.6 if flight_kind == "rig" else 3.2) - rise() + cam
	# Its flame trails about two tiles below its feet.
	return origin.y + (tip + 6.5) * tile_px < top_px
