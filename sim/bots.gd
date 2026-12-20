extends RefCounted
## Scripted players for the balance simulation. Each bot follows one tunnel
## policy with simple rules for placing devices. Running every policy over
## many seeds shows whether one layout wins everywhere: a dominant strategy,
## which the content should be retuned to remove.

const C = preload("res://sim/consts.gd")
const World = preload("res://sim/world.gd")
const Contracts = preload("res://sim/contracts.gd")

const W := C.W
const H := C.H
const N := C.N
const POLICIES: Array[String] = ["shaft", "comb", "spiral", "loop", "hybrid"]

const GOAL_KNOWN_ORE := 0
const GOAL_UNSCANNED := 1
## Walking costs 1 a tile, digging 3.
const DIG_COST := 3


## Line segments to dig as [x0, y0, x1, y1], and devices as [x, y, id].
static func layout(policy: String, ex: int, ey: int) -> Dictionary:
	match policy:
		"shaft":
			# One long straight road: a perfect sentry lane and nothing else.
			return {
				"lines": [[ex, ey, ex, ey + 34]],
				"devices": [[ex, ey + 2, "sentry"], [ex, ey + 13, "sentry"], [ex, ey + 24, "sentry"]],
			}
		"comb":
			# A shaft with side teeth: more rock reached, several junctions.
			var lines := [[ex, ey, ex, ey + 28]]
			for k in 5:
				var y := ey + 5 + k * 5
				var side := 1 if k % 2 == 1 else -1
				lines.append([ex, y, ex + side * 9, y])
			return {
				"lines": lines,
				"devices": [[ex, ey + 2, "sentry"], [ex, ey + 5, "coil"], [ex, ey + 10, "coil"]],
			}
		"spiral":
			# A winding road: long to walk, full of bends, no long lanes.
			var lines := [[ex, ey, ex, ey + 14]]
			var x := ex
			var y := ey + 14
			var dirs := [[1, 0], [0, 1], [-1, 0], [0, -1]]
			for k in 9:
				var length := 3 + (k / 2) * 3
				var nx: int = x + dirs[k % 4][0] * length
				var ny: int = maxi(ey + 4, y + dirs[k % 4][1] * length)
				lines.append([x, y, nx, ny])
				x = nx
				y = ny
			return {
				"lines": lines,
				"devices": [[ex, ey + 2, "sentry"], [ex, ey + 14, "coil"], [ex, ey + 8, "coil"]],
			}
		"hybrid":
			# A combination: a straight haul road with a blast door on it, and a
			# winding detour beside it. Haulers pass the door; sleepers cannot, so
			# they take the detour, past a coil on its bends. A sentry covers the
			# road's top, where the detour comes back in.
			return {
				"lines": [
					[ex, ey, ex, ey + 22],
					[ex, ey + 3, ex + 6, ey + 3],
					[ex + 6, ey + 3, ex + 6, ey + 6],
					[ex + 6, ey + 6, ex + 3, ey + 6],
					[ex + 3, ey + 6, ex + 3, ey + 9],
					[ex + 3, ey + 9, ex + 6, ey + 9],
					[ex + 6, ey + 9, ex + 6, ey + 12],
					[ex + 6, ey + 12, ex, ey + 12],
				],
				"devices": [[ex, ey + 2, "sentry"], [ex + 1, ey + 12, "coil"], [ex, ey + 8, "door"]],
			}
	# A ring: two routes to everything, long straights on each side.
	return {
		"lines": [
			[ex, ey, ex, ey + 5],
			[ex - 9, ey + 5, ex + 9, ey + 5],
			[ex - 9, ey + 5, ex - 9, ey + 27],
			[ex + 9, ey + 5, ex + 9, ey + 27],
			[ex - 9, ey + 27, ex + 9, ey + 27],
		],
		"devices": [[ex, ey + 2, "sentry"], [ex, ey + 5, "coil"], [ex - 9, ey + 5, "sentry"]],
	}


## Tiles a careful player leaves alone: sleeping nests and the rock around them.
static func keep_out(w: World) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(N)
	for nest in w.nests:
		if nest.state != World.DORMANT:
			continue
		for t in nest.tiles:
			for dy in range(-2, 3):
				for dx in range(-2, 3):
					var x := t % W + dx
					var y := t / W + dy
					if C.in_bounds(x, y):
						out[y * W + x] = 1
	return out


## After the base layout is dug, every bot mines the same way: a tunnel to the
## nearest ore it has scanned, or toward unscanned rock when it knows of none.
## The layouts differ; the appetite does not.
static func dig_toward(w: World, goal: int) -> Array[int]:
	var avoid := keep_out(w)
	var tiles := w.tiles
	var revealed := w.revealed
	# Walking distance from the drill across the open network.
	var walk := PackedInt32Array()
	walk.resize(N)
	walk.fill(-1)
	var start := w.drill().tile if w.drill().alive else w.entrance
	var open: Array[int] = [start]
	walk[start] = 0
	var q := 0
	while q < open.size():
		var t := open[q]
		q += 1
		for d in 4:
			var n := C.nb(t, d)
			if n >= 0 and walk[n] < 0 and tiles[n] == C.OPEN:
				walk[n] = walk[t] + 1
				open.append(n)
	# Cheapest route by bucketed Dijkstra.
	var dist := PackedInt32Array()
	dist.resize(N)
	dist.fill(1 << 30)
	var parent := PackedInt32Array()
	parent.resize(N)
	parent.fill(-1)
	var buckets: Array[Array] = []
	for t in open:
		var c := walk[t]
		dist[t] = c
		while buckets.size() <= c:
			buckets.append([])
		buckets[c].append(t)
	var c := 0
	while c < buckets.size():
		var bucket: Array = buckets[c]
		var k := 0
		while k < bucket.size():
			var t: int = bucket[k]
			k += 1
			if dist[t] != c:
				continue
			if parent[t] >= 0:
				var hit := false
				if goal == GOAL_KNOWN_ORE:
					hit = revealed[t] != 0 and C.ore_of_tile(tiles[t]) > 0
				else:
					hit = revealed[t] == 0
				if hit:
					var path: Array[int] = []
					var at := t
					while parent[at] >= 0:
						path.append(at)
						at = parent[at]
					path.reverse()
					return path
			for d in 4:
				var n := C.nb(t, d)
				if n < 0 or avoid[n] != 0 or dist[n] <= c + DIG_COST:
					continue
				var type := tiles[n]
				if type == C.VOID or type == C.NEST or type == C.OPEN:
					continue
				if revealed[n] != 0 and (type == C.GAS or type == C.MAGMA):
					continue
				parent[n] = t
				dist[n] = c + DIG_COST
				while buckets.size() <= c + DIG_COST:
					buckets.append([])
				buckets[c + DIG_COST].append(n)
		c += 1
	return []


## True if the tunnels beyond `tile` still reach the rig with `tile` shut.
static func route_around(w: World, tile: int) -> bool:
	var seen := PackedByteArray()
	seen.resize(N)
	seen[tile] = 1
	seen[w.entrance] = 1
	var open: Array[int] = [w.entrance]
	var q := 0
	while q < open.size():
		var t := open[q]
		q += 1
		for d in 4:
			var n := C.nb(t, d)
			if n >= 0 and seen[n] == 0 and w.pass_e[n] != 0:
				seen[n] = 1
				open.append(n)
	for d in 4:
		var n := C.nb(tile, d)
		if n >= 0 and w.pass_e[n] != 0 and seen[n] == 0:
			return false
	return true


## Turns a layout into an ordered dig plan that keeps clear of nests.
static func plan_tiles(w: World, lay: Dictionary) -> Array[int]:
	var want := PackedByteArray()
	want.resize(N)
	for line: Array in lay.lines:
		var x0: int = line[0]
		var y0: int = line[1]
		var x1: int = line[2]
		var y1: int = line[3]
		var steps := maxi(absi(x1 - x0), absi(y1 - y0))
		for s in steps + 1:
			var x := x0 + signi(x1 - x0) * s
			var y := y0 + signi(y1 - y0) * s
			if C.in_bounds(x, y) and w.tiles[y * W + x] != C.VOID:
				want[y * W + x] = 1
	# An experienced player scans first and does not dig into a sleeping nest.
	var avoid := keep_out(w)
	for i in N:
		if avoid[i] != 0:
			want[i] = 0
	# Depth-first from the rig, so the drill finishes one branch before the next.
	var order: Array[int] = []
	var seen := PackedByteArray()
	seen.resize(N)
	var stack: Array[int] = [w.entrance]
	seen[w.entrance] = 1
	while not stack.is_empty():
		var t: int = stack.pop_back()
		order.append(t)
		for d in range(3, -1, -1):
			var n := C.nb(t, d)
			if n >= 0 and want[n] != 0 and seen[n] == 0:
				seen[n] = 1
				stack.append(n)
	return order


## Plays one whole run with a policy and returns the world for inspection.
## `bail_hull_pct`: leave when the hull drops to this percentage.
## `max_ticks`: stop after this many ticks even if the run is not over.
static func play_bot(seed_value: int, policy: String, bail_hull_pct: int = 40, max_ticks: int = -1, asteroid: String = "iron", terms: Dictionary = {}, rig: String = "prospector") -> World:
	var w := World.new(seed_value, asteroid, rig, {}, terms)
	w.emit = false
	var lay := layout(policy, w.entrance % W, w.entrance / W)
	w.apply({"k": "scan"})
	w.apply({"k": "plan", "tiles": plan_tiles(w, lay)})
	var wishes: Array = lay.devices.duplicate()
	# Doors wait until the first layout is dug, so a detour round them is open.
	var laid := false

	# Scans in a row that turned up nothing new to mine.
	var dry := 0
	var scans := 0
	while w.phase != "over" and (max_ticks < 0 or w.tick < max_ticks):
		if w.phase == "pick":
			w.apply({"k": "pick", "i": 0})
			continue
		if w.tick % 5 == 0:
			laid = laid or w.plan.is_empty()
			var i := 0
			while i < wishes.size():
				var wish: Array = wishes[i]
				var tile: int = wish[1] * W + wish[0]
				if wish[2] == "door" and laid and not route_around(w, tile):
					wishes.remove_at(i)  # No way round: a door here would only be chewed.
					continue
				if (laid or wish[2] != "door") and w.place_error(tile, wish[2]) == "":
					w.apply({"k": "place", "tile": tile, "dev": wish[2]})
					wishes.remove_at(i)
				else:
					i += 1
			if w.scan_cd == 0:
				w.apply({"k": "scan"})
				scans += 1
			if w.liftoff < 0:
				if w.plan.is_empty():
					var path := dig_toward(w, GOAL_KNOWN_ORE)
					if path.is_empty():
						path = dig_toward(w, GOAL_UNSCANNED).slice(0, 8)
					if not path.is_empty():
						w.apply({"k": "plan", "tiles": path})
						dry = 0
						scans = 0
					elif scans > 0:
						dry += scans
						scans = 0
				var idle := dry >= 2 and w.plan.is_empty() and not w.wave_active() and w.loose_count == 0
				if idle or w.hull * 100 <= w.hull_max * bail_hull_pct or w.window_left <= 45 * C.TPS:
					w.apply({"k": "liftoff"})
		w.tick_once()
	return w


## One run, summarised.
static func run_bot(seed_value: int, policy: String, asteroid: String = "iron", terms: Dictionary = {}, rig: String = "prospector") -> Dictionary:
	var w := play_bot(seed_value, policy, 40, -1, asteroid, terms, rig)
	return {
		"policy": policy,
		"seed": seed_value,
		"result": w.result,
		"banked": w.banked,
		"seconds": w.tick / C.TPS,
		"waves": w.stat_waves,
		"hull": maxi(0, w.hull),
		"dug": w.stat_dug,
		"core": 1 if w.core_cleared() else 0,
		"contracts": contracts_done(w),
		"hash": w.state_hash(),
	}


## Ids of every contract this finished run would have completed.
static func contracts_done(w: World) -> Array[String]:
	var out: Array[String] = []
	for c: Dictionary in Contracts.all():
		if Contracts.fits(c, w.asteroid_id) and Contracts.status(w, c).state == "done":
			out.append(String(c.id))
	return out
