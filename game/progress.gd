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
	if raw.get("workshop") is Dictionary:
		for item: Dictionary in data().workshop:
			m.workshop[item.id] = clampi(int(raw.workshop.get(item.id, 0)), 0, item.tiers.size())
	return m


## What the next run starts with, for World.new.
static func loadout(m: Dictionary) -> Dictionary:
	var out := {"devices": m.devices.duplicate()}
	for item: Dictionary in data().workshop:
		var level := int(m.workshop.get(item.id, 0))
		if level > 0:
			out[item.id] = int(item.tiers[level - 1].value)
	return out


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


## Price of a purchase key: "device/<id>" or "workshop/<id>". 0 if not for sale.
static func price(m: Dictionary, key: String) -> int:
	var parts := key.split("/")
	if parts.size() != 2:
		return 0
	if parts[0] == "device":
		return 0 if owns_device(m, parts[1]) else device_price(parts[1])
	if parts[0] == "workshop":
		var tier := next_tier(m, parts[1])
		return int(tier.get("price", 0))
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
	else:
		m.workshop[parts[1]] = level(m, parts[1]) + 1
	return true


## Banks a finished run. Returns what it opened up, for the results card.
static func bank_run(m: Dictionary, banked: int, result: String) -> Array[String]:
	m.bank = int(m.bank) + banked
	m.ore = int(m.ore) + banked
	m.runs = int(m.runs) + 1
	m.best = maxi(int(m.best), banked)
	var news: Array[String] = []
	if result == "lifted" and not m.asteroids.has("ice"):
		m.asteroids.append("ice")
		news.append("ice")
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
