extends SceneTree
## Headless balance simulation.
##
##   godot --headless --path . --script res://tools/balance.gd                     200 seeds per policy
##   godot --headless --path . --script res://tools/balance.gd -- --seeds 1000     the full run from the design document
##   godot --headless --path . --script res://tools/balance.gd -- --policy comb --seeds 50 --verbose
##   godot --headless --path . --script res://tools/balance.gd -- --asteroid ice
##   godot --headless --path . --script res://tools/balance.gd -- --rig mole
##   godot --headless --path . --script res://tools/balance.gd -- --bots static
##   godot --headless --path . --script res://tools/balance.gd -- --hazard 4
##   godot --headless --path . --script res://tools/balance.gd -- --hazard 3 --mods dense,dark
##   godot --headless --path . --script res://tools/balance.gd -- --contracts
##
## `--contracts` adds how often the bots complete each contract. The bots play
## for ore, not for contracts, so read these as rates for a player who ignores
## them: a contract nobody completes by accident is a real job.
##
## At hazard 3 and up, rocks carry modifiers. Without --mods each seed draws
## its own, as the drop screen would; with --mods every rock carries those.
##
## The bots react to waves by default (see `sim/bots.gd`): `--bots static`
## plays the first bots, which lay their devices at the start and never move
## them, for comparison with older tables.
##
## Reports survival rate, ore banked and run length for each tunnel policy.
## A policy that wins everywhere is a dominant strategy; retune until none is.
## Runs are split across one process per processor core (`--jobs N` to choose).

const Content = preload("res://sim/content.gd")
const Bots = preload("res://sim/bots.gd")
const Rng = preload("res://sim/rng.gd")
const Contracts = preload("res://sim/contracts.gd")

## Whether the bots react to waves.
var _smart := true



func _flag(args: PackedStringArray, name: String, fallback: String) -> String:
	var i := args.find("--" + name)
	return args[i + 1] if i >= 0 and i + 1 < args.size() else fallback


## A worker process: plays every `stride`-th run and writes one JSON row per line.
## The terms a seed is played on.
static func terms_for(seed_value: int, hazard: int, mods: String) -> Dictionary:
	if hazard <= 1 and mods == "":
		return {}
	var count := int(Content.hazard(hazard).get("modifiers", 0))
	var picked: Array[String] = []
	if mods != "":
		for m in mods.split(",", false):
			picked.append(m)
	elif count > 0:
		var pool: Array[String] = []
		for row in Content.modifiers:
			pool.append(String(row.id))
		var rng := Rng.new(Rng.mix_seed(seed_value, 0x4A2))
		for i in count:
			picked.append(pool.pop_at(rng.below(pool.size())))
	return {"hazard": hazard, "mods": picked}


func _work(path: String, policies: Array[String], first: int, seeds: int, stride: int, offset: int, asteroid: String, hazard: int, mods: String, rig: String) -> void:
	var out := FileAccess.open(path + ".part", FileAccess.WRITE)
	var n := 0
	for policy in policies:
		for s in seeds:
			if n % stride == offset:
				out.store_line(JSON.stringify(Bots.run_bot(first + s, policy, asteroid, terms_for(first + s, hazard, mods), rig, _smart)))
				out.flush()
			n += 1
	out.close()
	DirAccess.rename_absolute(path + ".part", path)


## GDScript threads share one interpreter's locks and gain almost nothing here,
## so the runs are split across child processes instead.
func _farm(policies: Array[String], first: int, seeds: int, jobs: int, asteroid: String, hazard: int, mods: String, rig: String) -> Dictionary:
	var stem := OS.get_cache_dir().path_join("drillbot-balance-%d" % OS.get_process_id())
	var paths: Array[String] = []
	var pids: Array[int] = []
	for k in jobs:
		var path := "%s-%d.jsonl" % [stem, k]
		paths.append(path)
		pids.append(OS.create_process(OS.get_executable_path(), [
			"--headless", "--path", ProjectSettings.globalize_path("res://"),
			"--script", "res://tools/balance.gd", "--",
			"--worker", path, "--policy", ",".join(policies), "--from", str(first),
			"--seeds", str(seeds), "--stride", str(jobs), "--offset", str(k), "--asteroid", asteroid,
			"--hazard", str(hazard), "--mods", mods if mods != "" else "-", "--rig", rig,
			"--bots", "smart" if _smart else "static"]))
	var by_policy := {}
	for policy in policies:
		by_policy[policy] = []
	for k in jobs:
		while OS.is_process_running(pids[k]):
			OS.delay_msec(100)
		if not FileAccess.file_exists(paths[k]):
			push_error("balance worker %d stopped without finishing" % k)
			DirAccess.remove_absolute(paths[k] + ".part")
			return {}
		for line in FileAccess.get_file_as_string(paths[k]).split("\n", false):
			var row: Dictionary = JSON.parse_string(line)
			for key: String in row:
				if row[key] is float and key != "contracts":
					row[key] = int(row[key])
			by_policy[row.policy].append(row)
		DirAccess.remove_absolute(paths[k])
	for policy in policies:
		by_policy[policy].sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return x.seed < y.seed)
	return by_policy


static func _mean(rows: Array, key: String) -> float:
	var sum := 0.0
	for r: Dictionary in rows:
		sum += r[key]
	return sum / maxi(1, rows.size())


static func _share(rows: Array, result: String) -> String:
	var n := 0
	for r: Dictionary in rows:
		if r.result == result:
			n += 1
	return "%d%%" % roundi(n * 100.0 / maxi(1, rows.size()))


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var seeds := int(_flag(args, "seeds", "200"))
	var first := int(_flag(args, "from", "1"))
	var only := _flag(args, "policy", "all")
	var jobs := int(_flag(args, "jobs", "0"))
	var verbose := args.has("--verbose")
	var asteroid := _flag(args, "asteroid", "iron")
	var hazard := int(_flag(args, "hazard", "1"))
	var mods := _flag(args, "mods", "")
	var rig := _flag(args, "rig", "prospector")
	_smart = _flag(args, "bots", "smart") != "static"
	if mods == "-":
		mods = ""
	var wanted := only.split(",")
	var policies: Array[String] = []
	for p in Bots.POLICIES:
		if only == "all" or wanted.has(p):
			policies.append(p)
	Content.ensure()

	var worker := _flag(args, "worker", "")
	if worker != "":
		_work(worker, policies, first, seeds, int(_flag(args, "stride", "1")), int(_flag(args, "offset", "0")), asteroid, hazard, mods, rig)
		quit()
		return

	if jobs <= 0:
		jobs = OS.get_processor_count()
	jobs = clampi(jobs, 1, maxi(1, seeds * policies.size()))
	print("DrillBot balance run: %d seeds x %d policies (%s asteroid, hazard %d%s, %s rig, %s bots), %d at a time\n" % [
		seeds, policies.size(), asteroid, hazard, (", " + mods) if mods != "" else "", rig, "smart" if _smart else "static", jobs])
	var started := Time.get_ticks_msec()
	var by_policy := {}
	if jobs == 1:
		for policy in policies:
			by_policy[policy] = []
			for s in seeds:
				by_policy[policy].append(Bots.run_bot(first + s, policy, asteroid, terms_for(first + s, hazard, mods), rig, _smart))
	else:
		by_policy = _farm(policies, first, seeds, jobs, asteroid, hazard, mods, rig)
		if by_policy.is_empty():
			quit(1)
			return

	print("%-8s%8s%9s%9s%9s%9s%9s%7s%7s%6s%6s%6s" % [
		"policy", "lifted", "ejected", "timeout", "ore avg", "ore p10", "ore p90", "secs", "waves", "hull", "dug", "core"])
	var summary: Array[Dictionary] = []
	for policy in policies:
		var _rows: Array = by_policy[policy]
		var ore: Array[int] = []
		for r: Dictionary in _rows:
			ore.append(r.banked)
			if verbose:
				print("  %s seed %d: %s banked %d in %ds, waves %d, hull %d" % [
					policy, r.seed, r.result, r.banked, r.seconds, r.waves, r.hull])
		ore.sort()
		var lifted := _share(_rows, "lifted")
		summary.append({"policy": policy, "lifted": int(lifted), "ore": _mean(_rows, "banked")})
		print("%-8s%8s%9s%9s%9.1f%9d%9d%7.0f%7.1f%6.0f%6.0f%5.0f%%" % [
			policy, lifted, _share(_rows, "ejected"), _share(_rows, "stranded"),
			_mean(_rows, "banked"), ore[mini(ore.size() - 1, ore.size() / 10)], ore[mini(ore.size() - 1, ore.size() * 9 / 10)],
			_mean(_rows, "seconds"), _mean(_rows, "waves"), _mean(_rows, "hull"), _mean(_rows, "dug"), _mean(_rows, "core") * 100.0])

	if summary.size() > 1:
		var best_ore := summary[0]
		var best_life := summary[0]
		for s in summary:
			if s.ore > best_ore.ore:
				best_ore = s
			if s.lifted > best_life.lifted:
				best_life = s
		print("")
		if best_ore.policy == best_life.policy:
			var next: Dictionary = {}
			for s in summary:
				if s.policy != best_ore.policy and (next.is_empty() or s.ore > next.ore):
					next = s
			var lead := "%d" % roundi((best_ore.ore / next.ore - 1.0) * 100.0) if next.ore > 0.0 else "n/a"
			print("\"%s\" leads on both survival and ore (ore +%s%% over \"%s\"). A large lead here means a dominant layout." % [
				best_ore.policy, lead, next.policy])
		else:
			print("No single policy leads both columns: \"%s\" survives most, \"%s\" banks most." % [
				best_life.policy, best_ore.policy])
	if args.has("--contracts"):
		var all_rows: Array = []
		for policy in policies:
			all_rows.append_array(by_policy[policy])
		print("\nContracts completed by the bots, all policies (%d runs):" % all_rows.size())
		for c: Dictionary in Contracts.all():
			if not Contracts.fits(c, asteroid):
				continue
			var n := 0
			for r: Dictionary in all_rows:
				if r.contracts.has(c.id):
					n += 1
			print("  %-16s%4d%%   %s" % [c.id, roundi(n * 100.0 / maxi(1, all_rows.size())), Contracts.goal(c)])
	print("\n%.1fs" % ((Time.get_ticks_msec() - started) / 1000.0))
	quit()
