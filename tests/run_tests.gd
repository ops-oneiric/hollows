extends SceneTree
## Simulation tests. Run headless:
##
##   godot --headless --path . --script res://tests/run_tests.gd
##   godot --headless --path . --script res://tests/run_tests.gd -- --full
##   godot --headless --path . --script res://tests/run_tests.gd -- --part 1/3
##
## `--part 1/3` runs every third test from the first, so three processes
## (1/3, 2/3, 3/3) together run them all, side by side.
##
## Exits with status 1 if any test fails. `--full` checks every recorded run
## in tests/golden.txt instead of the first few.

const C = preload("res://sim/consts.gd")
const Content = preload("res://sim/content.gd")
const Gen = preload("res://sim/gen.gd")
const World = preload("res://sim/world.gd")
const Bots = preload("res://sim/bots.gd")
const Hashes = preload("res://tools/hashes.gd")
const Gate1 = preload("res://tools/gate1.gd")
const RunLog = preload("res://game/runlog.gd")
const Storage = preload("res://game/storage.gd")
const Progress = preload("res://game/progress.gd")
const Store = preload("res://game/store.gd")
const FakeStore = preload("res://tests/fake_store.gd")
const Contracts = preload("res://sim/contracts.gd")
const Voice = preload("res://game/voice.gd")
const Center = preload("res://game/center.gd")
const Credits = preload("res://game/credits.gd")
const FakeApple = preload("res://tests/fake_apple.gd")
const Music = preload("res://game/music.gd")
const Sound = preload("res://game/sound.gd")
const Haptics = preload("res://game/haptics.gd")

const W := C.W
const TPS := C.TPS

var _failures: Array[String] = []
var _checks := 0
var _full := false


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	_full = args.has("--full")
	# `--only tide` runs just the tests with "tide" in their names.
	var only := args[args.find("--only") + 1] if args.find("--only") >= 0 and args.find("--only") + 1 < args.size() else ""
	var part := (args[args.find("--part") + 1] if args.find("--part") >= 0 else "1/1").split("/")
	Content.ensure()
	var failed := 0
	var count := 0
	var seen := -1
	for method in get_method_list():
		var name: String = method.name
		if not name.begins_with("test_") or (only != "" and not name.contains(only)):
			continue
		seen += 1
		if seen % int(part[1]) != int(part[0]) - 1:
			continue
		count += 1
		_failures.clear()
		var started := Time.get_ticks_msec()
		call(name)
		var took := Time.get_ticks_msec() - started
		if _failures.is_empty():
			print("ok    %s (%d ms)" % [name.trim_prefix("test_"), took])
		else:
			failed += 1
			print("FAIL  %s" % name.trim_prefix("test_"))
			for f in _failures:
				print("        " + f)
	print("\n%d tests, %d failed, %d checks" % [count, failed, _checks])
	quit(1 if failed > 0 else 0)


func ok(cond: bool, what: String = "") -> void:
	_checks += 1
	if not cond:
		_failures.append("expected true: " + what)


func eq(got: Variant, want: Variant, what: String = "") -> void:
	_checks += 1
	if got != want:
		_failures.append("%s: got %s, want %s" % [what, got, want])


func run(w: World, ticks: int) -> void:
	for i in ticks:
		if w.phase == "over":
			return
		if w.phase == "pick":
			w.apply({"k": "pick", "i": 0})
		w.tick_once()


## A straight plan from the shaft: `n` tiles down.
func shaft(w: World, n: int) -> Array[int]:
	var out: Array[int] = []
	for k in range(2, 2 + n):
		out.append(w.entrance + k * W)
	return out


func test_generation_gives_a_valid_asteroid_for_every_seed() -> void:
	for def in Content.asteroids:
		_check_generation(def)


func _check_generation(def: Content.AsteroidDef) -> void:
	for seed_value in range(1, 301):
		var a := Gen.generate(seed_value, def)
		eq(a.nests.size(), def.nests + 1, "%s: its nests plus the core" % def.id)
		var cores := 0
		for n in a.nests:
			if n.core:
				cores += 1
		eq(cores, 1, "one core")
		ok(a.ore_value >= def.ore_min and a.ore_value <= def.ore_max, "ore in range (seed %d)" % seed_value)
		var ore := 0
		for t in a.tiles:
			ore += C.ORE_VALUE[C.ore_of_tile(t)]
		eq(ore, a.ore_value, "ore total")
		for nest in a.nests:
			ok(C.manhattan(nest.center, a.entrance) >= 12, "no nest within 12 tiles of the rig")
			for t in nest.tiles:
				eq(a.tiles[t], C.NEST, "nest tile")
		eq(a.tiles[a.entrance], C.OPEN, "entrance is open")


func test_generation_same_seed_same_rock() -> void:
	var def := Content.asteroids[0]
	var a := Gen.generate(42, def)
	var b := Gen.generate(42, def)
	ok(a.tiles == b.tiles, "same seed, same tiles")
	ok(a.tiles != Gen.generate(43, def).tiles, "another seed differs")


func test_digging_follows_the_plan_and_adds_tremor() -> void:
	var w := World.new(11)
	var plan := shaft(w, 6)
	w.apply({"k": "plan", "tiles": plan})
	run(w, 20 * TPS)
	for t in plan:
		eq(w.tiles[t], C.OPEN, "plan tile is open")
	eq(w.stat_dug, 6, "tiles dug")
	ok(w.tremor >= 600, "at least one tremor per tile")
	eq(w.plan.size(), 0, "plan is finished")


func test_digging_never_reaches_a_tile_off_the_network() -> void:
	var w := World.new(11)
	var far := w.entrance + 10 * W
	w.apply({"k": "plan", "tiles": [far]})
	run(w, 10 * TPS)
	ok(w.tiles[far] != C.OPEN, "far tile untouched")
	eq(w.stat_dug, 0, "nothing dug")


func test_tapping_a_planned_tile_cancels_the_rest_of_the_stroke() -> void:
	var w := World.new(11)
	var plan := shaft(w, 8)
	w.apply({"k": "plan", "tiles": plan})
	w.apply({"k": "cancel", "tile": plan[3]})
	eq(w.plan, plan.slice(0, 3), "first three tiles stay")
	run(w, 20 * TPS)
	eq(w.stat_dug, 3, "three dug")


func test_ore_counts_only_once_it_is_in_the_hold() -> void:
	# Find a seed with ore on the shaft line, dig it, and watch it come home.
	for seed_value in range(1, 200):
		var w := World.new(seed_value)
		var plan := shaft(w, 8)
		var has_ore := false
		for t in plan:
			if C.ore_of_tile(w.tiles[t]) != 0:
				has_ore = true
		if not has_ore:
			continue
		w.apply({"k": "plan", "tiles": plan})
		var saw_loose := false
		for i in 60 * TPS:
			w.tick_once()
			if w.loose_count > 0:
				saw_loose = true
				var carrying := false
				for b in w.bots:
					if not b.cargo.is_empty():
						carrying = true
				if not carrying:
					ok(w.stat_ore_dropped > w.hold_value(), "loose ore is not in the hold")
		ok(saw_loose, "ore dropped in the tunnel")
		ok(w.hold_value() > 0, "the hauler banked the ore")
		eq(w.loose_count, 0, "nothing left lying")
		return
	ok(false, "no seed with ore under the rig")


func test_tremor_wakes_a_nest_which_digs_to_the_tunnels() -> void:
	var w := World.new(5)
	w.tremor = w.thresholds()[0] * 100
	w.tick_once()
	var woken: Array[World.Nest] = []
	for n in w.nests:
		if n.state != World.DORMANT:
			woken.append(n)
	eq(woken.size(), 1, "one nest woke")
	ok(not woken[0].core, "the core sleeps until the others have woken")
	eq(woken[0].state, World.STIRRING, "it is stirring")
	run(w, 60 * TPS)
	ok(w.rig_all[woken[0].center] < C.INF, "the brood reached the network")
	ok(w.stat_kills > 0 or not w.enemies.is_empty() or w.hull < w.hull_max, "sleepers came out")


func test_digging_beside_a_nest_wakes_it_at_once_and_stronger() -> void:
	var calm := World.new(5)
	calm.tremor = calm.thresholds()[0] * 100
	calm.tick_once()
	var calm_size := 0
	for n in calm.nests:
		if n.state != World.DORMANT:
			calm_size = n.queue.size()

	# Carve a tunnel to the tile beside the chamber by hand, then dig that tile.
	var w := World.new(5)
	var beside := C.nb(w.nests[0].tiles[1], 0)
	var t := w.entrance
	var path: Array[int] = []
	while t / W < beside / W:
		t += W
		path.append(t)
	while t % W != beside % W:
		t += signi(beside % W - t % W)
		path.append(t)
	for i in path.size() - 1:
		if w.tiles[path[i]] != C.NEST:
			w.tiles[path[i]] = C.OPEN
	w.dirty_tiles = true
	w.apply({"k": "plan", "tiles": [beside]})
	run(w, 20 * TPS)
	ok(w.nests[0].state != World.DORMANT, "the nest woke")
	ok(w.nests[0].breached, "it was breached")
	ok(calm_size > 0, "a tremor wake has a wave too")


func test_a_blast_door_blocks_sleepers_but_not_the_route_through_it() -> void:
	var w := World.new(11)
	var plan := shaft(w, 8)
	w.apply({"k": "plan", "tiles": plan})
	run(w, 20 * TPS)
	var deep := plan[7]
	ok(w.rig_dist[deep] < C.INF, "route before the door")
	w.apply({"k": "place", "tile": plan[2], "dev": "door"})
	run(w, 3 * TPS)
	eq(w.rig_dist[deep], C.INF, "no door-free route")
	ok(w.rig_all[deep] < C.INF, "but a route exists through the door")
	eq(w.power_used(), 1, "door power")


func test_a_sentry_fires_only_along_straight_tunnels() -> void:
	var w := World.new(11)
	var plan := shaft(w, 8)
	var all := plan.duplicate()
	all.append_array([plan[7] + 1, plan[7] + 2, plan[7] + 3])
	w.apply({"k": "plan", "tiles": all})
	run(w, 30 * TPS)
	w.apply({"k": "place", "tile": plan[1], "dev": "sentry"})
	run(w, 3 * TPS)
	var sentry := w.devices[0]
	eq(sentry.lanes[2], 6, "sees straight down the shaft")
	eq(sentry.lanes[1], 0, "nothing east")
	eq(sentry.lanes[3], 0, "nothing west")


func test_devices_draw_power_and_removing_one_refunds_it() -> void:
	var w := World.new(11)
	var plan := shaft(w, 10)
	w.apply({"k": "plan", "tiles": plan})
	run(w, 25 * TPS)
	var devs := ["sentry", "sentry", "coil"]
	for i in devs.size():
		w.apply({"k": "place", "tile": plan[i * 2], "dev": devs[i]})
	eq(w.power_used(), 6, "power in use")
	eq(w.place_error(plan[7], "door"), "Not enough power", "no power left")
	w.apply({"k": "remove", "tile": plan[0]})
	eq(w.power_used(), 4, "power after removing")
	eq(w.place_error(plan[7], "door"), "", "room for a door")


func test_a_seismic_charge_collapses_tunnel_and_burns_its_power() -> void:
	var w := World.new(11)
	var plan := shaft(w, 8)
	w.apply({"k": "plan", "tiles": plan})
	run(w, 20 * TPS)
	var before := w.power_total()
	w.apply({"k": "place", "tile": plan[5], "dev": "charge"})
	run(w, 4 * TPS)
	eq(w.tiles[plan[5]], C.ROCK, "charge tile")
	eq(w.tiles[plan[4]], C.ROCK, "tile above")
	eq(w.tiles[plan[6]], C.ROCK, "tile below")
	eq(w.tiles[plan[2]], C.OPEN, "tunnel further up stays")
	eq(w.power_total(), before - 1, "power burned")
	eq(w.devices.size(), 0, "charge is spent")


func test_on_ice_an_unused_tunnel_freezes_shut_and_digs_again_fast() -> void:
	var w := World.new(11, "ice")
	var plan := shaft(w, 8)
	w.apply({"k": "plan", "tiles": plan})
	run(w, 15 * TPS)
	eq(w.tiles[plan[7]], C.OPEN, "dug, and quickly")
	w.apply({"k": "place", "tile": plan[3], "dev": "door"})
	w.apply({"k": "recall"})
	# Keep the haulers home, so nothing walks the shaft.
	for b in w.bots:
		if not b.drill:
			b.alive = false
			b.respawn = 99999
	run(w, 100 * TPS)
	var frozen := 0
	for t in plan:
		if w.tiles[t] == C.FROST:
			frozen += 1
	ok(frozen > 0, "unused tunnel froze (%d tiles)" % frozen)
	eq(w.tiles[w.entrance], C.OPEN, "the rig's entrance never freezes")
	eq(w.tiles[plan[3]], C.OPEN, "nor a tile with a device on it")
	ok(C.is_solid_diggable(C.FROST), "frozen tunnel can be dug again")
	eq(C.DIG_TICKS[C.FROST], C.DIG_TICKS[C.REGOLITH], "as fast as loose regolith")

	var iron := World.new(11)
	iron.apply({"k": "plan", "tiles": shaft(iron, 8)})
	run(iron, 150 * TPS)
	for t in shaft(iron, 8):
		ok(iron.tiles[t] != C.FROST, "iron never freezes")


func test_a_flame_vent_burns_everything_in_its_short_lane() -> void:
	var w := World.new(11)
	var plan := shaft(w, 12)
	w.apply({"k": "plan", "tiles": plan})
	run(w, 30 * TPS)
	w.apply({"k": "place", "tile": plan[1], "dev": "flame"})
	run(w, 4 * TPS)
	eq(w.devices[0].lanes[2], 4, "sees four tiles down the shaft")
	var swarm := Content.enemy("swarmling")
	for k in [3, 4, 5]:
		w._spawn(swarm, plan[k], -1)
	w._spawn(swarm, plan[1], -1)  # One on the vent itself burns too.
	w._spawn(Content.enemy("crawler"), plan[10], -1)
	w.tick_once()
	eq(w.enemies.size(), 1, "the three in the lane burned")
	eq(w.enemies[0].def.id, "crawler", "the one beyond it is left")
	eq(w.enemies[0].hp, w.enemies[0].def.health, "and unhurt")


func test_sleepers_speed_up_on_a_long_straight() -> void:
	var w := World.new(11)
	var plan := shaft(w, 16)
	w.apply({"k": "plan", "tiles": plan})
	run(w, 40 * TPS)
	w._spawn(Content.enemy("crawler"), plan[15], -1)
	var e := w.enemies[0]
	run(w, 3 * TPS)
	ok(e.run >= World.STRAIGHT_RUN, "no turns yet, so it is on the fast road")
	run(w, 2 * TPS)
	# At its base 1.2 tiles a second, 5 seconds is 6 tiles.
	ok(15 - plan.find(e.tile) >= 7, "faster than walking pace: %d tiles" % (15 - plan.find(e.tile)))


func test_a_coil_gets_past_a_shellbacks_front_armor() -> void:
	var w := World.new(11)
	var plan := shaft(w, 10)
	w.apply({"k": "plan", "tiles": plan})
	run(w, 25 * TPS)
	w.apply({"k": "place", "tile": plan[4], "dev": "coil"})
	run(w, 3 * TPS)
	w._spawn(Content.enemy("shellback"), plan[5], -1)
	var e := w.enemies[0]
	var hp := e.hp
	w.tick_once()
	eq(hp - e.hp, Content.device("coil").damage, "full damage from a coil")


func test_a_decoy_pulls_sleepers_off_their_route_then_burns_out() -> void:
	var w := World.new(11)
	var plan := shaft(w, 14)
	w.apply({"k": "plan", "tiles": plan})
	run(w, 35 * TPS)
	w.apply({"k": "place", "tile": plan[13], "dev": "decoy"})
	run(w, 2 * TPS)
	var free := w.power_total() - w.power_used()
	w._spawn(Content.enemy("crawler"), plan[7], -1)
	var start := w.rig_dist[plan[7]]
	run(w, 1)
	ok(w.devices[0].live > 0, "lit by a sleeper in reach")
	run(w, 2 * TPS)
	ok(w.enemies[0].tile != plan[7] and w.rig_dist[w.enemies[0].tile] > start, "walked away from the rig, toward the decoy")
	run(w, 11 * TPS)
	eq(w.devices.size(), 0, "burnt out or chewed up")
	eq(w.power_total() - w.power_used(), free + 1, "its power comes back")


func test_a_repair_station_mends_devices_in_reach_only() -> void:
	var w := World.new(11)
	var plan := shaft(w, 12)
	w.apply({"k": "plan", "tiles": plan})
	run(w, 30 * TPS)
	w.apply({"k": "place", "tile": plan[2], "dev": "repair"})
	w.apply({"k": "place", "tile": plan[4], "dev": "door"})
	w.apply({"k": "place", "tile": plan[10], "dev": "door"})
	run(w, 3 * TPS)
	var near := w.devices[w.device_at[plan[4]]]
	var far := w.devices[w.device_at[plan[10]]]
	near.hp = 50
	far.hp = 50
	run(w, 3 * TPS)
	ok(near.hp >= 50 + 8, "the door in reach was mended")
	eq(far.hp, 50, "the door out of reach was not")


func test_lift_off_banks_the_whole_hold_and_ejecting_keeps_a_quarter() -> void:
	var w := World.new(11)
	w.hold_centi = 4000
	w.apply({"k": "liftoff"})
	run(w, 16 * TPS)
	eq(w.result, "lifted", "result")
	eq(w.banked, 40, "banked")

	var e := World.new(11)
	e.hold_centi = 4000
	e.hull = 0
	e.tick_once()
	eq(e.result, "ejected", "result")
	eq(e.banked, 10, "banked")


func test_the_run_ends_when_the_window_closes() -> void:
	var w := World.new(11)
	run(w, 601 * TPS)
	eq(w.phase, "over", "phase")
	eq(w.result, "stranded", "result")
	eq(w.tick, 600 * TPS, "length")


func test_the_same_seed_and_inputs_give_the_same_run() -> void:
	for policy in Bots.POLICIES:
		var a := Bots.play_bot(77, policy)
		var b := Bots.play_bot(77, policy)
		eq(a.tick, b.tick, "tick " + policy)
		eq(a.state_hash(), b.state_hash(), "hash " + policy)
		eq(a.banked, b.banked, "banked " + policy)


func test_a_run_can_be_rebuilt_from_its_seed_and_input_log() -> void:
	var a := Bots.play_bot(123, "comb")
	ok(a.history.size() > 5, "the log has entries")
	var b: World = World.replay(a.config(), a.history)
	eq(b.tick, a.tick, "tick")
	eq(b.state_hash(), a.state_hash(), "hash")
	eq(b.result, a.result, "result")
	eq(b.banked, a.banked, "banked")


func test_replaying_a_saved_run_restores_the_exact_state() -> void:
	var a := Bots.play_bot(9, "spiral", 40, 150 * TPS)
	eq(a.phase, "play", "still playing")
	# Through JSON, as the save file does: every number comes back a float.
	var saved: Dictionary = JSON.parse_string(JSON.stringify({"cfg": a.config(), "log": a.history, "tick": a.tick}))
	var b: World = World.replay(saved.cfg, saved.log, int(saved.tick))
	eq(b.tick, a.tick, "tick")
	eq(b.state_hash(), a.state_hash(), "hash")
	# Both continue identically.
	for i in 300:
		a.tick_once()
		b.tick_once()
	eq(b.state_hash(), a.state_hash(), "hash after playing on")


func test_an_upgrade_pick_changes_the_run_and_is_logged() -> void:
	var w := World.new(5)
	w.pending_offers = 1
	w.tick_once()
	eq(w.phase, "pick", "a pick is open")
	eq(w.offer.size(), 3, "three choices")
	var tick_before := w.tick
	w.tick_once()
	eq(w.tick, tick_before, "time stops while a pick is open")
	var id := w.offer[1]
	w.apply({"k": "pick", "i": 1})
	eq(w.phase, "play", "play resumes")
	eq(w.owned, [id] as Array[String], "the upgrade is owned")
	eq(w.history[w.history.size() - 1].c.k, "pick", "the pick is in the log")


func test_the_upgrade_pick_waits_until_every_sleeper_is_dead() -> void:
	var w := World.new(11)
	var plan := shaft(w, 8)
	w.apply({"k": "plan", "tiles": plan})
	run(w, 20 * TPS)
	w._spawn(Content.enemy("shellback"), plan[7], -1)
	w._clear_nest(w.nests[0])
	w.tick_once()
	eq(w.phase, "play", "no pick while a sleeper is still in the tunnels")
	eq(w.pending_offers, 1, "but the pick is owed")
	w.enemies[0].hp = 0
	w.tick_once()
	w.tick_once()
	eq(w.phase, "pick", "the pick opens once the tunnels are quiet")


func test_every_upgrade_names_a_real_mod() -> void:
	var mods := World.Mods.new()
	for u in Content.upgrades:
		for k: String in u.add.keys() + u.put.keys():
			ok(mods.get(k) != null, "%s changes unknown mod %s" % [u.id, k])
		ok(u.needs == "" or Content.upgrade(u.needs) != null, "%s needs a real upgrade" % u.id)


## The recorded runs were made by the first (TypeScript) version of the
## simulation. A change to these numbers means the rules changed: if that was
## meant, record them again with tools/hashes.gd.
func test_recorded_runs_replay_for_the_gate_1_tool() -> void:
	var dir := "user://test_runs"
	for name in RunLog.list(dir):
		DirAccess.remove_absolute(dir.path_join(name))
	var worlds: Array = []
	for policy: String in ["comb", "loop"]:
		var w := Bots.play_bot(4, policy)
		worlds.append(w)
		var rec := RunLog.finished(w)
		rec.ended = "2026-01-01T00:00:0%d" % worlds.size()
		ok(RunLog.save(JSON.parse_string(JSON.stringify(rec)), dir) != "", "run saved")
	var names := RunLog.list(dir)
	eq(names.size(), 2, "both runs listed")
	for k in names.size():
		var w: World = worlds[k]
		var a := Gate1.analyse(RunLog.load_run(dir.path_join(names[k])))
		eq(a.verified, "yes", "replay matches the recording")
		eq(a.dug_before + a.dug_after, w.stat_dug, "every drilled tile is counted once")
		ok(a.first_wake > 0, "the first wake is found")
		ok(a.enough and a.shift >= 0.0, "a shift is measured")
		var img: Image = Gate1.picture(a)
		eq(img.get_width(), C.W * Gate1.PX, "picture size")
	# An unfinished run replays only as far as it went.
	var w2 := Bots.play_bot(4, "shaft", 40, 3000)
	var part := RunLog.abandoned({"cfg": w2.config(), "log": w2.history, "tick": w2.tick})
	var b := Gate1.analyse(JSON.parse_string(JSON.stringify(part)))
	eq(b.ticks, 3000, "abandoned run stops where it was left")
	eq(b.dug_before + b.dug_after, w2.stat_dug, "abandoned run counts its digging")
	for name in RunLog.list(dir):
		DirAccess.remove_absolute(dir.path_join(name))


func test_the_save_is_signed_and_edits_are_caught() -> void:
	var root := "user://test_storage"
	DirAccess.make_dir_recursive_absolute(root)
	Storage._root = root
	for name in DirAccess.get_files_at(root):
		DirAccess.remove_absolute(root.path_join(name))
	eq(Storage.read_save(), {}, "no save yet")
	var data := {"meta": {"bank": 120, "runs": 3, "best": 80}, "settings": {"sound": false}, "run": null}
	ok(Storage.write_save(data), "save written")
	ok(not FileAccess.file_exists(Storage.save_path() + ".tmp"), "no temporary file left behind")
	var back := Storage.read_save()
	eq(int(back.meta.bank), 120, "save reads back")
	# Raise the banked ore by hand.
	var text := FileAccess.get_file_as_string(Storage.save_path())
	var edited := FileAccess.open(Storage.save_path(), FileAccess.WRITE)
	edited.store_string(text.replace("120", "99999"))
	edited.close()
	eq(Storage.read_save(), {"rejected": true}, "an edited save is rejected")
	ok(not FileAccess.file_exists(Storage.save_path()), "and moved aside")
	ok(FileAccess.file_exists(Storage.save_path() + ".rejected"), "kept as .rejected")
	# A plain JSON save with no signature is rejected too.
	var plain := FileAccess.open(Storage.save_path(), FileAccess.WRITE)
	plain.store_string(JSON.stringify(data))
	plain.close()
	eq(Storage.read_save(), {"rejected": true}, "an unsigned save is rejected")
	for name in DirAccess.get_files_at(root):
		DirAccess.remove_absolute(root.path_join(name))
	Storage._root = ""


func test_a_loadout_limits_devices_and_adds_the_workshop_bonuses() -> void:
	var plain := World.new(5)
	var lo := {"devices": ["sentry", "door", "charge"], "hull": 14, "power": 1, "amber": 2}
	var w := World.new(5, "iron", "prospector", lo)
	eq(w.hull_max, (plain.hull_max * 114) / 100, "hull +14%")
	eq(w.hull, w.hull_max, "starts at full hull")
	eq(w.power_total(), plain.power_total() + 1, "one more power")
	eq(w.amber, 2, "starting amber")
	var plan := shaft(w, 8)
	w.apply({"k": "plan", "tiles": plan})
	run(w, 25 * TPS)
	eq(w.place_error(plan[4], "coil"), "Not unlocked", "a locked device cannot be placed")
	eq(w.place_error(plan[4], "sentry"), "", "an owned one can")
	w.apply({"k": "place", "tile": plan[4], "dev": "coil"})
	eq(w.devices.size(), 0, "a logged place of a locked device does nothing")
	ok(plain.can_use("flame") and plain.allowed.is_empty(), "no loadout means every device")
	# The loadout travels with the run and its replay.
	eq(w.config().loadout, lo, "config carries the loadout")
	ok(not plain.config().has("loadout"), "and only when there is one")
	var cfg: Dictionary = JSON.parse_string(JSON.stringify(w.config()))
	var log: Array = JSON.parse_string(JSON.stringify(w.history))
	var again: World = World.replay(cfg, log, w.tick)
	eq(again.state_hash(), w.state_hash(), "a run with a loadout replays to the same state")
	# Upgrades about locked devices are never offered. Rolling uses the run's dice, so last.
	for i in 40:
		for id in w._roll_offer():
			ok(id != "wide_arc" and id != "sticky_foam", "no coil or foam upgrade offered (%s)" % id)


func test_the_daily_rock_is_the_same_all_day_and_turns_over_daily() -> void:
	var a := Progress.daily_for("2026-12-21")
	eq(a, Progress.daily_for("2026-12-21"), "the same date gives the same daily")
	var types := {}
	var rigs := {}
	var seeds := {}
	var day := "2026-12-21"
	for i in 20:
		var d := Progress.daily_for(day)
		types[d.asteroid] = true
		rigs[d.rig] = true
		seeds[d.seed] = true
		ok(d.mods.size() == 1 and int(d.hazard) == Progress.DAILY_HAZARD, "one modifier at the daily hazard")
		var w := World.new(int(d.seed), String(d.asteroid), String(d.rig), Progress.daily_loadout(), {"hazard": d.hazard, "mods": d.mods})
		ok(w.modifiers == d.mods and w.rig_id == d.rig and w.can_use("coil"), "a world builds from it, with every device")
		day = Time.get_date_string_from_unix_time((Progress.day_number(day) + 1) * 86400)
	eq(types.size(), Progress.DAILY_TYPES.size(), "twenty days visit every rock")
	eq(rigs.size(), Content.rigs.size(), "and every rig")
	eq(seeds.size(), 20, "and no seed repeats")
	eq(Progress.day_before("2027-01-01"), "2026-12-31", "the day before New Year")


func test_the_full_game_is_off_until_bought_and_survives_a_save() -> void:
	var m := Progress.fresh()
	ok(not Progress.full_game(m), "a new player does not own the full game")
	eq(Progress.level_lock(m, 3), "Clear a core at hazard 2", "hazard 3 waits on hazard 2 first")
	m.hazard = 3
	eq(Progress.level_lock(m, 3), "Full game", "then on the full game")
	m.full = true
	eq(Progress.level_lock(m, 3), "", "which opens it")
	var back := Progress.read(JSON.parse_string(JSON.stringify(m)))
	ok(Progress.full_game(back), "and ownership survives a save")
	ok(not Progress.full_game(Progress.read({"runs": 3})), "an old save without it does not own it")


func test_the_daily_takes_one_try_and_counts_a_streak() -> void:
	var m := Progress.fresh()
	ok(Progress.daily_open(m, "2026-12-20"), "a new player has the daily open")
	Progress.daily_begin(m, "2026-12-20")
	ok(not Progress.daily_open(m, "2026-12-20"), "starting it takes the day's try")
	eq(int(m.daily.streak), 1, "a first day is a streak of one")
	Progress.daily_end(m, "2026-12-20", 120, "lifted")
	eq([int(m.daily.banked), String(m.daily.result)], [120, "lifted"], "the try's end is recorded")
	Progress.daily_begin(m, "2026-12-20")
	eq(int(m.daily.banked), 120, "starting again the same day changes nothing")
	Progress.daily_begin(m, "2026-12-21")
	eq(int(m.daily.streak), 2, "the next day grows the streak")
	eq(Progress.daily_streak(m, "2026-12-22"), 2, "and it still stands the day after")
	eq(Progress.daily_streak(m, "2026-12-23"), 0, "but not once a day is missed")
	Progress.daily_begin(m, "2026-12-23")
	eq([int(m.daily.streak), int(m.daily.best_streak)], [1, 2], "a missed day starts again at one; the best is kept")
	var back := Progress.read(JSON.parse_string(JSON.stringify(m)))
	eq(back.daily, m.daily, "the daily survives a save")
	var bad := Progress.read({"daily": {"day": "yesterday", "streak": 99}})
	eq(bad.daily, Progress.fresh_daily(), "a daily with a broken date is dropped")


func test_banked_ore_buys_unlocks_and_workshop_tiers() -> void:
	var m := Progress.fresh()
	eq(m.devices, ["sentry", "door", "charge"], "starts with the three devices")
	eq(m.asteroids, ["iron"], "and the Iron asteroid")
	var news := Progress.bank_run(m, 90, "ejected")
	eq([int(m.ore), int(m.bank), int(m.runs), int(m.best)], [90, 90, 1, 90], "a run banks its ore")
	ok(news.is_empty() and not m.asteroids.has("ice"), "an ejection does not open Ice")
	news = Progress.bank_run(m, 70, "lifted")
	ok(news == ["ice"] and m.asteroids.has("ice"), "the first lift-off opens Ice")
	eq(Progress.bank_run(m, 0, "lifted"), [], "only once")
	eq(int(m.ore), 160, "ore adds up")
	ok(not Progress.buy(m, "device/foam"), "foam costs more than 160")
	ok(Progress.buy(m, "device/coil"), "the coil is affordable")
	eq(int(m.ore), 160 - Progress.device_price("coil"), "and costs its price")
	ok(not Progress.buy(m, "device/coil"), "it cannot be bought twice")
	ok(not Progress.buy(m, "device/sentry") and not Progress.buy(m, "device/nothing"), "starting and unknown devices are not for sale")
	m.ore = 100000
	for i in 5:
		Progress.buy(m, "workshop/hull")
	eq(Progress.level(m, "hull"), 3, "hull stops at its last tier")
	ok(Progress.buy(m, "workshop/power") and not Progress.buy(m, "workshop/power"), "one power tier")
	var lo := Progress.loadout(m)
	eq(int(lo.hull), 20, "hull bonus tops out at 20%")
	eq(int(lo.power), 1, "power bonus")
	ok(not lo.has("amber"), "no amber bonus not bought")
	ok(lo.devices.has("coil"), "bought devices are in the loadout")
	var w := World.new(3, "iron", "prospector", lo)
	ok(w.hull_max * 100 <= World.new(3).hull_max * 120 and w.power_total() * 100 <= World.new(3).power_total() * 120,
		"the workshop adds at most 20% to hull and power")

	# An older save: totals only. Banked ore becomes spendable, flyers keep Ice.
	var old := Progress.read({"bank": 412, "runs": 9, "best": 88})
	eq([int(old.ore), int(old.bank), int(old.runs)], [412, 412, 9], "old bank becomes ore to spend")
	ok(old.asteroids.has("ice"), "a player who has flown keeps Ice")
	eq(old.devices, ["sentry", "door", "charge"], "and starts with the three devices")
	var odd := Progress.read({"ore": -5, "devices": ["coil", "coil", 7, "laser"], "workshop": {"hull": 99}, "asteroids": ["iron"]})
	eq(int(odd.ore), 0, "negative ore is clamped")
	eq(odd.devices, ["sentry", "door", "charge", "coil"], "devices are deduplicated and checked")
	eq(Progress.level(odd, "hull"), 3, "tiers are clamped")
	ok(not odd.asteroids.has("ice"), "a save that lists asteroids is taken as it is")
	# Hazard levels open one at a time, by clearing a core at the level below.
	var h := Progress.fresh()
	eq([int(h.hazard), int(h.level)], [1, 1], "hazard 1 to start")
	eq(Progress.level_lock(h, 2), "Clear a core, or 3 nests and lift off, at hazard 1", "level 2 says what opens it")
	eq(Progress.bank_run(h, 50, "lifted", 1, false), ["ice"], "no core, no new level")
	eq(Progress.bank_run(h, 50, "ejected", 1, true), ["hazard"], "a cleared core opens the next level, lift-off or not")
	eq(int(h.hazard), 2, "hazard 2 open")
	eq(Progress.level_lock(h, 2), "", "and pickable")
	ok(Progress.bank_run(h, 50, "lifted", 1, true).is_empty() and int(h.hazard) == 2, "a core at a lower level opens nothing more")
	# Hazard 2 also opens for three nests and a lift-off; the others do not.
	var by_nests := Progress.fresh()
	eq(Progress.bank_run(by_nests, 50, "ejected", 1, false, {"waves": 4}), [], "nests without the lift-off open nothing")
	eq(Progress.bank_run(by_nests, 50, "lifted", 1, false, {"waves": 2}), ["ice"], "nor do two nests")
	eq(Progress.bank_run(by_nests, 50, "lifted", 1, false, {"waves": 3}), ["hazard", "feat/bastion"], "three nests and a lift-off open hazard 2")
	eq(Progress.bank_run(by_nests, 50, "lifted", 1, false, {"waves": 5}), [], "and nothing more at hazard 1")
	eq(Progress.bank_run(by_nests, 50, "lifted", 2, false, {"waves": 5}), [], "hazard 3 still asks for a core")
	eq(Progress.level_lock(by_nests, 3), "Clear a core at hazard 2", "and says so")
	eq(Progress.bank_run(by_nests, 50, "lifted", 2, true, {"waves": 5}), ["hazard"], "which opens it")
	# What the ore is building toward: the cheapest thing still out of reach.
	var saver := Progress.fresh()
	eq(Progress.next_unlock(saver), "device/coil", "the coil is the first thing to save for")
	saver.ore = 160
	eq(Progress.next_unlock(saver), "workshop/amber", "then the next price up")
	eq(Progress.shop_name("workshop/amber"), "Amber stash", "named as the workshop names it")
	saver.ore = 99999
	eq(Progress.next_unlock(saver), "", "nothing once all is in reach")
	for key in Progress.shop_keys():
		ok(Progress.shop_name(key) != "", "%s has a name" % key)
	for c: Dictionary in Contracts.all():
		ok(Contracts.short(c) != "" and not Contracts.short(c).contains("{") and Contracts.short(c).length() <= 16, "%s has a short label" % c.id)
	h.hazard = 5
	ok(Progress.bank_run(h, 50, "lifted", 5, true).is_empty() and int(h.hazard) == 5, "5 is the top")
	eq(int(Progress.read({"hazard": 9, "level": 7}).hazard), 5, "saved levels are clamped")
	eq(int(Progress.read({"hazard": 2, "level": 4}).level), 2, "the picked level is never above the open one")
	var roundtrip := Progress.read(JSON.parse_string(JSON.stringify(m)))
	eq(roundtrip, Progress.read(m), "meta survives the save file")


func test_the_guided_rock_sends_smaller_broods_and_saves_as_such() -> void:
	var plain := World.new(5, "iron")
	var gentle := World.new(5, "iron", "prospector", {}, {"gentle": true})
	eq(gentle.tiles, plain.tiles, "it is the same rock")
	ok(not plain.config().has("terms"), "a plain run saves no terms")
	var again := World.replay(JSON.parse_string(JSON.stringify(gentle.config())), [], 0)
	ok(again.gentle and again.wave_pct == gentle.wave_pct, "a gentle one saves that it is")
	var sent := [0, 0]
	for s in 20:
		for k in 2:
			var w := World.new(s, "iron", "prospector", {}, {"gentle": true} if k == 1 else {})
			sent[k] += w._compose_wave(w.nests[0]).size()
	ok(sent[1] * 10 < sent[0] * 8, "broods are clearly smaller (%d sleepers against %d)" % [sent[1], sent[0]])


## The nest wakes on one tick and picks its way out on a later one, and a phone
## draws frames in between: the prompts must not run ahead of the stop.
func test_the_guided_stop_comes_however_often_frames_are_drawn() -> void:
	for frames in [0, 1, 4]:
		var w := World.new(5, "iron", "prospector", {}, {"gentle": true})
		var voice := Voice.new()
		voice.reset(true, w)
		w.apply({"k": "plan", "tiles": shaft(w, 12)})
		run(w, 20 * TPS)
		w.hold_centi = 500
		w.apply({"k": "place", "tile": w.entrance + 3 * W, "dev": "sentry"})
		for i in 5:
			voice.update(w, 0.016)
		eq(voice.step, 3, "the lesson has reached the tremor marks")
		w.tremor = w.thresholds()[0] * 100
		var stopped := false
		for i in 60:
			w.tick_once()
			if voice.stop_for_wake(w):
				stopped = true
				break
			for f: int in frames:
				voice.update(w, 0.016)
		ok(stopped and not w.breaches.is_empty(), "time stops with the route known, at %d frames a tick" % frames)
		voice.update(w, 0.016, true)
		eq(voice.prompt, Voice.STEPS[Voice.WAKE], "asking for a sentry")
		var again := Voice.new()
		again.reset(true, w)
		ok(not again.stop_for_wake(w), "a run resumed after the wake does not stop twice")


func test_the_lessons_last_until_the_first_lift_off() -> void:
	var m := Progress.fresh()
	ok(Progress.learning(m), "a new player is learning")
	Progress.bank_run(m, 3, "ejected")
	ok(Progress.learning(m), "and still is after an ejection")
	Progress.bank_run(m, 30, "lifted")
	ok(not Progress.learning(m), "but not after a lift-off")


func test_hazard_levels_set_the_terms_of_a_run() -> void:
	var h1 := World.new(9)
	var h3 := World.new(9, "iron", "prospector", {}, {"hazard": 3})
	var h5 := World.new(9, "iron", "prospector", {}, {"hazard": 5})
	eq(h1.window_left, 600 * TPS, "hazard 1: ten minutes")
	eq(h3.window_left, 540 * TPS, "hazard 3: nine minutes")
	eq([h1.ore_pct, h3.ore_pct, h5.ore_pct], [100, 120, 140], "ore bonus by level")
	eq([h1.mods.eject_keep_pct, h5.mods.eject_keep_pct], [25, 10], "hazard 5 ejects with 10%")
	eq(h1.tiles, h5.tiles, "the level alone does not change the rock")
	# Hazard 2: bigger waves, and depth-2 sleepers in the first nest.
	var cost := [0, 0]
	var deep := [0, 0]
	for seed_value in range(1, 41):
		for i in 2:
			var w := World.new(seed_value, "iron", "prospector", {}, {"hazard": i + 1})
			var first := w.next_to_wake()
			if first.depth != 1:
				continue
			for id in w._compose_wave(first):
				var def := Content.enemy(id)
				cost[i] += (def.cost * 100) / def.group  # A group of swarmlings is one pick.
				if def.first_depth >= 2:
					deep[i] += 1
	eq(deep[0], 0, "hazard 1: a depth-1 first nest holds only depth-1 sleepers")
	ok(deep[1] > 0, "hazard 2: depth-2 sleepers in the first nest (%d)" % deep[1])
	ok(cost[1] * 100 >= cost[0] * 115, "hazard 2 waves are bigger (%d vs %d)" % [cost[1], cost[0]])
	# Hazard 5: the last ordinary nest wakes the core with it.
	for level in [4, 5]:
		var w := World.new(9, "iron", "prospector", {}, {"hazard": level})
		var core: World.Nest = null
		for n in w.nests:
			if n.core:
				core = n
		for n in w.nests:
			if not n.core:
				w._wake(n, false)
		eq(core.state != World.DORMANT, level == 5, "hazard %d: core wakes with the last nest" % level)
	# Hazard 5: a tougher boss.
	h5._spawn(Content.enemy("matriarch"), h5.entrance + 3 * W, -1)
	h1._spawn(Content.enemy("matriarch"), h1.entrance + 3 * W, -1)
	eq(h5.enemies[0].hp, (h1.enemies[0].hp * 150) / 100, "hazard 5 boss has 50% more health")
	eq(h5.enemies[0].hp_max, h5.enemies[0].hp, "and a matching health bar")


func test_modifiers_change_the_rock_and_the_rules() -> void:
	for mods: Array in [["dense"], ["gassy"], ["light"], ["dense", "gassy", "light"]]:
		for id in ["iron", "ice"]:
			_check_generation(Content.rock(id, mods))
	ok(Content.rock("iron", []) == Content.asteroid("iron") and Content.rock("iron", ["dark"]) == Content.asteroid("iron"),
		"rules-only modifiers leave the shared rock alone")
	var hard := [0, 0]
	var gas := [0, 0]
	var ore := [0, 0]
	for seed_value in range(1, 41):
		for i in 2:
			var a := Gen.generate(seed_value, Content.rock("iron", ["gassy"] if i == 1 else []))
			var b := Gen.generate(seed_value, Content.rock("iron", ["dense"]))
			for t in a.tiles:
				if i == 1 and t == C.GAS:
					gas[1] += 1
				if i == 0 and t == C.GAS:
					gas[0] += 1
				if i == 0 and t == C.HARD:
					hard[0] += 1
			if i == 0:
				ore[0] += a.ore_value
				ore[1] += b.ore_value
				for t in b.tiles:
					if t == C.HARD:
						hard[1] += 1
	ok(hard[1] * 100 >= hard[0] * 135, "Dense: much more hard rock (%d vs %d)" % [hard[1], hard[0]])
	ok(ore[1] * 100 >= ore[0] * 118, "Dense: more ore (%d vs %d)" % [ore[1], ore[0]])
	ok(gas[1] >= gas[0] * 2, "Gassy: more gas (%d vs %d)" % [gas[1], gas[0]])
	var light := Content.rock("iron", ["light"])
	eq(light.thresholds[0], (Content.asteroid("iron").thresholds[0] * 75) / 100, "Light sleepers: lower thresholds")

	var w := World.new(9, "iron", "prospector", {}, {"hazard": 3, "mods": ["rich", "short", "dark", "brittle"]})
	eq(w.ore_pct, 100 + 20 + 50 + 40, "hazard, Rich veins and Short window bonuses add up")
	eq(w.mods.tremor_pct, 125, "Rich veins: tremor 25% faster")
	eq(w.window_left, 420 * TPS, "Short window wins over the hazard's nine minutes")
	eq(w.mods.scan_radius_pct, 50, "Dark halves the scan")
	var plan := shaft(w, 10)
	w.apply({"k": "plan", "tiles": plan})
	run(w, 25 * TPS)
	w.apply({"k": "place", "tile": plan[5], "dev": "charge"})
	run(w, 4 * TPS)
	var shut := 0
	for t in plan:
		if w.tiles[t] == C.ROCK:
			shut += 1
	eq(shut, 6, "Brittle: a charge collapses twice the tiles")
	var cfg: Dictionary = JSON.parse_string(JSON.stringify(w.config()))
	var log: Array = JSON.parse_string(JSON.stringify(w.history))
	eq(World.replay(cfg, log, w.tick).state_hash(), w.state_hash(), "a run with modifiers replays to the same state")

	var tw := World.new(4, "ice", "prospector", {}, {"mods": ["twin"]})
	var first: World.Nest = null
	for n in tw.nests:
		if not n.core and tw.twin[n.id] >= 0:
			first = n
			break
	tw._wake(first, false)
	ok(tw.nests[tw.twin[first.id]].state != World.DORMANT, "Twin nests: the partner wakes too")
	var woke := 0
	for n in tw.nests:
		if n.state != World.DORMANT:
			woke += 1
	eq(woke, 2, "and only the pair")


func test_contracts_track_the_run_and_pay_out() -> void:
	var w := World.new(11)
	var ids := {}
	for c: Dictionary in Contracts.all():
		ok(not ids.has(c.id), "contract ids are unique (%s)" % c.id)
		ids[c.id] = true
		ok(not c.has("client") and not c.has("line"), "%s has no client or quote" % c.id)
		ok(not Contracts.goal(c).contains("{"), "%s fills in its numbers" % c.id)
		ok([1, 2, 3].has(int(c.get("tier", 0))), "%s has a tier" % c.id)
		for cur: String in ["ore", "amber"]:
			ok(Contracts.payback(c, cur) > Contracts.stake(c, cur) and Contracts.stake(c, cur) > 0, "%s pays back more %s than it stakes" % [c.id, cur])
		ok(["open", "ready"].has(Contracts.status(w, c).state), "%s starts open" % c.id)
	ok(ids.size() >= 25, "about thirty templates (%d)" % ids.size())

	var c_dig := Contracts.find("big_dig")
	var c_guns := Contracts.find("no_sentries")
	var c_blind := Contracts.find("dig_blind")
	var c_iron := Contracts.find("iron_bank")
	var plan := shaft(w, 8)
	w.apply({"k": "plan", "tiles": plan})
	run(w, 25 * TPS)
	eq(Contracts.status(w, c_dig).have, w.stat_dug, "progress counts tiles dug")
	eq(Contracts.status(w, c_blind).state, "open", "no scan yet")
	w.apply({"k": "scan"})
	eq(Contracts.status(w, c_blind).state, "failed", "a scan breaks Dig blind")
	w.apply({"k": "place", "tile": plan[4], "dev": "sentry"})
	eq(Contracts.status(w, c_guns).state, "failed", "a sentry breaks No sentries")
	w.hold_count[1] = 40
	eq(Contracts.status(w, c_iron).state, "ready", "iron in the hold is ready, not done, until lift-off")
	w.apply({"k": "liftoff"})
	run(w, 30 * TPS)
	eq(w.result, "lifted", "lifted off")
	eq(Contracts.status(w, c_iron).state, "done", "and done once lifted")
	eq(Contracts.status(w, c_dig).state, "failed", "unfinished counts fail at the end")

	# Harder tiers stake more and pay more.
	var tiers: Array = Contracts.data().tiers
	for i in range(1, tiers.size()):
		for cur: String in ["ore", "amber"]:
			ok(int(tiers[i][cur]) > int(tiers[i - 1][cur]) and int(tiers[i][cur + "Back"]) > int(tiers[i - 1][cur + "Back"]),
				"tier %d stakes and pays more %s than tier %d" % [i + 1, cur, i])

	var per_tier := [0, 0, 0, 0]
	for c: Dictionary in Contracts.all():
		per_tier[int(c.tier)] += 1
	ok(per_tier[1] >= 4 and per_tier[2] >= 4 and per_tier[3] >= 4, "every tier has jobs to choose from %s" % [per_tier])

	# A hull kept whole by leaving at once is not a job done.
	var idle := World.new(11)
	var c_hull := Contracts.find("hull_proud")
	eq(Contracts.status(idle, c_hull).state, "open", "a full hull alone does not meet the hull contract")
	idle.stat_waves = int(c_hull.m)
	eq(Contracts.status(idle, c_hull).state, "ready", "with its nests cleared it does")

	# Offers: only what the player can stake.
	var m := Progress.fresh()
	m.ore = 0
	eq(Progress.pick_contracts(m, "iron", 0).size(), 0, "with nothing to stake there are no contracts")
	var low := Contracts.stake(Contracts.find("big_dig"), "ore")
	m.ore = low
	for i in 40:
		var picked := Progress.pick_contracts(m, "iron", 0)
		ok(picked.size() >= 1 and picked.size() <= 3, "a little ore buys a few contracts (%d)" % picked.size())
		for o in picked:
			ok(o.cur == "ore" and int(o.stake) <= low, "never a stake the bank cannot cover (%s %d)" % [o.id, int(o.stake)])
			eq(int(Contracts.find(o.id).tier), 1, "only the easy tier fits %d ore" % low)
	m.ore = 5000
	for i in 40:
		var picked := Progress.pick_contracts(m, "iron", 6)
		eq(picked.size(), 3, "a rich player gets three")
		var checks := {}
		var tiers_seen := {}
		var upgrade := false
		for o in picked:
			var c := Contracts.find(o.id)
			checks[c.check] = true
			tiers_seen[int(c.tier)] = true
			upgrade = upgrade or Contracts.pays_upgrade(c)
			ok(Contracts.fits(c, "iron"), "no Ice-only contract on Iron (%s)" % o.id)
			eq(int(o.stake), Contracts.stake(c, o.cur), "the stake is the tier's")
			ok(o.cur != "amber" or int(o.stake) <= 6, "amber stakes fit the amber at hand")
		eq(checks.size(), 3, "three different kinds of job")
		eq(tiers_seen.size(), 3, "one of each tier")
		ok(upgrade, "one of them pays an upgrade while some are locked")

	# Staking: ore leaves the bank, amber is counted for the run.
	m.ore = 100
	var take: Array[Dictionary] = [
		{"id": "big_dig", "cur": "ore", "stake": 25, "back": 50},
		{"id": "core_job", "cur": "amber", "stake": 3, "back": 12},
		{"id": "big_bank", "cur": "ore", "stake": 90, "back": 270},
	]
	eq(Progress.take_contracts(m, take, 4), 3, "the amber stake is taken from the run")
	eq(int(m.ore), 75, "the ore stake leaves the bank")
	eq(take.size(), 2, "and a stake the bank can no longer cover is dropped")

	# Paying out: the stake back and the winnings; an upgrade contract adds one.
	var start: int = m.upgrades.size()
	m.amber_next = 0
	var paid := Progress.pay_contracts(m, [take[0], take[1], {"id": "nonsense", "cur": "ore", "back": 9}])
	eq(paid.size(), 2, "unknown ids are ignored")
	eq(int(m.ore), 125, "ore comes back with its winnings")
	eq(int(paid[0].ore), 50, "and the results say how much")
	ok(paid[1].has("upgrade") and m.upgrades.has(paid[1].upgrade) and m.upgrades.size() == start + 1, "an upgrade joins the pool")
	eq(int(m.amber_next), 12, "amber waits for the next run")
	eq(int(Progress.loadout(m).amber), 12, "and comes with its loadout")
	Progress.pay_contracts(m, [take[1], take[1]])
	ok(int(m.amber_next) <= Progress.AMBER_NEXT_CAP, "waiting amber is capped")

	# The pool limits what a run offers.
	var pool := ["tempered_bit", "quiet_bit", "plating"]
	var pw := World.new(5, "iron", "prospector", {"upgrades": pool})
	for i in 20:
		for id in pw._roll_offer():
			ok(pool.has(id), "only pool upgrades are offered (%s)" % id)
	var fresh := Progress.fresh()
	eq(fresh.upgrades.size(), 13, "13 upgrades to start")
	ok(fresh.upgrades.all(func(id: String) -> bool: return Content.upgrade(id) != null), "all real upgrades")


## A borer set down in the rock, away from the tunnels.
func _borer_at(w: World, dx: int, dy: int) -> int:
	var t := w.entrance + dy * W + dx
	w.tiles[t] = C.OPEN
	w.dirty_tiles = true
	w._spawn(Content.enemy("borer"), t, -1)
	return t


func test_a_borer_digs_its_own_straight_tunnel_to_the_rig() -> void:
	var w := World.new(11)
	var start := _borer_at(w, 6, 18)
	var row := start / W
	var col := w.entrance % W
	run(w, 4 * TPS)
	ok(w.enemies[0].tile != start or w.enemies[0].dig > 0, "it starts digging")
	var hull := w.hull
	for i in 200:
		run(w, TPS)
		if w.hull < hull or w.enemies.is_empty():
			break
	ok(w.hull < hull, "it reaches the rig on its own tunnel")
	for x in range(mini(col, start % W), maxi(col, start % W) + 1):
		var t := row * W + x
		ok(w.tiles[t] == C.OPEN or w.nest_at[t] >= 0, "across: tile %d open" % x)
	var straight := 0
	for y in range(w.entrance / W + 1, row):
		if w.tiles[y * W + col] == C.OPEN:
			straight += 1
	ok(straight >= row - w.entrance / W - 3, "then straight up the shaft's column (%d tiles)" % straight)

	# Brittle rock: twice as fast.
	var slow := World.new(11)
	var fast := World.new(11, "iron", "prospector", {}, {"mods": ["brittle"]})
	_borer_at(slow, 6, 18)
	_borer_at(fast, 6, 18)
	run(slow, 20 * TPS)
	run(fast, 20 * TPS)
	# Digging takes half the time; walking does not change.
	ok(C.manhattan(fast.enemies[0].tile, fast.entrance) < C.manhattan(slow.enemies[0].tile, slow.entrance),
		"Brittle: further along after 20 seconds (%d vs %d tiles to go)" % [
			C.manhattan(fast.enemies[0].tile, fast.entrance), C.manhattan(slow.enemies[0].tile, slow.entrance)])


## A sleeping nest on the shaft's column, right above a borer, used to make
## it step aside and straight back for ever.
func test_a_borer_goes_round_a_nest_on_its_line() -> void:
	var w := World.new(11)
	var start := _borer_at(w, 1, 18)
	var col := w.entrance % W
	var row := start / W
	for y in range(row - 4, row - 1):
		for x in range(col - 1, col + 2):
			w.tiles[y * W + x] = C.NEST
	w.dirty_tiles = true
	var hull := w.hull
	var seen := {}
	var last := start
	var back := 0
	var closest := C.manhattan(start, w.entrance)
	for i in 300 * TPS:
		w.tick_once()
		if w.hull < hull or w.enemies.is_empty():
			break
		var t := w.enemies[0].tile
		closest = mini(closest, C.manhattan(t, w.entrance))
		if t != last:
			if seen.has(t):
				back += 1
			seen[last] = true
			last = t
	eq(back, 0, "it never walks back onto a tile it left")
	# At the rig it bites the hull, unless the rig's gun gets it first.
	ok(closest <= 2, "it goes round the nest and reaches the rig (%d tiles short)" % closest)


func test_a_brood_guard_waits_until_its_nest_is_disturbed() -> void:
	var w := World.new(9)
	var nest: World.Nest = null
	for n in w.nests:
		if not n.core and C.manhattan(n.center, w.entrance) > 15:
			nest = n
			break
	w._wake(nest, false)
	nest.queue = ["crawler", "brood_guard"]
	nest.state = World.AWAKE
	nest.spawn_cd = 1
	var guard: World.Enemy = null
	for i in 60 * TPS:
		w.tick_once()
		for e in w.enemies:
			if e.def.guard:
				guard = e
		if w.phase == "pick":
			break
	ok(guard != null, "the guard came out of the queue")
	eq(guard.nest, -1, "it is not counted in the wave")
	eq(guard.home, nest.id, "it remembers its nest")
	ok(not guard.roused, "and is still waiting")
	eq(nest.state, World.CLEARED, "the nest clears once the rest of its wave is dead")
	eq(w.phase, "pick", "and the upgrade pick does not wait for the guard")
	ok(not w.hostiles(), "a waiting guard is not a hostile")
	w.apply({"k": "pick", "i": 0})
	var spot := guard.tile
	run(w, 5 * TPS)
	eq(guard.tile, spot, "it stays put")
	guard.hp -= 1
	run(w, 2)
	ok(guard.roused and w.hostiles(), "a hit wakes it")

	# Coming close wakes it too.
	var w2 := World.new(9)
	var shaft2 := shaft(w2, 9)
	w2.apply({"k": "plan", "tiles": shaft2})
	run(w2, 30 * TPS)
	w2.apply({"k": "recall"})
	run(w2, 15 * TPS)
	w2._spawn(Content.enemy("brood_guard"), shaft2[8], nest.id)
	var g2: World.Enemy = w2.enemies[w2.enemies.size() - 1]
	w2.tick_once()
	ok(not g2.roused, "asleep with nobody near")
	w2.drill().tile = shaft2[6]
	w2.tick_once()
	ok(g2.roused, "the drill coming within 2 tiles wakes it")
	# A nest the drill dug into wakes its guard at once.
	var w3 := World.new(9)
	var n3: World.Nest = w3.nests[nest.id]
	w3._wake(n3, true)
	w3._spawn(Content.enemy("brood_guard"), n3.center, n3.id)
	w3.tick_once()
	ok(w3.enemies[w3.enemies.size() - 1].roused, "a guard in a dug-into nest is awake from the start")

	# One guard to a wave at most, and only from depth 3.
	var seen := 0
	for seed_value in range(1, 60):
		var w4 := World.new(seed_value)
		for n in w4.nests:
			var wave := w4._compose_wave(n)
			ok(wave.count("brood_guard") <= 1, "at most one guard a wave")
			if wave.has("brood_guard"):
				seen += 1
				ok(n.depth >= 3, "guards only in deep nests")
			ok(n.depth >= 2 or not wave.has("borer"), "no borers in shallow nests")
	ok(seen > 0, "guards do turn up (%d)" % seen)


func test_hollow_caverns_link_every_nest_and_show_from_the_start() -> void:
	var def := Content.rock("hollow", [])
	eq(def.boss, "bore_worm", "a Hollow core holds a bore worm")
	eq(Content.rock("iron", []).boss, "matriarch", "Iron keeps the matriarch")
	for seed_value in range(1, 41):
		var a := Gen.generate(seed_value, def)
		var rock := 0
		var open := 0
		for t in a.tiles:
			if t != C.VOID:
				rock += 1
			if t == C.OPEN:
				open += 1
		ok(open * 100 >= rock * 21, "seed %d: big caverns (%d of %d tiles open)" % [seed_value, open, rock])
		# Every nest reachable from the first through caverns alone.
		var seen := {a.nests[0].center: true}
		var queue: Array[int] = [a.nests[0].center]
		while not queue.is_empty():
			var t: int = queue.pop_back()
			for d in 4:
				var n := C.nb(t, d)
				if n >= 0 and not seen.has(n) and (a.tiles[n] == C.OPEN or a.tiles[n] == C.NEST):
					seen[n] = true
					queue.append(n)
		for k in a.nests.size():
			ok(seen.has(a.nests[k].center), "seed %d: nest %d linked by caverns" % [seed_value, k])
	var w := World.new(4, "hollow")
	var hidden := 0
	for i in World.N:
		if w.tiles[i] == C.OPEN and w.revealed[i] == 0:
			hidden += 1
	eq(hidden, 0, "the caverns show from the start")


func test_the_cinder_mother_bursts_pockets_beside_tunnels_near_her() -> void:
	eq(Content.asteroid("lava").boss, "cinder_mother", "the cinder mother is the Lava core's boss")
	var w := World.new(3, "lava")
	var ex := w.entrance % W
	var ey := w.entrance / W
	var top := ey + 12
	for y in range(top - 3, top + 12):
		for x in range(ex - 3, ex + 4):
			w.tiles[y * W + x] = C.ROCK
	for i in World.N:
		if w.tiles[i] == C.MAGMA:
			w.tiles[i] = C.ROCK
	# A shaft from the rig down past her, a pocket beside it near her, one
	# sealed in rock near her, and one beside the shaft out of her reach.
	for y in range(ey + 1, top + 11):
		w.tiles[y * W + ex] = C.OPEN
	var beside := top * W + ex + 1
	var sealed := (top + 1) * W + ex - 2
	var far := (top + 9) * W + ex + 1
	for t in [beside, sealed, far]:
		w.tiles[t] = C.MAGMA
	w.dirty_tiles = true
	w.tick_once()
	w._spawn(Content.enemy("cinder_mother"), (top + 2) * W + ex, -1)
	var mother := w.enemies[w.enemies.size() - 1]
	var full := mother.hp
	for i in 2 * TPS:
		w.tick_once()
	eq(w.lava_bursts, 1, "she bursts one pocket")
	ok(w.tiles[beside] != C.MAGMA, "the one beside the tunnel near her")
	eq(w.tiles[sealed], C.MAGMA, "not one sealed in rock")
	eq(w.tiles[far], C.MAGMA, "nor one out of her reach")
	var flooded := false
	for t in w.hot:
		if t % W == ex and t / W > top:
			flooded = true
	ok(flooded, "the shaft below the pocket floods")
	eq(mother.hp, full, "lava does not burn her")
	ok(w.tiles[mother.tile] == C.LAVA or w.tiles[mother.tile] == C.OPEN, "she stands in it, not pushed away")
	for i in 4 * TPS:
		w.tick_once()
	eq(w.tiles[far], C.MAGMA, "she is not pushed down to the pocket below")


func test_the_rime_queen_freezes_the_tunnel_shut_behind_her() -> void:
	eq(Content.asteroid("ice").boss, "rime_queen", "the rime queen is the Ice core's boss")
	var w := World.new(11, "ice")
	# One straight shaft, with a sentry partway down and a hauler parked at
	# the bottom, below where she comes in.
	var tunnel := shaft(w, 16)
	for t in tunnel:
		w.tiles[t] = C.OPEN
	w.tiles[w.entrance + W] = C.OPEN
	w.dirty_tiles = true
	w.tick_once()
	w.apply({"k": "place", "tile": tunnel[6], "dev": "sentry"})
	var hauler: World.Bot = null
	for b in w.bots:
		if not b.drill:
			hauler = b
	for b in w.bots:
		if b != hauler:
			b.alive = false
			b.respawn = 99999
	hauler.tile = tunnel[15]
	hauler.next = -1
	hauler.home = false
	hauler.wait = 99999
	w._spawn(Content.enemy("rime_queen"), tunnel[13], -1)
	var queen := w.enemies[0]
	var lost := w.haulers_lost
	run(w, 25 * TPS)
	ok(C.manhattan(queen.tile, w.entrance) < 10, "she climbs toward the rig (%d tiles to go)" % C.manhattan(queen.tile, w.entrance))
	var frozen := 0
	for k in range(7, 14):
		if tunnel[k] / W > queen.tile / W + 1 and w.tiles[tunnel[k]] == C.FROST:
			frozen += 1
	ok(frozen >= 4, "the shaft behind her froze shut (%d tiles)" % frozen)
	eq(w.tiles[tunnel[6]], C.OPEN, "but not the tile with the sentry on it")
	ok(w.rime_frozen >= frozen, "and the rock counts it")
	for k in range(0, 5):
		if tunnel[k] / W < queen.tile / W:
			eq(w.tiles[tunnel[k]], C.OPEN, "the shaft ahead of her stays open (%d)" % k)
	eq(w.haulers_lost, lost + 1, "a hauler below her, now cut off from the rig, is lost")

	# With a second way round, nothing below her is cut off.
	var loop := World.new(11, "ice")
	var main := shaft(loop, 16)
	for t in main:
		loop.tiles[t] = C.OPEN
	loop.tiles[loop.entrance + W] = C.OPEN
	# A parallel shaft two columns over, joined at the top and the bottom.
	for y in range(1, 18):
		loop.tiles[loop.entrance + y * W + 2] = C.OPEN
	for x in range(0, 3):
		loop.tiles[loop.entrance + W + x] = C.OPEN
		loop.tiles[loop.entrance + 17 * W + x] = C.OPEN
	loop.dirty_tiles = true
	loop.tick_once()
	var h2: World.Bot = null
	for b in loop.bots:
		if not b.drill:
			h2 = b
	for b in loop.bots:
		if b != h2:
			b.alive = false
			b.respawn = 99999
	h2.tile = main[15]
	h2.next = -1
	h2.home = false
	h2.wait = 99999
	# She comes up the main shaft from below the hauler's row, so the tile
	# between them freezes too.
	loop._spawn(Content.enemy("rime_queen"), main[13], -1)
	var lost2 := loop.haulers_lost
	run(loop, 25 * TPS)
	ok(loop.rime_frozen > 0, "she froze the main shaft behind her")
	eq(loop.haulers_lost, lost2, "the hauler still has a way home round the loop")
	eq(loop.tiles[loop.entrance + W], C.OPEN, "the tile under the rig, where every route meets, never freezes")


## Tiles of a plan dug after `secs` seconds on a rig: a short shaft, then
## two arms either side of it, so two drills have two faces to work.
var _dug_tremor := 0


func _dug_on(rig: String, secs: int) -> int:
	var w := World.new(11, "iron", rig)
	var plan := shaft(w, 4)
	var row := plan[3]
	for k in range(1, 9):
		plan.append(row - k)
	for k in range(1, 9):
		plan.append(row + k)
	w.apply({"k": "plan", "tiles": plan})
	run(w, secs * TPS)
	var dug := 0
	for t in plan:
		if w.tiles[t] == C.OPEN:
			dug += 1
	_dug_tremor = w.tremor
	return dug


func test_two_drills_each_keep_to_their_own_tunnel() -> void:
	var w := World.new(11, "iron", "mole")
	var ex := w.entrance % W
	var row := w.entrance / W + 10
	# A shaft down to an open corridor, with plain rock under it: every tile
	# of the row below can be dug from the side, so either drill could reach
	# any of them.
	for y in range(w.entrance / W + 1, row):
		w.tiles[y * W + ex] = C.OPEN
	for x in range(3, W - 3):
		w.tiles[row * W + x] = C.OPEN
		w.tiles[(row + 1) * W + x] = C.ROCK
	w.dirty_tiles = true
	var drills := w.bots.filter(func(b: World.Bot) -> bool: return b.drill)
	drills[0].tile = row * W + ex - 9
	drills[1].tile = row * W + ex + 9
	# The right-hand tunnel is drawn first, then the left.
	var right: Array[int] = []
	var left: Array[int] = []
	for k in range(6, 14):
		right.append((row + 1) * W + ex + k)
		left.append((row + 1) * W + ex - k)
	w.apply({"k": "plan", "tiles": right})
	w.apply({"k": "plan", "tiles": left})
	var crossed := 0
	var both := 0
	for i in 40 * TPS:
		w.tick_once()
		if drills[0].tile % W > ex or drills[1].tile % W < ex:
			crossed += 1
		if drills[0].dig >= 0 and drills[1].dig >= 0:
			both += 1
		if w.plan.is_empty():
			break
	var dug := 0
	for t in right + left:
		if w.tiles[t] == C.OPEN:
			dug += 1
	eq(dug, 16, "both tunnels are dug")
	eq(crossed, 0, "and neither drill crosses to the other's side")
	ok(both > 0, "the two drills dig at the same time")


func test_each_rig_plays_to_its_strength() -> void:
	var ids: Array[String] = []
	for r in Content.rigs:
		ids.append(r.id)
	eq(ids, ["prospector", "mole", "bastion", "ghost"] as Array[String], "four rigs")
	for r in Content.rigs:
		ok(r.strength != "" and r.weakness != "", "%s has its lines" % r.id)

	# Tremor from one plain rock tile, on each rig.
	var shake := {}
	for id in ids:
		var w := World.new(11, "iron", id)
		var t := w.entrance + 2 * W
		w.tiles[t] = C.ROCK
		var before := w.tremor
		w._open_tile(t, true)
		shake[id] = w.tremor - before
	eq(shake.ghost, (shake.prospector * 60) / 100, "Ghost: 40% less tremor a tile")
	eq(shake.bastion, (shake.prospector * 120) / 100, "Bastion: a heavy drill shakes 20% more")

	# Mole: two drills, a weak hull, and twice the digging on two faces.
	var mole := World.new(11, "iron", "mole")
	var drills := mole.bots.filter(func(b: World.Bot) -> bool: return b.drill)
	eq(drills.size(), 2, "Mole: two drill bots")
	eq(mole.hull_max, 70, "Mole: a weak hull")
	var plain := _dug_on("prospector", 15)
	var plain_shake := _dug_tremor
	var two := _dug_on("mole", 15)
	ok(two * 100 >= plain * 140, "Mole: two drills dig far more of a forked plan (%d tiles to %d)" % [two, plain])
	eq(Content.rig("mole").tremor_pct, 85, "Mole: each tile shakes a little less")
	ok(_dug_tremor * 100 >= plain_shake * 120, "Mole: but tremor still builds faster (%d to %d)" % [_dug_tremor, plain_shake])

	# Bastion: strong hull, more power, a longer and harder gun, a slow drill.
	var bastion := World.new(11, "iron", "bastion")
	eq(bastion.hull_max, 120, "Bastion: a strong hull")
	eq(bastion.power_total(), 7, "Bastion: 7 power")
	ok(bastion.rig.gun_range > 3 and bastion.rig.gun_damage > 5, "Bastion: a stronger gun")
	var slow := _dug_on("bastion", 15)
	ok(slow * 100 <= plain * 80, "Bastion: a slow drill (%d tiles to %d)" % [slow, plain])

	# Ghost: no gun. A crawler at the rig's mouth is left alone, and no gun
	# upgrade is offered.
	var ghost := World.new(11, "iron", "ghost")
	eq(ghost.hull_max, 80, "Ghost: a light hull")
	var shot := World.new(11, "iron", "prospector")
	for w: World in [ghost, shot]:
		w.tiles[w.entrance + W] = C.OPEN
		w.tiles[w.entrance + 2 * W] = C.OPEN
		w.dirty_tiles = true
		w._spawn(Content.enemy("crawler"), w.entrance + 2 * W, -1)
		w.enemies[0].next = -1
		for i in 20:
			w.tick_once()
	ok(shot.enemies.is_empty() or shot.enemies[0].hp < shot.enemies[0].hp_max, "the Prospector's gun shoots it")
	ok(ghost.enemies.size() == 1 and ghost.enemies[0].hp == ghost.enemies[0].hp_max, "the Ghost has no gun to shoot with")
	var offered := false
	for i in 40:
		if ghost._roll_offer().has("twin_gun"):
			offered = true
	ok(not offered, "Ghost: never offered the twin gun")


func _worm(w: World) -> World.Enemy:
	var core: World.Nest = null
	for n in w.nests:
		if n.core:
			core = n
	w._wake(core, false)
	core.queue.clear()
	core.state = World.AWAKE
	w._spawn(Content.enemy("bore_worm"), core.center, core.id)
	return w.enemies[w.enemies.size() - 1]


func test_a_bore_worm_loops_through_the_rock_then_comes_for_the_rig() -> void:
	var w := World.new(6, "hollow")
	# A short shaft is the only way into the rig, with a door across it.
	for k in range(1, 5):
		w.tiles[w.entrance + k * W] = C.OPEN
	for t in [w.entrance - 1, w.entrance + 1, w.entrance + W - 1, w.entrance + W + 1]:
		w.tiles[t] = C.VOID
	w.dirty_tiles = true
	w.tick_once()
	var door := w.entrance + 2 * W
	eq(w.place_error(door, "door"), "", "the door can go in the shaft")
	w.apply({"k": "place", "tile": door, "dev": "door"})
	var e := _worm(w)
	var route := w.worm_route(e)
	ok(route.size() > 0 and route[route.size() - 1] == w.entrance, "its route ends at the rig")
	var steps_ok := C.manhattan(route[0], e.tile) == 1
	var x0 := W
	var x1 := 0
	for i in route.size():
		if i > 0 and C.manhattan(route[i], route[i - 1]) != 1:
			steps_ok = false
		ok(World._worm_can(w.tiles[route[i]]), "no void or sleeping nest on the route")
		x0 = mini(x0, route[i] % W)
		x1 = maxi(x1, route[i] % W)
	ok(steps_ok, "the route goes one tile at a time")
	ok(route.size() > 4 * C.manhattan(e.tile, w.entrance), "it loops (%d tiles for a %d-tile climb)" % [route.size(), C.manhattan(e.tile, w.entrance)])
	ok(x1 - x0 >= 14, "the loops are wide (%d tiles)" % (x1 - x0))
	ok(route.has(door), "and come up through the door")
	var open := 0
	for t in w.tiles:
		if t == C.OPEN:
			open += 1
	var hull := w.hull
	var left := route.size()
	var chewed := false
	for i in 300:
		run(w, TPS)
		if w.device_at[door] < 0:
			chewed = true
		if w.hull < hull:
			break
		if i == 30:
			ok(w.worm_route(e).size() < left, "it keeps to its route")
	ok(chewed, "it chews through the door in its way")
	ok(w.hull < hull, "and reaches the rig")
	var after := 0
	for t in w.tiles:
		if t == C.OPEN:
			after += 1
	ok(after >= open + 40, "it leaves new tunnels behind (%d tiles dug)" % (after - open))


func test_every_rock_comes_with_the_full_game() -> void:
	var m := Progress.fresh()
	ok(not m.asteroids.has("hollow") and not Progress.can_fly_rock(m, "lava"), "not in range to start")
	eq(Progress.own_full_game(m), ["hollow", "lava", "tide", "hive"] as Array[String], "the full game gives the other four rocks")
	for id in ["hollow", "lava", "tide", "hive"]:
		ok(Progress.can_fly_rock(m, id), "%s is ready to fly" % id)
	ok(Progress.own_full_game(m).is_empty(), "once")
	for key in Progress.shop_keys() + Progress.paint_keys():
		ok(not key.begins_with("asteroid/"), "%s: no rock is sold for ore" % key)
	var old := Progress.read({"full": true, "asteroids": ["iron", "ice"], "mastery": {}})
	ok(old.asteroids.has("hollow") and old.asteroids.has("hive"), "a save that owned the full game before it came with them gets them")
	Progress.disown_full_game(old)
	ok(not Progress.full_game(old) and not old.asteroids.has("hollow"), "the test switch takes both back")


func test_ore_paid_for_rocks_comes_back_once() -> void:
	var paid := {"full": true, "ore": 40, "asteroids": ["iron", "ice", "hollow", "lava", "hive"]}
	var m := Progress.read(paid)
	eq(int(m.ore), 40 + 1100 + 1400, "Lava and Hive are paid back")
	m = Progress.read(JSON.parse_string(JSON.stringify(m)))
	eq(int(m.ore), 40 + 1100 + 1400, "and not again after a save")
	# A test unlock lends every rock: only what was bought before it counts.
	var lent := {"ore": 40, "asteroids": ["iron", "ice", "hollow", "lava", "tide", "hive"], "test_backup": {"asteroids": ["iron", "ice", "tide"]}}
	eq(int(Progress.read(lent).ore), 40 + 1200, "rocks lent by the test unlock are not paid back")
	eq(int(Progress.read({"ore": 40, "asteroids": ["iron", "ice"]}).ore), 40, "nothing bought, nothing back")


func test_mastery_fills_by_cores_and_earns_paint() -> void:
	var m := Progress.fresh()
	eq(Progress.mastery_total(), 30, "six rocks at five hazard levels")
	ok(not Progress.bank_run(m, 50, "lifted", 1, false, {"rock": "iron"}).has("mastery/iron"), "no core, no square")
	ok(Progress.bank_run(m, 5, "ejected", 1, true, {"rock": "iron"}).has("mastery/iron"), "a cleared core fills one, lift-off or not")
	eq([Progress.mastery(m, "iron"), Progress.mastery_count(m)], [1, 1], "one square")
	ok(not Progress.bank_run(m, 50, "lifted", 1, true, {"rock": "iron"}).has("mastery/iron"), "the same core again fills nothing")
	Progress.bank_run(m, 50, "lifted", 3, true, {"rock": "ice"})
	eq([Progress.mastery(m, "ice"), Progress.mastery_count(m)], [3, 4], "a harder level fills the easier ones too")
	ok(not Progress.bank_run(m, 50, "lifted", 2, true, {"rock": "ice"}).has("mastery/ice") and Progress.mastery(m, "ice") == 3, "an easier one later changes nothing")
	ok(not Progress.owns_paint(m, "iron_hide"), "no paint yet")
	eq(Progress.bank_run(m, 50, "lifted", 5, true, {"rock": "iron"}), ["mastery/iron", "paint/iron_hide"], "hazard 5 earns the rock's paint")
	ok(Progress.owns_paint(m, "iron_hide") and not Progress.owns_paint(m, "frostbite"), "that one only")
	var news := []
	for rock in ["ice", "hollow", "lava", "tide", "hive"]:
		ok(not Progress.owns_paint(m, "motherlode"), "the last paint waits for the whole card")
		news = Progress.bank_run(m, 50, "lifted", 5, true, {"rock": rock})
	eq(Progress.mastery_count(m), 30, "the card is full")
	eq(news, ["mastery/hive", "paint/honeycomb", "paint/motherlode"], "and earns the last two together")
	m.paint = "motherlode"
	var back := Progress.read(JSON.parse_string(JSON.stringify(m)))
	eq([Progress.mastery_count(back), back.paint], [30, "motherlode"], "all of it is saved")
	var odd := Progress.read({"mastery": {"iron": 99, "cheese": 3, "ice": -2}, "paint": "motherlode", "paints": ["tiger", "tiger", 4, "plaid"]})
	eq(odd.mastery, {"iron": 5}, "odd values are clamped or dropped")
	eq([odd.paints, odd.paint], [["tiger"], ""], "and a paint not owned is not worn")


func test_paint_is_bought_with_ore_and_never_changes_a_run() -> void:
	var m := Progress.fresh()
	var for_ore := 0
	var ids := {}
	for p: Dictionary in Progress.paints():
		ok(not ids.has(p.id) and p.name != "", "%s has its own id and a name" % p.id)
		ids[p.id] = true
		ok(p.has("price") != p.has("rock"), "%s is for ore or for mastery, not both" % p.id)
		if p.has("price"):
			for_ore += int(p.price)
	eq(for_ore, 5600, "the ore paints cost 5,600 in all")
	for def in Content.asteroids:
		ok(not Progress.mastery_paint(def.id).is_empty(), "%s has a paint to earn" % def.id)
	eq(Progress.price(m, "paint/magma"), 0, "a mastery paint is not for sale")
	m.ore = 100000
	ok(not Progress.buy(m, "paint/magma"), "for any ore")
	m.ore = 799
	ok(not Progress.buy(m, "paint/tiger"), "one ore short")
	m.ore = 800
	var kit := Progress.loadout(m)
	ok(Progress.buy(m, "paint/tiger") and Progress.owns_paint(m, "tiger") and int(m.ore) == 0, "bought at its price")
	eq(Progress.price(m, "paint/tiger"), 0, "once")
	eq(Progress.loadout(m), kit, "and the next run starts the same")
	# Paint stays out of the goals until everything that changes a run is owned.
	var rich := Progress.fresh()
	ok(not Progress.next_unlock(rich).begins_with("paint/"), "there are better things to save for first")
	Progress.own_full_game(rich)
	for id in Progress.data().rigs:
		rich.rigs.append(id)
	for id in Progress.data().devices:
		rich.devices.append(id)
	for it: Dictionary in Progress.data().workshop:
		rich.workshop[it.id] = it.tiers.size()
	eq(Progress.next_unlock(rich), "paint/rustbucket", "then paint is what is left")
	rich.ore = 250
	eq(Progress.for_sale(rich), Vector2i(12, 4), "with twelve for sale, four in reach")
	# The sprite: every pattern draws something, and stays on the hull.
	var Paint := preload("res://game/paint.gd")
	var hull := PackedVector2Array([Vector2(-1.7, -1.2), Vector2(-1.7, -3.5), Vector2(1.7, -3.5), Vector2(1.7, -1.2)])
	for p: Dictionary in Progress.paints():
		var look := Paint.look(p.id)
		ok(look.hull.size() == 3, "%s has three hull colors" % p.id)
		if look.pattern == "":
			continue
		var marks := Paint.marks(look.pattern, hull)
		var inside := not marks.is_empty()
		for mark: Array in marks:
			for v: Vector2 in mark[0]:
				inside = inside and absf(v.x) <= 1.71 and v.y >= -3.51 and v.y <= Paint.BAND + 0.01
		ok(inside, "%s's pattern stays on the hull (%d pieces)" % [p.id, marks.size()])
	Paint._marks.clear()  # Cut to this test's square hull, not the rig's.


func test_the_full_game_shuts_and_opens_again() -> void:
	var m := Progress.read({"full": true, "ore": 50, "asteroids": ["iron", "ice", "lava"], "rigs": ["prospector", "mole"],
		"feats": ["mole"], "rig": "mole", "hazard": 5, "level": 4, "mastery": {}})
	ok(Progress.can_fly_rock(m, "lava") and Progress.can_fly_rock(m, "hollow") and Progress.can_fly_rig(m, "mole"), "owned, all of it flies")
	Progress.disown_full_game(m)
	ok(not Progress.can_fly_rock(m, "lava") and not Progress.can_fly_rock(m, "hollow"), "shut, its rocks do not")
	ok(Progress.can_fly_rock(m, "iron") and Progress.can_fly_rock(m, "ice"), "Iron and Ice are free")
	ok(not Progress.can_fly_rig(m, "mole") and Progress.rig_lock(m, "mole") == "Full game", "nor do its rigs")
	ok(m.rig == "prospector" and int(m.level) == 2, "the picks fall back to free ones")
	m = Progress.read(JSON.parse_string(JSON.stringify(m)))
	Progress.own_full_game(m)
	ok(Progress.can_fly_rock(m, "lava") and Progress.can_fly_rock(m, "hollow") and Progress.can_fly_rig(m, "mole") and int(m.ore) == 50,
		"owned again, everything is back")
	# Both test switches, in either order.
	Progress.test_unlock(m)
	Progress.disown_full_game(m)
	Progress.test_lock(m)
	ok(not Progress.full_game(m), "the full game locked while everything is open stays locked")
	Progress.test_unlock(m)
	Progress.own_full_game(m)
	Progress.test_lock(m)
	ok(Progress.full_game(m) and Progress.can_fly_rock(m, "hollow"), "and one bought meanwhile stays owned")


func test_a_purchase_always_arrives() -> void:
	var store := Store.new()
	var kit := FakeStore.new()
	store._kit = kit
	store.mode = "storekit"
	var heard: Array = []
	store.unlocked.connect(func(asked: bool) -> void: heard.append(asked))
	store.said.connect(func(text: String, good: bool) -> void: heard.append([text, good]))
	var hear := func() -> Array:
		var out := heard.duplicate()
		heard.clear()
		return out

	store.buy()
	ok(kit.bought == 0, "nothing can be bought before Apple has the product")
	hear.call()
	store._product = RefCounted.new()
	store.buy()
	store.buy()
	ok(kit.bought == 1 and store.busy, "two taps make one purchase")
	var t := FakeStore.Transaction.new()
	t.on_finish = func() -> void: heard.append("finished")
	store._on_purchase(t, 0, "")
	eq(hear.call(), [true, "finished", ["Full game unlocked. Thank you!", true]], "a purchase opens the game, and only then is Apple told")
	ok(not store.busy, "and the button works again")

	for status in [1, 2, 3, 4, 5, 6]:
		store._on_purchase(null, status, "")
		ok(not hear.call().has(true) and not store.busy, "answer %d opens nothing and frees the button" % status)

	# Interrupted, approved later, or bought on another device.
	t = FakeStore.Transaction.new()
	store._on_transaction(t)
	ok(hear.call() == [false] and t.finished == 1, "one that arrives late opens the game")
	store.check()
	store._on_entitlements([FakeStore.Transaction.new()])
	eq(hear.call(), [false], "so does one found at start-up")
	store.check()
	store._on_entitlements([])
	eq(hear.call(), [], "an empty answer takes nothing away")
	t = FakeStore.Transaction.new()
	t.productID = "something.else"
	store._on_transaction(t)
	eq(hear.call(), [], "another product opens nothing")

	# Restore.
	store.restore()
	store._on_restore(0, "")
	store._on_entitlements([FakeStore.Transaction.new()])
	eq(hear.call(), [true, ["Full game restored.", true]], "a restore opens the game")
	store._on_restore(0, "")
	store._on_entitlements([])
	eq(hear.call(), [["No full-game purchase on this Apple Account.", false]], "or says there is nothing")
	store._on_restore(2, "No connection")
	store._on_entitlements([FakeStore.Transaction.new()])
	eq(hear.call(), [true, ["Full game restored.", true]], "offline, a purchase the phone knows of still counts")
	store._on_restore(2, "No connection")
	store._on_entitlements([])
	eq(hear.call(), [["No connection", false]], "and otherwise the trouble is shown")
	store.check()
	store._on_restore(0, "")
	store._on_entitlements([])
	eq(hear.call(), [], "an older check does not answer for the restore")
	store._on_entitlements([FakeStore.Transaction.new()])
	eq(hear.call(), [true, ["Full game restored.", true]], "its own does")

	# A refunded purchase opens nothing.
	t = FakeStore.Transaction.new()
	t.revocationDate = 1000.0
	store._on_transaction(t)
	ok(hear.call() == [] and t.finished == 1, "a refunded purchase opens nothing")
	store.free()


func test_rigs_open_with_a_feat_then_ore() -> void:
	var m := Progress.fresh()
	eq(m.rigs, ["prospector"], "a new player flies the Prospector")
	eq(String(m.rig), "prospector", "and has it picked")
	eq(Progress.rig_lock(m, "mole"), "Full game", "the other rigs are in the full game")
	m.full = true
	eq(Progress.price(m, "rig/mole"), 0, "the Mole is not for sale before its feat")
	eq(Progress.rig_lock(m, "mole"), "Feat first", "and says why")
	m.ore = 5000
	ok(not Progress.buy(m, "rig/mole"), "ore alone does not buy it")

	# An ejection never counts, and a feat needs every number it names.
	var news := Progress.bank_run(m, 40, "ejected", 1, false, {"dug": 300, "waves": 4, "woken": 4})
	ok(not news.has("feat/mole") and m.feats.is_empty(), "no feat from an ejection")
	news = Progress.bank_run(m, 90, "lifted", 1, false, {"dug": 260, "waves": 1, "woken": 3})
	ok(news.has("feat/mole") and m.feats.has("mole"), "Mole: 250 tiles dug and lifted off")
	ok(not news.has("feat/ghost"), "Ghost: not with three nests woken")
	news = Progress.bank_run(m, 85, "lifted", 1, false, {"dug": 100, "waves": 2, "woken": 2})
	ok(news.has("feat/ghost"), "Ghost: 80 ore with two nests woken")
	ok(not news.has("feat/mole"), "a feat is news only once")
	news = Progress.bank_run(m, 10, "lifted", 1, false, {"dug": 100, "waves": 3, "woken": 3})
	ok(news.has("feat/bastion"), "Bastion: three nests cleared")

	var price := int(Progress.rig_unlock("mole").price)
	ok(price > 0, "the Mole has a price")
	eq(Progress.price(m, "rig/mole"), price, "for sale once its feat is done")
	m.ore = price
	ok(Progress.buy(m, "rig/mole") and m.rigs.has("mole"), "bought")
	eq(int(m.ore), 0, "at its price")
	eq(Progress.price(m, "rig/mole"), 0, "and only once")
	m.rig = "mole"
	var back := Progress.read(JSON.parse_string(JSON.stringify(m)))
	ok(back.rigs.has("mole") and back.feats.has("ghost") and String(back.rig) == "mole", "rigs, feats and the pick are saved")
	var odd := Progress.read({"rigs": ["prospector", "nonsense"], "rig": "ghost"})
	ok(not odd.rigs.has("nonsense"), "an unknown rig in a save is dropped")
	eq(String(odd.rig), "prospector", "a picked rig the player does not own falls back")


## Kills every sleeper and runs until the core's stage is over or it rests.
func _finish_stage(w: World, core: World.Nest) -> Array[String]:
	core.state = World.AWAKE
	core.spawn_cd = 1
	var met: Array[String] = []
	for i in 120 * TPS:
		run(w, 1)
		for e in w.enemies:
			if not met.has(e.def.id):
				met.append(e.def.id)
			e.hp = 0
		if core.state != World.AWAKE:
			break
	return met


func test_a_hive_core_wakes_in_stages_and_brings_its_boss_last() -> void:
	var w := World.new(5, "hive")
	eq(w.nests.size(), 1, "a Hive has one nest")
	var core := w.nests[0]
	ok(core.core and core.tiles.size() >= 21, "a giant core (%d tiles)" % core.tiles.size())
	var stages := w.asteroid.stages
	eq(stages, 5, "five stages")
	eq(stages, w.asteroid.thresholds.size(), "one for each tremor mark")
	var offers := w.pending_offers + w.stat_waves
	for k in range(1, stages + 1):
		w._wake(core, false)
		eq(core.stage, k, "stage %d wakes" % k)
		var boss_in := core.queue.has("matriarch")
		eq(boss_in, k == stages, "the boss comes only in the last stage (stage %d)" % k)
		var met := _finish_stage(w, core)
		if k < stages:
			eq(core.state, World.DORMANT, "after stage %d the core sleeps again" % k)
			ok(not w.core_cleared(), "and is not cleared")
			eq(w.tiles[core.center], C.OPEN, "its chamber stays open")
		else:
			ok(met.has("matriarch"), "the boss came out")
			ok(w.core_cleared(), "the last stage clears the core")
			eq(w.tiles[core.center], C.AMBER, "leaving amber")
	eq(w.stat_waves, stages, "each stage counts as a wave cleared")

	# A tremor mark passed while a stage is out wakes the next stage as soon as
	# that one is dead.
	var w2 := World.new(5, "hive")
	var c2 := w2.nests[0]
	w2._wake(c2, false)
	w2.threshold_idx = 2
	_finish_stage(w2, c2)
	eq(c2.stage, 2, "the mark is not lost")
	ok(c2.state == World.STIRRING or c2.state == World.AWAKE, "the next stage is already stirring")


func test_the_test_unlock_opens_everything_and_puts_it_back() -> void:
	var m := Progress.fresh()
	m.ore = 123
	m.runs = 4
	Progress.test_unlock(m)
	ok(Progress.test_unlocked(m) and Progress.full_game(m), "the test unlock owns the full game")
	ok(m.asteroids.size() == Content.asteroids.size() and m.rigs.size() == Content.rigs.size(), "every rock and rig is open")
	ok(m.devices.size() == 3 + Progress.data().devices.size() and Progress.locked_upgrades(m).is_empty(), "every device and upgrade is open")
	ok(int(m.hazard) == Content.hazards.size() and int(m.ore) == 123, "every hazard level is open and no ore was spent")
	ok(m.paints.size() == Progress.paints().size(), "every paint is open")
	Progress.bank_run(m, 0, "lifted", 5, true, {"rock": "iron"})
	m.paint = "magma"
	m.rig = "ghost"
	m.level = 5
	var back := Progress.read(JSON.parse_string(JSON.stringify(m)))
	ok(Progress.test_unlocked(back) and back.rigs.size() == Content.rigs.size(), "the test unlock survives a save")
	Progress.test_lock(back)
	ok(not Progress.test_unlocked(back) and not Progress.full_game(back), "locking again takes the full game back")
	ok(back.asteroids == ["iron"] and back.rigs == ["prospector"] and back.devices.size() == 3, "and leaves what the player had")
	ok(back.rig == "prospector" and int(back.level) == 1 and int(back.ore) == 123 and int(back.runs) == 5, "picks fall back; ore and runs stay")
	ok(back.paints.is_empty() and back.paint == "" and back.mastery.is_empty(), "the paint goes back, and squares filled meanwhile do not count")


func test_every_rock_is_on_every_list() -> void:
	var game := preload("res://game/game.gd")
	var bought: Array = Progress.full_game_rocks()
	var starts: Array = Progress.data().startAsteroids
	for def in Content.asteroids:
		ok(game.DROP_TYPES.has(def.id), "%s: on the drop card" % def.id)
		ok(game.ROCK_TAGS.has(def.id), "%s: has a few words for its row" % def.id)
		ok(Progress.DAILY_TYPES.has(def.id), "%s: comes round as the daily rock" % def.id)
		ok(bought.has(def.id) or starts.has(def.id) or def.id == "ice", "%s: is free or comes with the full game" % def.id)
	eq(game.DROP_TYPES.size(), Content.asteroids.size(), "the drop card lists no rock that does not exist")
	eq(Progress.DAILY_TYPES.size(), Content.asteroids.size(), "nor does the daily")


## A Tide rock with its water line set by hand and held there, and a shaft
## from the rig straight down through it.
func _tide_shaft(seed_value: int, row: int) -> World:
	var w := World.new(seed_value, "tide")
	var ex := w.entrance % W
	for y in range(w.entrance / W + 1, w.bottom - 2):
		w.tiles[y * W + ex] = C.OPEN
	w.tide_row = row
	w.tide_cd = 1 << 20
	w.dirty_tiles = true
	return w


func test_the_tide_rises_surges_at_marks_and_stops_below_the_rig() -> void:
	var iron := World.new(4)
	eq(iron.tide_row, World.H, "no water on Iron")
	ok(not iron.under_water(World.N - 1), "nothing under it")
	var w := World.new(4, "tide")
	eq(w.tide_row, w.bottom + 1, "the water starts below the rock")
	for i in w.asteroid.tide_start - 1:
		w.tick_once()
	eq(w.tide_risen(), 0, "and waits before it starts")
	w.tick_once()
	eq(w.tide_risen(), 1, "then rises a row")
	for i in w.asteroid.tide_ticks - 1:
		w.tick_once()
	eq(w.tide_risen(), 1, "and waits again")
	w.tick_once()
	eq(w.tide_risen(), 2, "for the next")
	w.tremor = w.asteroid.thresholds[0] * 100
	w.tick_once()
	eq(w.tide_risen(), 2 + w.asteroid.tide_surge, "a tremor mark surges it")
	for i in 3000:
		w._raise_tide(1, false)
	eq(w.tide_row, w.entrance / W + w.asteroid.tide_dry, "it never comes within %d rows of the rig" % w.asteroid.tide_dry)


func test_the_tide_takes_bots_and_devices_and_nothing_is_dug_or_built_under_it() -> void:
	var w := _tide_shaft(6, World.H)
	w.tick_once()
	var ex := w.entrance % W
	var low := (w.entrance / W + 14) * W + ex
	eq(w.place_error(low, "sentry"), "", "a sentry goes on the shaft while it is dry")
	w.apply({"k": "place", "tile": low, "dev": "sentry"})
	var hauler: World.Bot = null
	for b in w.bots:
		if not b.drill:
			hauler = b
	hauler.tile = low + W
	var beside := low + W + 1
	w.tiles[beside] = C.ROCK
	w.apply({"k": "plan", "tiles": [beside]})
	eq(w.plan.size(), 1, "rock beside the shaft can be planned")
	w.emit = true
	w._raise_tide(World.H - low / W, false)
	w.tick_once()
	ok(w.under_water(low) and w.devices.is_empty(), "the water took the sentry")
	ok(not hauler.alive, "and the hauler")
	eq(w.drowned, 2, "both counted")
	ok(w.plan.is_empty(), "the plan under it is dropped")
	w.apply({"k": "plan", "tiles": [beside]})
	ok(w.plan.is_empty(), "and rock under it cannot be planned")
	eq(w.place_error(low, "sentry"), "Under water", "nor a device placed")
	ok(w.dry_all[low] >= C.INF and w.rig_all[low] < C.INF, "bots keep above it; sleepers still pass")
	var drown := w.events.filter(func(e: Dictionary) -> bool: return e.e == "drown")
	eq(drown.size(), 2, "a drown event for each")


func test_sleepers_wade_through_the_tide_and_the_undertow_swims_and_heals() -> void:
	var w := _tide_shaft(8, 0)
	var ex := w.entrance % W
	var line := w.entrance / W + 14
	w.tide_row = line
	w.dirty_tiles = true
	var crawler := Content.enemy("crawler")
	w._spawn(crawler, (line + 12) * W + ex, -1)
	w._spawn(crawler, (line - 3) * W + ex, -1)
	var wet := w.enemies[0]
	var dry := w.enemies[1]
	var wet0 := wet.tile
	var dry0 := dry.tile
	for i in 150:
		w.tick_once()
	var wet_moved := (wet0 - wet.tile) / W
	var dry_moved := (dry0 - dry.tile) / W
	ok(dry_moved >= 2 and wet_moved * 2 <= dry_moved + 1, "a crawler wades at half speed (%d rows against %d)" % [wet_moved, dry_moved])
	w.enemies.clear()
	w._spawn(Content.enemy("undertow"), (line + 12) * W + ex, -1)
	var eel := w.enemies[0]
	eel.hp -= 100
	var hp0 := eel.hp
	var eel0 := eel.tile
	for i in 150:
		w.tick_once()
	ok(eel.hp > hp0 and w.tide_healed > 0, "the undertow heals in the water (%d to %d)" % [hp0, eel.hp])
	var swum := (eel0 - eel.tile) / W
	ok(swum > wet_moved, "and swims faster than a crawler wades (%d rows against %d)" % [swum, wet_moved])


func test_lava_pockets_are_hidden_and_only_on_lava_rocks() -> void:
	var pockets := 0
	var hidden := 0
	for seed_value in range(1, 21):
		var w := World.new(seed_value, "lava")
		for i in World.N:
			if w.tiles[i] == C.MAGMA:
				pockets += 1
				if w.revealed[i] == 0:
					hidden += 1
				ok(C.manhattan(i, w.entrance) >= 10, "no pocket by the rig's shaft")
		var iron := World.new(seed_value)
		ok(not iron.tiles.has(C.MAGMA), "no lava on Iron")
	ok(pockets >= 20 * 8, "pockets on every lava rock (%d)" % pockets)
	eq(hidden, pockets, "all hidden until scanned")
	ok(C.is_solid_diggable(C.MAGMA) and not C.is_solid_diggable(C.LAVA), "a pocket can be dug; molten lava cannot")


func test_an_opened_lava_pocket_floods_down_and_cools() -> void:
	var w := World.new(3, "lava")
	var ex := w.entrance % W
	var ey := w.entrance / W
	var top := ey + 12
	# A clean column: shaft from the rig down to a pocket, tunnel below it.
	for y in range(top - 3, top + 12):
		for x in range(ex - 2, ex + 3):
			w.tiles[y * W + x] = C.ROCK
	for y in range(ey + 1, top):
		w.tiles[y * W + ex] = C.OPEN
	var pocket := top * W + ex
	w.tiles[pocket] = C.MAGMA
	for y in range(top + 1, top + 11):
		w.tiles[y * W + ex] = C.OPEN
	var side := (top + 3) * W + ex + 1
	w.tiles[side] = C.OPEN
	for i in World.N:
		if w.tiles[i] == C.MAGMA and i != pocket:
			w.tiles[i] = C.ROCK
	w.dirty_tiles = true
	w.tick_once()
	var ore_at := (top + 3) * W + ex
	w.loose[ore_at] = C.ORE_COBALT
	w.loose_count += 1
	var drill := w.drill()
	drill.tile = pocket - W
	drill.path = []
	drill.dig = -1
	var crawler := Content.enemy("crawler")
	w._spawn(crawler, (top + 4) * W + ex, -1)
	var sleeper := w.enemies[w.enemies.size() - 1]
	var far := (top + 10) * W + ex

	w._open_tile(pocket, true)
	var max_hot := 0
	var reached_above := false
	for i in 4 * TPS:
		w.tick_once()
		max_hot = maxi(max_hot, w.hot.size())
		if w.tiles[pocket - 2 * W] == C.LAVA:
			reached_above = true
	eq(w.lava_bursts, 1, "the pocket erupts")
	ok(w.drills_lost >= 1, "the drill that opened it is lost")
	eq(w.loose[ore_at], 0, "loose ore in its path is gone")
	ok(w.ore_burned >= C.ORE_VALUE[C.ORE_COBALT], "and counted as burned")
	ok(sleeper.hp <= 0 or not w.enemies.has(sleeper), "a sleeper in its path burns")
	ok(not reached_above, "it never climbs past the tile above the pocket")
	ok(max_hot <= World.LAVA_VOLUME, "it floods at most %d tiles (%d)" % [World.LAVA_VOLUME, max_hot])
	ok(w.tiles[side] == C.LAVA, "it runs sideways into a branch")
	ok(w.tiles[far] == C.OPEN, "and stops before the far end of the tunnel")
	ok(w.place_error(pocket + W, "sentry") != "", "nothing can be built on molten lava")
	for i in 12 * TPS:
		w.tick_once()
	eq(w.hot.size(), 0, "it cools")
	eq(w.tiles[pocket + W], C.OPEN, "back to open tunnel")
	eq(w.tiles[pocket], C.OPEN, "the pocket too")


func test_runs_still_match_the_recorded_hashes() -> void:
	var lines := FileAccess.get_file_as_string("res://tests/golden.txt").strip_edges().split("\n")
	ok(lines.size() >= 3, "golden file has runs")
	var count := lines.size() if _full else 3
	for i in count:
		var seed_value := int(lines[i].get_slice(" ", 0))
		eq(Hashes.line(seed_value), lines[i], "seed %d" % seed_value)


## A rock with a straight shaft `n` tiles down from the rig, dug.
func _dug(n: int) -> World:
	var w := World.new(11)
	w.apply({"k": "plan", "tiles": shaft(w, n)})
	run(w, 25 * TPS)
	return w


func _haulers(w: World) -> Array:
	return w.bots.filter(func(b: World.Bot) -> bool: return not b.drill)


func _bench(w: World) -> void:
	# Takes every bot out of play, so only the rule under test moves ore.
	for b in w.bots:
		b.alive = false
		b.respawn = 1 << 20


func test_wide_bore_opens_the_tile_beside_each_one_dug() -> void:
	var plain := _dug(6)
	var wide := World.new(11)
	wide._apply_upgrade(Content.upgrade("wide_bore"))
	wide.apply({"k": "plan", "tiles": shaft(wide, 6)})
	run(wide, 25 * TPS)
	var beside := 0
	for t in shaft(wide, 6):
		eq(wide.tiles[t], C.OPEN, "the planned tile is dug")
		if wide.tiles[t + 1] == C.OPEN or wide.tiles[t - 1] == C.OPEN:
			beside += 1
	ok(beside >= 5, "most planned tiles have a dug tile beside them (%d of 6)" % beside)
	ok(wide.stat_dug > plain.stat_dug + 3, "more tiles dug (%d to %d)" % [wide.stat_dug, plain.stat_dug])
	ok(wide.tremor > plain.tremor, "and more tremor")


func test_backfill_fills_a_tunnel_with_rubble_from_the_rig_side() -> void:
	var w := _dug(6)
	var t := w.entrance + 5 * W
	w.apply({"k": "fill", "tile": t})
	eq(w.fills.size(), 0, "no fill without the upgrade")
	w._apply_upgrade(Content.upgrade("backfill"))
	ok(w.fill_error(w.entrance + W) != "", "not beside the rig")
	w.apply({"k": "fill", "tile": t})
	eq(w.fills, [t] as Array[int], "queued")
	run(w, 10 * TPS)
	eq(w.tiles[t], C.REGOLITH, "filled with rubble")
	eq(w.fills.size(), 0, "and off the list")
	ok(w.drill().alive and w.is_connected_tile(w.drill().tile), "the drill stayed on the rig's side")
	ok(not w.is_connected_tile(t + W), "the tunnel beyond is cut off")
	# A fill can be called off like a plan.
	w.apply({"k": "fill", "tile": w.entrance + 3 * W})
	w.apply({"k": "cancel", "tile": w.entrance + 3 * W})
	eq(w.fills.size(), 0, "cancelled")


func test_ore_magnet_picks_up_beside_the_hauler() -> void:
	var w := _dug(6)
	var h: World.Bot = _haulers(w)[0]
	var t := w.entrance + 4 * W
	h.tile = t
	h.next = -1
	h.path = []
	h.cargo = []
	w.tiles[t + 1] = C.OPEN
	w.loose[t + 1] = 2
	w.loose_count += 1
	w._update_hauler(h)
	eq(h.cargo.size(), 0, "nothing without the magnet")
	w._apply_upgrade(Content.upgrade("ore_magnet"))
	h.next = -1
	w._update_hauler(h)
	eq(h.cargo, [2] as Array[int], "the cobalt beside it is picked up")


func test_the_conveyor_moves_ore_near_the_rig_by_itself() -> void:
	var w := _dug(12)
	_bench(w)
	var near := w.entrance + 5 * W
	var far := w.entrance + 11 * W
	for t in [near, far]:
		w.loose[t] = 1
		w.loose_count += 1
	w.dirty_ore = true
	var held := w.hold_count[1]
	run(w, 4 * TPS)
	eq(w.hold_count[1], held, "nothing moves without it")
	w._apply_upgrade(Content.upgrade("conveyor"))
	run(w, 4 * TPS)
	eq(w.hold_count[1], held + 1, "the near ore reached the hold")
	eq(w.loose[far], 1, "the far ore did not move")


func test_priority_haul_fetches_the_rich_ore_first() -> void:
	var w := _dug(10)
	var h: World.Bot = _haulers(w)[0]
	h.tile = w.entrance
	var iron := w.entrance + 3 * W
	var lumen := w.entrance + 9 * W
	w.loose[iron] = 1
	w.loose[lumen] = 3
	w.loose_count += 2
	var path: Array[int] = w._find_ore(h)
	eq(path[path.size() - 1], iron, "the nearest ore first")
	w._apply_upgrade(Content.upgrade("priority_haul"))
	path = w._find_ore(h)
	eq(path[path.size() - 1], lumen, "the lumen first")


func test_the_charge_crate_gives_free_charges_after_a_wave() -> void:
	var w := _dug(8)
	w._apply_upgrade(Content.upgrade("charge_crate"))
	eq(w.free_charges, 0, "none until a wave is cleared")
	w._wave_done()
	eq(w.free_charges, 2, "two after a wave")
	var power := w.power_total()
	w.apply({"k": "place", "tile": w.entrance + 6 * W, "dev": "charge"})
	eq(w.power_used(), 0, "a free charge uses no power")
	eq(w.free_charges, 1, "one left")
	run(w, 3 * TPS)
	eq(w.power_total(), power, "and burns none")


func test_auto_repair_mends_devices_between_waves() -> void:
	var w := _dug(8)
	w._apply_upgrade(Content.upgrade("auto_repair"))
	w.apply({"k": "place", "tile": w.entrance + 4 * W, "dev": "sentry"})
	run(w, 4 * TPS)
	var d: World.Device = w.devices[0]
	d.hp = 1
	run(w, 3 * TPS)
	ok(d.hp > 1 and d.hp < d.hp_max, "mending slowly (%d of %d)" % [d.hp, d.hp_max])


func test_the_shockwave_stuns_once_a_wave() -> void:
	var w := _dug(8)
	w._apply_upgrade(Content.upgrade("shockwave"))
	ok(w.shock_ready, "charged when picked")
	w._spawn(Content.enemy("crawler"), w.entrance + 3 * W, -1)
	w._spawn(Content.enemy("crawler"), w.entrance + 6 * W, -1)
	w.tick_once()
	ok(not w.shock_ready, "spent")
	ok(w.enemies[0].stun > 0 and w.enemies[1].stun > 0, "both within 6 tiles stunned")
	var at := w.enemies[0].tile
	for i in 30:
		w.tick_once()
	eq(w.enemies[0].tile, at, "a stunned sleeper stands still")
	w._wave_done()
	ok(w.shock_ready, "charged again after a wave")


func test_live_cargo_shocks_sleepers_beside_a_loaded_hauler() -> void:
	var w := _dug(8)
	w._apply_upgrade(Content.upgrade("live_cargo"))
	var h: World.Bot = _haulers(w)[0]
	h.tile = w.entrance + 5 * W
	h.cargo = [1]
	w._spawn(Content.enemy("crawler"), w.entrance + 6 * W, -1)
	var e: World.Enemy = w.enemies[0]
	w._live_cargo()
	ok(e.hp < e.hp_max, "shocked")
	e.hp = e.hp_max
	h.cargo = []
	w._live_cargo()
	eq(e.hp, e.hp_max, "an empty hauler does nothing")


func test_an_echo_chamber_zaps_from_a_cleared_nest() -> void:
	var w := World.new(11)
	var nest: World.Nest = w.nests[0]
	nest.state = World.CLEARED
	var t: int = nest.tiles[0] if nest.tiles[0] != nest.center else nest.tiles[1]
	w._spawn(Content.enemy("shellback"), t, -1)
	var e: World.Enemy = w.enemies[0]
	e.stun = 1000
	w.tick_once()
	eq(e.hp, e.hp_max, "nothing without the relic")
	w._apply_upgrade(Content.upgrade("echo_chamber"))
	w.tick_once()
	ok(e.hp < e.hp_max, "zapped")


func test_fault_line_crushes_sleepers_in_a_collapse() -> void:
	for relic in [false, true]:
		var w := _dug(8)
		if relic:
			w._apply_upgrade(Content.upgrade("fault_line"))
		var t := w.entrance + 6 * W
		w._spawn(Content.enemy("shellback"), t, -1)
		var e: World.Enemy = w.enemies[0]
		var dev := World.Device.new()
		dev.def = Content.device("charge")
		dev.tile = t
		w._collapse(dev)
		if relic:
			ok(e.hp < e.hp_max, "crushed with the relic")
		else:
			eq(e.hp, e.hp_max, "only shoved without it")


func test_hunting_fields_are_worked_out_when_read() -> void:
	var w := World.new(9)
	run(w, 5 * TPS)
	w._rebuild()
	ok(w._bot_stale, "no sleeper has asked where the bots are, so it was not worked out")
	var bot: int = w.bots[0].tile
	eq(w._bot_field()[bot], 0, "asked for, it starts from a bot")
	ok(not w._bot_stale, "and is kept until something changes")
	var fresh := w._ints(0)
	w._bfs(fresh, w.pass_e, w._bot_src)
	ok(w._bot_field() == fresh, "and is the same field as working it out at once")


func test_every_rock_can_reach_its_core_in_a_run() -> void:
	# A run digs about 210 tiles. Marks far beyond that never come up.
	for id: String in ["iron", "ice", "hollow", "hive", "lava", "tide"]:
		var marks := Content.asteroid(id).thresholds
		var last_nest := mini(marks.size(), Content.asteroid(id).nests + 1 if Content.asteroid(id).stages <= 1 else marks.size())
		ok(marks[last_nest - 2] <= 270, "%s: the mark before the core is within a run (%d)" % [id, marks[last_nest - 2]])
		for i in range(1, marks.size()):
			ok(marks[i] > marks[i - 1], "%s: marks climb" % id)


func test_a_run_from_older_rules_gives_its_stakes_back() -> void:
	var m := Progress.fresh()
	m.ore = 100
	m.amber_next = 1
	m.daily = {"day": "2026-03-01", "banked": 0, "result": "flying", "streak": 4, "best_streak": 4}
	Progress.void_run(m, {"daily": "2026-03-01", "contracts": [
		{"id": "a", "cur": "ore", "stake": 50, "back": 125}, {"id": "b", "cur": "amber", "stake": 2, "back": 5}, "old"]})
	eq(int(m.ore), 150, "the ore stake is back in the bank")
	eq(int(m.amber_next), 3, "the amber stake comes with the next drop")
	ok(Progress.daily_open(m, "2026-03-01"), "the daily rock can be tried again")
	Progress.daily_begin(m, "2026-03-01")
	eq(int(m.daily.streak), 4, "and the streak is as it was")


func test_lullaby_lets_the_next_mark_pass() -> void:
	var w := World.new(11)
	w._apply_upgrade(Content.upgrade("lullaby"))
	eq(w.lull, 1, "one mark to sleep through")
	var marks := w.thresholds()
	w.tremor = marks[0] * 100
	w._check_thresholds()
	eq(w.waves_woken, 0, "the first mark woke nothing")
	w.tremor = marks[1] * 100
	w._check_thresholds()
	eq(w.waves_woken, 1, "the next one does")


func test_relics_are_rare_and_one_a_hand() -> void:
	var w := World.new(7)
	var hands := 400
	var with_relic := 0
	for i in hands:
		var hand := w._roll_offer()
		eq(hand.size(), 3, "three choices")
		var relics := 0
		for id in hand:
			if Content.upgrade(id).family == "relic":
				relics += 1
		ok(relics <= 1, "at most one relic")
		with_relic += relics
	ok(with_relic > hands * 30 / 100 and with_relic < hands * 50 / 100, "about two hands in five (%d of %d)" % [with_relic, hands])


func test_smart_bots_meet_a_wave_on_its_road() -> void:
	var w := _dug(12)
	# A sleeper walking up the shaft: the road is the shaft above it.
	w._spawn(Content.enemy("crawler"), w.entrance + 11 * W, -1)
	w.enemies[0].stun = 1000
	w.tick_once()
	var road := Bots.threat_road(w)
	ok(road[w.entrance + 6 * W] > 0 and road[w.entrance] > 0, "the road runs up the shaft to the rig")
	eq(road[w.entrance + 12 * W], 0, "and not below the sleeper")
	Bots.meet_wave(w)
	eq(w.devices.size(), 1, "a device goes down")
	var d: World.Device = w.devices[0]
	ok(Bots.cover(w, d.tile, d.def.id, road) >= Bots.MIN_COVER, "covering the road")


func test_smart_bots_pick_by_rank_and_hold_the_drill() -> void:
	eq(Bots.choose(["wide_bore", "plating", "assay"] as Array[String]), 1, "plating over the others")
	eq(Bots.choose(["backfill", "seismograph", "lullaby"] as Array[String]), 2, "a relic first")
	var w := _dug(8)
	ok(not Bots.should_hold(w), "no hold without a wave")
	w._spawn(Content.enemy("crawler"), w.entrance + 7 * W, -1)
	w.tremor = w.thresholds()[0] * 100 - 300
	ok(Bots.should_hold(w), "hold with a sleeper out and a mark two tiles off")
	w.tremor = 0
	ok(not Bots.should_hold(w), "no hold far from a mark")


func test_smart_bot_runs_replay_exactly() -> void:
	var a := Bots.play_bot(31, "spiral", 40, -1, "iron", {}, "prospector", true)
	var b := Bots.play_bot(31, "spiral", 40, -1, "iron", {}, "prospector", true)
	eq(a.state_hash(), b.state_hash(), "same seed, same smart run")
	var again: World = World.replay(a.config(), a.history)
	eq(again.state_hash(), a.state_hash(), "and its log replays to the same end")


# ------------------------------------------------------------- game center

## Plays every waiting run again, as the frames of the game would.
func _settle(center: Center) -> void:
	center.check()
	while center._task >= 0:
		OS.delay_msec(5)
		center._process(0.0)


## Today's daily rock, left alone until its window closes, or lifted off.
func _daily_run(day: String, lift: bool) -> World:
	var d := Progress.daily_for(day)
	var w := World.new(int(d.seed), String(d.asteroid), String(d.rig), Progress.daily_loadout(), {"hazard": d.hazard, "mods": d.mods})
	w.emit = false
	if lift:
		w.apply({"k": "liftoff"})
	while w.phase == "play":
		w.tick_once()
	return w


func test_center_data_fits_app_store_connect() -> void:
	var d := Center.data()
	var ids := [d.daily, d.best]
	var points := 0
	var killed: Array[String] = []
	for a: Dictionary in d.achievements:
		ok(not ids.has(a.id) and String(a.id).begins_with("com.helix.drillbot."), "%s: one id each" % a.id)
		ids.append(a.id)
		ok(int(a.points) >= 1 and int(a.points) <= 100, "%s: 1 to 100 points" % a.id)
		points += int(a.points)
		ok(String(a.name) != "" and String(a.before) != "" and String(a.after) != "", "%s: has its texts" % a.id)
		if String(a.need) == "kill":
			killed.append(String(a.kind))
	ok(points <= 1000, "no more than 1000 points in all (%d)" % points)
	for def in Content.enemies:
		if def.boss:
			ok(killed.has(def.id), "beating the %s is an achievement" % def.id)


func test_center_reads_a_run_by_playing_it_again() -> void:
	var w := Bots.play_bot(4, "comb")
	var rec: Dictionary = JSON.parse_string(JSON.stringify(RunLog.finished(w)))
	var facts := Center.judge(rec, "")
	eq([facts.get("score"), facts.get("daily")], [w.banked, false], "the score is the replay's own")
	eq(facts.earned.has("com.helix.drillbot.first_liftoff"), w.result == "lifted", "and so are the achievements")
	var richer := rec.duplicate(true)
	richer.banked = w.banked + 100
	eq(Center.judge(richer, ""), {}, "a record that claims more ore is thrown out")
	var shorter := rec.duplicate(true)
	shorter.log = shorter.log.slice(0, shorter.log.size() / 2)
	eq(Center.judge(shorter, ""), {}, "and so is one with moves missing")
	eq(Center.judge({}, ""), {}, "and an unreadable one")
	# The daily counts only as the daily.
	var day := "2026-12-20"
	var dw := _daily_run(day, false)
	var daily: Dictionary = JSON.parse_string(JSON.stringify(RunLog.finished(dw)))
	ok(Center.judge(daily, day).daily, "the day's rock with the day's kit is a daily score")
	ok(not Center.judge(daily, "2026-12-21").daily, "but not on another day")
	ok(not Center.judge(rec, day).daily, "and no other rock is")


func test_center_book_survives_a_save() -> void:
	var book := {"check": [{"file": "2026-12-20_10-00-00_seed5.json", "day": "2026-12-20"}], "best": 88,
		"daily": {"day": "2026-12-20", "score": 31}, "earned": ["com.helix.drillbot.big_haul"]}
	eq(Center.read_book(JSON.parse_string(JSON.stringify(book))), book, "what waits is kept")
	eq(Center.read_book(null), Center.fresh_book(), "an older save has nothing waiting")
	eq(Center.read_book({"check": [{"file": "../../save.json"}, {"file": "x.txt"}, 4], "best": -5,
		"daily": {"day": "soon", "score": 9}, "earned": ["made_up"]}), Center.fresh_book(), "junk is dropped")


func test_center_sends_what_waited() -> void:
	var dir := "user://test_center"
	var old_root := Storage._root
	Storage._root = dir
	DirAccess.make_dir_recursive_absolute(Storage.runs_dir())
	for name in RunLog.list():
		DirAccess.remove_absolute(Storage.runs_dir().path_join(name))
	var ids := Center.data()
	var today := Progress.today()
	var center := Center.new()
	var apple := FakeApple.new()
	center.apple = apple
	apple.others[ids.daily] = [500, 400]
	var w := Bots.play_bot(4, "comb")
	center.add_run(RunLog.save(RunLog.finished(w)), "")
	var dw := _daily_run(today, true)
	var rec := RunLog.finished(dw)
	rec.ended = "2026-12-20T10:00:01"
	center.add_run(RunLog.save(rec), today)
	center.add_streak(7)
	_settle(center)
	eq(apple.sent, [], "signed out, nothing is sent")
	eq([int(center.book.best), center.book.daily], [maxi(w.banked, dw.banked), {"day": today, "score": dw.banked}], "but the checked scores wait")
	ok(center.book.earned.has("com.helix.drillbot.daily_week"), "and a streak needs no run to show for it")
	eq(center.daily_line(), "", "nor is anything said about a leaderboard")
	# Signing in with no connection, then with one.
	apple.offline = true
	center.sign_in()
	eq(apple.sent, [], "offline, nothing goes")
	ok(not center.book.daily.is_empty() and center.daily_line().begins_with("Not sent yet"), "the daily score waits, and says so")
	apple.offline = false
	center.send()
	eq(int(apple.scores.get(ids.best, -1)), int(center.book.best), "back online, the best haul goes")
	eq(int(apple.scores.get(ids.daily, -1)), dw.banked, "and the daily")
	eq(apple.has.size(), center.book.earned.size(), "and every achievement")
	ok(center.book.daily.is_empty(), "the daily is done with")
	eq(center.daily_line(), "Rank 3 of 3 today", "and has its place")
	var count := apple.sent.size()
	center.send()
	eq(apple.sent.size(), count, "nothing is sent twice")
	# One try, one score: a second device's or a reinstalled game's is not sent.
	center.book.daily = {"day": today, "score": 999}
	center.send()
	eq([int(apple.scores[ids.daily]), center.book.daily], [dw.banked, {}], "a score already on today's board stands")
	center.free()

	# The board turned over, or the phone's date is wrong.
	var late := Center.new()
	var board := FakeApple.new()
	late.apple = board
	late.book.daily = {"day": Progress.day_before(today), "score": 60}
	late.sign_in()
	ok(late.book.daily.is_empty() and not board.scores.has(ids.daily), "yesterday's score is not put on today's board")
	late.book.daily = {"day": today, "score": 60}
	board.board_day = Progress.day_before(today)
	late.send()
	ok(not late.book.daily.is_empty() and not board.scores.has(ids.daily), "nor is one from a phone whose date is ahead of the board's")
	late.free()

	# A board that is not running says yes and keeps nothing.
	var early := Center.new()
	var idle := FakeApple.new()
	early.apple = idle
	idle.asleep = true
	early.book.daily = {"day": today, "score": 60}
	early.sign_in()
	ok(not early.book.daily.is_empty() and early.daily_line().begins_with("Sent."), "a score the board does not show is kept")
	idle.asleep = false
	early.send()
	ok(early.book.daily.is_empty() and early.daily_line() == "Rank 1 of 1 today", "and sent again until it does")
	early.free()

	# Turned down.
	var out := Center.new()
	var no := FakeApple.new()
	no.lets_in = false
	out.apple = no
	out.sign_in()
	ok(not out.signed_in and not out.signing_in and out.note != "", "a declined sign-in says how to turn it on")
	no.lets_in = true
	out.sign_in()
	ok(out.signed_in and out.note == "", "and can be tried again")
	out.free()
	for name in RunLog.list():
		DirAccess.remove_absolute(Storage.runs_dir().path_join(name))
	Storage._root = old_root


func test_the_daily_day_is_utc() -> void:
	eq(Progress.today(), Time.get_datetime_string_from_unix_time(int(Time.get_unix_time_from_system())).left(10), "today is the UTC date")


func test_the_card_filter_never_runs_away() -> void:
	# Above half the output's sample rate, Godot's filter goes to infinity and
	# silences everything. A phone's rate can drop for a headset or a call.
	for rate: float in [8000.0, 16000.0, 22050.0, 24000.0, 32000.0, 44100.0, 48000.0]:
		var safe := true
		for i in 21:
			safe = safe and Music.cutoff(i / 20.0, rate) < rate * 0.5
		ok(safe, "the filter stays under half of %d Hz, all the way behind a card" % rate)
	ok(absf(Music.cutoff(1.0, 44100.0) - Music.WALL_HZ) < 1.0, "and still muffles as far as it should")
	var m := Music.new()
	Music.set_up_buses()
	var bus := AudioServer.get_bus_index("Music")
	var before := AudioServer.get_bus_effect_count(bus)
	m._set_wall(0.5)
	var first := AudioServer.get_bus_effect(bus, 0)
	m._set_wall(1.0)
	ok(AudioServer.get_bus_effect_count(bus) == before + 1 and AudioServer.get_bus_effect(bus, 0) == first, "one filter goes on behind a card")
	m._set_wall(0.0)
	eq(AudioServer.get_bus_effect_count(bus), before, "and comes off when it closes")
	m._set_wall(0.5)
	ok(AudioServer.get_bus_effect(bus, 0) != first, "each card gets a new one")
	m._set_wall(0.0)
	m.free()


func test_music_follows_the_dig() -> void:
	var w := World.new(5, "iron")
	eq(Music.mix_for(w), {"base": 1.0, "groove": 0.0, "danger": 0.0, "boss": 0.0, "color": 1.0}, "a quiet rock has the bed and the tune")
	w.tremor = w.thresholds()[0] * 100 / 2
	var half: float = Music.mix_for(w).groove
	ok(half > 0.0 and half < 0.7, "the bass creeps in on the way to the first mark")
	w.tremor = w.thresholds()[0] * 100
	ok(absf(Music.mix_for(w).groove - 0.7) < 0.001, "and is well up when it is reached")
	var plain: World.Nest = null
	var core: World.Nest = null
	for nest in w.nests:
		if nest.core:
			core = nest
		else:
			plain = nest
	plain.state = World.AWAKE
	w.waves_woken = 1
	var out := Music.mix_for(w)
	ok(out.groove == 1.0 and out.danger == 1.0 and out.boss == 0.0 and out.color < 1.0, "a brood brings the drums, and the tune steps back")
	core.state = World.AWAKE
	eq(Music.mix_for(w).boss, 1.0, "the core brings the brass")
	core.state = World.CLEARED
	plain.state = World.CLEARED
	eq(Music.mix_for(w).danger, 0.0, "and it calms when they are dead")
	w.apply({"k": "liftoff"})
	ok(w.liftoff >= 0 and Music.mix_for(w).danger > 0.5, "leaving is tense")


func test_every_sound_is_there() -> void:
	for id in Sound.FILES:
		for path in Sound._paths(id):
			ok(ResourceLoader.exists(path), "%s exists" % path)
	var drill: AudioStreamWAV = load(Sound.MOTOR)
	eq(drill.loop_mode, AudioStreamWAV.LOOP_FORWARD, "the drill's motor loops")
	ok(not drill.stereo, "and sits in the middle")
	for a in Content.asteroids:
		var long := 0.0
		for id in Music.LAYERS:
			var song: AudioStreamOggVorbis = load(Music._layer(a.id, id))
			ok(song.loop, "%s %s loops" % [a.id, id])
			if long == 0.0:
				long = song.get_length()
			eq(song.get_length(), long, "%s %s is as long as the rest" % [a.id, id])
		ok((load(Music._place_sound(a.id)) as AudioStreamOggVorbis).loop, "%s has its ambience" % a.id)
		for kind: String in Music.FAR[a.id]:
			for i in Music.FAR_KINDS:
				ok(ResourceLoader.exists("res://audio/sfx/far_%s_%d.ogg" % [kind, i]), "far off: %s %d" % [kind, i])
	ok((load(Music._song("home")) as AudioStreamOggVorbis).loop, "the home piece loops")


class Taptic extends RefCounted:
	var starts := 0
	func start_haptic_engine() -> void:
		starts += 1


func test_haptic_engine_is_started_ahead() -> void:
	var h := Haptics.new()
	var apple := Taptic.new()
	h._apple = apple
	var w := World.new(5, "iron")
	h.reset()
	eq(apple.starts, 1, "a run starts it before the first tap")
	for i in 61 * 10:
		h.update(0.1, w)
	eq(apple.starts, 4, "and it is nudged every twenty seconds")
	h.on = false
	h.update(30.0, w)
	eq(apple.starts, 4, "but not with haptics off")
	h.on = true
	h.update(0.1, w)
	eq(apple.starts, 5, "and at once when they are turned on")


func test_recall_brings_every_drill_home() -> void:
	var w := World.new(5, "iron", "mole")
	var row := w.entrance + W
	w.apply({"k": "plan", "tiles": [row - 1, row - 2, row - 3, row - 4, row - 5]})
	w.apply({"k": "plan", "tiles": [row + 1, row + 2, row + 3, row + 4, row + 5]})
	var both := func() -> bool: return w.bots.filter(func(b: World.Bot) -> bool: return b.drill and b.dig >= 0).size() == 2
	for i in 20 * TPS:
		w.tick_once()
		if both.call():
			break
	ok(both.call(), "both drills are digging")
	w.apply({"k": "recall"})
	for b in w.bots:
		if b.drill:
			eq(b.dig, -1, "a recalled drill stops digging")


func test_last_minute_is_ready_only_when_it_will_count() -> void:
	var c := Contracts.find("last_minute")
	var w := World.new(5)
	w.apply({"k": "liftoff"})
	w.tick_once()
	eq(Contracts.status(w, c).state, "failed", "lifting off early misses it")
	for spare in [-1, 0, 1, 2]:
		w = World.new(5)
		w.window_left = int(c.n) * TPS + w.mods.lift_ticks + spare
		w.apply({"k": "liftoff"})
		w.tick_once()
		var said: String = Contracts.status(w, c).state
		run(w, w.mods.lift_ticks + 1)
		eq(w.phase, "over", "off")
		eq(said == "ready", Contracts.status(w, c).state == "done", "what it says on the way is what it pays (%d)" % spare)


func test_only_charges_that_go_off_count() -> void:
	var c := Contracts.find("use_charges")
	var w := World.new(11)
	var plan := shaft(w, 8)
	w.apply({"k": "plan", "tiles": plan})
	run(w, 20 * TPS)
	for i in 3:
		w.apply({"k": "place", "tile": plan[5], "dev": "charge"})
		w.apply({"k": "remove", "tile": plan[5]})
	eq(Contracts.status(w, c).have, 0, "placed and taken back does not count")
	w.apply({"k": "place", "tile": plan[5], "dev": "charge"})
	run(w, 4 * TPS)
	eq(Contracts.status(w, c).have, 1, "one that went off does")


func test_a_device_buried_by_your_own_charge_is_lost() -> void:
	var w := World.new(11)
	w.emit = true
	var plan := shaft(w, 8)
	w.apply({"k": "plan", "tiles": plan})
	run(w, 20 * TPS)
	w.apply({"k": "place", "tile": plan[4], "dev": "sentry"})
	w.apply({"k": "place", "tile": plan[5], "dev": "charge"})
	w.events.clear()
	var told := 0
	for i in 4 * TPS:
		w.tick_once()
		told += w.events.filter(func(ev: Dictionary) -> bool: return ev.e == "devlost").size()
		w.events.clear()
	eq(w.devices.size(), 0, "the sentry is gone")
	eq(w.devices_lost, 1, "counted once, and the charge itself not at all")
	eq(told, 1, "and announced")
	eq(Contracts.status(w, Contracts.find("no_write_offs")).state, "failed", "so the contract knows")


func test_the_hive_is_never_offered_what_does_nothing_there() -> void:
	ok(not Contracts.fits(Contracts.find("amber_tithe"), "hive"), "no contract for more amber than it holds")
	ok(Contracts.fits(Contracts.find("amber_tithe"), "iron"), "elsewhere it stands")
	ok(not Content.modifiers_for("hive").has("twin"), "no twin for its one nest")
	eq(Content.modifiers_for("ice").size(), Content.modifiers.size(), "other rocks carry any modifier")
	var pool := {"upgrades": Content.upgrades.map(func(u: Content.UpgradeDef) -> String: return u.id)}
	var hive := World.new(3, "hive", "prospector", pool)
	var iron := World.new(3, "iron", "prospector", pool)
	var seen := [0, 0]
	for i in 600:
		seen[0] += 1 if hive._roll_offer().has("lullaby") else 0
		seen[1] += 1 if iron._roll_offer().has("lullaby") else 0
	eq(seen[0], 0, "no Lullaby on the Hive")
	ok(seen[1] > 0, "Lullaby elsewhere")
	var mods: Array[String] = []
	for m in Content.modifiers:
		mods.append(String(m.id))
	var n := Progress.day_number("2026-01-01")
	var moved := 0
	for i in 800:
		var day := Time.get_date_string_from_unix_time((n + i) * 86400)
		var d := Progress.daily_for(day)
		var before := mods[Progress._mix((n + i) * 31 + 5) % mods.size()]
		ok(d.asteroid != "hive" or d.mods != ["twin"], "%s: no twin on the Hive" % day)
		if d.mods[0] != before:
			moved += 1
			ok(d.asteroid == "hive" and before == "twin", "%s: only such days changed" % day)
	ok(moved > 0, "some did (%d of 800)" % moved)


func test_amber_brought_into_a_run_called_off_comes_back() -> void:
	var m := Progress.fresh()
	Progress.void_run(m, {"brought": 6, "contracts": [{"id": "b", "cur": "amber", "stake": 2, "back": 5}]})
	eq(int(m.amber_next), 6, "what was brought, the stake being part of it")
	Progress.void_run(m, {"brought": 100, "contracts": []})
	eq(int(m.amber_next), Progress.AMBER_NEXT_CAP, "within the cap")


func test_a_resumed_run_does_not_repeat_itself() -> void:
	var w := World.new(5)
	var v := Voice.new()
	v.reset(false, w)
	ok(v.line != "", "a new run has its welcome")
	v._say("connect")
	var heard := v.said()
	run(w, TPS)
	var again := Voice.new()
	again.reset(false, w, heard)
	eq(again.line, "", "a resumed one does not")
	again._say("connect")
	eq(again.line, "", "nor the tips it has heard")
	again._say("cleared")
	ok(again.line != "", "but the ones it has not")


func test_every_notice_ships_with_the_game() -> void:
	eq(Credits.license("nunito"), FileAccess.get_file_as_string("res://fonts/OFL.txt"), "the font's license is the one it came with")
	for id: String in ["plugins", "swiftgodot"]:
		var text := Credits.license(id)
		ok(text.begins_with("Copyright (c)") and text.contains("Miguel de Icaza") and text.contains("WITHOUT WARRANTY OF ANY KIND"), "%s: notice and license" % id)
	ok(Engine.get_license_text().contains("Godot Engine contributors"), "Godot's own")
	var parts := "\n".join(Credits.parts())
	var texts := Credits.part_licenses()
	for part: Dictionary in Engine.get_copyright_info():
		ok(parts.contains(String(part.name)), "%s is credited" % part.name)
		for piece: Dictionary in part.parts:
			for holder: String in piece.copyright:
				ok(parts.contains(holder.replace("\\'", "'").replace("\\\"", "\"")), "%s: %s" % [part.name, holder])
			for id in String(piece.license).replace(" or ", " and ").split(" and "):
				ok(texts.has(id), "the text of %s is there" % id)
	for id: String in texts:
		var before := String(texts[id])
		var strip := RegEx.create_from_string("[\\s\\-=*_]+")
		eq(strip.sub(Credits.reflow(before), "", true), strip.sub(before, "", true), "%s: fitted to the card without losing a word" % id)
