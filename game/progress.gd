extends RefCounted
## What the player keeps between runs: banked ore, unlocks and the workshop.
##
## Banked ore buys new options (devices) and a few small rig bonuses. Ore is
## never sold, and the workshop bonuses stay small, so a veteran and a new
## player with the same loadout have nearly the same strength. Prices live in
## res://data/unlocks.json.
##
## The meta dictionary, as saved:
##   bank, runs, best   lifetime totals (ints)
##   ore                ore left to spend
##   devices            device ids the player owns
##   asteroids          asteroid types the player can drop on
##   workshop           workshop item id -> tiers bought
##   hazard             highest hazard level open (1 to 5)
##   level              hazard level picked for the next drop
##   upgrades           upgrade ids in the pool runs draw from
##   amber_next         amber from contracts, paid at the start of the next run
##   rigs               rig ids the player owns
##   feats              rig ids whose feat the player has done
##   rig                rig picked for the next drop

const Content = preload("res://sim/content.gd")
const Contracts = preload("res://sim/contracts.gd")

## Contract amber waiting for the next run is capped here.
const AMBER_NEXT_CAP := 6

## Hazard levels 3 to 5 belong to the $4.99 unlock. The purchase is not built
## yet, so the prototype owns it; the gate is in place for when it is.
const PROTOTYPE_OWNS_FULL_GAME := true

static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/unlocks.json"))
		assert(parsed is Dictionary, "Could not read res://data/unlocks.json")
		_data = parsed
	return _data


static func fresh() -> Dictionary:
	return {
		"bank": 0, "runs": 0, "best": 0, "ore": 0,
		"devices": _strings(data().startDevices),
		"asteroids": _strings(data().startAsteroids),
		"workshop": {},
		"hazard": 1, "level": 1,
		"upgrades": _strings(data().startUpgrades),
		"amber_next": 0,
		"rigs": ["prospector"], "feats": [], "rig": "prospector",
	}


## Reads saved meta, filling in what an older save did not have.
static func read(raw: Variant) -> Dictionary:
	var m := fresh()
	if not raw is Dictionary:
		return m
	for k: String in ["bank", "runs", "best"]:
		m[k] = maxi(0, int(raw.get(k, 0)))
	# Saves from before ore could be spent: everything banked is still there.
	m.ore = maxi(0, int(raw.get("ore", m.bank)))
	if raw.get("devices") is Array:
		for id: Variant in raw.devices:
			if id is String and not m.devices.has(id) and data().devices.has(id):
				m.devices.append(id)
	if raw.get("asteroids") is Array:
		for id: Variant in raw.asteroids:
			if id is String and not m.asteroids.has(id):
				m.asteroids.append(id)
	elif m.runs > 0 and not m.asteroids.has("ice"):
		# Testers from before the unlock track have flown already.
		m.asteroids.append("ice")
	if raw.get("upgrades") is Array:
		Content.ensure()
		for id: Variant in raw.upgrades:
			if id is String and not m.upgrades.has(id) and Content._by_id.has("upgrade/" + id):
				m.upgrades.append(id)
	m.amber_next = clampi(int(raw.get("amber_next", 0)), 0, AMBER_NEXT_CAP)
	Content.ensure()
	for key: String in ["rigs", "feats"]:
		if raw.get(key) is Array:
			for id: Variant in raw[key]:
				if id is String and not m[key].has(id) and Content._by_id.has("rig/" + id):
					m[key].append(id)
	var picked := String(raw.get("rig", "prospector"))
	m.rig = picked if m.rigs.has(picked) else "prospector"
	m.hazard = clampi(int(raw.get("hazard", 1)), 1, 5)
	m.level = clampi(int(raw.get("level", 1)), 1, m.hazard)
	if raw.get("workshop") is Dictionary:
		for item: Dictionary in data().workshop:
			m.workshop[item.id] = clampi(int(raw.workshop.get(item.id, 0)), 0, item.tiers.size())
	return m


## What the next run starts with, for World.new.
static func loadout(m: Dictionary) -> Dictionary:
	var out := {"devices": m.devices.duplicate(), "upgrades": m.upgrades.duplicate()}
	for item: Dictionary in data().workshop:
		var level := int(m.workshop.get(item.id, 0))
		if level > 0:
			out[item.id] = int(item.tiers[level - 1].value)
	var bonus := int(m.get("amber_next", 0))
	if bonus > 0:
		out["amber"] = int(out.get("amber", 0)) + bonus
	return out


## Upgrades not yet in the pool, in data order.
static func locked_upgrades(m: Dictionary) -> Array[String]:
	Content.ensure()
	var out: Array[String] = []
	for u in Content.upgrades:
		if not m.upgrades.has(u.id):
			out.append(u.id)
	return out


## Three contracts for a run on this asteroid type: from three different
## clients, and while upgrades remain locked, at least one that pays one.
static func pick_contracts(m: Dictionary, asteroid: String) -> Array[String]:
	var pool: Array = Contracts.all().filter(func(c: Dictionary) -> bool: return Contracts.fits(c, asteroid))
	pool.shuffle()
	var out: Array[String] = []
	var clients := {}
	var want_upgrade := not locked_upgrades(m).is_empty()
	if want_upgrade:
		for c: Dictionary in pool:
			if Contracts.pays_upgrade(c):
				out.append(c.id)
				clients[c.client] = true
				break
	for c: Dictionary in pool:
		if out.size() >= 3:
			break
		if not clients.has(c.client) and not out.has(c.id):
			out.append(c.id)
			clients[c.client] = true
	out.shuffle()
	return out


## Pays out the contracts a run completed. Upgrade rewards add a random locked
## upgrade to the pool, or 2 amber once the pool is full; amber waits for the
## next run. Returns one entry per contract paid: {id, upgrade} or {id, amber}.
static func pay_contracts(m: Dictionary, done: Array) -> Array[Dictionary]:
	var paid: Array[Dictionary] = []
	for id: Variant in done:
		var c := Contracts.find(String(id))
		if c.is_empty():
			continue
		var locked := locked_upgrades(m)
		if Contracts.pays_upgrade(c) and not locked.is_empty():
			var u: String = locked[randi() % locked.size()]
			m.upgrades.append(u)
			paid.append({"id": c.id, "upgrade": u})
		else:
			var gain := Contracts.amber(c) if not Contracts.pays_upgrade(c) else 2
			m.amber_next = mini(AMBER_NEXT_CAP, int(m.amber_next) + gain)
			paid.append({"id": c.id, "amber": gain})
	return paid


static func device_price(id: String) -> int:
	return int(data().devices.get(id, 0))


static func owns_device(m: Dictionary, id: String) -> bool:
	return m.devices.has(id)


## The workshop item with this id, or an empty dictionary.
static func item(id: String) -> Dictionary:
	for it: Dictionary in data().workshop:
		if it.id == id:
			return it
	return {}


static func level(m: Dictionary, id: String) -> int:
	return int(m.workshop.get(id, 0))


## The next tier of a workshop item, or an empty dictionary when maxed out.
static func next_tier(m: Dictionary, id: String) -> Dictionary:
	var it := item(id)
	var lv := level(m, id)
	return it.tiers[lv] if not it.is_empty() and lv < it.tiers.size() else {}


## A rig's price and feat, as in unlocks.json, or an empty dictionary.
static func rig_unlock(id: String) -> Dictionary:
	return data().get("rigs", {}).get(id, {})


## Why a rig cannot be bought yet, or "" if it can (or is owned): the full
## game, then its feat.
static func rig_lock(m: Dictionary, id: String) -> String:
	if m.rigs.has(id):
		return ""
	if not full_game(m):
		return "Full game"
	if not m.feats.has(id):
		return "Feat first"
	return ""


## Whether a finished run's numbers meet a feat: `min` and `max` hold run
## numbers (dug, waves, woken, banked), and the run must have lifted off.
static func feat_met(feat: Dictionary, stats: Dictionary) -> bool:
	if String(stats.get("result", "")) != "lifted":
		return false
	for k: String in feat.get("min", {}):
		if int(stats.get(k, 0)) < int(feat.min[k]):
			return false
	for k: String in feat.get("max", {}):
		if int(stats.get(k, 0)) > int(feat.max[k]):
			return false
	return true


static func asteroid_price(id: String) -> int:
	return int(data().get("asteroids", {}).get(id, 0))


## Price of a purchase key: "device/<id>", "workshop/<id>" or "asteroid/<id>".
## 0 if not for sale. Rocks bought with ore are part of the full game.
static func price(m: Dictionary, key: String) -> int:
	var parts := key.split("/")
	if parts.size() != 2:
		return 0
	if parts[0] == "device":
		return 0 if owns_device(m, parts[1]) else device_price(parts[1])
	if parts[0] == "workshop":
		var tier := next_tier(m, parts[1])
		return int(tier.get("price", 0))
	if parts[0] == "asteroid":
		return 0 if m.asteroids.has(parts[1]) or not full_game(m) else asteroid_price(parts[1])
	if parts[0] == "rig":
		var unlock := rig_unlock(parts[1])
		if unlock.is_empty() or m.rigs.has(parts[1]) or rig_lock(m, parts[1]) != "":
			return 0
		return int(unlock.price)
	return 0


## Buys one thing with spendable ore. Returns false and changes nothing if the
## player cannot afford it or it is not for sale.
static func buy(m: Dictionary, key: String) -> bool:
	var cost := price(m, key)
	if cost <= 0 or int(m.ore) < cost:
		return false
	m.ore = int(m.ore) - cost
	var parts := key.split("/")
	if parts[0] == "device":
		m.devices.append(parts[1])
	elif parts[0] == "asteroid":
		m.asteroids.append(parts[1])
	elif parts[0] == "rig":
		m.rigs.append(parts[1])
	else:
		m.workshop[parts[1]] = level(m, parts[1]) + 1
	return true


## Whether the player owns the full game (hazard 3 to 5, later Hollow and Hive).
static func full_game(m: Dictionary) -> bool:
	return PROTOTYPE_OWNS_FULL_GAME or bool(m.get("full", false))


## Why a hazard level cannot be picked, or "" if it can.
static func level_lock(m: Dictionary, level: int) -> String:
	if level > int(m.hazard):
		return "Clear a core at hazard %d" % (level - 1)
	if bool(Content.hazard(level).get("fullGame", false)) and not full_game(m):
		return "Full game"
	return ""


## Banks a finished run. Returns what it opened up, for the results card:
## "ice" for the Ice asteroid, "hazard" for the next hazard level, and
## "feat/<rig>" for each rig feat the run did. `hazard` is the level played,
## `core` whether its core was cleared, and `stats` the run's numbers for the
## feats (dug, waves, woken).
static func bank_run(m: Dictionary, banked: int, result: String, hazard: int = 1, core: bool = false, stats: Dictionary = {}) -> Array[String]:
	m.bank = int(m.bank) + banked
	m.ore = int(m.ore) + banked
	m.runs = int(m.runs) + 1
	m.best = maxi(int(m.best), banked)
	var news: Array[String] = []
	if result == "lifted" and not m.asteroids.has("ice"):
		m.asteroids.append("ice")
		news.append("ice")
	Content.ensure()
	if core and hazard == int(m.hazard) and hazard < Content.hazards.size():
		m.hazard = hazard + 1
		news.append("hazard")
	var numbers := stats.duplicate()
	numbers.result = result
	numbers.banked = banked
	for id: String in data().get("rigs", {}):
		if not m.feats.has(id) and feat_met(rig_unlock(id).feat, numbers):
			m.feats.append(id)
			news.append("feat/" + id)
	return news


## How many things are for sale, and how many of those the player can afford.
static func for_sale(m: Dictionary) -> Vector2i:
	var n := 0
	var afford := 0
	var keys: Array[String] = []
	for id: String in data().devices:
		keys.append("device/" + id)
	for it: Dictionary in data().workshop:
		keys.append("workshop/" + String(it.id))
	for id: String in data().get("asteroids", {}):
		keys.append("asteroid/" + id)
	for id: String in data().get("rigs", {}):
		keys.append("rig/" + id)
	for key in keys:
		var p := price(m, key)
		if p > 0:
			n += 1
			if p <= int(m.ore):
				afford += 1
	return Vector2i(n, afford)


static func _strings(a: Array) -> Array:
	var out := []
	for v: Variant in a:
		out.append(String(v))
	return out
