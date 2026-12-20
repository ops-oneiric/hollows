extends RefCounted
## Asteroid generation. Integer math only: the same seed gives the same rock on
## every device, which is what makes the daily asteroid fair.
##
## Steps follow the design document:
##   1. Shape: an ellipse roughened with noise.
##   2. Hardness bands that increase with depth.
##   3. Caverns and gas pockets. A Hollow rock is carved into large caverns.
##   4. Ore veins laid as random walks, richer deeper down.
##   5. Nests, spaced apart and stronger with depth, plus one at the core. In
##      a Hollow rock, cavern corridors then chain the nests together.
##   6. Validation; a seed that fails is rerolled.

const C = preload("res://sim/consts.gd")
const Content = preload("res://sim/content.gd")
const Rng = preload("res://sim/rng.gd")

const W := C.W
const H := C.H
const N := C.N
const CX := W >> 1
const TOP := 6
const CY := 30
const RX := 16
const RY := 25
const CELL := 5


class NestSeed:
	var tiles: Array[int] = []
	var center: int
	## 1 is the shallowest band, 3 the deepest.
	var depth: int
	var core: bool


class Asteroid:
	var tiles: PackedByteArray
	var nests: Array[NestSeed] = []
	## The open tile directly under the rig. Every tunnel connects back to it.
	var entrance: int
	## First and last rows that hold rock.
	var top: int
	var bottom: int
	var ore_value: int
	## How many rerolls the seed needed.
	var attempt: int


var _rng: Rng
var _tiles: PackedByteArray
var _edge: PackedInt32Array
var _bottom: int
var _entrance: int
var _nests: Array[NestSeed]


static func generate(seed_value: int, def: Content.AsteroidDef) -> Asteroid:
	for attempt in 200:
		var maker := new()
		var a := maker._try(Rng.new(Rng.mix_seed(seed_value, attempt)), def)
		if a != null:
			a.attempt = attempt
			return a
	push_error("No valid asteroid for seed %d" % seed_value)
	return null


static func _is_plain_rock(t: int) -> bool:
	return t == C.REGOLITH or t == C.ROCK or t == C.HARD


static func _isqrt(v: int) -> int:
	var r := 0
	while (r + 1) * (r + 1) <= v:
		r += 1
	return r


func _edge_noise() -> PackedInt32Array:
	var ctrl := PackedInt32Array()
	for k in H / 6 + 2:
		ctrl.append(_rng.between(-2, 2))
	var out := PackedInt32Array()
	out.resize(H)
	for y in H:
		var k := y / 6
		var f := y % 6
		out[y] = ctrl[k] + ((ctrl[k + 1] - ctrl[k]) * f) / 6
	return out


func _depth_pct(y: int) -> int:
	return ((y - TOP) * 100) / (_bottom - TOP)


## A random rock tile within a depth band, at least `min_edge` from the surface.
func _pick_tile(pct_lo: int, pct_hi: int, min_edge: int) -> int:
	for tries in 60:
		var y := TOP + ((_bottom - TOP) * _rng.between(pct_lo, pct_hi)) / 100
		var x := _rng.between(2, W - 3)
		var i := y * W + x
		if _is_plain_rock(_tiles[i]) and _edge[i] >= min_edge:
			return i
	return -1


func _vein(type: int, count: int, pct_lo: int, pct_hi: int) -> void:
	for v in count:
		var at := _pick_tile(pct_lo, pct_hi, 1)
		if at < 0:
			continue
		var steps := _rng.between(4, 8)
		for s in steps:
			if _is_plain_rock(_tiles[at]) and C.manhattan(at, _entrance) > 1:
				_tiles[at] = type
			var n := C.nb(at, _rng.below(4))
			if n >= 0 and _tiles[n] != C.VOID:
				at = n


## Each nest is a 3x3 chamber; a bigger one (radius 2 and up) has its
## corners cut off.
func _place_nest(cx: int, cy: int, depth: int, core: bool, r: int = 1) -> bool:
	var center := cy * W + cx
	var cells: Array[int] = []
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			if r >= 2 and absi(dx) == r and absi(dy) == r:
				continue
			var x := cx + dx
			var y := cy + dy
			if not C.in_bounds(x, y):
				return false
			var i := y * W + x
			if _tiles[i] == C.VOID or _edge[i] < 3:
				return false
			cells.append(i)
	if C.manhattan(center, _entrance) < 12:
		return false
	for other in _nests:
		if C.manhattan(center, other.center) < 9:
			return false
	for i in cells:
		_tiles[i] = C.NEST
	# Nothing open or explosive may touch a sleeping nest.
	for dy in range(-r - 1, r + 2):
		for dx in range(-r - 1, r + 2):
			var x := cx + dx
			var y := cy + dy
			if not C.in_bounds(x, y):
				continue
			var i := y * W + x
			if _tiles[i] == C.OPEN or _tiles[i] == C.GAS or _tiles[i] == C.MAGMA:
				_tiles[i] = C.ROCK
	var nest := NestSeed.new()
	nest.tiles = cells
	nest.center = center
	nest.depth = depth
	nest.core = core
	_nests.append(nest)
	return true


func _try(rng: Rng, def: Content.AsteroidDef) -> Asteroid:
	_rng = rng
	_tiles = PackedByteArray()
	_tiles.resize(N)
	_nests = []

	# 1. Shape. Each row gets a half-width from the ellipse plus smooth noise
	# on the left and right edges.
	var nl := _edge_noise()
	var nr := _edge_noise()
	_bottom = TOP
	for y in range(TOP, H):
		var t := y - CY
		var s := RY * RY - t * t
		if s <= 0:
			continue
		var hw := (RX * _isqrt(s)) / RY
		if hw <= 0:
			continue
		var left := CX - hw + nl[y]
		var right := CX + hw - 1 + nr[y]
		if y <= TOP + 2:
			# Keep a landing pad under the rig.
			left = mini(left, CX - 2)
			right = maxi(right, CX + 2)
		left = maxi(1, left)
		right = mini(W - 2, right)
		for x in range(left, right + 1):
			_tiles[y * W + x] = C.ROCK
		if right >= left:
			_bottom = y

	# Distance from each rock tile to open space, for the regolith shell and
	# for keeping caverns and nests away from the surface.
	_edge = PackedInt32Array()
	_edge.resize(N)
	_edge.fill(-1)
	var queue: Array[int] = []
	for i in N:
		if _tiles[i] == C.VOID:
			continue
		var exposed := false
		for d in 4:
			var n := C.nb(i, d)
			if n < 0 or _tiles[n] == C.VOID:
				exposed = true
		if exposed:
			_edge[i] = 1
			queue.append(i)
	var q := 0
	while q < queue.size():
		var i := queue[q]
		q += 1
		for d in 4:
			var n := C.nb(i, d)
			if n >= 0 and _tiles[n] != C.VOID and _edge[n] < 0:
				_edge[n] = _edge[i] + 1
				queue.append(n)

	# 2. Hardness. Blobby value noise on a coarse lattice, with a threshold
	# that rises with depth.
	var lw := W / CELL + 2
	var lh := H / CELL + 2
	var lattice := PackedInt32Array()
	lattice.resize(lw * lh)
	for i in lw * lh:
		lattice[i] = _rng.below(256)
	for y in H:
		for x in W:
			var i := y * W + x
			if _tiles[i] == C.VOID:
				continue
			if _edge[i] <= 2:
				_tiles[i] = C.REGOLITH
				continue
			var gx := x / CELL
			var gy := y / CELL
			var fx := x % CELL
			var fy := y % CELL
			var a := lattice[gy * lw + gx]
			var b := lattice[gy * lw + gx + 1]
			var c := lattice[(gy + 1) * lw + gx]
			var d := lattice[(gy + 1) * lw + gx + 1]
			var v := ((a * (CELL - fx) + b * fx) * (CELL - fy) + (c * (CELL - fx) + d * fx) * fy) / (CELL * CELL)
			var threshold := 45 + (_depth_pct(y) * 60) / 100 + def.hard_bias
			if v < threshold:
				_tiles[i] = C.HARD

	_entrance = TOP * W + CX

	# 3. Caverns and gas pockets.
	if def.cavern_cut > 0:
		_hollow_out(def.cavern_cut)
	for c in def.caverns:
		var at := _pick_tile(20, 90, 4)
		if at < 0 or C.manhattan(at, _entrance) < 8:
			continue
		var steps := _rng.between(10, 16)
		for s in steps:
			_tiles[at] = C.OPEN
			var n := C.nb(at, _rng.below(4))
			if n >= 0 and _tiles[n] != C.VOID and _edge[n] >= 3:
				at = n
	for g in def.gas_pockets:
		var at := _pick_tile(12, 98, 2)
		if at < 0 or C.manhattan(at, _entrance) < 6:
			continue
		_tiles[at] = C.GAS
		if _rng.chance(50):
			var n := C.nb(at, _rng.below(4))
			if n >= 0 and _is_plain_rock(_tiles[n]) and C.manhattan(n, _entrance) >= 6:
				_tiles[n] = C.GAS

	# Lava pockets: seams of two to four tiles, kept out of the rig's first view.
	for l in def.lava_pockets:
		var at := _pick_tile(15, 96, 2)
		if at < 0 or C.manhattan(at, _entrance) < 10:
			continue
		_tiles[at] = C.MAGMA
		for k in _rng.between(1, 3):
			var n := C.nb(at, _rng.below(4))
			if n >= 0 and _is_plain_rock(_tiles[n]) and _edge[n] >= 2 and C.manhattan(n, _entrance) >= 10:
				_tiles[n] = C.MAGMA
				at = n

	# 4. Ore veins.
	_vein(C.IRON, def.veins_iron, 4, 60)
	_vein(C.COBALT, def.veins_cobalt, 28, 85)
	_vein(C.LUMEN, def.veins_lumen, 55, 98)

	# 5. Nests. The core nest sits deep on the center line.
	var core_y := TOP + ((_bottom - TOP) * 68) / 100
	var placed_core := false
	var tries := 0
	while tries < 20 and not placed_core:
		var nx := CX + _rng.between(-2, 2)
		var ny := core_y + _rng.between(-2, 2)
		placed_core = _place_nest(nx, ny, 3, true, def.core_size)
		tries += 1
	if not placed_core:
		return null

	var bands: Array[Vector2i] = [Vector2i(22, 40), Vector2i(42, 60), Vector2i(70, 88)]
	var side := 1 if _rng.chance(50) else -1
	for n in def.nests:
		var depth := 1 + (n * 3) / def.nests
		var band := bands[depth - 1]
		var ok := false
		tries = 0
		while tries < 40 and not ok:
			var y := TOP + ((_bottom - TOP) * _rng.between(band.x, band.y)) / 100
			var x := CX + side * _rng.between(5, 12)
			ok = _place_nest(x, y, depth, false)
			tries += 1
		if not ok:
			return null
		side = -side
	# Wake order should run shallow to deep; keep the core last. A stable
	# insertion sort, so equal rows keep the order they were placed in.
	for i in range(1, _nests.size()):
		var j := i
		while j > 0 and _nest_before(_nests[j], _nests[j - 1]):
			var swap := _nests[j]
			_nests[j] = _nests[j - 1]
			_nests[j - 1] = swap
			j -= 1

	if def.link_nests:
		for i in range(_nests.size() - 1):
			_link(_nests[i], _nests[i + 1])

	# The richest ore rings the core nest. That is the reason to stay late.
	var core := _nests[_nests.size() - 1]
	var ring := def.core_size + 2
	for k in def.core_ore:
		var dx := _rng.between(-ring, ring)
		var dy := _rng.between(-ring, ring)
		if maxi(absi(dx), absi(dy)) < ring - 1:
			continue
		var x := core.center % W + dx
		var y := core.center / W + dy
		if not C.in_bounds(x, y):
			continue
		var i := y * W + x
		if _is_plain_rock(_tiles[i]):
			_tiles[i] = C.LUMEN if _rng.chance(60) else C.COBALT

	# The rig's starting shaft.
	_tiles[_entrance] = C.OPEN
	_tiles[(TOP + 1) * W + CX] = C.OPEN

	# 6. Validation.
	var ore_value := 0
	for i in N:
		ore_value += C.ORE_VALUE[C.ore_of_tile(_tiles[i])]
	if ore_value < def.ore_min or ore_value > def.ore_max:
		return null

	# Every nest must be reachable by digging from the rig.
	var seen := PackedByteArray()
	seen.resize(N)
	var reach: Array[int] = [_entrance]
	seen[_entrance] = 1
	q = 0
	while q < reach.size():
		var i := reach[q]
		q += 1
		for d in 4:
			var n := C.nb(i, d)
			if n < 0 or seen[n] != 0 or _tiles[n] == C.VOID:
				continue
			seen[n] = 1
			if _tiles[n] != C.NEST:
				reach.append(n)
	for nest in _nests:
		var touched := false
		for i in nest.tiles:
			if seen[i] != 0:
				touched = true
		if not touched:
			return null

	var out := Asteroid.new()
	out.tiles = _tiles
	out.nests = _nests
	out.entrance = _entrance
	out.top = TOP
	out.bottom = _bottom
	out.ore_value = ore_value
	return out


## Large caverns: rock where a second, coarser noise field runs high is
## opened, well inside the surface and clear of the rig's shaft.
const HOLLOW_MIN := 24

func _hollow_out(cut: int) -> void:
	const BIG := 7
	var lw := W / BIG + 2
	var lh := H / BIG + 2
	var lattice := PackedInt32Array()
	lattice.resize(lw * lh)
	for i in lw * lh:
		lattice[i] = _rng.below(256)
	var spots := PackedInt32Array()
	var values := PackedInt32Array()
	for y in H:
		for x in W:
			var i := y * W + x
			if _tiles[i] == C.VOID or _edge[i] < 3 or C.manhattan(i, _entrance) < 9:
				continue
			var gx := x / BIG
			var gy := y / BIG
			var fx := x % BIG
			var fy := y % BIG
			var a := lattice[gy * lw + gx]
			var b := lattice[gy * lw + gx + 1]
			var c := lattice[(gy + 1) * lw + gx]
			var d := lattice[(gy + 1) * lw + gx + 1]
			var v := ((a * (BIG - fx) + b * fx) * (BIG - fy) + (c * (BIG - fx) + d * fx) * fy) / (BIG * BIG)
			spots.append(i)
			values.append(v)
	# A rock whose lattice came out low still gets big caverns: lower the cut
	# until at least HOLLOW_MIN percent of the rock is open.
	var rock := 0
	for t in _tiles:
		if t != C.VOID:
			rock += 1
	var floor_cut := cut
	while floor_cut > cut - 40:
		var open := 0
		for v in values:
			if v >= floor_cut:
				open += 1
		if open * 100 >= rock * HOLLOW_MIN:
			break
		floor_cut -= 4
	for k in spots.size():
		if values[k] >= floor_cut:
			_tiles[spots[k]] = C.OPEN


## A winding cavern corridor from one nest's chamber to the next one's. It
## opens rock right up to both chambers, so once a tunnel reaches any part of
## the system every nest on it has a road to the rig. Other nests' chambers
## and the rig's shaft are kept clear.
func _link(a: NestSeed, b: NestSeed) -> void:
	var at := a.center
	var goal := b.center
	for step in 400:
		if b.tiles.has(at):
			return
		var dx := goal % W - at % W
		var dy := goal / W - at / W
		var dir := 0
		if _rng.chance(70):
			# Toward the goal, along the longer way more often.
			var along_x := absi(dx) * 100 > _rng.below((absi(dx) + absi(dy)) * 100 + 1)
			if along_x and dx != 0:
				dir = 1 if dx > 0 else 3
			else:
				dir = 2 if dy > 0 else 0
				if dy == 0:
					dir = 1 if dx > 0 else 3
		else:
			dir = _rng.below(4)
		var n := C.nb(at, dir)
		if n < 0 or _tiles[n] == C.VOID or _edge[n] < 2 or C.manhattan(n, _entrance) < 9:
			continue
		if _tiles[n] == C.NEST and not a.tiles.has(n) and not b.tiles.has(n):
			continue
		if _tiles[n] != C.NEST:
			_tiles[n] = C.OPEN
		at = n


static func _nest_before(a: NestSeed, b: NestSeed) -> bool:
	if a.core == b.core:
		return a.center / W < b.center / W
	return b.core
