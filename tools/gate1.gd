extends SceneTree
## Gate 1 from the design document: do players dig differently once they have
## seen a wave? Replays recorded runs, splits the player's digging at the
## moment the first nest wakes, and compares the shape of the two halves.
##
##   godot --headless --path . --script res://tools/gate1.gd -- [runs folder] [--out folder]
##
## The runs folder defaults to this machine's own (the game's data folder,
## runs). Runs from a test phone are copied off with Xcode's device tools,
## as the README describes; name that folder here. The report and one picture per run go to --out
## (default user://gate1).
##
## Shape changes as any run goes on: an opening layout gives way to mining
## branches. So the tool compares only the last tiles dug before the first
## wave with the first tiles dug after it, and replays the five scripted bots
## on the same rock for reference. The bots never react to waves, so their
## shift is the change that happens anyway. A player counts as digging
## differently only when their shift is larger than every bot's.
## `--no-baseline` skips the bots (much faster, no verdict).

const C = preload("res://sim/consts.gd")
const Content = preload("res://sim/content.gd")
const World = preload("res://sim/world.gd")
const Bots = preload("res://sim/bots.gd")
const RunLog = preload("res://game/runlog.gd")

const PX := 8
## Tiles compared on each side of the first wave, and the fewest worth judging.
const WINDOW := 30
const MIN_SIDE := 15


## Where each kind of tile sits in the tunnel network.
static func spot(tiles: PackedByteArray, t: int) -> String:
	var open: Array[int] = []
	for d in 4:
		var n := C.nb(t, d)
		if n >= 0 and tiles[n] == C.OPEN:
			open.append(d)
	if open.size() >= 3:
		return "junction"
	if open.size() == 2:
		return "straight" if (open[0] + 2) % 4 == open[1] else "bend"
	return "dead end" if open.size() == 1 else "alone"


## Length of the longest straight run of open tiles through a tile.
static func lane(tiles: PackedByteArray, t: int) -> int:
	var best := 1
	for axis in 2:
		var run := 1
		for d: int in [axis, axis + 2]:
			var at := C.nb(t, d)
			while at >= 0 and tiles[at] == C.OPEN:
				run += 1
				at = C.nb(at, d)
		best = maxi(best, run)
	return best


## Walking distance from the rig across open tiles.
static func walk(tiles: PackedByteArray, from: int) -> PackedInt32Array:
	var dist := PackedInt32Array()
	dist.resize(C.N)
	dist.fill(-1)
	dist[from] = 0
	var queue: Array[int] = [from]
	var q := 0
	while q < queue.size():
		var t := queue[q]
		q += 1
		for d in 4:
			var n := C.nb(t, d)
			if n >= 0 and dist[n] < 0 and tiles[n] == C.OPEN:
				dist[n] = dist[t] + 1
				queue.append(n)
	return dist


## Shape of a set of dug tiles, read on the tunnel network as it stood.
static func shape(tiles: PackedByteArray, dug: Array, entrance: int) -> Dictionary:
	var counts := {"straight": 0, "bend": 0, "junction": 0, "dead end": 0, "alone": 0}
	var lanes := 0
	var reach := 0
	var reached := 0
	var dist := walk(tiles, entrance)
	for t: int in dug:
		counts[spot(tiles, t)] += 1
		lanes += lane(tiles, t)
		if dist[t] >= 0:
			reach += dist[t]
			reached += 1
	var n := maxi(1, dug.size())
	return {
		"dug": dug.size(),
		"straight": 100.0 * counts.straight / n,
		"bend": 100.0 * counts.bend / n,
		"junction": 100.0 * counts.junction / n,
		"dead_end": 100.0 * counts["dead end"] / n,
		"lane": float(lanes) / n,
		"reach": float(reach) / maxi(1, reached),
		"rig_lane": lane(tiles, entrance),
	}


## How far the shape moved: the share points that changed, plus the change
## in average lane length (100 for a doubling or a halving).
static func shift(before: Dictionary, after: Dictionary) -> float:
	var d := 0.0
	for key: String in ["straight", "bend", "junction", "dead_end"]:
		d += absf(after[key] - before[key])
	return d + 100.0 * absf(log(maxf(0.1, after.lane) / maxf(0.1, before.lane))) / log(2.0)


## The five bots' shifts on the same rock, which never react to a wave.
static func baseline(seed_value: int, asteroid: String = "iron") -> Array[float]:
	var out: Array[float] = []
	for policy in Bots.POLICIES:
		var a := analyse(RunLog.finished(Bots.play_bot(seed_value, policy, 40, -1, asteroid)))
		if a.enough:
			out.append(a.shift)
	return out


## Replays one recorded run and measures it. Returns {} if it cannot be read.
static func analyse(rec: Dictionary) -> Dictionary:
	if rec.is_empty():
		return {}
	var cfg: Dictionary = rec.cfg
	var w := World.new(int(cfg.seed), String(cfg.get("asteroid", "iron")), String(cfg.get("rig", "prospector")))
	var start := w.tiles.duplicate()
	w.emit = true
	var entries: Array = rec.log
	var end_tick := int(rec.get("ticks", -1))
	var first_wake := -1
	var before: Array[int] = []
	var after: Array[int] = []
	var at_wake := PackedByteArray()
	var at_window := PackedByteArray()
	var placed: Array[Array] = []
	var i := 0
	while true:
		while i < entries.size() and int(entries[i].t) == w.tick:
			var c: Dictionary = entries[i].c
			if c.k == "place" and w.place_error(int(c.tile), String(c.dev)) == "":
				placed.append([w.tick, int(c.tile), String(c.dev)])
			w.apply(c)
			i += 1
		if w.phase == "over" or (end_tick >= 0 and w.tick >= end_tick):
			break
		if w.phase == "pick":
			break  # Waiting for a pick that the log does not hold.
		w.events.clear()
		w.tick_once()
		for ev: Dictionary in w.events:
			if ev.e == "dig":
				(before if first_wake < 0 else after).append(int(ev.tile))
				if after.size() == WINDOW:
					at_window = w.tiles.duplicate()
			elif ev.e == "wake" and first_wake < 0:
				first_wake = w.tick
				at_wake = w.tiles.duplicate()
		w.events.clear()
	if first_wake < 0:
		at_wake = w.tiles.duplicate()
	if at_window.is_empty():
		at_window = w.tiles.duplicate()

	var verified := "unchecked"
	if rec.has("hash") and w.phase == "over":
		verified = "yes" if w.state_hash() == int(rec.hash) else "no"

	var shape_before := shape(at_wake, before.slice(maxi(0, before.size() - WINDOW)), w.entrance)
	var shape_after := shape(at_window, after.slice(0, WINDOW), w.entrance)
	var devices := {"before": [], "after": []}
	for p in placed:
		var side := "before" if first_wake < 0 or int(p[0]) < first_wake else "after"
		devices[side].append({"tile": p[1], "dev": p[2], "spot": spot(at_wake if side == "before" else w.tiles, p[1])})

	var enough := first_wake >= 0 and before.size() >= MIN_SIDE and after.size() >= MIN_SIDE
	return {
		"seed": int(cfg.seed), "asteroid": String(cfg.get("asteroid", "iron")), "result": String(rec.get("result", "?")), "banked": int(rec.get("banked", w.banked)),
		"ticks": w.tick, "first_wake": first_wake, "verified": verified,
		"before": shape_before, "after": shape_after, "devices": devices,
		"shift": shift(shape_before, shape_after), "enough": enough,
		"dug_before": before.size(), "dug_after": after.size(),
		"_start": start, "_final": w.tiles.duplicate(), "_before": before, "_after": after,
		"_entrance": w.entrance,
	}


## A map of the run: the player's digging before the first wave in orange,
## after it in cyan, devices as squares (white before, pink after).
static func picture(a: Dictionary) -> Image:
	var img := Image.create(C.W * PX, C.H * PX, false, Image.FORMAT_RGBA8)
	var start: PackedByteArray = a._start
	var final: PackedByteArray = a._final
	var paint := {}
	for t in C.N:
		var color := Color("#0c0e22")
		match start[t]:
			C.VOID:
				color = Color("#0c0e22")
			C.HARD:
				color = Color("#2a2233")
			C.NEST, C.AMBER:
				color = Color("#3d2450")
			C.OPEN:
				color = Color("#6b5a48")
			_:
				color = Color("#3a2a24") if C.ore_of_tile(start[t]) == 0 else Color("#5a4a2a")
		if final[t] == C.OPEN and start[t] != C.OPEN:
			color = Color("#8a7560")  # Opened by something other than the drill.
		paint[t] = color
	for t: int in a._before:
		paint[t] = Color("#ff9a3c")
	for t: int in a._after:
		paint[t] = Color("#5ff0c0")
	paint[int(a._entrance)] = Color("#ffd23f")
	for t: int in paint:
		img.fill_rect(Rect2i(t % C.W * PX, t / C.W * PX, PX, PX), paint[t])
	for side: String in ["before", "after"]:
		for d: Dictionary in a.devices[side]:
			var t: int = d.tile
			img.fill_rect(Rect2i(t % C.W * PX + 2, t / C.W * PX + 2, PX - 4, PX - 4),
				Color.WHITE if side == "before" else Color("#ff4fd8"))
	return img


func _flag(args: PackedStringArray, name: String, fallback: String) -> String:
	var i := args.find("--" + name)
	return args[i + 1] if i >= 0 and i + 1 < args.size() else fallback


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var dir := RunLog.Storage.runs_dir()
	for k in args.size():
		if not args[k].begins_with("--") and (k == 0 or args[k - 1] != "--out"):
			dir = args[k]
	var out := _flag(args, "out", "user://gate1")
	var with_bots := not args.has("--no-baseline")
	Content.ensure()
	var names := RunLog.list(dir)
	if names.is_empty():
		print("No runs in %s" % ProjectSettings.globalize_path(dir))
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(out)

	var rows: Array[String] = []
	var judged := 0
	var changed := 0
	var mismatched := 0
	var bot_cache := {}
	print("Gate 1: %d runs from %s" % [names.size(), ProjectSettings.globalize_path(dir)])
	print("Last %d tiles dug before the first wave against the first %d after it.\n" % [WINDOW, WINDOW])
	print("%-30s %-9s %5s %8s %10s %10s %10s %7s %6s %11s  %s" % [
		"run", "result", "ore", "dug b/a", "junction%", "bend%", "lane", "dev b/a", "shift", "bots", "verdict"])
	for name in names:
		var a := analyse(RunLog.load_run(dir.path_join(name)))
		if a.is_empty():
			print("%-30s unreadable" % name)
			continue
		if a.verified == "no":
			mismatched += 1
		var b: Dictionary = a.before
		var f: Dictionary = a.after
		var image := name.get_basename() + ".png"
		picture(a).save_png(out.path_join(image))
		var bots_text := "-"
		var verdict := ""
		if a.first_wake < 0:
			verdict = "no wave"
		elif not a.enough:
			verdict = "too little digging to tell"
		elif with_bots:
			var key := "%s/%d" % [a.asteroid, a.seed]
			if not bot_cache.has(key):
				bot_cache[key] = baseline(a.seed, a.asteroid)
			var bots: Array[float] = bot_cache[key]
			if bots.is_empty():
				verdict = "no bot reference"
			else:
				var top: float = bots.max()
				bots_text = "%.0f-%.0f" % [bots.min(), top]
				judged += 1
				if a.shift > top:
					changed += 1
					verdict = "dug differently"
				else:
					verdict = "within the bots' range"
		else:
			verdict = "not judged"
		if a.verified == "no":
			verdict += " (replay differs from the recording)"
		print("%-30s %-9s %5d %3d/%-4d %4.0f>%-4.0f %4.0f>%-4.0f %4.1f>%-4.1f %3d/%-3d %6.0f %11s  %s" % [
			name.get_basename().left(30), a.result, a.banked, a.dug_before, a.dug_after, b.junction, f.junction,
			b.bend, f.bend, b.lane, f.lane, a.devices.before.size(), a.devices.after.size(), a.shift, bots_text, verdict])
		rows.append("| %s | %s | %d | %d / %d | %.0f → %.0f | %.0f → %.0f | %.1f → %.1f | %d / %d | %.0f | %s | %s | ![](%s) |" % [
			name.get_basename(), a.result, a.banked, a.dug_before, a.dug_after, b.junction, f.junction, b.bend, f.bend,
			b.lane, f.lane, a.devices.before.size(), a.devices.after.size(), a.shift, bots_text, verdict, image])

	var summary := "%d of %d runs had a wave and enough digging on both sides of it to judge against the bots." % [judged, names.size()]
	if judged > 0:
		summary += " In %d of them (%d%%) the player's digging shifted more after the first wave than any bot's did on the same rock." % [
			changed, roundi(changed * 100.0 / judged)]
	if mismatched > 0:
		summary += " %d runs replayed differently from how they were recorded, so the game's rules changed since: treat those rows with care." % mismatched
	print("\n" + summary)
	var report := FileAccess.open(out.path_join("report.md"), FileAccess.WRITE)
	report.store_string("\n".join([
		"# Gate 1: do players dig differently after the first wave?", "",
		summary, "",
		"Each row compares the last %d tiles the player dug before the first nest woke with the first %d dug after it: the share of those tiles at junctions, bends, straights and dead ends, and the average length of the straight lane each sits on." % [WINDOW, WINDOW], "",
		"**Shift** adds up how far those shares moved, in points, plus 100 for each doubling or halving of lane length. **Bots** is the range of shift for the five scripted bots on the same asteroid. The bots never react to waves, so their shift is what changes anyway as a run moves from its opening layout to mining. A player whose shift is above that range dug differently after seeing a wave.", "",
		"In the pictures, tunnels dug before the first wave are orange and after it cyan. Devices placed before are white squares, after are pink. Yellow is the rig's entrance. This measure is a first attempt: look at the pictures and the players before trusting it.", "",
		"| Run | Result | Ore | Dug before / after | Junction % | Bend % | Lane | Devices before / after | Shift | Bots | Verdict | Map |",
		"| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |",
	] + rows) + "\n")
	report.close()
	print("Report and pictures: %s" % ProjectSettings.globalize_path(out))
	quit()
