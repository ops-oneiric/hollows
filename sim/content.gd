extends RefCounted
## Content is data. Each enemy, device, upgrade, asteroid type and rig is an
## entry in a JSON file under res://data. This script loads them once and
## converts the human-friendly numbers (seconds, tiles per second) to integer
## sim units.

const C = preload("res://sim/consts.gd")

# What an enemy heads for.
const TARGET_RIG := 0
const TARGET_ORE := 1
const TARGET_DEVICE := 2
const TARGET_BOTS := 3
const TARGETS: Array[String] = ["rig", "ore", "device", "bots"]

# What a device does.
const KIND_LANE := 0
const KIND_AREA := 1
const KIND_DOOR := 2
const KIND_SLOW := 3
const KIND_CHARGE := 4
const KIND_FLAME := 5
const KIND_DECOY := 6
const KIND_REPAIR := 7
const KINDS: Array[String] = ["lane", "area", "door", "slow", "charge", "flame", "decoy", "repair"]


class EnemyDef:
	var id: String
	var name: String
	var health: int
	## Sub-tile units per tick.
	var speed_u: int
	var damage: int
	var attack_ticks: int
	var target: int
	var reach: int
	var heal_per_ore: int
	var front_armor: int
	## Percent of sentry shots a fast enemy slips past.
	var evade_lane: int
	var tremor_per_second: int
	var on_death_spawn: String
	var on_death_count: int
	var spawner_spawn: String
	var spawner_ticks: int
	var boss: bool
	## Borers dig their own straight tunnel: ticks per tile of plain rock.
	var bore_ticks: int
	## Bore worms tunnel in shrinking loops before going for the rig: ticks
	## per tile of plain rock, and how many loops.
	var loop_ticks: int
	var loop_laps: int
	## Brood guards wait in their nest until it is disturbed.
	var guard: bool
	## The rime queen: each tile she walks off freezes shut this many ticks
	## later. 0 for everyone else.
	var rime_ticks: int
	## The cinder mother: every `magma_ticks` she bursts the nearest lava
	## pocket within `magma_reach` tiles that borders a tunnel. Lava does not
	## burn her. 0 for everyone else.
	var magma_ticks: int
	var magma_reach: int
	## The undertow: its speed under the tide, as a percent of its own (0 for
	## everyone else, who wade at half speed), and the health it regains
	## each second it spends there.
	var swim_pct: int
	var swim_heal: int
	## At most this many in one wave; 0 for no limit.
	var max_per_wave: int
	var first_depth: int
	var cost: int
	var group: int
	var body: Color
	var accent: Color
	var segments: int
	var size: float


class DeviceDef:
	var id: String
	var name: String
	var power: int
	var health: int
	var build_ticks: int
	var kind: int
	var reach: int
	var damage: int
	var fire_ticks: int
	var slow_percent: int
	var collapse: int
	var single_use: bool
	## Ticks a decoy stays lit once a sleeper comes near.
	var lure_ticks: int
	## Health a repair station restores to each thing in reach, per pulse.
	var heal: int
	var hint: String


class UpgradeDef:
	var id: String
	var family: String
	var name: String
	var text: String
	var needs: String
	## A device the upgrade is about; offered only when the run can use it.
	var device: String
	## Mod name to amount.
	var add: Dictionary
	var put: Dictionary
	## Rocks it does nothing on, where it is never offered.
	var not_on: Array = []


class AsteroidDef:
	var id: String
	var name: String
	var nests: int
	var thresholds: Array[int]
	var veins_iron: int
	var veins_cobalt: int
	var veins_lumen: int
	var caverns: int
	var gas_pockets: int
	var hard_bias: int
	var ore_min: int
	var ore_max: int
	## Ore totals that split rocks of this type into thirds: below the first is
	## lean, from the second up is rich. Measured over 600 seeds.
	var ore_hint: Array[int] = []
	## Dig time as a percentage of the usual.
	var dig_pct: int
	## Ticks without traffic before an open tunnel freezes shut; 0 for never.
	var refreeze_ticks: int
	## One line on what makes this rock different, for the drop choice.
	var twist: String
	## Hollow rocks: noise level above which rock is carved into caverns (0 for
	## none), whether cavern corridors chain the nests together, and whether
	## caverns can be seen from the start.
	var cavern_cut: int = 0
	var link_nests: bool = false
	var reveal_caverns: bool = false
	## The enemy that comes out of the core nest.
	var boss: String = "matriarch"
	## The core chamber's radius (1 for 3x3), how many rich ore tiles ring it,
	## and how many times it wakes: a Hive core wakes once at every tremor mark
	## and brings its boss only on the last.
	var core_size: int = 1
	## Lava rocks: how many lava pockets are buried in the rock.
	var lava_pockets: int = 0
	## Tide rocks: ticks before the water starts to rise, ticks per row it
	## rises, rows it surges at every tremor mark, and rows below the rig's
	## that it never reaches. 0 ticks per row for no tide.
	var tide_start: int = 0
	var tide_ticks: int = 0
	var tide_surge: int = 0
	var tide_dry: int = 0
	var core_ore: int = 16
	var stages: int = 1
	## Color name to Color.
	var palette: Dictionary


class RigDef:
	var id: String
	var name: String
	## One line each for the workshop and the drop card.
	var strength: String
	var weakness: String
	## Percent of the usual tremor per tile dug.
	var tremor_pct: int
	## Percent of the usual time the drill takes to dig a tile.
	var dig_time_pct: int
	var hull: int
	var power: int
	var drill_bots: int
	var haulers: int
	var gun_range: int
	var gun_damage: int
	var gun_fire_ticks: int
	var drill_health: int
	var drill_speed_u: int
	var hauler_health: int
	var hauler_speed_u: int
	var hauler_capacity: int


static var enemies: Array[EnemyDef] = []
static var devices: Array[DeviceDef] = []
static var upgrades: Array[UpgradeDef] = []
static var asteroids: Array[AsteroidDef] = []
static var rigs: Array[RigDef] = []
## Hazard levels 1 to 5, as rows of res://data/hazards.json.
static var hazards: Array[Dictionary] = []
## Asteroid modifiers, as rows of res://data/hazards.json.
static var modifiers: Array[Dictionary] = []
static var _by_id: Dictionary = {}


## The ids of the modifiers a rock can carry. Twin nests needs more than one
## nest, so the Hive never has it.
static func modifiers_for(asteroid_id: String) -> Array[String]:
	ensure()
	var out: Array[String] = []
	for m in modifiers:
		if not (m.get("notOn", []) as Array).has(asteroid_id):
			out.append(String(m.id))
	return out


static var _loaded := false


## Loads every data file. Safe to call again. Call it once on the main thread
## before running worlds on worker threads.
static func ensure() -> void:
	if _loaded:
		return
	for e: Dictionary in _read("enemies"):
		var d := EnemyDef.new()
		d.id = e.id
		d.name = e.name
		d.health = int(e.health)
		d.speed_u = _speed_u(e.speed)
		d.damage = int(e.damage)
		d.attack_ticks = C.secs(e.attackSeconds)
		d.target = TARGETS.find(e.target)
		d.reach = int(e.get("range", 0))
		d.heal_per_ore = int(e.get("healPerOre", 0))
		d.front_armor = int(e.get("frontArmor", 0))
		d.evade_lane = int(e.get("evadeLane", 0))
		d.tremor_per_second = int(e.get("tremorPerSecond", 0))
		if e.has("onDeath"):
			d.on_death_spawn = e.onDeath.spawn
			d.on_death_count = int(e.onDeath.count)
		if e.has("spawner"):
			d.spawner_spawn = e.spawner.spawn
			d.spawner_ticks = C.secs(e.spawner.everySeconds)
		d.boss = bool(e.get("boss", false))
		if e.has("bore"):
			d.bore_ticks = C.secs(e.bore.secondsPerTile)
		if e.has("loop"):
			d.loop_ticks = C.secs(e.loop.secondsPerTile)
			d.loop_laps = int(e.loop.laps)
		d.guard = bool(e.get("guard", false))
		if e.has("rime"):
			d.rime_ticks = C.secs(e.rime.freezeSeconds)
		if e.has("magma"):
			d.magma_ticks = C.secs(e.magma.everySeconds)
			d.magma_reach = int(e.magma.reach)
		if e.has("swim"):
			d.swim_pct = int(e.swim.speedPercent)
			d.swim_heal = int(e.swim.healPerSecond)
		d.max_per_wave = int(e.get("maxPerWave", 0))
		d.first_depth = int(e.firstDepth)
		d.cost = int(e.cost)
		d.group = int(e.get("group", 1))
		d.body = Color(String(e.look.body))
		d.accent = Color(String(e.look.accent))
		d.segments = int(e.look.segments)
		d.size = float(e.look.size)
		assert(d.target >= 0, "Unknown target for enemy %s" % d.id)
		enemies.append(d)
		_by_id["enemy/" + d.id] = d
	for e: Dictionary in _read("devices"):
		var d := DeviceDef.new()
		d.id = e.id
		d.name = e.name
		d.power = int(e.power)
		d.health = int(e.health)
		d.build_ticks = C.secs(e.get("buildSeconds", 0))
		d.kind = KINDS.find(e.kind)
		d.reach = int(e.get("range", 0))
		d.damage = int(e.get("damage", 0))
		d.fire_ticks = C.secs(e.get("fireSeconds", 0))
		d.slow_percent = int(e.get("slowPercent", 0))
		d.collapse = int(e.get("collapse", 0))
		d.single_use = bool(e.get("singleUse", false))
		d.lure_ticks = C.secs(e.get("lureSeconds", 0))
		d.heal = int(e.get("heal", 0))
		d.hint = e.get("hint", "")
		assert(d.kind >= 0, "Unknown kind for device %s" % d.id)
		devices.append(d)
		_by_id["device/" + d.id] = d
	for e: Dictionary in _read("upgrades"):
		var d := UpgradeDef.new()
		d.id = e.id
		d.family = e.family
		d.name = e.name
		d.text = e.text
		d.needs = e.get("needs", "")
		d.device = e.get("device", "")
		d.add = _mods(e.get("add", {}))
		d.put = _mods(e.get("set", {}))
		d.not_on = e.get("notOn", [])
		upgrades.append(d)
		_by_id["upgrade/" + d.id] = d
	for e: Dictionary in _read("asteroids"):
		var d := AsteroidDef.new()
		d.id = e.id
		d.name = e.name
		d.nests = int(e.nests)
		for t: float in e.thresholds:
			d.thresholds.append(int(t))
		d.veins_iron = int(e.veins.iron)
		d.veins_cobalt = int(e.veins.cobalt)
		d.veins_lumen = int(e.veins.lumen)
		d.caverns = int(e.caverns)
		d.gas_pockets = int(e.gasPockets)
		d.hard_bias = int(e.hardBias)
		d.ore_min = int(e.oreValueRange[0])
		d.ore_max = int(e.oreValueRange[1])
		for v: float in e.get("oreHint", [d.ore_min, d.ore_max]):
			d.ore_hint.append(int(v))
		d.dig_pct = int(e.get("digPercent", 100))
		d.refreeze_ticks = C.secs(e.get("refreezeSeconds", 0))
		d.twist = e.get("twist", "")
		d.cavern_cut = int(e.get("cavernCut", 0))
		d.link_nests = bool(e.get("linkNests", false))
		d.reveal_caverns = bool(e.get("revealCaverns", false))
		d.boss = String(e.get("boss", "matriarch"))
		d.core_size = int(e.get("coreSize", 1))
		d.lava_pockets = int(e.get("lavaPockets", 0))
		if e.has("tide"):
			d.tide_start = C.secs(e.tide.startSeconds)
			d.tide_ticks = C.secs(e.tide.riseSeconds)
			d.tide_surge = int(e.tide.surgeRows)
			d.tide_dry = int(e.tide.dryRows)
		d.core_ore = int(e.get("coreOre", 16))
		d.stages = int(e.get("stages", 1))
		for k: String in e.palette:
			d.palette[k] = Color(String(e.palette[k]))
		asteroids.append(d)
		_by_id["asteroid/" + d.id] = d
	for e: Dictionary in _read("rigs"):
		var d := RigDef.new()
		d.id = e.id
		d.name = e.name
		d.strength = String(e.get("strength", ""))
		d.weakness = String(e.get("weakness", ""))
		d.tremor_pct = int(e.get("tremorPct", 100))
		d.dig_time_pct = int(e.drill.get("digTimePct", 100))
		d.hull = int(e.hull)
		d.power = int(e.power)
		d.drill_bots = int(e.drillBots)
		d.haulers = int(e.haulers)
		d.gun_range = int(e.gun.range)
		d.gun_damage = int(e.gun.damage)
		d.gun_fire_ticks = C.secs(e.gun.fireSeconds)
		d.drill_health = int(e.drill.health)
		d.drill_speed_u = _speed_u(e.drill.speed)
		d.hauler_health = int(e.hauler.health)
		d.hauler_speed_u = _speed_u(e.hauler.speed)
		d.hauler_capacity = int(e.hauler.capacity)
		rigs.append(d)
		_by_id["rig/" + d.id] = d
	var haz: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/hazards.json"))
	assert(haz is Dictionary, "Could not read res://data/hazards.json")
	for row: Dictionary in haz.levels:
		hazards.append(row)
	for row: Dictionary in haz.modifiers:
		modifiers.append(row)
		_by_id["modifier/" + String(row.id)] = row
	_loaded = true


static func enemy(id: String) -> EnemyDef:
	return _find("enemy/" + id)


static func device(id: String) -> DeviceDef:
	return _find("device/" + id)


static func upgrade(id: String) -> UpgradeDef:
	return _find("upgrade/" + id)


static func asteroid(id: String) -> AsteroidDef:
	return _find("asteroid/" + id)


static func rig(id: String) -> RigDef:
	return _find("rig/" + id)


## The row for a hazard level, clamped to 1-5.
static func hazard(level: int) -> Dictionary:
	ensure()
	return hazards[clampi(level, 1, hazards.size()) - 1]


static func modifier(id: String) -> Dictionary:
	return _find("modifier/" + id)


## An asteroid type with the generation side of its modifiers applied: Dense,
## Gassy and Light sleepers change the rock itself. Returns the shared
## definition untouched when no modifier changes it.
static func rock(id: String, mod_ids: Array) -> AsteroidDef:
	var base := asteroid(id)
	var hard := 0
	var ore_pct := 100
	var gas_pct := 100
	var mark_pct := 100
	for m: Variant in mod_ids:
		var row := modifier(String(m))
		hard += int(row.get("hardBias", 0))
		ore_pct = (ore_pct * int(row.get("orePlacedPct", 100))) / 100
		gas_pct = (gas_pct * int(row.get("gasPct", 100))) / 100
		mark_pct = (mark_pct * int(row.get("thresholdPct", 100))) / 100
	if hard == 0 and ore_pct == 100 and gas_pct == 100 and mark_pct == 100:
		return base
	var d := AsteroidDef.new()
	for prop in ["id", "name", "nests", "caverns", "dig_pct", "refreeze_ticks", "twist", "palette",
			"cavern_cut", "link_nests", "reveal_caverns", "boss", "core_size", "core_ore", "stages", "lava_pockets",
			"tide_start", "tide_ticks", "tide_surge", "tide_dry"]:
		d.set(prop, base.get(prop))
	d.hard_bias = base.hard_bias + hard
	d.gas_pockets = (base.gas_pockets * gas_pct) / 100
	d.veins_iron = (base.veins_iron * ore_pct + 50) / 100
	d.veins_cobalt = (base.veins_cobalt * ore_pct + 50) / 100
	d.veins_lumen = (base.veins_lumen * ore_pct + 50) / 100
	d.ore_min = (base.ore_min * ore_pct) / 100
	d.ore_max = (base.ore_max * ore_pct) / 100
	for v in base.ore_hint:
		d.ore_hint.append((v * ore_pct) / 100)
	for t in base.thresholds:
		d.thresholds.append((t * mark_pct) / 100)
	return d


static func _find(key: String) -> Variant:
	ensure()
	assert(_by_id.has(key), "Unknown content: " + key)
	return _by_id[key]


static func _read(file: String) -> Array:
	var path := "res://data/%s.json" % file
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	assert(parsed is Array, "Could not read " + path)
	return parsed


static func _speed_u(tiles_per_second: float) -> int:
	return roundi(tiles_per_second * 100.0)


## Upgrade files name mods in camelCase; the sim's fields are snake_case.
static func _mods(raw: Dictionary) -> Dictionary:
	var out := {}
	for k: String in raw:
		out[k.to_snake_case()] = int(raw[k])
	return out
