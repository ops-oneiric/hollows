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
##   mastery            rock id -> hardest hazard level its core was cleared at
##   paints             ids of the paint jobs bought with ore
##   paint              the paint every rig wears, or "" for its own colors

const Content = preload("res://sim/content.gd")
const Contracts = preload("res://sim/contracts.gd")

## Contract amber waiting for the next run is capped here.
const AMBER_NEXT_CAP := 12

static var _data: Dictionary = {}
static var _paints: Array = []


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/unlocks.json"))
		assert(parsed is Dictionary, "Could not read res://data/unlocks.json")
		_data = parsed
	return _data


## The paint jobs, in shop order: {id, name, price or rock, colors, pattern}.
static func paints() -> Array:
	if _paints.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/paints.json"))
		assert(parsed is Dictionary, "Could not read res://data/paints.json")
		_paints = parsed.paints
	return _paints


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
		"mastery": {}, "paints": [], "paint": "",
		"daily": fresh_daily(),
		"full": false,
	}


## Lava, Tide and Hive rocks cost ore before the full game came with them.
## Saves from then get back what they paid: the ones the player had, not the
## ones a test unlock lent.
static func _refund_rocks(m: Dictionary, raw: Dictionary) -> void:
	var had: Variant = raw.get("asteroids")
	if raw.get("test_backup") is Dictionary:
		had = raw.test_backup.get("asteroids")
	if had is Array:
		for id: String in data().rocksOnceCost:
			if had.has(id):
				m.ore = int(m.ore) + int(data().rocksOnceCost[id])


static func fresh_daily() -> Dictionary:
	return {"day": "", "banked": 0, "result": "", "streak": 0, "best_streak": 0}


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
	if raw.get("mastery") is Dictionary:
		for id: Variant in raw.mastery:
			if id is String and Content._by_id.has("asteroid/" + id):
				var at := clampi(int(raw.mastery[id]), 0, Content.hazards.size())
				if at > 0:
					m.mastery[id] = at
	else:
		_refund_rocks(m, raw)
	if raw.get("paints") is Array:
		for id: Variant in raw.paints:
			if id is String and not m.paints.has(id) and not paint(id).is_empty():
				m.paints.append(id)
	m.paint = String(raw.get("paint", ""))
	m.full = bool(raw.get("full", false))
	if m.full:
		own_full_game(m)  # Saves from before the full game came with every rock.
	_settle(m)
	if bool(raw.get("test_closed", false)):
		m.test_closed = true
	if raw.get("test_backup") is Dictionary and not raw.test_backup.has("test_backup"):
		var b := read(raw.test_backup)
		m.test_backup = {}
		for k: String in TEST_KEYS:
			m.test_backup[k] = b[k]
	var d: Variant = raw.get("daily")
	if d is Dictionary and _is_day(String(d.get("day", ""))):
		m.daily.day = String(d.day)
		m.daily.banked = maxi(0, int(d.get("banked", 0)))
		var res := String(d.get("result", ""))
		m.daily.result = res if res in DAILY_RESULTS else "flying"
		m.daily.streak = clampi(int(d.get("streak", 0)), 0, 100000)
		m.daily.best_streak = clampi(int(d.get("best_streak", 0)), m.daily.streak, 100000)
	return m


# ---------------------------------------------------------------- daily rock

## The daily rock is the same for everyone on a calendar date: the rock type
## turns over each day through all six, and the rig, the seed and one
## modifier follow from the date. Everyone flies it with the same kit.
const DAILY_TYPES: Array[String] = ["iron", "ice", "lava", "hollow", "hive", "tide"]
const DAILY_HAZARD := 2
const DAILY_RESULTS: Array[String] = ["flying", "lifted", "ejected", "stranded", "abandoned"]


static func _is_day(day: String) -> bool:
	var re := RegEx.new()
	re.compile("^\\d{4}-\\d{2}-\\d{2}$")
	return re.search(day) != null


## Today's date in UTC, as YYYY-MM-DD: the daily rock and its leaderboard
## turn over at the same moment for everyone.
static func today() -> String:
	return Time.get_date_string_from_unix_time(int(Time.get_unix_time_from_system()) + clock_shift)


## Seconds the clock is moved by, for tests.
static var clock_shift := 0


## Days since 1970-01-01 for a YYYY-MM-DD date.
static func day_number(day: String) -> int:
	return int(Time.get_unix_time_from_datetime_string(day)) / 86400


static func day_before(day: String) -> String:
	return Time.get_date_string_from_unix_time((day_number(day) - 1) * 86400)


## A well-stirred number from an integer, the same on every device.
static func _mix(x: int) -> int:
	x = (x ^ (x >> 30)) * -4658895280553007687
	x = (x ^ (x >> 27)) * -7723592293110705685
	x = x ^ (x >> 31)
	return x & 0x7fffffffffffffff


## The daily rock for a date: {day, asteroid, seed, rig, hazard, mods}.
static func daily_for(day: String) -> Dictionary:
	Content.ensure()
	var n := day_number(day)
	var rigs: Array[String] = []
	for r in Content.rigs:
		rigs.append(r.id)
	var mods: Array[String] = []
	for m: Dictionary in Content.modifiers:
		mods.append(String(m.id))
	var rock := DAILY_TYPES[posmod(n, DAILY_TYPES.size())]
	var pick := _mix(n * 31 + 5)
	var twist := mods[pick % mods.size()]
	var fit := Content.modifiers_for(rock)
	if not fit.has(twist):
		twist = fit[pick % fit.size()]
	return {
		"day": day,
		"asteroid": rock,
		"seed": _mix(n * 7919 + 17) % 2147483647,
		# Steps one along each day, and skips one each lap of the rocks, so
		# a rock does not keep meeting the same rig.
		"rig": rigs[posmod(n + n / DAILY_TYPES.size(), rigs.size())],
		"hazard": DAILY_HAZARD,
		"mods": [twist],
	}


## The kit everyone flies the daily with: every device, the starting upgrade
## pool, no workshop tiers and no contract amber.
static func daily_loadout() -> Dictionary:
	Content.ensure()
	var devices: Array[String] = []
	for d in Content.devices:
		devices.append(d.id)
	return {"devices": devices, "upgrades": _strings(data().startUpgrades)}


## True while today's daily has not been tried.
static func daily_open(m: Dictionary, day: String) -> bool:
	return String(m.daily.day) != day


## The streak as it stands today: days in a row ending today or yesterday.
static func daily_streak(m: Dictionary, day: String) -> int:
	var last := String(m.daily.day)
	if last == day or last == day_before(day):
		return int(m.daily.streak)
	return 0


## Takes today's one try. The streak grows if yesterday's was taken too.
static func daily_begin(m: Dictionary, day: String) -> void:
	if not daily_open(m, day):
		return
	var streak := int(m.daily.streak) + 1 if String(m.daily.day) == day_before(day) else 1
	m.daily = {
		"day": day, "banked": 0, "result": "flying", "streak": streak,
		"best_streak": maxi(int(m.daily.best_streak), streak),
	}


## Records how today's try ended.
static func daily_end(m: Dictionary, day: String, banked: int, result: String) -> void:
	if String(m.daily.day) != day:
		return
	m.daily.banked = banked
	m.daily.result = result if result in DAILY_RESULTS else "flying"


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


## Contracts on offer for a drop on this asteroid type, up to three, each
## with its stake: ore from the bank, or amber the run starts with
## (`amber`). Only contracts the player can afford are offered, so with
## nothing to stake there are none. They come from different checks, one of
## each tier where it can, and while upgrades remain locked one pays one.
## Each offer is {id, cur ("ore" or "amber"), stake, back}.
static func pick_contracts(m: Dictionary, asteroid: String, amber: int = 0) -> Array[Dictionary]:
	var ore := int(m.ore)
	var offers: Array[Dictionary] = []
	for c: Dictionary in Contracts.all():
		if not Contracts.fits(c, asteroid):
			continue
		var can: Array[String] = []
		if Contracts.stake(c, "ore") <= ore:
			can.append("ore")
		if Contracts.stake(c, "amber") <= amber:
			can.append("amber")
		if can.is_empty():
			continue
		# Amber is scarcer, so it is the stake about one time in three.
		var cur := "amber" if can.size() == 1 or randi() % 3 == 0 else "ore"
		if not can.has(cur):
			cur = can[0]
		offers.append({"id": c.id, "cur": cur, "stake": Contracts.stake(c, cur), "back": Contracts.payback(c, cur)})
	offers.shuffle()
	var out: Array[Dictionary] = []
	var checks := {}
	var tiers := {}
	var take := func(o: Dictionary) -> void:
		var c := Contracts.find(o.id)
		out.append(o)
		checks[c.check] = true
		tiers[int(c.tier)] = true
	if not locked_upgrades(m).is_empty():
		for o in offers:
			if Contracts.pays_upgrade(Contracts.find(o.id)):
				take.call(o)
				break
	for spread: bool in [true, false]:
		for o in offers:
			if out.size() >= 3:
				break
			var c := Contracts.find(o.id)
			if out.has(o) or checks.has(c.check) or (spread and tiers.has(int(c.tier))):
				continue
			take.call(o)
	out.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		return int(Contracts.find(x.id).tier) < int(Contracts.find(y.id).tier))
	return out


## Sets aside a saved run that this version of the game cannot play back: its
## stakes come home, with the amber won earlier and loaded into it, and a
## daily rock can be tried again.
static func void_run(m: Dictionary, run: Dictionary) -> void:
	var amber := 0
	for o: Variant in run.get("contracts", []):
		if o is Dictionary:
			var stake := maxi(0, int(o.get("stake", 0)))
			if String(o.get("cur", "ore")) == "amber":
				amber += stake
			else:
				m.ore = int(m.ore) + stake
	# Amber stakes came out of what was loaded, so the two are not added up.
	amber = maxi(amber, int(run.get("brought", 0)))
	m.amber_next = mini(int(m.amber_next) + amber, AMBER_NEXT_CAP)
	var day := String(run.get("daily", ""))
	if day != "" and String(m.daily.day) == day:
		m.daily.day = day_before(day)
		m.daily.streak = maxi(0, int(m.daily.streak) - 1)


## Takes the stakes of the contracts the player agreed to: ore from the bank
## at once. Returns the amber to take from the run. Offers the bank cannot
## cover are dropped from `offers`.
static func take_contracts(m: Dictionary, offers: Array[Dictionary], amber: int) -> int:
	var taken := 0
	for o in offers.duplicate():
		var n := int(o.stake)
		if String(o.cur) == "amber":
			if taken + n > amber:
				offers.erase(o)
				continue
			taken += n
		else:
			if n > int(m.ore):
				offers.erase(o)
				continue
			m.ore = int(m.ore) - n
	return taken


## Pays out the contracts a run met: each one's stake back and its winnings,
## ore into the bank or amber for the next run, and for an upgrade contract a
## random locked upgrade into the pool. A contract missed keeps nothing.
## Returns one entry per contract paid: {id, ore or amber, upgrade?}.
static func pay_contracts(m: Dictionary, done: Array) -> Array[Dictionary]:
	var paid: Array[Dictionary] = []
	for o: Variant in done:
		if not o is Dictionary:
			continue
		var c := Contracts.find(String(o.get("id", "")))
		if c.is_empty():
			continue
		var entry := {"id": c.id}
		var back := int(o.get("back", 0))
		if String(o.get("cur", "ore")) == "amber":
			var before := int(m.amber_next)
			m.amber_next = mini(AMBER_NEXT_CAP, before + back)
			entry["amber"] = int(m.amber_next) - before
		else:
			m.ore = int(m.ore) + back
			entry["ore"] = back
		var locked := locked_upgrades(m)
		if Contracts.pays_upgrade(c) and not locked.is_empty():
			var u: String = locked[randi() % locked.size()]
			m.upgrades.append(u)
			entry["upgrade"] = u
		paid.append(entry)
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


## Why a rig cannot be bought or flown yet, or "" if it can: the full game,
## then its feat.
static func rig_lock(m: Dictionary, id: String) -> String:
	if rig_unlock(id).is_empty():
		return ""
	if not full_game(m):
		return "Full game"
	if not m.rigs.has(id) and not m.feats.has(id):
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


## Rocks that come with the full game, ready to fly.
static func full_game_rocks() -> Array:
	return data().fullGameRocks


## Marks the full game owned and hands over its rocks. Returns the rocks
## that are new to the player.
static func own_full_game(m: Dictionary) -> Array[String]:
	m.full = true
	if test_unlocked(m):
		own_full_game(m.test_backup)
	var given: Array[String] = []
	for id in full_game_rocks():
		if not m.asteroids.has(id):
			m.asteroids.append(id)
			given.append(id)
	return given


## Debug builds only: takes the full game back, with the rocks it gave. What
## was bought with ore stays the player's, shut until the full game is owned
## again.
static func disown_full_game(m: Dictionary) -> void:
	m.full = false
	for id in full_game_rocks():
		m.asteroids.erase(id)
	if test_unlocked(m):
		m.test_backup.full = false
		for id in full_game_rocks():
			m.test_backup.asteroids.erase(id)
	_settle(m)


## Whether a rock can be flown: opened, and, for one that is part of the full
## game, with the full game owned.
static func can_fly_rock(m: Dictionary, id: String) -> bool:
	return m.asteroids.has(id) and (full_game(m) or not full_game_rocks().has(id))


## The same for a rig.
static func can_fly_rig(m: Dictionary, id: String) -> bool:
	return m.rigs.has(id) and (full_game(m) or rig_unlock(id).is_empty())


## The rigs that can be flown, in the order they were opened.
static func open_rigs(m: Dictionary) -> Array:
	return m.rigs.filter(func(id: String) -> bool: return can_fly_rig(m, id))


## Moves a rig, paint or hazard level picked for the next drop back to one
## the player has.
static func _settle(m: Dictionary) -> void:
	if not can_fly_rig(m, String(m.rig)):
		m.rig = "prospector"
	if not owns_paint(m, String(m.paint)):
		m.paint = ""
	m.level = clampi(int(m.level), 1, int(m.hazard))
	while int(m.level) > 1 and level_lock(m, int(m.level)) != "":
		m.level = int(m.level) - 1


## Price of a purchase key: "device/<id>", "workshop/<id>", "rig/<id>" or
## "paint/<id>". 0 if not for sale.
static func price(m: Dictionary, key: String) -> int:
	var parts := key.split("/")
	if parts.size() != 2:
		return 0
	if parts[0] == "device":
		return 0 if owns_device(m, parts[1]) else device_price(parts[1])
	if parts[0] == "workshop":
		var tier := next_tier(m, parts[1])
		return int(tier.get("price", 0))
	if parts[0] == "paint":
		return 0 if m.paints.has(parts[1]) else int(paint(parts[1]).get("price", 0))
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
	elif parts[0] == "paint":
		m.paints.append(parts[1])
	elif parts[0] == "rig":
		m.rigs.append(parts[1])
	else:
		m.workshop[parts[1]] = level(m, parts[1]) + 1
	return true


# ------------------------------------------------------- mastery and paint

## The squares filled on the mastery card, out of mastery_total(). Clearing a
## rock's core fills its square for that hazard level and every easier one.
static func mastery_count(m: Dictionary) -> int:
	var n := 0
	for id: String in m.mastery:
		n += int(m.mastery[id])
	return n


static func mastery_total() -> int:
	Content.ensure()
	return Content.asteroids.size() * Content.hazards.size()


## The hardest hazard level a rock's core was cleared at, 0 for none.
static func mastery(m: Dictionary, rock: String) -> int:
	return int(m.mastery.get(rock, 0))


## A paint job by id, or an empty dictionary.
static func paint(id: String) -> Dictionary:
	for p: Dictionary in paints():
		if p.id == id:
			return p
	return {}


## The paint a rock's mastery earns; "all" is the one for every rock.
static func mastery_paint(rock: String) -> Dictionary:
	for p: Dictionary in paints():
		if String(p.get("rock", "")) == rock:
			return p
	return {}


## Whether a paint can be worn. "" is each rig's own colors. A paint with a
## `rock` is never sold: it is earned by filling that rock's row, or for
## "all" the whole card.
static func owns_paint(m: Dictionary, id: String) -> bool:
	if id == "" or m.paints.has(id):
		return true
	match String(paint(id).get("rock", "")):
		"":
			return false
		"all":
			return mastery_count(m) >= mastery_total()
		var rock:
			return mastery(m, rock) >= Content.hazards.size()


# ------------------------------------------------------------- test unlock

## What the test unlock opens, and puts back when it is turned off.
const TEST_KEYS: Array[String] = ["devices", "asteroids", "rigs", "feats", "hazard", "upgrades", "full", "mastery", "paints"]


static func test_unlocked(m: Dictionary) -> bool:
	return m.get("test_backup") is Dictionary


## Debug builds only: opens every device, rock, rig, paint, hazard level and
## upgrade, and the full game, without spending ore. What the player had is kept in
## `test_backup` for test_lock(). Ore, the workshop, runs and the daily are
## left alone.
static func test_unlock(m: Dictionary) -> void:
	if test_unlocked(m):
		return
	var backup := {}
	for k: String in TEST_KEYS:
		backup[k] = m[k].duplicate() if m[k] is Array or m[k] is Dictionary else m[k]
	m.test_backup = backup
	Content.ensure()
	for id: String in data().devices:
		if not m.devices.has(id):
			m.devices.append(id)
	for a in Content.asteroids:
		if not m.asteroids.has(a.id):
			m.asteroids.append(a.id)
	for r in Content.rigs:
		for k: String in ["rigs", "feats"]:
			if not m[k].has(r.id):
				m[k].append(r.id)
	for p: Dictionary in paints():
		if not m.paints.has(p.id):
			m.paints.append(p.id)
	m.upgrades.append_array(locked_upgrades(m))
	m.hazard = Content.hazards.size()
	m.full = true


## Puts back what the player had before test_unlock().
static func test_lock(m: Dictionary) -> void:
	if not test_unlocked(m):
		return
	var b: Dictionary = m.test_backup
	for k: String in TEST_KEYS:
		m[k] = b[k]
	m.erase("test_backup")
	_settle(m)


## Whether the player owns the full game: hazards 3 to 5, the Hollow, Lava,
## Tide and Hive rocks and the daily rock at once, and the Mole, Bastion and
## Ghost rigs to buy with ore.
static func full_game(m: Dictionary) -> bool:
	return bool(m.get("full", false))


## Why a hazard level cannot be picked, or "" if it can.
static func level_lock(m: Dictionary, level: int) -> String:
	if level > int(m.hazard):
		var nests := int(Content.hazard(level).get("openNests", 0))
		if nests > 0:
			return "Clear a core, or %d nests and lift off, at hazard %d" % [nests, level - 1]
		return "Clear a core at hazard %d" % (level - 1)
	if bool(Content.hazard(level).get("fullGame", false)) and not full_game(m):
		return "Full game"
	return ""


## Whether a run opens the level above the one it was flown at: by clearing the
## core, whatever came after, or, for a level with `openNests` in
## data/hazards.json, by clearing that many nests and lifting off.
static func opens_next(hazard: int, result: String, core: bool, nests: int) -> bool:
	if hazard >= Content.hazards.size():
		return false
	var enough := int(Content.hazard(hazard + 1).get("openNests", 0))
	return core or (enough > 0 and nests >= enough and result == "lifted")


## True until the player's first lift-off, which opens Ice.
static func learning(m: Dictionary) -> bool:
	return not m.asteroids.has("ice")


## Banks a finished run. Returns what it opened up, for the results card:
## "ice" for the Ice asteroid, "hazard" for the next hazard level,
## "feat/<rig>" for each rig feat the run did, "mastery/<rock>" for a rock's
## core cleared at a harder level than before and "paint/<id>" for each paint
## that earned. `hazard` is the level played, `core` whether its core was
## cleared, and `stats` the run's rock and its numbers for the feats (rock,
## dug, waves, woken).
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
	if hazard == int(m.hazard) and opens_next(hazard, result, core, int(stats.get("waves", 0))):
		m.hazard = hazard + 1
		news.append("hazard")
	var numbers := stats.duplicate()
	numbers.result = result
	numbers.banked = banked
	for id: String in data().get("rigs", {}):
		if not m.feats.has(id) and feat_met(rig_unlock(id).feat, numbers):
			m.feats.append(id)
			news.append("feat/" + id)
	var rock := String(stats.get("rock", ""))
	if core and rock != "" and hazard > mastery(m, rock):
		var had := paints().filter(func(p: Dictionary) -> bool: return owns_paint(m, p.id))
		m.mastery[rock] = hazard
		news.append("mastery/" + rock)
		for p: Dictionary in paints():
			if owns_paint(m, p.id) and not had.has(p):
				news.append("paint/" + String(p.id))
	return news


## Everything the workshop sells that changes how a run plays, as purchase
## keys. Paint is apart: see paint_keys().
static func shop_keys() -> Array[String]:
	var keys: Array[String] = []
	for id: String in data().devices:
		keys.append("device/" + id)
	for it: Dictionary in data().workshop:
		keys.append("workshop/" + String(it.id))
	for id: String in data().get("rigs", {}):
		keys.append("rig/" + id)
	return keys


static func paint_keys() -> Array[String]:
	var keys: Array[String] = []
	for p: Dictionary in paints():
		if p.has("price"):
			keys.append("paint/" + String(p.id))
	return keys


## What the player's ore is for now: the things that change a run, and once
## those are all bought, paint. Otherwise cheap paint would hide the goals.
static func goal_keys(m: Dictionary) -> Array[String]:
	var tools := shop_keys()
	for key in tools:
		if price(m, key) > 0:
			return tools
	return paint_keys()


## How many of those are for sale, and how many the player can afford.
static func for_sale(m: Dictionary) -> Vector2i:
	var n := 0
	var afford := 0
	for key in goal_keys(m):
		var p := price(m, key)
		if p > 0:
			n += 1
			if p <= int(m.ore):
				afford += 1
	return Vector2i(n, afford)


## The cheapest of those the player cannot afford yet, or "" when nothing is
## out of reach.
static func next_unlock(m: Dictionary) -> String:
	var best := ""
	for key in goal_keys(m):
		var p := price(m, key)
		if p > int(m.ore) and (best == "" or p < price(m, best)):
			best = key
	return best


## A purchase key's name, as the workshop shows it.
static func shop_name(key: String) -> String:
	var id := key.get_slice("/", 1)
	match key.get_slice("/", 0):
		"device":
			return Content.device(id).name
		"paint":
			return "%s paint" % paint(id).name
		"rig":
			return "%s rig" % Content.rig(id).name
	for it: Dictionary in data().workshop:
		if it.id == id:
			return String(it.name)
	return ""


static func _strings(a: Array) -> Array:
	var out := []
	for v: Variant in a:
		out.append(String(v))
	return out
