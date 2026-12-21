extends SceneTree
## Gate 2 report: does every rock, rig and boss play fair and differently?
##
##   godot --headless --path . --script res://tools/gate2.gd
##   godot --headless --path . --script res://tools/gate2.gd -- --seeds 40 --jobs 8
##   godot --headless --path . --script res://tools/gate2.gd -- --part bosses
##
## Plays the reactive bots (see `sim/bots.gd`) in three parts and checks each
## against the conditions below, which were set before the numbers were read.
## `--seeds` scales every part (default 20: about 1,800 runs and trials);
## `--trials` sets the boss trials per rock (default twice the seeds).
##
## Rocks: every rock with every tunnel layout, at hazard 1 and hazard 3.
##   Fair:      at hazard 1 each rock lifts off in 85% of runs or more, and no
##              layout falls under 75% on any rock (no layout is a trap at the
##              teaching level); at hazard 3 the rocks lie within 20 points of
##              each other, and no rock is both 10 points safer and 10% richer
##              than another (no rock is a trap or a gift); no layout leads
##              both lift-off and ore by 10% or more on any rock (no dominant
##              layout; lift-off counted in points).
##   Different: each rock's twist shows in play (its own measure below), and
##              at hazard 3 every two rocks differ by 20% or more on at least
##              two of tiles dug, waves per 100 tiles, ore per tile, run
##              length, hull left, nests that wake, tiles frozen, lava
##              pockets burst and rows the tide rose, or a different best
##              layout counts as one.
##
## Rigs: every rig on every rock at hazard 2, the layouts taken in turn.
##   Fair:      each rig lifts off within 10 points of the Prospector, with
##              ore within 20% of it.
##   Different: each rig's strength shows by 15% or more against the
##              Prospector: the Mole digs more, the Bastion ends with more hull,
##              the Ghost wakes fewer nests per tile dug.
##
## Bosses: a boss trial per rock at hazard 2 (see `Bots.run_trial`): the same
## run twice up to the boss, then defended by moving devices onto its road or
## by leaving them where they are.
##   Fair:      the moving defense beats or holds the boss in 30% of trials or
##              more; it ends better than the still defense in 10% of trials
##              or more (what the player does about a boss matters); the boss
##              first reaches the hull 20 seconds or more after its turn
##              (median), so there is time to answer it.
##   Different: each boss does its own thing in most trials: the Matriarch
##              sends a brood of 20 or more, the bore worm digs 40 tiles or
##              more of its own, the rime queen freezes 10 tiles or more, the
##              cinder mother bursts a lava pocket, the undertow swims 5 tiles
##              or more through the tide. A rock that borrows another
##              rock's boss is named.

const Content = preload("res://sim/content.gd")
const Bots = preload("res://sim/bots.gd")
const C = preload("res://sim/consts.gd")
const Balance = preload("res://tools/balance.gd")

const ROCKS: Array[String] = ["iron", "ice", "hollow", "hive", "lava", "tide"]
const RIGS: Array[String] = ["prospector", "mole", "bastion", "ghost"]

var _fails: Array[String] = []


func _flag(args: PackedStringArray, name: String, fallback: String) -> String:
	var i := args.find("--" + name)
	return args[i + 1] if i >= 0 and i + 1 < args.size() else fallback


## One unit of work, run in whichever process it falls to.
static func _do(task: Dictionary) -> Dictionary:
	var seed_value := int(task.seed)
	var terms := Balance.terms_for(seed_value, int(task.hazard), "")
	var row: Dictionary
	if task.kind == "trial":
		row = Bots.run_trial(seed_value, task.rock, bool(task.react), terms)
	else:
		row = Bots.run_bot(seed_value, task.policy, task.rock, terms, task.rig, true)
		row.erase("contracts")
	row.merge(task)
	return row


func _tasks(part: String, seeds: int, trials: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if part == "all" or part == "rocks":
		for hazard in [1, 3]:
			for rock in ROCKS:
				for policy in Bots.POLICIES:
					for s in seeds:
						out.append({"kind": "rock", "rock": rock, "policy": policy, "hazard": hazard, "rig": "prospector", "seed": 1 + s})
	if part == "all" or part == "rigs":
		for rig in RIGS:
			for rock in ROCKS:
				for s in seeds:
					out.append({"kind": "rig", "rock": rock, "policy": Bots.POLICIES[s % Bots.POLICIES.size()], "hazard": 2, "rig": rig, "seed": 1001 + s})
	if part == "all" or part == "bosses":
		for rock in ROCKS:
			for s in trials:
				for react in [true, false]:
					out.append({"kind": "trial", "rock": rock, "react": react, "hazard": 2, "seed": 2001 + s})
	return out


func _work(list_path: String, path: String, stride: int, offset: int) -> void:
	var tasks: Array = JSON.parse_string(FileAccess.get_file_as_string(list_path))
	var out := FileAccess.open(path + ".part", FileAccess.WRITE)
	for i in tasks.size():
		if i % stride == offset:
			out.store_line(JSON.stringify(_do(tasks[i])))
			out.flush()
	out.close()
	DirAccess.rename_absolute(path + ".part", path)


func _farm(tasks: Array[Dictionary], jobs: int) -> Array:
	var stem := OS.get_cache_dir().path_join("drillbot-gate2-%d" % OS.get_process_id())
	var list_path := stem + "-tasks.json"
	var f := FileAccess.open(list_path, FileAccess.WRITE)
	f.store_string(JSON.stringify(tasks))
	f.close()
	var paths: Array[String] = []
	var pids: Array[int] = []
	for k in jobs:
		var path := "%s-%d.jsonl" % [stem, k]
		paths.append(path)
		pids.append(OS.create_process(OS.get_executable_path(), [
			"--headless", "--path", ProjectSettings.globalize_path("res://"),
			"--script", "res://tools/gate2.gd", "--",
			"--worker", path, "--tasks", list_path, "--stride", str(jobs), "--offset", str(k)]))
	var rows: Array = []
	for k in jobs:
		while OS.is_process_running(pids[k]):
			OS.delay_msec(200)
		if not FileAccess.file_exists(paths[k]):
			push_error("gate2 worker %d stopped without finishing" % k)
			return []
		for line in FileAccess.get_file_as_string(paths[k]).split("\n", false):
			rows.append(JSON.parse_string(line))
		DirAccess.remove_absolute(paths[k])
	DirAccess.remove_absolute(list_path)
	return rows


static func _pick(rows: Array, want: Dictionary) -> Array:
	var out: Array = []
	for r: Dictionary in rows:
		var ok := true
		for key: String in want:
			if r.get(key) != want[key]:
				ok = false
				break
		if ok:
			out.append(r)
	return out


static func _mean(rows: Array, key: String) -> float:
	var sum := 0.0
	for r: Dictionary in rows:
		sum += float(r.get(key, 0))
	return sum / maxi(1, rows.size())


static func _pct(rows: Array, test: Callable) -> float:
	var n := 0
	for r: Dictionary in rows:
		if test.call(r):
			n += 1
	return n * 100.0 / maxi(1, rows.size())


static func _lifted(rows: Array) -> float:
	return _pct(rows, func(r: Dictionary) -> bool: return r.result == "lifted")


static func _median(values: Array) -> float:
	if values.is_empty():
		return -1.0
	values.sort()
	return float(values[values.size() / 2])


func _check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["pass" if ok else "FAIL", what])
	if not ok:
		_fails.append(what)


## The five measures two rocks are compared on.
static func _fingerprint(rows: Array) -> Dictionary:
	var dug := _mean(rows, "dug")
	return {
		"dug": dug,
		"woken": _mean(rows, "woken") * 100.0 / maxf(1.0, dug),
		"ore/tile": _mean(rows, "banked") / maxf(1.0, dug),
		"secs": _mean(rows, "seconds"),
		"hull left": _mean(rows, "hull"),
		"nests": _mean(rows, "nests"),
		"frozen": _mean(rows, "frozen"),
		"lava": _mean(rows, "erupted"),
		"tide": _mean(rows, "risen"),
		"rate": dug * 60.0 / maxf(1.0, _mean(rows, "seconds")),
	}


func _rocks(rows: Array) -> void:
	print("\nROCKS (prospector, every layout)\n")
	print("%-8s%5s%9s%8s%8s%8s%9s%8s%8s%10s" % ["rock", "haz", "lifted", "worst", "ore", "dug", "woken", "secs", "hull", "best"])
	var prints := {}
	var h1 := {}
	var h3 := {}
	var h3_ore := {}
	for hazard in [1, 3]:
		for rock in ROCKS:
			var all := _pick(rows, {"kind": "rock", "rock": rock, "hazard": hazard})
			var worst := 100.0
			var worst_p := ""
			var best_life := -1.0
			var best_ore := -1.0
			var life_p := ""
			var ore_p := ""
			var ores := {}
			for policy in Bots.POLICIES:
				var some := _pick(all, {"policy": policy})
				var l := _lifted(some)
				var o := _mean(some, "banked")
				ores[policy] = o
				if l < worst:
					worst = l
					worst_p = policy
				if l > best_life:
					best_life = l
					life_p = policy
				if o > best_ore:
					best_ore = o
					ore_p = policy
			var lifted := _lifted(all)
			var fp := _fingerprint(all)
			print("%-8s%5d%8.0f%%%7.0f%%%8.0f%8.0f%9.2f%8.0f%8.0f%10s" % [
				rock, hazard, lifted, worst, _mean(all, "banked"), fp.dug, fp.woken, fp.secs, fp["hull left"], ore_p])
			if hazard == 3:
				prints[rock] = fp
				prints[rock]["best"] = ore_p
			if hazard == 1:
				h1[rock] = fp
				_check(lifted >= 85.0, "%s, hazard 1: lifts off in %.0f%% of runs (85%% or more)" % [rock, lifted])
				_check(worst >= 75.0, "%s, hazard 1: the weakest layout (%s) lifts off in %.0f%% (75%% or more)" % [rock, worst_p, worst])
			else:
				h3[rock] = lifted
				h3_ore[rock] = _mean(all, "banked")
			if life_p == ore_p:
				var next := 0.0
				for policy in Bots.POLICIES:
					if policy != ore_p:
						next = maxf(next, ores[policy])
				var lead := (best_ore / maxf(1.0, next) - 1.0) * 100.0
				var life_next := 0.0
				for policy in Bots.POLICIES:
					if policy != life_p:
						life_next = maxf(life_next, _lifted(_pick(all, {"policy": policy})))
				# Lift-off is itself a percentage, so its lead is counted in
				# points: one run in 20 is 5 points, which is not a lead.
				if lead >= 10.0 and best_life - life_next >= 10.0:
					_check(false, "%s, hazard %d: %s leads both lift-off (by %.0f points) and ore (by %.0f%%)" % [rock, hazard, ore_p, best_life - life_next, lead])
	var lo: float = h3.values().min()
	var hi: float = h3.values().max()
	_check(hi - lo <= 20.0, "hazard 3: the rocks lift off between %.0f%% and %.0f%% (20 points or less apart)" % [lo, hi])
	var gifts: Array[String] = []
	for a in ROCKS:
		for b in ROCKS:
			if a != b and h3[a] >= h3[b] + 10.0 and h3_ore[a] >= h3_ore[b] * 1.1:
				gifts.append("%s over %s" % [a, b])
	_check(gifts.is_empty(), "hazard 3: no rock is both 10 points safer and 10%% richer than another%s" % ("" if gifts.is_empty() else " (" + ", ".join(gifts) + ")"))
	print("  No layout led both lift-off (by 10 points) and ore (by 10%) anywhere else.")

	print("\n  The twist in play (hazard 1):")
	var iron: Array = _pick(rows, {"kind": "rock", "rock": "iron", "hazard": 1})
	var ice: Array = _pick(rows, {"kind": "rock", "rock": "ice", "hazard": 1})
	var lava: Array = _pick(rows, {"kind": "rock", "rock": "lava", "hazard": 1})
	var frozen := _pct(ice, func(r: Dictionary) -> bool: return int(r.frozen) > 0)
	_check(frozen >= 50.0, "ice: tunnels freeze shut in %.0f%% of runs (half or more)" % frozen)
	var erupted := _pct(lava, func(r: Dictionary) -> bool: return int(r.erupted) > 0)
	var mean_erupt := _mean(lava, "erupted")
	_check(erupted >= 50.0, "lava: a pocket floods the tunnels in %.0f%% of runs (half or more; %.1f a run)" % [erupted, mean_erupt])
	var tide: Array = _pick(rows, {"kind": "rock", "rock": "tide", "hazard": 1})
	var risen := _pct(tide, func(r: Dictionary) -> bool: return int(r.risen) >= 10)
	var took := _pct(tide, func(r: Dictionary) -> bool: return int(r.drowned) > 0)
	_check(risen >= 50.0, "tide: the water rises 10 rows or more in %.0f%% of runs (half or more; it takes a bot or device in %.0f%%)" % [risen, took])
	var hollow_w: float = h1.hollow.woken / maxf(0.01, h1.iron.woken)
	_check(hollow_w >= 1.3, "hollow: nests wake %.1f times as often per tile dug as on Iron (1.3 or more)" % hollow_w)
	var richest := ""
	var most := -1.0
	for rock in ROCKS:
		var o := _mean(_pick(rows, {"kind": "rock", "rock": rock, "hazard": 1}), "banked")
		if o > most:
			most = o
			richest = rock
	var hive_w: float = h1.hive.woken / maxf(0.01, h1.iron.woken)
	_check(richest == "hive" and hive_w >= 1.3, "hive: the richest rock (%s banks most) and its stages wake %.1f times as often per tile as Iron's nests (1.3 or more)" % [richest, hive_w])
	print("  Iron is the baseline the others are measured against.")

	print("\n  Every two rocks at hazard 3, measures 20% or more apart (two needed):")
	var keys := ["dug", "woken", "ore/tile", "secs", "hull left", "nests", "frozen", "lava", "tide"]
	for i in ROCKS.size():
		for j in range(i + 1, ROCKS.size()):
			var a: Dictionary = prints[ROCKS[i]]
			var b: Dictionary = prints[ROCKS[j]]
			var apart: Array[String] = []
			for k: String in keys:
				var x: float = a[k]
				var y: float = b[k]
				if maxf(x, y) > 0.05 and absf(x - y) / maxf(absf(x), absf(y)) >= 0.2:
					apart.append(k)
			if a.best != b.best:
				apart.append("best layout")
			_check(apart.size() >= 2, "%s and %s: %s" % [ROCKS[i], ROCKS[j], ", ".join(apart) if not apart.is_empty() else "nothing"])


func _rigs(rows: Array) -> void:
	print("\nRIGS (every rock, hazard 2, layouts in turn)\n")
	print("%-12s%9s%8s%8s%10s%10s%9s" % ["rig", "lifted", "ore", "dug", "tiles/min", "hull end", "woken"])
	var stats := {}
	for rig in RIGS:
		var all := _pick(rows, {"kind": "rig", "rig": rig})
		var fp := _fingerprint(all)
		stats[rig] = {"lifted": _lifted(all), "ore": _mean(all, "banked"), "dug": fp.dug, "hull": _mean(all, "hull"), "woken": fp.woken}
		print("%-12s%8.0f%%%8.0f%8.0f%10.1f%10.0f%9.2f" % [rig, stats[rig].lifted, stats[rig].ore, fp.dug, fp.rate, stats[rig].hull, fp.woken])
	var base: Dictionary = stats.prospector
	for rig in RIGS:
		if rig == "prospector":
			continue
		var s: Dictionary = stats[rig]
		var gap: float = s.lifted - base.lifted
		var ore_gap: float = (s.ore / maxf(1.0, base.ore) - 1.0) * 100.0
		_check(absf(gap) <= 10.0 and absf(ore_gap) <= 20.0, "%s: lift-off %+.0f points, ore %+.0f%% against the Prospector (10 points, 20%%)" % [rig, gap, ore_gap])
	var mole: float = (stats.mole.dug / maxf(1.0, base.dug) - 1.0) * 100.0
	_check(mole >= 15.0, "mole: digs %+.0f%% tiles a run (15%% more or better)" % mole)
	var bastion: float = (stats.bastion.hull / maxf(1.0, base.hull) - 1.0) * 100.0
	_check(bastion >= 15.0, "bastion: ends with %+.0f%% hull (15%% more or better)" % bastion)
	var ghost: float = (stats.ghost.woken / maxf(0.01, base.woken) - 1.0) * 100.0
	_check(ghost <= -15.0, "ghost: wakes %+.0f%% nests per tile dug (15%% fewer or better)" % ghost)


func _bosses(rows: Array) -> void:
	print("\nBOSSES (trials at hazard 2; moving defense / still defense)\n")
	print("%-8s%-14s%7s%9s%9s%9s%9s%8s%7s%6s%7s%7s%7s" % ["rock", "boss", "trials", "beat", "held", "fled", "lost", "first", "brood", "dug", "froze", "lava", "swum"])
	var seen_boss := {}
	for rock in ROCKS:
		var def := Content.asteroid(rock)
		var boss := String(def.boss)
		var moved := _pick(rows, {"kind": "trial", "rock": rock, "react": true})
		var still := _pick(rows, {"kind": "trial", "rock": rock, "react": false})
		var played: Array = moved.filter(func(r: Dictionary) -> bool: return r.result != "skip")
		var played_still: Array = still.filter(func(r: Dictionary) -> bool: return r.result != "skip")
		var share := func(list: Array, what: String) -> float: return _pct(list, func(r: Dictionary) -> bool: return r.result == what)
		var hits: Array = []
		for r: Dictionary in played:
			if int(r.first_hit) >= 0:
				hits.append(int(r.first_hit))
		var first := _median(hits)
		print("%-8s%-14s%7d%4.0f/%-4.0f%4.0f/%-4.0f%4.0f/%-4.0f%4.0f/%-4.0f%7.0fs%7.0f%6.0f%7.0f%7.1f%7.0f" % [
			rock, boss, played.size(),
			share.call(played, "beat"), share.call(played_still, "beat"),
			share.call(played, "held"), share.call(played_still, "held"),
			share.call(played, "fled"), share.call(played_still, "fled"),
			share.call(played, "lost"), share.call(played_still, "lost"),
			first, _mean(played, "spawned"), _mean(played, "opened"), _mean(played, "frozen"), _mean(played, "erupted"), _mean(played, "swum")])
		var won: float = share.call(played, "beat") + share.call(played, "held")
		_check(played.size() >= 10, "%s: %d trials reached the boss (10 or more)" % [rock, played.size()])
		_check(won >= 30.0, "%s: moving defense beats or holds the %s in %.0f%% of trials (30%% or more)" % [rock, boss, won])
		var better := 0
		var by_seed := {}
		for r: Dictionary in played_still:
			by_seed[int(r.seed)] = r
		var order := ["lost", "fled", "held", "beat"]
		for r: Dictionary in played:
			if by_seed.has(int(r.seed)):
				var other: Dictionary = by_seed[int(r.seed)]
				if order.find(r.result) > order.find(other.result) or (r.result == other.result and int(r.hull_lost) + 10 <= int(other.hull_lost)):
					better += 1
		var better_pct := better * 100.0 / maxi(1, played.size())
		_check(better_pct >= 10.0, "%s: moving the devices ends better in %.0f%% of trials (10%% or more)" % [rock, better_pct])
		_check(first < 0.0 or first >= 20.0, "%s: the boss first reaches the hull %.0f s after its turn (median; 20 s or more)" % [rock, first])
		var own := 0.0
		match boss:
			"matriarch":
				own = _pct(played, func(r: Dictionary) -> bool: return int(r.spawned) >= 20)
				_check(own >= 50.0, "%s: the Matriarch sends a brood of 20 or more in %.0f%% of trials" % [rock, own])
			"bore_worm":
				own = _pct(played, func(r: Dictionary) -> bool: return int(r.opened) >= 40)
				_check(own >= 50.0, "%s: the bore worm digs 40 tiles or more of its own in %.0f%% of trials" % [rock, own])
			"rime_queen":
				own = _pct(played, func(r: Dictionary) -> bool: return int(r.frozen) >= 10)
				_check(own >= 50.0, "%s: the rime queen freezes 10 tiles or more in %.0f%% of trials" % [rock, own])
			"cinder_mother":
				own = _pct(played, func(r: Dictionary) -> bool: return int(r.get("erupted", 0)) >= 1)
				_check(own >= 50.0, "%s: the cinder mother bursts a lava pocket in %.0f%% of trials" % [rock, own])
			"undertow":
				own = _pct(played, func(r: Dictionary) -> bool: return int(r.get("swum", 0)) >= 5)
				_check(own >= 50.0, "%s: the undertow swims 5 tiles or more through the tide in %.0f%% of trials" % [rock, own])
		if seen_boss.has(boss) and def.stages <= 1:
			_check(false, "%s: borrows %s's boss (the %s)" % [rock, seen_boss[boss], boss])
		elif not seen_boss.has(boss):
			seen_boss[boss] = rock


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	Content.ensure()
	var worker := _flag(args, "worker", "")
	if worker != "":
		_work(_flag(args, "tasks", ""), worker, int(_flag(args, "stride", "1")), int(_flag(args, "offset", "0")))
		quit()
		return
	var seeds := int(_flag(args, "seeds", "20"))
	var part := _flag(args, "part", "all")
	var jobs := int(_flag(args, "jobs", "0"))
	if jobs <= 0:
		jobs = OS.get_processor_count()
	var tasks := _tasks(part, seeds, int(_flag(args, "trials", str(seeds * 2))))
	print("DrillBot Gate 2: %d runs and trials, %d at a time" % [tasks.size(), jobs])
	var started := Time.get_ticks_msec()
	var rows := _farm(tasks, jobs)
	if rows.is_empty():
		quit(1)
		return
	if part == "all" or part == "rocks":
		_rocks(rows)
	if part == "all" or part == "rigs":
		_rigs(rows)
	if part == "all" or part == "bosses":
		_bosses(rows)
	print("\n%d checks failed." % _fails.size() if not _fails.is_empty() else "\nEvery check passed.")
	for f in _fails:
		print("  - " + f)
	print("\n%.0f s" % ((Time.get_ticks_msec() - started) / 1000.0))
	quit(1 if not _fails.is_empty() else 0)
