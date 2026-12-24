extends RefCounted
## Scripted players for the balance simulation. Each bot follows one tunnel
## policy with simple rules for placing devices. Running every policy over
## many seeds shows whether one layout wins everywhere: a dominant strategy,
## which the content should be retuned to remove.

const C = preload("res://sim/consts.gd")
const Content = preload("res://sim/content.gd")
const World = preload("res://sim/world.gd")
const Contracts = preload("res://sim/contracts.gd")

const W := C.W
const H := C.H
const N := C.N
const POLICIES: Array[String] = ["shaft", "comb", "spiral", "loop", "hybrid"]

const GOAL_KNOWN_ORE := 0
const GOAL_UNSCANNED := 1
## Known ore no higher than this many rows above a Tide rock's water line:
## the bots mine that first, before the water takes it.
const DEEP_ROWS := 12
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
static func dig_toward(w: World, goal: int, skip: PackedByteArray = PackedByteArray(), min_row: int = 0) -> Array[int]:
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
			if n >= 0 and walk[n] < 0 and tiles[n] == C.OPEN and not w.under_water(n):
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
					hit = revealed[t] != 0 and C.ore_of_tile(tiles[t]) > 0 and t / W >= min_row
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
				if n < 0 or avoid[n] != 0 or dist[n] <= c + DIG_COST or (not skip.is_empty() and skip[n] != 0) or w.under_water(n):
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


## The next tunnel to dig: to the nearest scanned ore, or a short way into
## unscanned rock. A rig with two drills gets a second tunnel too, kept clear
## of the first, so neither drill waits on the other. Empty when there is
## nothing left worth digging.
static func next_dig(w: World) -> Array[int]:
	var path := _deep_first(w)
	if path.is_empty():
		path = dig_toward(w, GOAL_KNOWN_ORE)
	if path.is_empty():
		path = dig_toward(w, GOAL_UNSCANNED).slice(0, 8)
	if path.is_empty() or _drills(w) < 2:
		return path
	var skip := PackedByteArray()
	skip.resize(N)
	for t in path:
		skip[t] = 1
		for d in 4:
			var n := C.nb(t, d)
			if n >= 0:
				skip[n] = 1
	var second := dig_toward(w, GOAL_KNOWN_ORE, skip)
	if second.is_empty():
		second = dig_toward(w, GOAL_UNSCANNED, skip).slice(0, 8)
	path.append_array(second)
	return path


## With two drills, one can finish its tunnel while the other is still at
## work: the bot then plans the idle one a tunnel of its own, clear of the
## plan, as a player would, instead of leaving it to wait for the other.
static func top_up_dig(w: World) -> void:
	if w.recalled or w.plan.is_empty() or _drills(w) < 2:
		return
	var waiting := false
	for b in w.bots:
		# `wait` is set when the drill looked for planned rock and found none.
		if b.drill and b.alive and b.aim < 0 and b.dig < 0 and b.wait > 0:
			waiting = true
	if not waiting:
		return
	var skip := PackedByteArray()
	skip.resize(N)
	for t in w.plan:
		skip[t] = 1
		for d in 4:
			var n := C.nb(t, d)
			if n >= 0:
				skip[n] = 1
	var path := dig_toward(w, GOAL_KNOWN_ORE, skip)
	if path.is_empty():
		path = dig_toward(w, GOAL_UNSCANNED, skip).slice(0, 8)
	if not path.is_empty():
		w.apply({"k": "plan", "tiles": path})


## On a Tide rock, a tunnel to known ore near the water line, or nothing.
static func _deep_first(w: World, skip: PackedByteArray = PackedByteArray()) -> Array[int]:
	if w.asteroid.tide_ticks <= 0 or w.tide_row >= H:
		return []
	return dig_toward(w, GOAL_KNOWN_ORE, skip, w.tide_row - DEEP_ROWS)


static func _drills(w: World) -> int:
	var n := 0
	for b in w.bots:
		if b.drill:
			n += 1
	return n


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


# ------------------------------------------------------------- reactive play
#
# A static bot lays its devices when the run starts and never touches them.
# A smart bot also reacts the way a person does: when a nest wakes it works
# out the road that brood will take to the rig and moves sentries and coils
# onto it, it stops digging during a wave when one more tile would wake the
# next nest, and it picks upgrades from a ranked list instead of the first
# card.

## Upgrades a smart bot prefers, best first. Anything unlisted comes last.
const PICK_ORDER: Array[String] = [
	"echo_chamber", "live_cargo", "fault_line", "lullaby",
	"plating", "field_repairs", "overcharge", "capacitors", "shockwave", "twin_gun",
	"long_barrels", "wide_arc", "auto_repair", "second_hauler", "third_hauler",
	"conveyor", "big_hoppers", "fast_treads", "ore_magnet", "priority_haul", "assay",
	"quiet_bit", "tempered_bit", "hard_rock_bit", "armored_haulers", "armored_drill",
	"spare_bot", "extended_window", "bigger_hold", "hot_start", "amber_press",
	"deep_scan", "fast_scan", "quick_build", "reinforced_doors", "sticky_foam",
]
## The devices a smart bot moves to meet a wave.
const MOVABLE: Array[String] = ["sentry", "coil"]
## A new spot must cover at least this much road to be worth a device.
const MIN_COVER := 4


## Each tile's weight on the roads the waking broods will take to the rig:
## how many nests or loose sleepers will walk over it.
static func threat_road(w: World) -> PackedInt32Array:
	var road := PackedInt32Array()
	road.resize(N)
	for nest in w.nests:
		if nest.state != World.STIRRING and nest.state != World.AWAKE:
			continue
		var from := nest.center
		for b in w.breaches:
			if b.nest == nest.id and b.at < b.path.size():
				for t in b.path.slice(b.at):
					road[t] += 1
				from = b.path[b.path.size() - 1]
		_walk_down(w, from, road)
	for e in w.enemies:
		if e.hp > 0 and not (e.def.guard and not e.roused) and e.def.bore_ticks == 0 and e.def.loop_laps == 0:
			_walk_down(w, e.tile, road)
		elif e.hp > 0 and e.def.loop_laps > 0:
			# A bore worm keeps to the route the player is shown: weigh it as
			# heavily as three broods, rock and all, since a coil reaches
			# through rock.
			for t in w.worm_route(e):
				road[t] += 3
	return road


## Follows the sleepers' field from a tile to the rig, marking the way.
static func _walk_down(w: World, from: int, road: PackedInt32Array) -> void:
	var field := w.rig_dist if w.rig_dist[from] < C.INF else w.rig_all
	var t := from
	if field[t] >= C.INF:
		# Not joined yet: start from the open tile beside it nearest the rig.
		var best := -1
		for d in 4:
			var n := C.nb(t, d)
			if n >= 0 and field[n] < C.INF and (best < 0 or field[n] < field[best]):
				best = n
		if best < 0:
			return
		t = best
	for guard in N:
		road[t] += 1
		if t == w.entrance:
			return
		var n := w._downhill(field, t, 0)
		if n < 0:
			return
		t = n


## How much road a device on `tile` would cover: a sentry down its four
## lanes, a coil within its radius.
static func cover(w: World, tile: int, dev_id: String, road: PackedInt32Array) -> int:
	var def := Content.device(dev_id)
	var sum := road[tile]
	if def.kind == Content.KIND_LANE:
		var reach := def.reach + w.mods.sentry_range
		for d in 4:
			var t := tile
			for k in reach:
				t = C.nb(t, d)
				if t < 0 or w.tiles[t] != C.OPEN:
					break
				sum += road[t]
	elif def.kind == Content.KIND_AREA:
		var r := def.reach + w.mods.coil_range
		var x0 := tile % W
		var y0 := tile / W
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if dx * dx + dy * dy <= r * r + r and C.in_bounds(x0 + dx, y0 + dy):
					sum += road[(y0 + dy) * W + x0 + dx]
	return sum


## One reactive step: put a sentry or coil where it covers the most road,
## moving one that covers none if power is short. At most one change a call.
static func meet_wave(w: World) -> void:
	var road := threat_road(w)
	var any := false
	for t in N:
		if road[t] > 0:
			any = true
			break
	if not any:
		return
	var free := w.power_total() - w.power_used()
	var idle: World.Device = null
	for d in w.devices:
		if MOVABLE.has(d.def.id) and d.build == 0 and cover(w, d.tile, d.def.id, road) == 0:
			if idle == null or d.def.power > idle.def.power:
				idle = d
	var best_tile := -1
	var best_id := ""
	var best := MIN_COVER - 1
	for id in MOVABLE:
		if not w.can_use(id):
			continue
		var cost := Content.device(id).power
		if cost > free + (idle.def.power if idle != null else 0):
			continue
		for t in N:
			if road[t] == 0 or w.rig_dist[t] < 2:
				continue
			var spots: Array[int] = [t]
			if id == "coil":
				for d in 4:
					var n := C.nb(t, d)
					if n >= 0:
						spots.append(n)
			for s in spots:
				if w.device_at[s] >= 0 or w.tiles[s] != C.OPEN or w.nest_at[s] >= 0 or not w.is_connected_tile(s):
					continue
				var c := cover(w, s, id, road)
				# Nearer the rig breaks ties: every road ends there.
				if c > best or (c == best and best_tile >= 0 and w.rig_all[s] < w.rig_all[best_tile]):
					best = c
					best_tile = s
					best_id = id
	if best_tile < 0:
		return
	if Content.device(best_id).power > free:
		w.apply({"k": "remove", "tile": idle.tile})
	if w.place_error(best_tile, best_id) == "":
		w.apply({"k": "place", "tile": best_tile, "dev": best_id})


## The card a smart bot takes from a hand.
static func choose(offer: Array[String]) -> int:
	var best := 0
	var rank := PICK_ORDER.size()
	for i in offer.size():
		var r := PICK_ORDER.find(offer[i])
		if r < 0:
			r = PICK_ORDER.size()
		if r < rank:
			rank = r
			best = i
	return best


## True when a wave is on and the next tremor mark is close enough that a few
## more tiles would wake another nest on top of it.
static func should_hold(w: World) -> bool:
	if not w.wave_active() and not w.hostiles():
		return false
	var marks := w.thresholds()
	if w.threshold_idx >= marks.size():
		return false
	return w.tremor + 600 >= marks[w.threshold_idx] * 100


## Plays one whole run with a policy and returns the world for inspection.
## `bail_hull_pct`: leave when the hull drops to this percentage.
## `max_ticks`: stop after this many ticks even if the run is not over.
## `smart`: react to waves (see above) instead of only following the layout.
## `watch`: called with the world after every tick; true stops the run there.
static func play_bot(seed_value: int, policy: String, bail_hull_pct: int = 40, max_ticks: int = -1, asteroid: String = "iron", terms: Dictionary = {}, rig: String = "prospector", smart: bool = false,
		watch: Callable = Callable()) -> World:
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
	var held := false
	while w.phase != "over" and (max_ticks < 0 or w.tick < max_ticks):
		if w.phase == "pick":
			w.apply({"k": "pick", "i": choose(w.offer) if smart else 0})
			continue
		if smart and w.tick % 15 == 0 and w.liftoff < 0:
			meet_wave(w)
			var hold := should_hold(w)
			if hold != held:
				# Recall toggles: the drill comes home, then goes back to work.
				w.apply({"k": "recall"})
				held = hold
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
				if laid and not held:
					top_up_dig(w)
				if w.plan.is_empty():
					var path := next_dig(w)
					if not path.is_empty():
						w.apply({"k": "plan", "tiles": path})
						dry = 0
						scans = 0
					elif scans > 0:
						dry += scans
						scans = 0
				var idle := dry >= 2 and w.plan.is_empty() and not w.wave_active() and w.loose_in_reach() == 0
				if idle or w.hull * 100 <= w.hull_max * bail_hull_pct or w.window_left <= 45 * C.TPS:
					w.apply({"k": "liftoff"})
		w.tick_once()
		if watch.is_valid() and watch.call(w):
			break
	return w


## One run, summarised.
static func run_bot(seed_value: int, policy: String, asteroid: String = "iron", terms: Dictionary = {}, rig: String = "prospector", smart: bool = false) -> Dictionary:
	var w := play_bot(seed_value, policy, 40, -1, asteroid, terms, rig, smart)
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
		"frozen": w.rime_frozen + w.refrozen,
		"burned": w.ore_burned,
		"erupted": w.lava_bursts,
		"risen": w.tide_risen(),
		"drowned": w.drowned,
		"devlost": w.devices_lost,
		"botslost": w.drills_lost + w.haulers_lost,
		"woken": w.waves_woken,
		"nests": w.nests.filter(func(n: World.Nest) -> bool: return n.state != World.DORMANT).size(),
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


# ------------------------------------------------------------------ boss trials

## How long a boss trial plays on after the core wakes before calling it a
## stand-off.
const TRIAL_TICKS := 240 * C.TPS


## A boss trial. A smart bot plays the rock as usual, without lifting off
## while the hull holds, until the boss's turn: the core wakes at its tremor
## mark, or at the first quiet moment once every other nest is cleared, the
## bot has nothing left to dig, or four minutes of the window are left, the
## core is woken (a Hive core at its last stage, where the boss is). Then the
## drill is called home and the bot defends: moving its sentries and coils
## onto the boss's road if `react`, leaving them where they are if not. Both
## kinds of trial play the same run up to the boss, so they differ only in
## the defense.
##
## "beat": the core was cleared. "fled": the hull fell to 40% and the bot lifted
## off. "lost": the rig was destroyed. "held": neither side won in four
## minutes. "skip": the run ended before the boss's turn (the window ran out,
## or the bot fled an earlier wave).
static func run_trial(seed_value: int, asteroid: String, react: bool, terms: Dictionary = {}, rig: String = "prospector") -> Dictionary:
	var w := World.new(seed_value, asteroid, rig, {}, terms)
	w.emit = false
	var out := {"seed": seed_value, "react": react, "result": "skip"}
	var lay := layout("hybrid", w.entrance % W, w.entrance / W)
	w.apply({"k": "scan"})
	w.apply({"k": "plan", "tiles": plan_tiles(w, lay)})
	var wishes: Array = lay.devices.duplicate()
	var laid := false
	var held := false
	var dry := 0
	var scans := 0
	# Up to the wake: play_bot's loop, smart.
	var core: World.Nest = null
	for n in w.nests:
		if n.core:
			core = n
	if core == null:
		return out
	var last_stage := maxi(1, w.asteroid.stages)
	var idle := false
	while w.phase != "over" and w.liftoff < 0 and not _boss_turn(w, core, last_stage, idle):
		if w.phase == "pick":
			w.apply({"k": "pick", "i": choose(w.offer)})
			continue
		if w.tick % 15 == 0 and w.liftoff < 0:
			meet_wave(w)
			var hold := should_hold(w)
			if hold != held:
				w.apply({"k": "recall"})
				held = hold
		if w.tick % 5 == 0:
			laid = laid or w.plan.is_empty()
			var i := 0
			while i < wishes.size():
				var wish: Array = wishes[i]
				var tile: int = wish[1] * W + wish[0]
				if wish[2] == "door" and laid and not route_around(w, tile):
					wishes.remove_at(i)
					continue
				if (laid or wish[2] != "door") and w.place_error(tile, wish[2]) == "":
					w.apply({"k": "place", "tile": tile, "dev": wish[2]})
					wishes.remove_at(i)
				else:
					i += 1
			if w.scan_cd == 0:
				w.apply({"k": "scan"})
				scans += 1
			if w.liftoff < 0 and laid and not held:
				top_up_dig(w)
			if w.liftoff < 0 and w.plan.is_empty():
				var path := next_dig(w)
				if not path.is_empty():
					w.apply({"k": "plan", "tiles": path})
				idle = path.is_empty()
			if w.liftoff < 0 and w.hull * 100 <= w.hull_max * 40:
				w.apply({"k": "liftoff"})
		w.tick_once()
	if w.phase == "over" or w.liftoff >= 0:
		return out
	if core.state == World.DORMANT:
		core.stage = maxi(core.stage, last_stage - 1)
		w._wake(core, false)
	out.start = w.tick / C.TPS
	# The window stays open for the trial: the boss decides it, not the clock.
	w.window_left = maxi(w.window_left, TRIAL_TICKS + 60 * C.TPS)
	if not w.recalled:
		w.apply({"k": "recall"})
	var start := w.tick
	var hull0 := w.hull
	var low := w.hull
	var dug0 := w.stat_dug
	var open0 := _open_count(w)
	var frozen0 := w.rime_frozen
	var bursts0 := w.lava_bursts
	var healed0 := w.tide_healed
	var swum0 := w.tide_swum
	var dev0 := w.devices_lost
	var bots0 := w.drills_lost + w.haulers_lost
	var seen := {}
	for e in w.enemies:
		seen[e.id] = true
	var spawned := 0
	var first_hit := -1
	var boss_seen := false
	while w.phase != "over" and w.tick - start < TRIAL_TICKS:
		if w.phase == "pick":
			w.apply({"k": "pick", "i": choose(w.offer)})
			continue
		if react and w.tick % 15 == 0 and w.liftoff < 0:
			meet_wave(w)
		if w.liftoff < 0 and w.hull * 100 <= w.hull_max * 40:
			w.apply({"k": "liftoff"})
		w.tick_once()
		for e in w.enemies:
			if not seen.has(e.id):
				seen[e.id] = true
				if e.def.boss:
					boss_seen = true
				elif e.nest == core.id:
					spawned += 1
		if w.hull < low:
			low = w.hull
			if first_hit < 0:
				first_hit = w.tick - start
		if core.state == World.CLEARED:
			break
	var result := "held"
	if core.state == World.CLEARED:
		result = "beat"
	elif w.phase == "over":
		result = "fled" if w.result == "lifted" else "lost"
	elif w.liftoff >= 0:
		result = "fled"
	out.result = result
	out.seconds = (w.tick - start) / C.TPS
	out.hull_lost = (hull0 - maxi(0, low)) * 100 / maxi(1, w.hull_max)
	out.first_hit = first_hit / C.TPS if first_hit >= 0 else -1
	out.spawned = spawned
	out.opened = maxi(0, _open_count(w) - open0 - (w.stat_dug - dug0))
	out.frozen = w.rime_frozen - frozen0
	out.erupted = w.lava_bursts - bursts0
	out.healed = w.tide_healed - healed0
	out.swum = w.tide_swum - swum0
	out.devlost = w.devices_lost - dev0
	out.botslost = w.drills_lost + w.haulers_lost - bots0
	out.boss = boss_seen
	return out


## True when the core's boss is out, or due: the core awake at its last
## stage; or asleep, all quiet, and the run has nothing else to offer (every
## other nest cleared, nothing left to dig, or the window running short).
static func _boss_turn(w: World, core: World.Nest, last_stage: int, idle: bool) -> bool:
	if core.state == World.STIRRING or core.state == World.AWAKE:
		return core.stage >= last_stage
	if core.state != World.DORMANT:
		return false
	if w.wave_active() or w.hostiles() or w.phase == "pick":
		return false
	if idle or w.window_left <= 240 * C.TPS:
		return true
	if core.stage < last_stage - 1:
		return false
	for n in w.nests:
		if not n.core and n.state != World.CLEARED:
			return false
	return true


static func _open_count(w: World) -> int:
	var n := 0
	for t in N:
		if w.tiles[t] == C.OPEN:
			n += 1
	return n
