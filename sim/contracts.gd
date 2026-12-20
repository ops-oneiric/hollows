extends RefCounted
## Contracts: optional jobs from named clients, three to a run. Each one is a
## test of the run's statistics, so it needs nothing from the client but the
## finished (or running) world. The templates are in res://data/contracts.json.

const C = preload("res://sim/consts.gd")
const Content = preload("res://sim/content.gd")

static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/contracts.json"))
		assert(parsed is Dictionary, "Could not read res://data/contracts.json")
		_data = parsed
	return _data


static func all() -> Array:
	return data().contracts


static func find(id: String) -> Dictionary:
	for c: Dictionary in all():
		if c.id == id:
			return c
	return {}


static func client(c: Dictionary) -> Dictionary:
	return data().clients[c.client]


## The goal with its numbers filled in.
static func goal(c: Dictionary) -> String:
	return String(c.goal).replace("{n}", str(int(c.get("n", 0)))).replace("{m}", str(int(c.get("m", 0))))


static func pays_upgrade(c: Dictionary) -> bool:
	return c.reward is String and c.reward == "upgrade"


static func amber(c: Dictionary) -> int:
	return 0 if pays_upgrade(c) else int(c.reward.get("amber", 0))


## Whether a contract can be offered on this asteroid type.
static func fits(c: Dictionary, asteroid: String) -> bool:
	return not c.has("asteroid") or c.asteroid == asteroid


## Where a contract stands in a world:
##   have, need   progress toward the number in the goal
##   state        "open", "ready" (met; counts on lift-off), "done" or "failed"
static func status(w: RefCounted, c: Dictionary) -> Dictionary:
	var n := int(c.get("n", 1))
	var m := int(c.get("m", 0))
	var over: bool = w.phase == "over"
	var lifted: bool = w.result == "lifted"
	var have := 0
	var need := n
	var met := false
	var lift := true   # Counts only if the rig lifts off.
	var broken := false  # Can no longer be met.
	match String(c.check):
		"hold":
			have = w.hold_count[int(c.kind)]
			met = have >= n
		"dug":
			have = w.stat_dug
			met = have >= n
			lift = false
		"haulers_safe":
			have = w.stat_waves
			met = have >= n
			broken = w.haulers_lost > 0
		"hull":
			have = maxi(0, (w.hull * 100) / w.hull_max)
			met = have >= n
		"core":
			have = 1 if w.core_cleared() else 0
			need = 1
			met = have >= 1
			lift = false
		"kills_of":
			have = int(w.kills_by.get(String(c.kind), 0))
			met = have >= n
			lift = false
		"kills":
			have = w.stat_kills
			met = have >= n
			lift = false
		"dug_into":
			have = w.nests_dug_into
			met = have >= n
		"thawed":
			have = w.thawed
			met = have >= n
			lift = false
		"devices_safe":
			have = w.stat_waves
			met = have >= n
			lift = false
			broken = w.devices_lost > 0
		"drill_safe":
			have = w.stat_waves
			met = have >= n
			broken = w.drills_lost > 0
		"light_touch":
			have = w.hold_value()
			need = m
			met = have >= m
			broken = w.stat_dug > n
		"placed_lift":
			have = int(w.placed_by.get(String(c.kind), 0))
			met = have >= n
		"amber":
			have = w.amber_earned
			met = have >= n
			lift = false
		"banked":
			have = w.banked if over else w.hold_value()
			met = have >= n
		"without":
			have = w.stat_waves
			met = have >= n
			lift = false
			broken = int(w.placed_by.get(String(c.kind), 0)) > 0
		"few_devices":
			have = w.stat_waves
			met = have >= n
			lift = false
			broken = w.most_devices > m
		"no_scan":
			have = w.hold_value()
			need = m
			met = have >= m
			broken = w.scans_used > 0
		"early":
			have = w.hold_value()
			need = m
			var left: int = w.lift_left if w.lift_left >= 0 else w.window_left
			met = have >= m and left >= n * C.TPS
			broken = left < n * C.TPS
		"nests":
			have = w.stat_waves
			met = have >= n
			lift = false
		"late":
			have = w.window_left / C.TPS
			met = w.liftoff >= 0 or over
			if over:
				met = w.window_left <= n * C.TPS
		_:
			assert(false, "Unknown contract check: " + String(c.check))
	var state := "open"
	if broken:
		state = "failed"
	elif met and (not lift or lifted):
		state = "done"
	elif met:
		state = "ready"
	if over and state != "done":
		state = "failed"
	var counted := not ["hull", "core", "late", "dug_into"].has(String(c.check))
	return {"have": have, "need": need, "state": state, "lift": lift, "counted": counted}
