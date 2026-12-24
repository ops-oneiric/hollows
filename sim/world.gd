extends RefCounted
## The run simulation: a deterministic state machine on a 36 x 56 grid.
##
## Rules of this file:
##   - Integer math only. No randf, no clocks, no floating point state.
##   - All change comes from tick_once() or from a logged command passed to
##     apply().
##   - A run can be rebuilt exactly from its config and its command log.
##
## Nothing in here touches nodes or drawing, so the same code runs in the game
## and headless for tests and the balance simulation.

const C = preload("res://sim/consts.gd")
const Content = preload("res://sim/content.gd")
const Gen = preload("res://sim/gen.gd")
const Rng = preload("res://sim/rng.gd")

const W := C.W
const H := C.H
const N := C.N
const TPS := C.TPS
const UNIT := C.UNIT
const INF := C.INF
const OPEN := C.OPEN

# Nest states.
const DORMANT := 0
const STIRRING := 1
const AWAKE := 2
const CLEARED := 3

## Counts changes to the rules a run is played by. A saved run is a seed and a
## log of commands, so it only comes back as itself under the rules it began
## with. Raise this with any change that alters tests/golden.txt, which is
## all Iron, or that alters how another rock is made or played.
const RULES := 4

# Wave strength budget. Each enemy has a cost; a nest spends its budget on
# enemies its depth allows. These are the main difficulty dials.
const WAVE_BASE := 10
const WAVE_PER_DEPTH := 8
const WAVE_PER_WAVE := 1
const WAVE_CORE_BONUS := 10
## The guided drop's broods, as a share of the usual.
const GENTLE_WAVE_PCT := 60

const SCAN_RADIUS := 9
## A long straight tunnel is a fast road: after this many steps without a
## turn, sleepers move this much faster, until the next bend.
const STRAIGHT_RUN := 3
const STRAIGHT_BONUS := 50
## A lit decoy pulls in sleepers this many steps away.
const DECOY_REACH := 8
const SCAN_TICKS := 20 * TPS
const GAS_DAMAGE := 40
## Ticks a brood needs to chew through each tile type.
const BREACH_TICKS: Array[int] = [12, 6, 12, 24, 12, 12, 12, 12, 12, 12, 12, 6, 12, 12]
## Route cost of each tile type for a breach. 0 means it cannot pass.
const BREACH_COST: Array[int] = [0, 2, 4, 8, 4, 4, 4, 12, 1, 0, 6, 2, 12, 0]

const BIG := 1 << 30
const SHOCK_RADIUS := 6
const SHOCK_TICKS := 3 * TPS
const FAULT_DAMAGE := 80
const RELIC_PCT := 40
## Lava: how many tiles a pocket floods, ticks for it to run one tile, ticks a
## tile stays molten, and what it does to a sleeper or device it reaches.
const LAVA_VOLUME := 10
const LAVA_STEP := 4
const LAVA_HOT := 12 * TPS
const LAVA_BURN := 70
const LAVA_DEVICE := 50
const LAVA_BURST: Array[int] = [0, 1, 2, 3]
const LAVA_RUN: Array[int] = [2, 1, 3]
## Sleepers wade through the tide at this percent of their speed, unless
## they swim.
const WADE_PCT := 50
## Cosine and sine for 32 steps round a circle, times 1000. Integers, so the
## same on every device.
const COS32: Array[int] = [1000, 981, 924, 831, 707, 556, 383, 195, 0, -195, -383, -556, -707, -831, -924, -981, -1000, -981, -924, -831, -707, -556, -383, -195, 0, 195, 383, 556, 707, 831, 924, 981]
const SIN32: Array[int] = [0, 195, 383, 556, 707, 831, 924, 981, 1000, 981, 924, 831, 707, 556, 383, 195, 0, -195, -383, -556, -707, -831, -924, -981, -1000, -981, -924, -831, -707, -556, -383, -195]


class Mover:
	var tile: int
	## Tile being moved into, or -1 when standing.
	var next: int = -1
	## Progress toward next, 0..UNIT.
	var prog: int = 0
	## Last direction moved (index into DX/DY).
	var dir: int = 0


class Enemy extends Mover:
	var id: int
	var def: Content.EnemyDef
	var hp: int
	var hp_max: int
	var cd: int
	var nest: int
	var spawn_cd: int
	var slowed: bool = false
	## Ticks left stunned by the rig's shockwave.
	var stun: int = 0
	## Steps taken in a straight line without turning.
	var run: int = 0
	## Brood guards: the nest they guard, and whether it has been disturbed.
	var home: int = -1
	var roused: bool = false
	## Borers: ticks spent on the tile being dug.
	var dig: int = 0
	## Bore worms: the tiles still to come, worked out when it hatched, and
	## how far along them it is.
	var route: PackedInt32Array
	var leg: int = 0
	## Tick of the last attack, for drawing.
	var acted: int = -99
	## The cinder mother: ticks until she can burst another pocket.
	var magma_cd: int = 0


class Device:
	var id: int
	var def: Content.DeviceDef
	var tile: int
	var hp: int
	var hp_max: int
	## Ticks of construction left. A device does nothing until this is zero.
	var build: int
	var cd: int = 0
	## Open tiles visible in each direction (sentries and flame vents).
	var lanes: Array[int] = [0, 0, 0, 0]
	## Decoys: 0 while waiting for a sleeper, then ticks left alight.
	var live: int = 0
	var aim_x: int = 0
	var aim_y: int = 0
	var fired: int = -99
	## A charge from the charge crate: it costs no power and burns none.
	var free: bool = false


class Bot extends Mover:
	var id: int
	var drill: bool
	var hp: int
	var hp_max: int
	var alive: bool = true
	var respawn: int = 0
	var path: Array[int] = []
	var wait: int = 0
	# Drill only. `aim` is the planned tile it is digging or heading for.
	var aim: int = -1
	var dig: int = -1
	var dig_prog: int = 0
	var dig_need: int = 0
	## Whether `dig` is a tunnel tile to fill with rubble (backfill).
	var fill: bool = false
	# Hauler only.
	var cargo: Array[int] = []
	var home: bool = false


class Nest:
	var id: int
	var tiles: Array[int]
	var center: int
	var depth: int
	var core: bool
	var state: int = 0
	var breached: bool = false
	var queue: Array[String] = []
	var spawn_cd: int = 0
	var alive: int = 0
	## Times this nest has woken. A Hive core wakes once per stage.
	var stage: int = 0
	## Echo chamber: ticks until a cleared chamber can zap again.
	var zap_cd: int = 0


## Lava running out of an opened pocket, one tile at a time.
class Flow:
	var order: Array[int] = []
	var at: int = 0
	var cd: int = 0


class Breach:
	var path: Array[int]
	var at: int = 0
	var prog: int = 0
	var nest: int


## Numbers that upgrades change. Field names match the keys in upgrades.json
## (written there in camelCase).
class Mods:
	var dig_pct: int = 100
	var hard_ticks: int = 75
	var tremor_pct: int = 100
	var drill_hp_pct: int = 100
	var respawn_ticks: int = 300
	var scan_radius_pct: int = 100
	var scan_cd_pct: int = 100
	var haulers: int = 0
	var haul_cap_pct: int = 100
	var haul_speed_pct: int = 100
	var haul_hp_pct: int = 100
	var rare_pct: int = 0
	var damage_pct: int = 100
	var sentry_range: int = 0
	var power: int = 0
	var door_hp_pct: int = 100
	var coil_range: int = 0
	var foam_slow_pct: int = 0
	var build_pct: int = 100
	var hull_pct: int = 100
	var gun_cd_pct: int = 100
	var repair_pct: int = 0
	var lift_ticks: int = 450
	var eject_keep_pct: int = 25
	var window_ticks: int = 18000
	var amber_pct: int = 100
	# Rule changes, 0 for off.
	var wide_bore: int = 0
	var backfill: int = 0
	var magnet: int = 0
	var conveyor: int = 0
	var priority: int = 0
	## Free seismic charges after each wave.
	var crate: int = 0
	var auto_repair: int = 0
	var seismograph: int = 0
	var shockwave: int = 0
	var live_cargo: int = 0
	var echo: int = 0
	var fault_line: int = 0
	var lullaby: int = 0


var seed_value: int
var asteroid_id: String
var rig_id: String
## The player's loadout as given to _init (see there).
var loadout: Dictionary = {}
## Devices this run may place. Empty: all of them.
var allowed: Array[String] = []
## Upgrades this run may offer. Empty: all of them.
var upgrade_pool: Array[String] = []
## Hazard level, 1 to 5, and the rock's modifiers (ids in data/hazards.json).
var hazard: int = 1
var modifiers: Array[String] = []
## Ore value as a percentage: hazard and modifier bonuses.
var ore_pct: int = 100
## Wave budget as a percentage.
var wave_pct: int = 100
## The guided drop's rock: smaller broods, so a first tunnel can hold.
var gentle := false
## The first nest to wake draws sleepers from at least this depth.
var first_nest_depth: int = 0
## The last ordinary nest wakes the core with it.
var last_two_together := false
var boss_hp_pct: int = 100
## Seismic charge collapse size as a percentage.
var charge_pct: int = 100
## Borer dig time as a percentage.
var bore_pct: int = 100
## Twin nests: each nest's partner, or -1.
var twin: Array[int] = []
var asteroid: Content.AsteroidDef
var rig: Content.RigDef
var rng: Rng
var tick: int = 0

var tiles: PackedByteArray
## Nest id per tile, or -1. Kept after a chamber opens, for drawing.
var nest_at: PackedInt32Array
var revealed: PackedByteArray
## Loose ore lying on an open tile (an ore kind), or 0.
var loose: PackedByteArray
var loose_count: int = 0
## Last tick anything moved through or stood on each tile (Ice asteroids).
var warm: PackedInt32Array
## Stroke id of a planned tile, or 0.
var planned: PackedInt32Array
var plan: Array[int] = []
var stroke_seq: int = 0

var entrance: int
var top: int
var bottom: int

## Passable for everyone / passable for enemies (built doors block them).
var pass_all: PackedByteArray
var pass_e: PackedByteArray
## Flow fields: steps to the rig, to loose ore, to a device, to a bot.
var rig_dist: PackedInt32Array
var rig_all: PackedInt32Array
var ore_dist: PackedInt32Array
var dev_dist: PackedInt32Array
var bot_dist: PackedInt32Array
## Steps to the nearest built decoy beacon.
var decoy_dist: PackedInt32Array
var decoys: int = 0
var _tmp_dist: PackedInt32Array
## Distances from another drill, when there are two (or more).
var _peer_dist: Array[PackedInt32Array] = []
var _queue: PackedInt32Array
var dirty_tiles: bool = true
## Read `bot_dist` and `ore_dist` through `_bot_field` and `_ore_field`.
var _bot_src: Array[int] = []
var _bot_stale := false
var _ore_src: Array[int] = []
var _ore_stale := false
var dirty_ore: bool = true
var dirty_dev: bool = true
var dirty_bots: bool = true

var hull: int
var hull_max: int
## Hold value in hundredths of an ore unit.
var hold_centi: int = 0
var hold_count: Array[int] = [0, 0, 0, 0]
var amber: int = 0
## Tremor in hundredths.
var tremor: int = 0
var threshold_idx: int = 0
var power_spent: int = 0
var window_left: int
var liftoff: int = -1
## Ticks left in the window when lift-off began, or -1.
var lift_left: int = -1
var recalled: bool = false
var scan_cd: int = 0
var gun_cd: int = 0

## "play", "pick" or "over".
var phase: String = "play"
## "", "lifted", "ejected" or "stranded".
var result: String = ""
var banked: int = 0
var offer: Array[String] = []
var pending_offers: int = 0
var owned: Array[String] = []
var mods := Mods.new()

var enemies: Array[Enemy] = []
var devices: Array[Device] = []
var device_at: PackedInt32Array
var bots: Array[Bot] = []
var nests: Array[Nest] = []
var breaches: Array[Breach] = []
## Lava: flows still running, molten tiles and the ticks each has left.
var flows: Array[Flow] = []
var hot: Array[int] = []
var hot_left: PackedInt32Array
var lava_bursts: int = 0
## A Tide rock's water line: every row from this one down is under water.
## H when nothing is, as on every other rock. `tide_cd` counts down to the
## next row, `tide_cap` is the highest row it reaches, and `drowned` counts
## the bots and devices it has taken.
var tide_row: int = H
var tide_cd: int = 0
var tide_cap: int = 0
var drowned: int = 0
## Health the undertow has won back from the water.
var tide_healed: int = 0
## Tiles the undertow has swum, for the tools.
var tide_swum: int = 0
## Open tiles above the water, and distances to the rig across them: bots
## keep to these on a Tide rock.
var pass_dry: PackedByteArray
var dry_all: PackedInt32Array
## The rime queen's trail: pairs of (tile she left, tick it freezes), and how
## many tiles it has frozen shut so far.
var rime: Array[int] = []
var rime_frozen: int = 0
## Backfill: tunnel tiles waiting for the drill to fill them, in order.
var fills: Array[int] = []
## Charge crate: free charges in hand.
var free_charges: int = 0
## Shockwave: whether it is charged for this wave.
var shock_ready: bool = false
## Tick of the last shockwave, for drawing.
var shocked: int = -999
## Lullaby: tremor marks still to pass without waking anything.
var lull: int = 0
var ore_burned: int = 0
## Unused Ice tunnels frozen shut this run (a measure for the balance tools;
## not hashed).
var refrozen: int = 0
var waves_woken: int = 0
var next_id: int = 1

## The rig's short-range gun covers its own entrance.
var gun_aim_x: int = 0
var gun_aim_y: int = 0
var gun_fired: int = -99

## Things that happened, for drawing and sound. Drained by the client.
var events: Array[Dictionary] = []
var emit: bool = true
## Every command applied, as {t = tick, c = command}.
var history: Array[Dictionary] = []
## Bumps whenever the terrain needs redrawing.
var gfx: int = 0
var stat_dug: int = 0
var stat_kills: int = 0
var stat_waves: int = 0
var stat_ore_dropped: int = 0
# Run statistics for contracts. None of them feed back into play.
## Enemy id -> kills.
var kills_by: Dictionary = {}
## Device id -> times placed.
var placed_by: Dictionary = {}
var devices_lost: int = 0
## Seismic charges that have gone off.
var charges_set_off: int = 0
var drills_lost: int = 0
var haulers_lost: int = 0
var amber_earned: int = 0
## Sleeping nests the drill dug into.
var nests_dug_into: int = 0
## Frozen tiles the drill dug back open.
var thawed: int = 0
var scans_used: int = 0
## The most devices standing at once.
var most_devices: int = 0


## `p_loadout` is what the player brings from the workshop and unlocks:
## {devices = [ids], hull = percent, power = n, amber = n}. Empty means every
## device and no bonuses, as the bots and the golden runs use.
## `p_terms` is the rock's difficulty: {hazard = 1-5, mods = [modifier ids],
## gentle = true on the guided drop}.
## Empty means hazard 1 with no modifiers.
func _init(p_seed: int, p_asteroid: String = "iron", p_rig: String = "prospector", p_loadout: Dictionary = {}, p_terms: Dictionary = {}) -> void:
	Content.ensure()
	seed_value = p_seed
	asteroid_id = p_asteroid
	rig_id = p_rig
	hazard = clampi(int(p_terms.get("hazard", 1)), 1, Content.hazards.size())
	gentle = bool(p_terms.get("gentle", false))
	for m: Variant in p_terms.get("mods", []):
		modifiers.append(String(m))
	loadout = p_loadout.duplicate(true)
	for id: Variant in loadout.get("devices", []):
		allowed.append(String(id))
	for id: Variant in loadout.get("upgrades", []):
		upgrade_pool.append(String(id))
	mods.hull_pct += int(loadout.get("hull", 0))
	mods.power += int(loadout.get("power", 0))
	amber = int(loadout.get("amber", 0))
	asteroid = Content.rock(p_asteroid, modifiers)
	rig = Content.rig(p_rig)
	var rock := Gen.generate(p_seed, asteroid)
	rng = Rng.new(Rng.mix_seed(p_seed, 0x5EED))
	tiles = rock.tiles
	entrance = rock.entrance
	top = rock.top
	bottom = rock.bottom
	nest_at = _ints(-1)
	device_at = _ints(-1)
	planned = _ints(0)
	warm = _ints(0)
	hot_left = _ints(0)
	revealed = _bytes()
	loose = _bytes()
	pass_all = _bytes()
	pass_e = _bytes()
	rig_dist = _ints(0)
	rig_all = _ints(0)
	ore_dist = _ints(0)
	dev_dist = _ints(0)
	bot_dist = _ints(0)
	decoy_dist = _ints(INF)
	_tmp_dist = _ints(0)
	_queue = _ints(0)
	for i in rock.nests.size():
		var seed_nest := rock.nests[i]
		var nest := Nest.new()
		nest.id = i
		nest.tiles = seed_nest.tiles
		nest.center = seed_nest.center
		nest.depth = seed_nest.depth
		nest.core = seed_nest.core
		for t in nest.tiles:
			nest_at[t] = i
		nests.append(nest)
	_apply_terms()
	hull = (rig.hull * mods.hull_pct) / 100
	hull_max = hull
	window_left = mods.window_ticks
	for i in rig.drill_bots:
		bots.append(_make_bot(true))
	for i in rig.haulers:
		bots.append(_make_bot(false))
	if asteroid.tide_ticks > 0:
		tide_row = bottom + 1
		tide_cd = asteroid.tide_start
		tide_cap = entrance / W + asteroid.tide_dry
		pass_dry = _bytes()
		dry_all = _ints(0)
	_reveal(entrance, 6)
	if asteroid.reveal_caverns:
		# A Hollow rock's caverns show from the start, so the player can plan
		# around them; what lies in their walls does not.
		for i in N:
			if tiles[i] == OPEN:
				revealed[i] = 1
	_rebuild()


## The play side of the hazard level and modifiers. The rock side (Dense,
## Gassy, Light sleepers) is already in `asteroid`.
func _apply_terms() -> void:
	var rows: Array[Dictionary] = [Content.hazard(hazard)]
	for m in modifiers:
		rows.append(Content.modifier(m))
	var window := 0
	for row in rows:
		ore_pct += int(row.get("orePct", 0))
		mods.tremor_pct += int(row.get("tremorPct", 0))
		mods.scan_radius_pct = (mods.scan_radius_pct * int(row.get("scanRadiusPct", 100))) / 100
		charge_pct = (charge_pct * int(row.get("chargePct", 100))) / 100
		bore_pct = (bore_pct * int(row.get("borePct", 100))) / 100
		var secs := int(row.get("windowSeconds", 0))
		if secs > 0 and (window == 0 or secs < window):
			window = secs
	var h := Content.hazard(hazard)
	wave_pct = int(h.get("wavePct", 100))
	if gentle:
		wave_pct = (wave_pct * GENTLE_WAVE_PCT) / 100
	first_nest_depth = int(h.get("firstNestDepth", 0))
	last_two_together = bool(h.get("lastTwoTogether", false))
	boss_hp_pct = int(h.get("bossHealthPct", 100))
	if h.has("ejectKeepPct"):
		mods.eject_keep_pct = int(h.ejectKeepPct)
	if window > 0:
		mods.window_ticks = window * TPS
	twin.resize(nests.size())
	twin.fill(-1)
	if modifiers.has("twin"):
		# Ordinary nests pair off in generation order, which runs shallow to deep.
		var last := -1
		for n in nests:
			if n.core:
				continue
			if last < 0:
				last = n.id
			else:
				twin[last] = n.id
				twin[n.id] = last
				last = -1


static func _ints(fill: int) -> PackedInt32Array:
	var a := PackedInt32Array()
	a.resize(N)
	if fill != 0:
		a.fill(fill)
	return a


static func _bytes() -> PackedByteArray:
	var a := PackedByteArray()
	a.resize(N)
	return a


# -------------------------------------------------------------------- queries

func drill() -> Bot:
	return bots[0]


func config() -> Dictionary:
	var cfg := {"seed": seed_value, "asteroid": asteroid_id, "rig": rig_id}
	if not loadout.is_empty():
		cfg["loadout"] = loadout.duplicate(true)
	if hazard > 1 or gentle or not modifiers.is_empty():
		cfg["terms"] = terms()
	return cfg


## True once the core nest has been cleared: what opens the next hazard level.
func core_cleared() -> bool:
	for n in nests:
		if n.core:
			return n.state == CLEARED
	return false


## The rock's difficulty, as given to _init.
func terms() -> Dictionary:
	var out := {"hazard": hazard, "mods": modifiers.duplicate()}
	if gentle:
		out["gentle"] = true
	return out


## Whether this run may place a device: the player has unlocked it.
func can_use(dev_id: String) -> bool:
	return allowed.is_empty() or allowed.has(dev_id)


func power_total() -> int:
	return rig.power + mods.power - power_spent


func power_used() -> int:
	var p := 0
	for d in devices:
		if not d.free:
			p += d.def.power
	return p


func hold_value() -> int:
	return hold_centi / 100


## True while any nest is awake or digging its way out.
func wave_active() -> bool:
	for n in nests:
		if n.state == STIRRING or n.state == AWAKE:
			return true
	return false


func thresholds() -> Array[int]:
	return asteroid.thresholds


func is_connected_tile(tile: int) -> bool:
	return rig_all[tile] < INF


## Position of a mover in sub-tile units.
## How many rows a Tide rock's water has risen, 0 elsewhere.
func tide_risen() -> int:
	return bottom + 1 - tide_row if asteroid.tide_ticks > 0 else 0


## Whether a tile is under a Tide rock's water.
func under_water(tile: int) -> bool:
	return tile >= tide_row * W


## Where bots may go, and their way home: above the water on a Tide rock,
## anywhere open elsewhere.
func _bot_pass() -> PackedByteArray:
	return pass_dry if asteroid.tide_ticks > 0 else pass_all


func _bot_home() -> PackedInt32Array:
	return dry_all if asteroid.tide_ticks > 0 else rig_all


## Loose ore the haulers can still fetch: all of it, except what lies under
## a Tide rock's water or is cut off from the rig above it.
func loose_in_reach() -> int:
	if asteroid.tide_ticks <= 0 or loose_count <= 0:
		return loose_count
	var n := 0
	for i in N:
		if loose[i] != 0 and dry_all[i] < INF:
			n += 1
	return n


func pos_x(m: Mover) -> int:
	var x := (m.tile % W) * UNIT
	if m.next >= 0:
		x += (m.next % W - m.tile % W) * m.prog
	return x


func pos_y(m: Mover) -> int:
	var y := (m.tile / W) * UNIT
	if m.next >= 0:
		y += (m.next / W - m.tile / W) * m.prog
	return y


## Why a device cannot be placed on a tile, or "" if it can.
func place_error(tile: int, dev_id: String) -> String:
	var def := Content.device(dev_id)
	if phase != "play":
		return "Not now"
	if not can_use(dev_id):
		return "Not unlocked"
	if tile < 0 or tile >= N or tiles[tile] != OPEN:
		return "Needs an open tunnel"
	if not is_connected_tile(tile):
		return "Not connected to the rig"
	if under_water(tile):
		return "Under water"
	if device_at[tile] >= 0:
		return "Tile already has a device"
	if nest_at[tile] >= 0:
		return "Not inside a nest"
	var from_rig := C.manhattan(tile, entrance)
	if from_rig == 0 or ((def.kind == Content.KIND_DOOR or def.kind == Content.KIND_CHARGE) and from_rig < 2):
		return "Too close to the rig"
	if power_used() + def.power > power_total() and not (def.kind == Content.KIND_CHARGE and free_charges > 0):
		return "Not enough power"
	return ""


## Why the drill cannot fill a tile with rubble, or "" if it can.
func fill_error(tile: int) -> String:
	if mods.backfill == 0:
		return "Needs the backfill upgrade"
	if tile < 0 or tile >= N or tiles[tile] != OPEN:
		return "Needs an open tunnel"
	if not is_connected_tile(tile):
		return "Not connected to the rig"
	if C.manhattan(tile, entrance) < 2:
		return "Too close to the rig"
	if under_water(tile):
		return "Under water"
	if nest_at[tile] >= 0:
		return "Not inside a nest"
	if device_at[tile] >= 0:
		return "Tile has a device"
	if loose[tile] != 0:
		return "Ore on that tile"
	return ""


# ------------------------------------------------------------------- commands

## Logs a command at the current tick and executes it.
##
## Commands are dictionaries with a kind `k`:
##   {k = "plan", tiles = [...]}    {k = "cancel", tile = n}
##   {k = "place", tile = n, dev = id}    {k = "remove", tile = n}
##   {k = "scan"}  {k = "recall"}  {k = "liftoff"}  {k = "fill", tile = n}
##   {k = "pick", i = n, again = bool}  {k = "reroll"}  {k = "skip"}
func apply(c: Dictionary) -> void:
	if phase == "over":
		return
	history.append({"t": tick, "c": c})
	_exec(c)


func _exec(c: Dictionary) -> void:
	var k: String = c.k
	if phase == "pick":
		if k == "pick":
			_pick(int(c.i), bool(c.get("again", false)))
		elif k == "reroll":
			if amber >= 1:
				amber -= 1
				offer = _roll_offer()
		elif k == "skip":
			_close_offer()
		return
	if phase != "play":
		return
	match k:
		"plan":
			stroke_seq = (stroke_seq % 65000) + 1
			for raw: Variant in c.tiles:
				var tile := int(raw)
				if tile < 0 or tile >= N:
					continue
				if planned[tile] != 0 or not C.is_solid_diggable(tiles[tile]) or under_water(tile):
					continue
				planned[tile] = stroke_seq
				plan.append(tile)
			recalled = false
		"cancel":
			var tile := int(c.tile)
			if tile < 0 or tile >= N:
				return
			if fills.has(tile):
				fills.erase(tile)
				return
			var stroke := planned[tile]
			if stroke == 0:
				return
			var from := plan.find(tile)
			var keep: Array[int] = []
			for i in plan.size():
				var t := plan[i]
				if i >= from and planned[t] == stroke:
					planned[t] = 0
				else:
					keep.append(t)
			plan = keep
		"place":
			var tile := int(c.tile)
			var dev_id: String = c.dev
			if place_error(tile, dev_id) != "":
				return
			var def := Content.device(dev_id)
			var dev := Device.new()
			dev.id = next_id
			next_id += 1
			dev.def = def
			dev.tile = tile
			dev.hp_max = (def.health * mods.door_hp_pct) / 100 if def.kind == Content.KIND_DOOR else def.health
			dev.hp = dev.hp_max
			dev.build = (def.build_ticks * mods.build_pct) / 100
			if def.kind == Content.KIND_CHARGE:
				dev.build = maxi(1, dev.build)
				if free_charges > 0:
					free_charges -= 1
					dev.free = true
			devices.append(dev)
			placed_by[dev_id] = int(placed_by.get(dev_id, 0)) + 1
			most_devices = maxi(most_devices, devices.size())
			_devices_changed()
		"remove":
			var tile := int(c.tile)
			if tile < 0 or tile >= N:
				return
			var at := device_at[tile]
			if at < 0:
				return
			if devices[at].free:
				free_charges += 1
			devices.remove_at(at)
			_devices_changed()
		"scan":
			if scan_cd > 0:
				return
			var center := drill().tile if drill().alive else entrance
			var radius := (SCAN_RADIUS * mods.scan_radius_pct) / 100
			_reveal(center, radius)
			scans_used += 1
			scan_cd = (SCAN_TICKS * mods.scan_cd_pct) / 100
			if emit:
				events.append({"e": "scan", "tile": center, "radius": radius})
		"fill":
			var tile := int(c.tile)
			if fill_error(tile) == "" and not fills.has(tile):
				fills.append(tile)
		"recall":
			recalled = not recalled
			for d in bots:
				if d.drill:
					d.dig = -1
					d.path = []
		"liftoff":
			if liftoff < 0:
				liftoff = mods.lift_ticks
				lift_left = window_left
				if emit:
					events.append({"e": "liftoff"})


# ----------------------------------------------------------------------- tick

func tick_once() -> void:
	if phase != "play":
		return
	if not emit:
		events.clear()
	_rebuild()

	if scan_cd > 0:
		scan_cd -= 1
	_update_breaches()
	_update_nests()
	for b in bots:
		_update_bot(b)
	# A spawner adds to the list mid-loop; the newcomers act this tick too.
	var i := 0
	while i < enemies.size():
		var en := enemies[i]
		var was := en.tile
		_update_enemy(en)
		if en.tile != was and en.def.rime_ticks > 0:
			rime.append(was)
			rime.append(tick + en.def.rime_ticks)
		if en.def.magma_ticks > 0 and en.hp > 0:
			_tap_pocket(en)
		i += 1
	_update_devices()
	_update_gun()
	if mods.echo != 0:
		_update_echo()
	if mods.live_cargo != 0 and tick % 15 == 0:
		_live_cargo()
	if shock_ready:
		_check_shockwave()
	if mods.conveyor != 0 and tick % 10 == 0:
		_convey()
	if not flows.is_empty() or not hot.is_empty():
		_update_lava()
	if not rime.is_empty():
		_update_rime()
	if asteroid.tide_ticks > 0:
		_update_tide()
	_sweep_dead()
	if tick % TPS == 0:
		if asteroid.refreeze_ticks > 0:
			_refreeze()
		_rescue_stranded()
		if mods.auto_repair != 0:
			_auto_repair()
	_check_thresholds()

	tick += 1
	if hull <= 0:
		_end("ejected")
		return
	if liftoff >= 0:
		liftoff -= 1
		if liftoff <= 0:
			_end("lifted")
			return
	window_left -= 1
	if window_left <= 0 and liftoff < 0:
		_end("stranded")
		return
	# A cleared nest earns a pick, but the pick waits until the fighting is
	# over: no nest awake or digging out, and no sleeper left in the tunnels.
	if pending_offers > 0 and phase == "play" and not hostiles() and not wave_active():
		_open_offer()


func _end(how: String) -> void:
	phase = "over"
	result = how
	var value := hold_value()
	banked = value if how == "lifted" else (value * mods.eject_keep_pct) / 100
	if emit:
		events.append({"e": "over", "result": how})


# ---------------------------------------------------------------- flow fields

## Breadth-first distances from a set of source tiles across passable tiles.
func _bfs(dist: PackedInt32Array, passable: PackedByteArray, sources: Array[int]) -> void:
	dist.fill(INF)
	var queue := _queue
	var head := 0
	var tail := 0
	for s in sources:
		if dist[s] != 0:
			dist[s] = 0
			queue[tail] = s
			tail += 1
	while head < tail:
		var i := queue[head]
		head += 1
		var d := dist[i] + 1
		var x := i % W
		var n := i - W
		if n >= 0 and passable[n] != 0 and dist[n] > d:
			dist[n] = d
			queue[tail] = n
			tail += 1
		n = i + 1
		if x < W - 1 and passable[n] != 0 and dist[n] > d:
			dist[n] = d
			queue[tail] = n
			tail += 1
		n = i + W
		if n < N and passable[n] != 0 and dist[n] > d:
			dist[n] = d
			queue[tail] = n
			tail += 1
		n = i - 1
		if x > 0 and passable[n] != 0 and dist[n] > d:
			dist[n] = d
			queue[tail] = n
			tail += 1


func _rebuild() -> void:
	if dirty_tiles:
		for i in N:
			var open := 1 if tiles[i] == OPEN else 0
			pass_all[i] = open
			pass_e[i] = 1 if open == 1 and not _door_blocks(i) else 0
		_bfs(rig_dist, pass_e, [entrance])
		_bfs(rig_all, pass_all, [entrance])
		if asteroid.tide_ticks > 0:
			var wet := tide_row * W
			for i in N:
				pass_dry[i] = pass_all[i] if i < wet else 0
			_bfs(dry_all, pass_dry, [entrance])
		# Anything joined to the network is visible, such as a cavern just reached.
		# Whether or not it was seen before, its tiles are drawn anew.
		gfx += 1
		for i in N:
			if rig_all[i] < INF and revealed[i] == 0:
				revealed[i] = 1
		_compute_lanes()
		dirty_tiles = false
		dirty_ore = true
		dirty_dev = true
		dirty_bots = true
	if dirty_ore:
		var src: Array[int] = []
		if loose_count > 0:
			for i in N:
				if loose[i] != 0 and pass_e[i] != 0:
					src.append(i)
		_ore_src = src
		_ore_stale = true
		dirty_ore = false
	if dirty_dev:
		var src: Array[int] = []
		for d in devices:
			if d.build == 0:
				src.append(d.tile)
		_bfs(dev_dist, pass_e, src)
		var lures: Array[int] = []
		for d in devices:
			if d.build == 0 and d.def.kind == Content.KIND_DECOY:
				lures.append(d.tile)
		decoys = lures.size()
		_bfs(decoy_dist, pass_e, lures)
		dirty_dev = false
	if dirty_bots:
		var src: Array[int] = []
		for b in bots:
			if b.alive and pass_e[b.tile] != 0:
				src.append(b.tile)
		_bot_src = src
		_bot_stale = true
		dirty_bots = false


## Distance to the nearest bot, for the sleepers that hunt them. Bots move all
## the time and few sleepers ask, so it is worked out on the first read after
## a change, from the sources `_rebuild` saw.
func _bot_field() -> PackedInt32Array:
	if _bot_stale:
		_bfs(bot_dist, pass_e, _bot_src)
		_bot_stale = false
	return bot_dist


## Distance to the nearest loose ore, worked out the same way.
func _ore_field() -> PackedInt32Array:
	if _ore_stale:
		_bfs(ore_dist, pass_e, _ore_src)
		_ore_stale = false
	return ore_dist


func _door_blocks(tile: int) -> bool:
	var at := device_at[tile]
	if at < 0:
		return false
	var d := devices[at]
	return d.def.kind == Content.KIND_DOOR and d.build == 0


func _devices_changed() -> void:
	device_at.fill(-1)
	for i in devices.size():
		device_at[devices[i].tile] = i
	dirty_tiles = true


## Each sentry stores the straight runs it can see.
func _compute_lanes() -> void:
	for dev in devices:
		if dev.def.kind != Content.KIND_LANE and dev.def.kind != Content.KIND_FLAME:
			continue
		var reach := dev.def.reach + (mods.sentry_range if dev.def.kind == Content.KIND_LANE else 0)
		for d in 4:
			var count := 0
			var at := dev.tile
			while count < reach:
				at = C.nb(at, d)
				if at < 0 or pass_e[at] == 0:
					break
				count += 1
			dev.lanes[d] = count


## The neighbor one step closer in a field, or -1. `salt` varies tie-breaks.
func _downhill(dist: PackedInt32Array, tile: int, salt: int) -> int:
	var best := -1
	var bd := dist[tile]
	for k in 4:
		var n := C.nb(tile, (k + salt) & 3)
		if n >= 0 and dist[n] < bd and tiles[n] == OPEN:
			bd = dist[n]
			best = n
	return best


func _reveal(center: int, radius: int) -> void:
	var cx := center % W
	var cy := center / W
	for dy in range(-radius, radius + 1):
		for dx in range(-radius, radius + 1):
			if dx * dx + dy * dy > radius * radius + radius:
				continue
			var x := cx + dx
			var y := cy + dy
			if x < 0 or y < 0 or x >= W or y >= H:
				continue
			revealed[y * W + x] = 1
	gfx += 1


# ---------------------------------------------------------------------- tiles

func _open_tile(i: int, by_drill: bool) -> void:
	var was := tiles[i]
	tiles[i] = OPEN
	warm[i] = tick
	if planned[i] != 0:
		planned[i] = 0
		plan.remove_at(plan.find(i))
	dirty_tiles = true
	var ore := C.ore_of_tile(was)
	if ore != 0:
		loose[i] = ore
		loose_count += 1
		dirty_ore = true
		stat_ore_dropped += C.ORE_VALUE[ore]
		if emit:
			events.append({"e": "ore", "tile": i, "kind": ore})
	_reveal(i, 1)
	if by_drill:
		stat_dug += 1
		if was == C.FROST:
			thawed += 1
		tremor += ((200 if was == C.HARD else 100) * mods.tremor_pct * rig.tremor_pct) / 10000
		if was == C.AMBER:
			var nest := nests[nest_at[i]]
			var amount := ((2 + nest.depth) * mods.amber_pct) / 100
			amber += amount
			amber_earned += amount
			if emit:
				events.append({"e": "amber", "tile": i, "amount": amount})
		if emit:
			events.append({"e": "dig", "tile": i, "was": was})
		# Touching a sleeping nest wakes it at once, and angrier.
		for d in 4:
			var n := C.nb(i, d)
			if n >= 0 and tiles[n] == C.NEST:
				var nest := nests[nest_at[n]]
				if nest.state == DORMANT:
					nests_dug_into += 1
					_wake(nest, true)
	elif emit:
		events.append({"e": "breach", "tile": i})
	if was == C.GAS:
		_burst(i)
	elif was == C.MAGMA:
		_erupt(i)


## An opened lava pocket. The lava bursts out one tile every way, so whatever
## dug into it is caught, then runs only down and sideways along open tunnel,
## never up, until it has flooded LAVA_VOLUME tiles. The rig's entrance and
## nest chambers are spared.
func _erupt(source: int) -> void:
	var f := Flow.new()
	var seen := {source: true}
	f.order.append(source)
	var h := 0
	while h < f.order.size() and f.order.size() < LAVA_VOLUME:
		var t := f.order[h]
		h += 1
		# Out of the pocket every way; after that down and sideways only.
		for d: int in (LAVA_BURST if t == source else LAVA_RUN):
			var n := C.nb(t, d)
			if n < 0 or seen.has(n) or tiles[n] != OPEN or n == entrance or nest_at[n] >= 0:
				continue
			seen[n] = true
			f.order.append(n)
			if f.order.size() >= LAVA_VOLUME:
				break
	flows.append(f)
	lava_bursts += 1
	if emit:
		events.append({"e": "lava", "tile": source})


func _update_lava() -> void:
	var kept: Array[Flow] = []
	for f in flows:
		f.cd -= 1
		if f.cd <= 0:
			f.cd = LAVA_STEP
			var t := f.order[f.at]
			f.at += 1
			if tiles[t] == OPEN:
				_melt(t)
		if f.at < f.order.size():
			kept.append(f)
	flows = kept
	var still: Array[int] = []
	for t in hot:
		hot_left[t] -= 1
		if hot_left[t] > 0:
			still.append(t)
		elif tiles[t] == C.LAVA:
			# Cooled: the tunnel is open again.
			tiles[t] = OPEN
			warm[t] = tick
			dirty_tiles = true
			gfx += 1
	hot = still


## Lava reaches a tile: loose ore there is gone, a bot there is lost, a
## sleeper is burned and pushed out, and a device is scorched.
func _melt(t: int) -> void:
	tiles[t] = C.LAVA
	hot.append(t)
	hot_left[t] = LAVA_HOT
	dirty_tiles = true
	gfx += 1
	if loose[t] != 0:
		ore_burned += C.ORE_VALUE[loose[t]]
		loose[t] = 0
		loose_count -= 1
		dirty_ore = true
	var gone := {t: true}
	for b in bots:
		if not b.alive:
			continue
		if b.tile == t:
			b.hp = 0
			b.next = -1
			b.prog = 0
		elif b.next == t:
			b.next = -1
			b.prog = 0
	for e in enemies:
		# The cinder mother wades in it: no burn, no push.
		if e.def.magma_ticks > 0:
			continue
		if e.tile == t:
			e.hp -= LAVA_BURN
		_shove(e, gone)
	if device_at[t] >= 0:
		devices[device_at[t]].hp -= LAVA_DEVICE
	if emit:
		events.append({"e": "melt", "tile": t})


## The cinder mother bursts the nearest lava pocket within her reach that
## borders a tunnel, as if the drill had opened it: the tunnels below flood.
## Pockets sealed in rock are left alone; she needs a tunnel to pour into.
func _tap_pocket(e: Enemy) -> void:
	if e.magma_cd > 0:
		e.magma_cd -= 1
		return
	var r := e.def.magma_reach
	var x0 := e.tile % W
	var y0 := e.tile / W
	var best := -1
	var best_d := 0
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var d := dx * dx + dy * dy
			if d > r * r or not C.in_bounds(x0 + dx, y0 + dy):
				continue
			var t := (y0 + dy) * W + x0 + dx
			if tiles[t] != C.MAGMA or (best >= 0 and d >= best_d):
				continue
			for k in 4:
				var n := C.nb(t, k)
				if n >= 0 and tiles[n] == OPEN:
					best = t
					best_d = d
					break
	if best < 0:
		return
	e.magma_cd = e.def.magma_ticks
	tiles[best] = OPEN
	revealed[best] = 1
	dirty_tiles = true
	gfx += 1
	if emit:
		events.append({"e": "tap", "tile": best, "from": e.tile})
	_erupt(best)


func _near(t: int, x: int, y: int) -> bool:
	var dx := t % W - x
	var dy := t / W - y
	return dx * dx + dy * dy <= 5


func _burst(tile: int) -> void:
	var x := tile % W
	var y := tile / W
	for e in enemies:
		if _near(e.tile, x, y):
			e.hp -= GAS_DAMAGE
	for b in bots:
		if b.alive and _near(b.tile, x, y):
			b.hp -= GAS_DAMAGE
	for d in devices:
		if _near(d.tile, x, y):
			d.hp -= GAS_DAMAGE
	if emit:
		events.append({"e": "gas", "tile": tile})


## A seismic charge turns open tunnel back into rock.
func _collapse(dev: Device) -> void:
	var out: Array[int] = []
	var seen := {dev.tile: true}
	var frontier: Array[int] = [dev.tile]
	var q := 0
	var size := (dev.def.collapse * charge_pct) / 100
	while q < frontier.size() and out.size() < size:
		var t := frontier[q]
		q += 1
		if nest_at[t] < 0 and C.manhattan(t, entrance) >= 2:
			out.append(t)
		for d in 4:
			var n := C.nb(t, d)
			if n >= 0 and tiles[n] == OPEN and not seen.has(n):
				seen[n] = true
				frontier.append(n)
	var gone := {}
	for t in out:
		gone[t] = true
		tiles[t] = C.ROCK
		if loose[t] != 0:
			loose[t] = 0
			loose_count -= 1
			dirty_ore = true
	charges_set_off += 1
	var kept: Array[Device] = []
	for d in devices:
		if d == dev or not gone.has(d.tile):
			kept.append(d)
			continue
		# Lost to the player's own charge is lost all the same.
		devices_lost += 1
		if emit:
			events.append({"e": "devlost", "tile": d.tile})
	devices = kept
	# Anything caught in the collapse is shoved to the nearest open tile; with
	# fault line, sleepers are crushed first.
	for e in enemies:
		if mods.fault_line != 0 and e.hp > 0 and (gone.has(e.tile) or (e.next >= 0 and gone.has(e.next))):
			_damage_enemy(e, (FAULT_DAMAGE * mods.damage_pct) / 100, -1)
		_shove(e, gone)
	for b in bots:
		_shove(b, gone)
		b.path = []
		b.dig = -1
	tremor += out.size() * 100
	if not dev.free:
		power_spent += dev.def.power
	gfx += 1
	if emit:
		events.append({"e": "collapse", "tiles": out})


func _shove(m: Mover, gone: Dictionary) -> void:
	if not gone.has(m.tile) and not (m.next >= 0 and gone.has(m.next)):
		return
	m.next = -1
	m.prog = 0
	if gone.has(m.tile):
		m.tile = _nearest_open(m.tile)


func _nearest_open(from: int) -> int:
	var seen := _bytes()
	var q: Array[int] = [from]
	seen[from] = 1
	var h := 0
	while h < q.size():
		var t := q[h]
		h += 1
		if tiles[t] == OPEN:
			return t
		for d in 4:
			var n := C.nb(t, d)
			if n >= 0 and seen[n] == 0:
				seen[n] = 1
				q.append(n)
	return entrance


# ---------------------------------------------------------------------- nests

func _check_thresholds() -> void:
	var marks := asteroid.thresholds
	while threshold_idx < marks.size() and tremor >= marks[threshold_idx] * 100:
		threshold_idx += 1
		if asteroid.tide_surge > 0:
			_raise_tide(asteroid.tide_surge, true)
		if lull > 0:
			lull -= 1
			if emit:
				events.append({"e": "lull"})
			continue
		var nest := next_to_wake()
		if nest != null:
			_wake(nest, false)


## The dormant nest that the next threshold will wake, or null.
func next_to_wake() -> Nest:
	var from := drill().tile if drill().alive else entrance
	var best: Nest = null
	var best_d := BIG
	for n in nests:
		if n.state != DORMANT:
			continue
		# The core sleeps until every other nest has woken.
		var d := C.manhattan(n.center, from) + (10000 if n.core else 0)
		if d < best_d:
			best_d = d
			best = n
	return best


func _wake(nest: Nest, breached: bool) -> void:
	nest.state = STIRRING
	nest.breached = breached
	nest.stage += 1
	for t in nest.tiles:
		tiles[t] = OPEN
	_reveal(nest.center, 2)
	nest.queue = _compose_wave(nest)
	waves_woken += 1
	dirty_tiles = true
	if emit:
		events.append({"e": "wake", "nest": nest.id, "breached": breached, "stage": nest.stage, "stages": asteroid.stages if nest.core else 1})
	var partner := twin[nest.id] if nest.id < twin.size() else -1
	if partner >= 0 and nests[partner].state == DORMANT:
		_wake(nests[partner], false)
	if last_two_together and not nest.core:
		var core: Nest = null
		var left := 0
		for n in nests:
			if n.core:
				core = n
			elif n.state == DORMANT:
				left += 1
		if left == 0 and core != null and core.state == DORMANT:
			_wake(core, false)


## A Hive core between stages: its brood is dead, so the player gets the
## upgrade pick, but the chamber only goes back to sleep. A tremor mark passed
## while the stage was out wakes the next stage at once.
func _rest_core(nest: Nest) -> void:
	nest.state = DORMANT
	nest.breached = false
	stat_waves += 1
	pending_offers += 1
	gfx += 1
	if mods.repair_pct != 0:
		hull = mini(hull_max, hull + (hull_max * mods.repair_pct) / 100)
	_wave_done()
	if emit:
		events.append({"e": "rested", "nest": nest.id, "stage": nest.stage, "stages": asteroid.stages})
	if threshold_idx > nest.stage:
		_wake(nest, false)


## Spends a strength budget on enemies the nest's depth allows.
func _compose_wave(nest: Nest) -> Array[String]:
	# A staged core (the Hive's) sends shallow broods first and its boss last.
	var staged := nest.core and asteroid.stages > 1
	var last := not staged or nest.stage >= asteroid.stages
	var nest_depth := mini(3, nest.stage) if staged else nest.depth
	var budget := WAVE_BASE + nest_depth * WAVE_PER_DEPTH + waves_woken * WAVE_PER_WAVE
	if nest.core and last:
		budget += WAVE_CORE_BONUS
	if nest.breached:
		budget = (budget * 150) / 100
	budget = (budget * wave_pct) / 100
	var depth := nest_depth
	if waves_woken == 0:
		depth = maxi(depth, first_nest_depth)
	var pool: Array[Content.EnemyDef] = []
	for e in Content.enemies:
		if not e.boss and e.cost > 0 and e.first_depth <= depth:
			pool.append(e)
	var out: Array[String] = []
	if nest.core and last:
		out.append(asteroid.boss)
	var misses := 0
	while budget > 0 and misses < 8:
		var def := pool[rng.below(pool.size())]
		if def.cost > budget + 1 or (def.max_per_wave > 0 and out.count(def.id) >= def.max_per_wave):
			misses += 1
			continue
		if def.guard:
			# A guard stays home unless disturbed, so it rides on top of the
			# wave instead of taking the place of attackers.
			out.append(def.id)
			continue
		budget -= def.cost
		for g in def.group:
			out.append(def.id)
	if out.is_empty():
		out.append("crawler")
	return out


func _update_nests() -> void:
	for nest in nests:
		if nest.state == STIRRING:
			if dirty_tiles:
				continue
			if rig_all[nest.center] < INF:
				nest.state = AWAKE
				nest.spawn_cd = TPS
				if emit:
					events.append({"e": "connect", "nest": nest.id})
			else:
				var digging := false
				for b in breaches:
					if b.nest == nest.id:
						digging = true
				if not digging:
					_start_breach(nest.center, nest.id)
		elif nest.state == AWAKE:
			if not nest.queue.is_empty():
				nest.spawn_cd -= 1
				if nest.spawn_cd <= 0:
					var def := Content.enemy(nest.queue.pop_front())
					_spawn(def, nest.tiles[rng.below(nest.tiles.size())], nest.id)
					nest.spawn_cd = 5 if def.group > 1 else 15
			elif nest.alive <= 0:
				_clear_nest(nest)


func _clear_nest(nest: Nest) -> void:
	if nest.core and nest.stage < asteroid.stages:
		_rest_core(nest)
		return
	nest.state = CLEARED
	# The chamber can now be mined for amber.
	tiles[nest.center] = C.AMBER
	for b in bots:
		if b.tile == nest.center:
			b.tile = _nearest_open(b.tile)
	for e in enemies:
		if e.tile == nest.center:
			e.tile = _nearest_open(e.tile)
	dirty_tiles = true
	gfx += 1
	stat_waves += 1
	pending_offers += 1
	if mods.repair_pct != 0:
		hull = mini(hull_max, hull + (hull_max * mods.repair_pct) / 100)
	_wave_done()
	if emit:
		events.append({"e": "cleared", "nest": nest.id})


func _spawn(def: Content.EnemyDef, tile: int, nest: int) -> void:
	var e := Enemy.new()
	e.id = next_id
	next_id += 1
	e.def = def
	e.hp = (def.health * boss_hp_pct) / 100 if def.boss else def.health
	e.hp_max = e.hp
	e.tile = tile
	e.cd = def.attack_ticks
	e.nest = nest
	e.spawn_cd = def.spawner_ticks
	if def.loop_laps > 0:
		e.route = _worm_route(tile, def.loop_laps, 1 if e.id % 2 == 0 else -1)
	if def.guard:
		# A guard stays behind: the wave is over without it.
		e.home = nest
		e.nest = -1
	enemies.append(e)
	if e.nest >= 0:
		nests[e.nest].alive += 1
	if emit:
		events.append({"e": "spawn", "tile": tile, "def": def.id})


# ------------------------------------------------------------------- breaches

## Sleepers move only through open tiles. A nest woken by tremor has no tunnel
## yet, so the brood digs one: the cheapest route from the chamber to the
## player's network. Where it comes out depends on where the player dug.
func _start_breach(from: int, nest: int) -> void:
	var path := _breach_path(from)
	if not path.is_empty():
		var b := Breach.new()
		b.path = path
		b.nest = nest
		breaches.append(b)


func _breach_path(from: int) -> Array[int]:
	var dist := _ints(BIG)
	var parent := _ints(-1)
	var q: Array[int] = [from]
	dist[from] = 0
	var h := 0
	while h < q.size():
		var t := q[h]
		h += 1
		if rig_all[t] < INF:
			continue  # Reached the network; no need to go on.
		for d in 4:
			var n := C.nb(t, d)
			if n < 0:
				continue
			var cost := BREACH_COST[tiles[n]]
			if cost == 0:
				continue
			if dist[t] + cost < dist[n]:
				dist[n] = dist[t] + cost
				parent[n] = t
				q.append(n)
	var goal := -1
	for i in N:
		if rig_all[i] < INF and dist[i] < (BIG if goal < 0 else dist[goal]):
			goal = i
	var path: Array[int] = []
	if goal < 0:
		return path
	var t := parent[goal]
	while t >= 0 and t != from:
		path.append(t)
		t = parent[t]
	path.reverse()
	return path


func _update_breaches() -> void:
	if breaches.is_empty():
		return
	var done := false
	for b in breaches:
		while b.at < b.path.size() and tiles[b.path[b.at]] == OPEN:
			b.at += 1
		if b.at >= b.path.size():
			done = true
			continue
		var tile := b.path[b.at]
		if tiles[tile] == C.LAVA:
			continue  # Wait for it to cool.
		b.prog += 1
		if b.prog >= BREACH_TICKS[tiles[tile]]:
			b.prog = 0
			b.at += 1
			if tiles[tile] != C.VOID and tiles[tile] != C.NEST:
				_open_tile(tile, false)
			if b.at >= b.path.size():
				done = true
	if done:
		var kept: Array[Breach] = []
		for b in breaches:
			if b.at < b.path.size():
				kept.append(b)
		breaches = kept


## If a collapse cut sleepers off from the rig, they dig a way back.
## On Ice, a connected tunnel nobody has used for a while freezes shut, for
## both sides. Anything standing on a tile keeps it open, as do a device, loose
## ore, a nest chamber and the rig's own entrance.
## The tide: a row every `tide_ticks` once it starts, up to `tide_cap`.
func _update_tide() -> void:
	tide_cd -= 1
	if tide_cd > 0:
		return
	tide_cd = asteroid.tide_ticks
	_raise_tide(1, false)


## Raises the water `rows` rows. Bots and devices it reaches are lost, and
## planned digs and fills under it are dropped. A surge is the jump at a
## tremor mark.
func _raise_tide(rows: int, surge: bool) -> void:
	var to := maxi(tide_cap, tide_row - rows)
	if to >= tide_row:
		return
	tide_row = to
	dirty_tiles = true
	for b in bots:
		if b.alive and (under_water(b.tile) or (b.next >= 0 and under_water(b.next))):
			drowned += 1
			if emit:
				events.append({"e": "drown", "tile": b.tile})
			_lose_bot(b)
	for d in devices:
		if d.hp > 0 and under_water(d.tile):
			d.hp = 0
			drowned += 1
			if emit:
				events.append({"e": "drown", "tile": d.tile})
	var p := 0
	while p < plan.size():
		if under_water(plan[p]):
			planned[plan[p]] = 0
			plan.remove_at(p)
		else:
			p += 1
	p = 0
	while p < fills.size():
		if under_water(fills[p]):
			fills.remove_at(p)
		else:
			p += 1
	if emit:
		events.append({"e": "tide", "row": tide_row, "surge": surge})


func _refreeze() -> void:
	for b in bots:
		if b.alive:
			warm[b.tile] = tick
			if b.next >= 0:
				warm[b.next] = tick
	for e in enemies:
		warm[e.tile] = tick
		if e.next >= 0:
			warm[e.next] = tick
	var limit := asteroid.refreeze_ticks
	var frozen: Array[int] = []
	for i in N:
		if tiles[i] == OPEN and tick - warm[i] >= limit and rig_all[i] < INF and i != entrance \
				and nest_at[i] < 0 and device_at[i] < 0 and loose[i] == 0:
			frozen.append(i)
	if frozen.is_empty():
		return
	refrozen += frozen.size()
	for i in frozen:
		tiles[i] = C.FROST
	dirty_tiles = true
	gfx += 1
	if emit:
		events.append({"e": "freeze", "tiles": frozen})


## The rime queen's trail freezes shut behind her: a tunnel she walked
## down is closed to bots and sleepers alike until it is dug again. A tile
## waits while anything stands on it; one with a device, loose ore or a nest
## never freezes, nor the rig's pad and the tiles touching it: every way in
## passes those, so two routes to the rig would not help if they froze.
func _update_rime() -> void:
	var keep: Array[int] = []
	var frozen: Array[int] = []
	var k := 0
	while k < rime.size():
		var t := rime[k]
		var due := rime[k + 1]
		k += 2
		if tiles[t] != OPEN or C.manhattan(t, entrance) <= 1 or nest_at[t] >= 0 or device_at[t] >= 0 or loose[t] != 0:
			continue
		if due > tick or _occupied(t) or frozen.has(t):
			if not frozen.has(t):
				keep.append(t)
				keep.append(due)
			continue
		frozen.append(t)
	rime = keep
	if frozen.is_empty():
		return
	for t in frozen:
		tiles[t] = C.FROST
	rime_frozen += frozen.size()
	dirty_tiles = true
	gfx += 1
	if emit:
		events.append({"e": "freeze", "tiles": frozen, "rime": true})


## True while a bot or a sleeper stands on a tile or is stepping onto it.
func _occupied(t: int) -> bool:
	for b in bots:
		if b.alive and (b.tile == t or b.next == t):
			return true
	for e in enemies:
		if e.hp > 0 and (e.tile == t or e.next == t):
			return true
	return false


func _rescue_stranded() -> void:
	if dirty_tiles:
		return
	for b in breaches:
		if b.nest < 0:
			return
	for e in enemies:
		if rig_all[e.tile] >= INF:
			_start_breach(e.tile, -1)
			return


# ----------------------------------------------------------------------- bots

func _make_bot(is_drill: bool) -> Bot:
	var base := rig.drill_health if is_drill else rig.hauler_health
	var pct := mods.drill_hp_pct if is_drill else mods.haul_hp_pct
	var b := Bot.new()
	b.id = next_id
	next_id += 1
	b.drill = is_drill
	b.tile = entrance
	b.dir = 2
	b.hp_max = (base * pct) / 100
	b.hp = b.hp_max
	return b


func _lose_bot(b: Bot) -> void:
	if b.drill:
		drills_lost += 1
	else:
		haulers_lost += 1
	b.alive = false
	b.respawn = mods.respawn_ticks
	b.cargo = []
	b.path = []
	b.dig = -1
	b.aim = -1
	b.next = -1
	b.prog = 0
	dirty_bots = true
	if emit:
		events.append({"e": "botlost", "tile": b.tile, "drill": b.drill})


## Advances a mover along its current step. Returns true on arrival.
func _step(m: Mover, speed: int) -> bool:
	if m.next < 0:
		return false
	if tiles[m.next] != OPEN:
		m.next = -1
		m.prog = 0
		return false
	m.prog += speed
	if m.prog < UNIT:
		return false
	m.prog -= UNIT
	m.tile = m.next
	m.next = -1
	warm[m.tile] = tick
	return true


func _set_next(m: Mover, n: int) -> void:
	m.next = n
	var dx := n % W - m.tile % W
	var dy := n / W - m.tile / W
	if dy < 0:
		m.dir = 0
	elif dx > 0:
		m.dir = 1
	elif dy > 0:
		m.dir = 2
	else:
		m.dir = 3


func _update_bot(b: Bot) -> void:
	if not b.alive:
		b.respawn -= 1
		if b.respawn <= 0:
			b.alive = true
			b.hp = b.hp_max
			b.tile = entrance
			b.home = false
			dirty_bots = true
		return
	if b.hp <= 0:
		_lose_bot(b)
		return
	# Cut off from the rig by a collapse: written off and replaced.
	if not dirty_tiles and b.next < 0 and _bot_home()[b.tile] >= INF:
		_lose_bot(b)
		return
	if b.wait > 0:
		b.wait -= 1
	var before := b.tile
	if b.drill:
		_update_drill(b)
	else:
		_update_hauler(b)
	if b.tile != before:
		dirty_bots = true


func _update_drill(b: Bot) -> void:
	var speed := rig.drill_speed_u
	if recalled:
		if b.next < 0 and b.tile != entrance:
			var n := _downhill(_bot_home(), b.tile, 0)
			if n >= 0:
				_set_next(b, n)
		if b.next < 0:
			b.prog = 0
		_step(b, speed)
		return
	if b.dig >= 0 and b.fill:
		if not fills.has(b.dig) or fill_error(b.dig) != "" or C.manhattan(b.dig, b.tile) != 1:
			b.dig = -1
			b.fill = false
		else:
			b.dig_prog = mini(b.dig_need, b.dig_prog + mods.dig_pct)
			# Rubble waits for the tile to be clear of bots and sleepers.
			if b.dig_prog >= b.dig_need and not _occupied(b.dig):
				var tile := b.dig
				b.dig = -1
				b.fill = false
				_fill_tile(tile)
			return
	if b.dig >= 0:
		if planned[b.dig] == 0 or not C.is_solid_diggable(tiles[b.dig]) or C.manhattan(b.dig, b.tile) != 1:
			b.dig = -1
		else:
			b.dig_prog += mods.dig_pct
			if b.dig_prog >= b.dig_need:
				var tile := b.dig
				b.dig = -1
				_open_tile(tile, true)
				if mods.wide_bore != 0:
					_widen(tile, b.dir)
			return
	if b.next >= 0:
		if not _step(b, speed):
			return
	if not b.path.is_empty():
		var n: int = b.path.pop_front()
		if C.manhattan(n, b.tile) == 1 and tiles[n] == OPEN:
			_set_next(b, n)
			return
		b.path = []
	b.prog = 0
	if (not plan.is_empty() or not fills.is_empty()) and b.wait == 0:
		_assign_dig(b)


## Picks a planned tile and heads for it. A lone drill takes the first one it
## can reach, so plans are dug in the order they were drawn. With two drills
## (the Mole), each passes over the tile the other is digging or heading for,
## and the tiles touching it, so they work two plans at once instead of
## queueing at one rock face; and each takes the nearest tile it can reach,
## leaving those the other drill is nearer to, so it keeps to its own tunnel
## rather than crossing the rock to finish the other's. A drill with nothing
## of its own left still takes a face the other is not working.
func _assign_dig(b: Bot) -> void:
	_bfs(_tmp_dist, _bot_pass(), [b.tile])
	var taken: Array[int] = []
	var peers := 0
	for o in bots:
		if o != b and o.drill and o.alive:
			if o.aim >= 0:
				taken.append(o.aim)
			if _peer_dist.size() <= peers:
				_peer_dist.append(_ints(0))
			_bfs(_peer_dist[peers], _bot_pass(), [o.tile])
			peers += 1
	b.aim = -1
	var pick := -1
	var pick_stand := -1
	var pick_cost := INF
	var mine := false
	var p := 0
	while p < plan.size():
		var tile := plan[p]
		var t := tiles[tile]
		if not C.is_solid_diggable(t) or under_water(tile):
			# Opened by something else, under water, or no longer diggable.
			planned[tile] = 0
			plan.remove_at(p)
			continue
		p += 1
		var near := false
		for a in taken:
			if C.manhattan(a, tile) <= 1:
				near = true
		if near:
			continue
		var stand := -1
		for d in 4:
			var n := C.nb(tile, d)
			if n >= 0 and _tmp_dist[n] < INF and (stand < 0 or _tmp_dist[n] < _tmp_dist[stand]):
				stand = n
		if stand < 0:
			continue
		if peers == 0:
			pick = tile
			pick_stand = stand
			break
		# Whose tile is it: the drill that can stand beside it soonest.
		var cost: int = _tmp_dist[stand]
		var theirs := INF
		for k in peers:
			for d in 4:
				var n := C.nb(tile, d)
				if n >= 0:
					theirs = mini(theirs, _peer_dist[k][n])
		var own := cost <= theirs
		if (own and not mine) or (own == mine and cost < pick_cost):
			pick = tile
			pick_stand = stand
			pick_cost = cost
			mine = own
	if pick >= 0:
		var tile := pick
		var t := tiles[tile]
		b.aim = tile
		if pick_stand == b.tile:
			b.dig = tile
			b.fill = false
			b.dig_prog = 0
			b.dig_need = ((mods.hard_ticks if t == C.HARD else C.DIG_TICKS[t]) * asteroid.dig_pct * rig.dig_time_pct) / 100
			# Face the rock without moving into it.
			_set_next(b, tile)
			b.next = -1
		else:
			b.path = _path_back(pick_stand, b.tile)
		return
	if _assign_fill(b, taken):
		return
	b.wait = 10


## Backfill: heads for the first tile waiting to be filled, standing on the
## rig's side of it so the drill is not shut out by its own rubble.
func _assign_fill(b: Bot, taken: Array[int]) -> bool:
	var p := 0
	while p < fills.size():
		var tile := fills[p]
		if fill_error(tile) != "":
			fills.remove_at(p)
			continue
		var near := false
		for a in taken:
			if C.manhattan(a, tile) <= 1:
				near = true
		var stand := -1
		if not near:
			for d in 4:
				var n := C.nb(tile, d)
				if n >= 0 and _tmp_dist[n] < INF and rig_all[n] < rig_all[tile] and (stand < 0 or _tmp_dist[n] < _tmp_dist[stand]):
					stand = n
		if stand < 0:
			p += 1
			continue
		b.aim = tile
		if stand == b.tile:
			b.dig = tile
			b.fill = true
			b.dig_prog = 0
			b.dig_need = (C.DIG_TICKS[C.ROCK] * asteroid.dig_pct * rig.dig_time_pct) / 100
			_set_next(b, tile)
			b.next = -1
		else:
			b.path = _path_back(stand, b.tile)
		return true
	return false


## Turns a tunnel tile back into loose rubble (regolith): no ore, no tremor.
func _fill_tile(t: int) -> void:
	tiles[t] = C.REGOLITH
	fills.erase(t)
	dirty_tiles = true
	gfx += 1
	if emit:
		events.append({"e": "fill", "tile": t})


## Wide bore: the tile beside one just dug, across the way the drill faces,
## opens too, on whichever side is plain rock or ore. Hard rock, gas, lava,
## amber and nests are left for the player to choose.
func _widen(tile: int, dir: int) -> void:
	for turn: int in [1, 3]:
		var n := C.nb(tile, (dir + turn) % 4)
		if n < 0:
			continue
		var t := tiles[n]
		if t == C.REGOLITH or t == C.ROCK or t == C.IRON or t == C.COBALT or t == C.LUMEN or t == C.FROST:
			if C.manhattan(n, entrance) == 0:
				continue
			_open_tile(n, true)
			return


## Walks _tmp_dist from `to` back to `from` and returns the forward path.
func _path_back(to: int, from: int) -> Array[int]:
	var path: Array[int] = []
	var t := to
	while t != from and path.size() < N:
		path.append(t)
		var n := _downhill(_tmp_dist, t, 0)
		if n < 0:
			return []
		t = n
	path.reverse()
	return path


func _update_hauler(b: Bot) -> void:
	var speed := (rig.hauler_speed_u * mods.haul_speed_pct) / 100
	if b.next >= 0:
		if not _step(b, speed):
			return
	var cap := (rig.hauler_capacity * mods.haul_cap_pct) / 100
	_pick_up(b, b.tile, cap)
	if mods.magnet != 0:
		for d in 4:
			var n := C.nb(b.tile, d)
			if n >= 0 and tiles[n] == OPEN:
				_pick_up(b, n, cap)
	if b.tile == entrance:
		for kind in b.cargo:
			_bank(kind)
		b.cargo = []
		b.home = false
	if b.cargo.size() >= cap:
		b.home = true
	if not b.home and not b.path.is_empty():
		var n: int = b.path.pop_front()
		var target: int = n if b.path.is_empty() else b.path[b.path.size() - 1]
		if C.manhattan(n, b.tile) == 1 and tiles[n] == OPEN and loose[target] != 0:
			_set_next(b, n)
			return
		b.path = []
	if not b.home and b.wait == 0:
		b.path = _find_ore(b)
		if not b.path.is_empty():
			_set_next(b, b.path.pop_front())
			return
		b.home = true
		b.wait = 15
	if b.home:
		if b.tile == entrance:
			b.home = false
			b.prog = 0
			return
		var n := _downhill(_bot_home(), b.tile, 0)
		if n >= 0:
			_set_next(b, n)
			return
	b.prog = 0


func _pick_up(b: Bot, t: int, cap: int) -> void:
	if loose[t] == 0 or b.cargo.size() >= cap:
		return
	var kind := loose[t]
	b.cargo.append(kind)
	loose[t] = 0
	loose_count -= 1
	dirty_ore = true
	if emit:
		events.append({"e": "pickup", "tile": t, "kind": kind})


## Ore reaching the hold.
func _bank(kind: int) -> void:
	hold_count[kind] += 1
	hold_centi += (C.ORE_VALUE[kind] * (100 + mods.rare_pct if kind > 1 else 100) * ore_pct) / 100
	if emit:
		events.append({"e": "bank", "kind": kind})


## Path to the nearest loose ore no other hauler is already fetching; with
## priority haul, to the most valuable, then the nearest of those.
func _find_ore(b: Bot) -> Array[int]:
	if loose_count <= 0:
		return []
	_bfs(_tmp_dist, _bot_pass(), [b.tile])
	var best := -1
	for i in N:
		if loose[i] == 0 or _tmp_dist[i] >= INF:
			continue
		if best >= 0:
			var worth := 0
			if mods.priority != 0:
				worth = C.ORE_VALUE[loose[i]] - C.ORE_VALUE[loose[best]]
			if worth < 0 or (worth == 0 and _tmp_dist[i] >= _tmp_dist[best]):
				continue
		var claimed := false
		for o in bots:
			if o != b and not o.drill and o.alive and not o.path.is_empty() and o.path[o.path.size() - 1] == i:
				claimed = true
		if not claimed:
			best = i
	if best < 0 or best == b.tile:
		return []
	return _path_back(best, b.tile)


## Conveyor: loose ore within 6 tiles of the rig steps one tile toward it,
## nearest first so a line of ore moves together, and banks on arrival.
func _convey() -> void:
	if loose_count <= 0:
		return
	var moving: Array[int] = []
	for i in N:
		if loose[i] != 0 and rig_all[i] <= 6:
			moving.append(i)
	moving.sort_custom(func(a: int, c: int) -> bool: return rig_all[a] < rig_all[c] or (rig_all[a] == rig_all[c] and a < c))
	for t in moving:
		var n := _downhill(rig_all, t, 0)
		if n < 0:
			continue
		var kind := loose[t]
		if n == entrance:
			loose[t] = 0
			loose_count -= 1
			_bank(kind)
		elif loose[n] == 0:
			loose[t] = 0
			loose[n] = kind
			if emit:
				events.append({"e": "convey", "tile": t, "to": n, "kind": kind})
		else:
			continue
		dirty_ore = true


## Live cargo: a hauler carrying ore shocks every sleeper on or beside it.
func _live_cargo() -> void:
	for b in bots:
		if b.drill or not b.alive or b.cargo.is_empty():
			continue
		var hit := false
		for e in enemies:
			if e.hp > 0 and C.manhattan(_near_tile(e), b.tile) <= 1:
				_damage_enemy(e, (4 * mods.damage_pct) / 100, -1)
				hit = true
		if hit and emit:
			events.append({"e": "spark", "x": pos_x(b), "y": pos_y(b)})


## Echo chamber: every cleared nest zaps like an arc coil from its center.
func _update_echo() -> void:
	var coil := Content.device("coil")
	var r := coil.reach + mods.coil_range
	for nest in nests:
		if nest.state != CLEARED:
			continue
		if nest.zap_cd > 0:
			nest.zap_cd -= 1
			continue
		var sx := nest.center % W
		var sy := nest.center / W
		var hit := false
		for e in enemies:
			if e.hp <= 0:
				continue
			var t := _near_tile(e)
			var dx := t % W - sx
			var dy := t / W - sy
			if dx * dx + dy * dy <= r * r + r:
				_damage_enemy(e, (coil.damage * mods.damage_pct) / 100, -1)
				hit = true
		if hit:
			nest.zap_cd = coil.fire_ticks
			if emit:
				events.append({"e": "zap", "tile": nest.center, "range": r, "echo": true})


## Shockwave: the first sleeper to come within 3 tiles of the rig in a wave
## sets it off, and everything within 6 tiles is stunned for 3 seconds.
func _check_shockwave() -> void:
	var near := false
	for e in enemies:
		if e.hp > 0 and not (e.def.guard and not e.roused) and C.manhattan(_near_tile(e), entrance) <= 3:
			near = true
			break
	if not near:
		return
	shock_ready = false
	shocked = tick
	var ex := entrance % W
	var ey := entrance / W
	for e in enemies:
		var t := _near_tile(e)
		var dx := t % W - ex
		var dy := t / W - ey
		if e.hp > 0 and dx * dx + dy * dy <= SHOCK_RADIUS * SHOCK_RADIUS + SHOCK_RADIUS:
			e.stun = SHOCK_TICKS
	gfx += 1
	if emit:
		events.append({"e": "shock", "tile": entrance, "range": SHOCK_RADIUS})


## Auto-repair: with no wave on, devices mend 5% of their health a second.
func _auto_repair() -> void:
	if wave_active() or hostiles():
		return
	for d in devices:
		if d.build == 0 and d.hp > 0 and d.hp < d.hp_max:
			d.hp = mini(d.hp_max, d.hp + maxi(1, d.hp_max / 20))


## Things that come back after every wave: charge crate charges and the
## shockwave.
func _wave_done() -> void:
	free_charges += mods.crate
	if mods.shockwave != 0:
		shock_ready = true


# -------------------------------------------------------------------- enemies

## Front armor turns aside shots from ahead. `from_tile` -1 means the damage
## comes from all sides at once (an arc coil), which armor does not stop.
func _damage_enemy(e: Enemy, amount: int, from_tile: int) -> void:
	if e.def.front_armor != 0 and from_tile >= 0:
		var sx := from_tile % W - e.tile % W
		var sy := from_tile / W - e.tile / W
		if C.DX[e.dir] * sx + C.DY[e.dir] * sy > 0:
			amount = maxi(1, (amount * (100 - e.def.front_armor)) / 100)
	e.hp -= amount


## True while any sleeper is out hunting. A brood guard still waiting in its
## nest does not count.
func hostiles() -> bool:
	for e in enemies:
		if not e.def.guard or e.roused:
			return true
	return false


func _update_enemy(e: Enemy) -> void:
	if e.hp <= 0:
		return
	if e.stun > 0:
		e.stun -= 1
		return
	var def := e.def
	if def.guard and not e.roused:
		if not _disturbed(e):
			e.prog = 0
			return
		e.roused = true
		if emit:
			events.append({"e": "roused", "x": pos_x(e), "y": pos_y(e)})
	if def.spawner_ticks > 0:
		e.spawn_cd -= 1
		if e.spawn_cd <= 0:
			e.spawn_cd = def.spawner_ticks
			_spawn(Content.enemy(def.spawner_spawn), e.tile, e.nest)
	if def.tremor_per_second != 0 and tick % TPS == 0:
		tremor += def.tremor_per_second * 100
	if e.cd > 0:
		e.cd -= 1

	var speed := def.speed_u
	e.slowed = false
	var ex := e.tile % W
	var ey := e.tile / W
	for d in devices:
		if d.def.kind != Content.KIND_SLOW or d.build > 0:
			continue
		var dx := d.tile % W - ex
		var dy := d.tile / W - ey
		var r := d.def.reach
		if dx * dx + dy * dy <= r * r + r:
			var pct := mods.foam_slow_pct if mods.foam_slow_pct != 0 else d.def.slow_percent
			speed = (speed * (100 - pct)) / 100
			e.slowed = true
			break
	if e.run >= STRAIGHT_RUN:
		speed = (speed * (100 + STRAIGHT_BONUS)) / 100
	if under_water(e.tile):
		# Most sleepers wade; the undertow swims, and the water mends it.
		speed = (speed * (def.swim_pct if def.swim_pct > 0 else WADE_PCT)) / 100
		if def.swim_heal > 0 and tick % TPS == 0 and e.hp < e.hp_max:
			tide_healed += mini(def.swim_heal, e.hp_max - e.hp)
			e.hp = mini(e.hp_max, e.hp + def.swim_heal)
	if def.bore_ticks > 0:
		_bore(e, speed)
		return
	if def.loop_laps > 0:
		_loop_worm(e, speed)
		return

	if e.next >= 0:
		if _door_blocks(e.next):
			e.next = -1
			e.prog = 0
		elif not _step(e, speed):
			return
		elif def.swim_pct > 0 and under_water(e.tile):
			tide_swum += 1

	# Standing on a tile: act on the target if it is in reach, else move on.
	var t := e.tile
	var want := Content.TARGET_RIG
	var field := rig_dist
	if def.target == Content.TARGET_ORE and _ore_field()[t] < INF:
		want = Content.TARGET_ORE
		field = ore_dist
	elif def.target == Content.TARGET_DEVICE and dev_dist[t] < INF:
		want = Content.TARGET_DEVICE
		field = dev_dist
	elif def.target == Content.TARGET_BOTS and _bot_field()[t] < INF:
		want = Content.TARGET_BOTS
		field = bot_dist
	elif rig_dist[t] >= INF:
		field = rig_all  # Only a door stands in the way.
	# A decoy beacon pulls in every sleeper near it, whatever it was after.
	if decoys > 0 and not def.boss and decoy_dist[t] <= DECOY_REACH:
		var lure := device_at[_source_of(decoy_dist, t)]
		if lure >= 0:
			var dv := devices[lure]
			if dv.live == 0:
				dv.live = dv.def.lure_ticks
				if emit:
					events.append({"e": "lure", "tile": dv.tile})
			want = Content.TARGET_DEVICE
			field = decoy_dist

	var dist := field[t]
	if want == Content.TARGET_ORE:
		if dist == 0:
			if e.cd == 0 and loose[t] != 0:
				loose[t] = 0
				loose_count -= 1
				dirty_ore = true
				e.hp = mini(def.health, e.hp + def.heal_per_ore)
				e.cd = def.attack_ticks
				e.acted = tick
				if emit:
					events.append({"e": "eat", "tile": t})
			e.prog = 0
			return
	elif want == Content.TARGET_DEVICE:
		if dist <= maxi(1, def.reach):
			if e.cd == 0:
				_hit_device(e, _source_of(field, t))
			e.prog = 0
			return
	elif want == Content.TARGET_BOTS:
		if dist <= 1:
			if e.cd == 0:
				var at := t if dist == 0 else _downhill(_bot_field(), t, 0)
				for b in bots:
					if b.alive and b.tile == at:
						b.hp -= def.damage
						e.cd = def.attack_ticks
						e.acted = tick
						break
			e.prog = 0
			return
	elif dist == 0:
		if e.cd == 0:
			hull -= def.damage
			e.cd = def.attack_ticks
			e.acted = tick
			if emit:
				events.append({"e": "hull", "amount": def.damage})
		e.prog = 0
		return
	var n := _downhill(field, t, e.id)
	if n < 0:
		e.prog = 0
		return
	if _door_blocks(n):
		if e.cd == 0:
			_hit_device(e, n)
		e.prog = 0
		e.run = 0
		return
	var was := e.dir
	_set_next(e, n)
	e.run = e.run + 1 if e.dir == was else 0


## A brood guard is disturbed when it is hurt, when its nest was dug into, or
## when a bot or device comes into its chamber or within 2 tiles of it.
func _disturbed(e: Enemy) -> bool:
	if e.hp < e.hp_max:
		return true
	var nest := nests[e.home] if e.home >= 0 else null
	if nest != null and nest.breached:
		return true
	for b in bots:
		if b.alive and (C.manhattan(b.tile, e.tile) <= 2 or (nest != null and nest_at[b.tile] == nest.id)):
			return true
	for d in devices:
		if C.manhattan(d.tile, e.tile) <= 2 or (nest != null and nest_at[d.tile] == nest.id):
			return true
	return false


## A borer ignores the tunnels and digs its own way to the rig: across until it
## is under the shaft, then straight up. Open tiles on that line it walks
## through; devices in the way it chews.
func _bore(e: Enemy, speed: int) -> void:
	if e.next >= 0:
		if _door_blocks(e.next):
			e.next = -1
			e.prog = 0
		elif not _step(e, speed):
			return
	var t := e.tile
	if t == entrance:
		if e.cd == 0:
			hull -= e.def.damage
			e.cd = e.def.attack_ticks
			e.acted = tick
			if emit:
				events.append({"e": "hull", "amount": e.def.damage})
		e.prog = 0
		return
	var n := _bore_step(e)
	if n < 0:
		e.prog = 0
		return
	if device_at[n] >= 0:
		if e.cd == 0:
			_hit_device(e, n)
		e.prog = 0
		return
	if tiles[n] == OPEN:
		e.dig = 0
		_set_next(e, n)
		return
	_set_next(e, n)
	e.next = -1  # Face the rock it is digging.
	e.dig += 1
	if e.dig >= (e.def.bore_ticks * BREACH_TICKS[tiles[n]] * bore_pct) / (12 * 100):
		e.dig = 0
		e.acted = tick
		_open_tile(n, false)


## The tile a borer heads for next. On its line it goes across toward the
## shaft's column, then up, and every step brings it closer. Once something
## it cannot dig through stands on that line (a sleeping nest, the void, lava)
## it works out a way round to the rig and keeps to it, so it never steps
## aside and straight back.
func _bore_step(e: Enemy) -> int:
	var t := e.tile
	if e.leg < e.route.size() and e.route[e.leg] == t:
		e.leg += 1
	if e.leg < e.route.size():
		var n := e.route[e.leg]
		if C.manhattan(n, t) == 1 and _worm_can(tiles[n]):
			return n
	elif e.route.is_empty():
		var n := _bore_line(t)
		if n >= 0:
			return n
	# Off the line, or the way round was cut: find a new way round.
	e.route = _worm_path(t, entrance)
	e.leg = 0
	return e.route[0] if not e.route.is_empty() else -1


## The next tile on a borer's line, or -1 if the line is blocked.
func _bore_line(t: int) -> int:
	var tx := t % W
	var ty := t / W
	var ex := entrance % W
	var ey := entrance / W
	var order: Array[int] = []
	if tx != ex:
		order.append(1 if ex > tx else 3)
	if ty != ey:
		order.append(0 if ey < ty else 2)
	for d in order:
		var n := C.nb(t, d)
		if n >= 0 and _worm_can(tiles[n]):
			return n
	return -1


## A bore worm follows the route it worked out when it hatched: open tiles it
## walks, rock it digs, devices it chews and bots in the way it bites. The
## tunnels it leaves join everything they touch.
func _loop_worm(e: Enemy, speed: int) -> void:
	if e.next >= 0:
		if device_at[e.next] >= 0:
			e.next = -1
			e.prog = 0
		elif not _step(e, speed):
			return
	var t := e.tile
	if t == entrance:
		if e.cd == 0:
			hull -= e.def.damage
			e.cd = e.def.attack_ticks
			e.acted = tick
			if emit:
				events.append({"e": "hull", "amount": e.def.damage})
		e.prog = 0
		return
	if e.leg < e.route.size() and e.route[e.leg] == t:
		e.leg += 1
	if e.leg >= e.route.size() or C.manhattan(e.route[e.leg], t) != 1 or not _worm_can(tiles[e.route[e.leg]]):
		_worm_detour(e)
		if e.route.is_empty():
			e.prog = 0
			return
	var n := e.route[e.leg]
	if device_at[n] >= 0:
		if e.cd == 0:
			_hit_device(e, n)
		e.prog = 0
		return
	if e.cd == 0:
		for b in bots:
			if b.alive and b.tile == n:
				b.hp -= e.def.damage
				e.cd = e.def.attack_ticks
				e.acted = tick
				break
	if tiles[n] == OPEN:
		e.dig = 0
		_set_next(e, n)
		return
	_set_next(e, n)
	e.next = -1  # Face the rock it is digging.
	e.dig += 1
	if e.dig >= (e.def.loop_ticks * BREACH_TICKS[tiles[n]] * bore_pct) / (12 * 100):
		e.dig = 0
		e.acted = tick
		_open_tile(n, false)


## The tiles a bore worm has still to cover, for drawing its path ahead.
func worm_route(e: Enemy) -> PackedInt32Array:
	return e.route.slice(e.leg)


static func _worm_can(kind: int) -> bool:
	return kind != C.VOID and kind != C.NEST and kind != C.AMBER and kind != C.LAVA


## Something now stands where the route went (a cleared nest, a shove): find
## the next tile of the route it can still reach and go round to it.
func _worm_detour(e: Enemy) -> void:
	var j := e.leg
	while j < e.route.size() and not _worm_can(tiles[e.route[j]]):
		j += 1
	var goal := entrance if j >= e.route.size() else e.route[j]
	var head := _worm_path(e.tile, goal)
	if goal == e.tile:
		head.append_array(e.route.slice(j + 1))
		e.route = head
	elif head.is_empty():
		e.route = PackedInt32Array()
	else:
		head.append_array(e.route.slice(j + 1))
		e.route = head
	e.leg = 0


## A bore worm's whole route, worked out when it hatches: loops round the
## rock, each smaller and higher than the last, then up to the rig. The player
## sees it, so devices can wait where it will pass.
func _worm_route(from: int, laps: int, turn: int) -> PackedInt32Array:
	var x0 := W
	var x1 := 0
	var y1 := 0
	for i in N:
		if tiles[i] != C.VOID:
			x0 = mini(x0, i % W)
			x1 = maxi(x1, i % W)
			y1 = maxi(y1, i / W)
	var cx := (x0 + x1) / 2
	var top := entrance / W + 7
	var rx0 := maxi(3, (x1 - x0) / 2 - 3)
	var ry0 := maxi(3, (y1 - 3 - top) / 2)
	# Start the first loop at the point nearest the hatching tile.
	var fx := from % W
	var fy := from / W
	var a0 := 0
	var best := BIG
	for a in 32:
		var dx := cx + (rx0 * COS32[a]) / 1000 - fx
		var dy := top + ry0 + (ry0 * SIN32[a]) / 1000 - fy
		if dx * dx + dy * dy < best:
			best = dx * dx + dy * dy
			a0 = a
	var ways: Array[int] = []
	for k in laps:
		var rx := (rx0 * (laps + 1 - k)) / (laps + 1)
		var ry := (ry0 * (laps + 1 - k)) / (laps + 1)
		var cy := top + ry
		for s in 16:
			var a := (a0 + turn * 2 * s) & 31
			var x := cx + (rx * COS32[a]) / 1000
			var y := maxi(top, cy + (ry * SIN32[a]) / 1000)
			# Pull points that fall off the rock back onto it.
			var tries := 0
			while tiles[y * W + x] == C.VOID and tries < 30:
				x += signi(cx - x)
				y += signi(cy - y)
				tries += 1
			ways.append(y * W + x)
	ways.append(entrance)
	var out := PackedInt32Array()
	var cur := from
	for w in ways:
		if w == cur or not _worm_can(tiles[w]):
			continue
		var seg := _worm_path(cur, w)
		if seg.is_empty():
			continue
		out.append_array(seg)
		cur = w
	return out


## Shortest way from a to b through anything a worm can dig or walk, without
## a; empty if there is none.
func _worm_path(a: int, b: int) -> PackedInt32Array:
	var from := PackedInt32Array()
	from.resize(N)
	from.fill(-1)
	from[a] = a
	var queue: Array[int] = [a]
	var head := 0
	while head < queue.size():
		var t := queue[head]
		head += 1
		if t == b:
			break
		for d in 4:
			var n := C.nb(t, d)
			if n >= 0 and from[n] < 0 and _worm_can(tiles[n]):
				from[n] = t
				queue.append(n)
	var out := PackedInt32Array()
	if from[b] < 0:
		return out
	var t := b
	while t != a:
		out.append(t)
		t = from[t]
	out.reverse()
	return out


## Follows a field downhill to the source tile it leads to.
func _source_of(dist: PackedInt32Array, tile: int) -> int:
	var t := tile
	while dist[t] > 0:
		var best := -1
		for d in 4:
			var n := C.nb(t, d)
			if n >= 0 and dist[n] < dist[t] and (best < 0 or dist[n] < dist[best]):
				best = n
		if best < 0:
			break
		t = best
	return t


func _hit_device(e: Enemy, tile: int) -> void:
	var at := device_at[tile]
	e.cd = e.def.attack_ticks
	if at < 0:
		return
	e.acted = tick
	devices[at].hp -= e.def.damage
	if emit:
		events.append({"e": "devhit", "tile": tile})
	if e.def.reach > 1 and emit:
		events.append({"e": "spit", "x": pos_x(e), "y": pos_y(e), "to": tile})


func _sweep_dead() -> void:
	var died := false
	var i := 0
	while i < enemies.size():
		var e := enemies[i]
		i += 1
		if e.hp > 0:
			continue
		died = true
		stat_kills += 1
		kills_by[e.def.id] = int(kills_by.get(e.def.id, 0)) + 1
		if e.nest >= 0:
			nests[e.nest].alive -= 1
		if emit:
			events.append({"e": "die", "x": pos_x(e), "y": pos_y(e), "def": e.def.id})
		if e.def.on_death_count > 0:
			var child := Content.enemy(e.def.on_death_spawn)
			for c in e.def.on_death_count:
				_spawn(child, e.tile, e.nest)
	if died:
		var alive: Array[Enemy] = []
		for e in enemies:
			if e.hp > 0:
				alive.append(e)
		enemies = alive

	var lost := false
	for d in devices:
		if d.hp <= 0:
			lost = true
			devices_lost += 1
			if emit:
				events.append({"e": "devlost", "tile": d.tile})
	if lost:
		var kept: Array[Device] = []
		for d in devices:
			if d.hp > 0:
				kept.append(d)
		devices = kept
		_devices_changed()


# -------------------------------------------------------------------- devices

func _update_devices() -> void:
	var changed := false
	# A collapse replaces the device list; this pass still walks the old one.
	var list := devices
	for dev in list:
		var def := dev.def
		if dev.build > 0:
			dev.build -= 1
			if dev.build == 0:
				changed = true
				if emit:
					events.append({"e": "built", "tile": dev.tile, "def": def.id})
				if def.kind == Content.KIND_CHARGE:
					_collapse(dev)
					dev.hp = -999  # Spent.
			continue
		if def.kind == Content.KIND_DECOY:
			if dev.live > 0:
				dev.live -= 1
				if dev.live == 0:
					dev.hp = -999  # Burnt out.
					if emit:
						events.append({"e": "burnout", "tile": dev.tile})
			continue
		if dev.cd > 0:
			dev.cd -= 1
			continue
		if def.kind == Content.KIND_FLAME:
			_fire_flame(dev)
		elif def.kind == Content.KIND_REPAIR:
			_mend(dev)
		elif def.kind == Content.KIND_LANE:
			var target := _lane_target(dev)
			if target != null:
				# Fast sleepers outrun a sentry lane: some shots land behind them.
				var miss := target.def.evade_lane > 0 and rng.chance(target.def.evade_lane)
				if not miss:
					_damage_enemy(target, (def.damage * mods.damage_pct) / 100, dev.tile)
				dev.cd = def.fire_ticks
				dev.aim_x = pos_x(target)
				dev.aim_y = pos_y(target)
				dev.fired = tick
				if emit:
					events.append({"e": "shot", "from": dev.tile, "x": dev.aim_x, "y": dev.aim_y, "gun": false})
		elif def.kind == Content.KIND_AREA:
			var r := def.reach + mods.coil_range
			var sx := dev.tile % W
			var sy := dev.tile / W
			var hit := false
			for e in enemies:
				if e.hp <= 0:
					continue
				var t := _near_tile(e)
				var dx := t % W - sx
				var dy := t / W - sy
				if dx * dx + dy * dy <= r * r + r:
					_damage_enemy(e, (def.damage * mods.damage_pct) / 100, -1)
					hit = true
			if hit:
				dev.cd = def.fire_ticks
				dev.fired = tick
				if emit:
					events.append({"e": "zap", "tile": dev.tile, "range": r})
	var spent := false
	for d in devices:
		if d.hp == -999:
			spent = true
	if spent:
		var kept: Array[Device] = []
		for d in devices:
			if d.hp != -999:
				kept.append(d)
		devices = kept
		changed = true
	if changed:
		_devices_changed()


## A flame vent bursts down whichever of its short lanes holds the most
## sleepers, burning every one of them.
func _fire_flame(dev: Device) -> void:
	var sx := dev.tile % W
	var sy := dev.tile / W
	var counts: Array[int] = [0, 0, 0, 0]
	for e in enemies:
		if e.hp > 0:
			var d := _flame_dir(dev, _near_tile(e), sx, sy)
			if d >= 0 and d < 4:  # 4 is the vent's own tile, burned whichever way it fires.
				counts[d] += 1
	var best := 0
	for d in range(1, 4):
		if counts[d] > counts[best]:
			best = d
	if counts[best] == 0:
		return
	var amount := (dev.def.damage * mods.damage_pct) / 100
	for e in enemies:
		if e.hp > 0:
			var d := _flame_dir(dev, _near_tile(e), sx, sy)
			if d == best or (d == 4):
				_damage_enemy(e, amount, dev.tile)
	dev.cd = dev.def.fire_ticks
	dev.fired = tick
	dev.aim_x = best
	dev.aim_y = dev.lanes[best]
	if emit:
		events.append({"e": "flame", "from": dev.tile, "dir": best, "len": dev.lanes[best]})


## Which of a vent's lanes a tile lies in, 4 for the vent's own tile, or -1.
func _flame_dir(dev: Device, t: int, sx: int, sy: int) -> int:
	var dx := t % W - sx
	var dy := t / W - sy
	if dx == 0 and dy == 0:
		return 4
	if dx == 0:
		if dy < 0:
			return 0 if -dy <= dev.lanes[0] else -1
		return 2 if dy <= dev.lanes[2] else -1
	if dy == 0:
		if dx > 0:
			return 1 if dx <= dev.lanes[1] else -1
		return 3 if -dx <= dev.lanes[3] else -1
	return -1


## A repair station mends the devices and drill bots in reach, a little each
## pulse. It does not mend itself or the hull.
func _mend(dev: Device) -> void:
	var r := dev.def.reach
	var sx := dev.tile % W
	var sy := dev.tile / W
	var mended := false
	for d in devices:
		if d == dev or d.build > 0 or d.hp <= 0 or d.hp >= d.hp_max:
			continue
		var dx := d.tile % W - sx
		var dy := d.tile / W - sy
		if dx * dx + dy * dy <= r * r + r:
			d.hp = mini(d.hp_max, d.hp + dev.def.heal)
			mended = true
	for b in bots:
		if not b.drill or not b.alive or b.hp >= b.hp_max:
			continue
		var t := _near_tile(b)
		var dx := t % W - sx
		var dy := t / W - sy
		if dx * dx + dy * dy <= r * r + r:
			b.hp = mini(b.hp_max, b.hp + dev.def.heal)
			mended = true
	dev.cd = dev.def.fire_ticks
	if mended:
		dev.fired = tick
		if emit:
			events.append({"e": "mend", "tile": dev.tile, "range": r})


## The tile a mover is closest to.
func _near_tile(m: Mover) -> int:
	return m.next if m.next >= 0 and m.prog * 2 >= UNIT else m.tile


## The closest enemy standing in one of a sentry's straight lanes.
func _lane_target(dev: Device) -> Enemy:
	var sx := dev.tile % W
	var sy := dev.tile / W
	var best: Enemy = null
	var best_d := BIG
	for e in enemies:
		if e.hp <= 0:
			continue
		var t := _near_tile(e)
		var dx := t % W - sx
		var dy := t / W - sy
		var ok := false
		if dx == 0:
			ok = -dy <= dev.lanes[0] if dy <= 0 else dy <= dev.lanes[2]
		elif dy == 0:
			ok = dx <= dev.lanes[1] if dx > 0 else -dx <= dev.lanes[3]
		var d := absi(dx) + absi(dy)
		if ok and d < best_d:
			best_d = d
			best = e
	return best


func _update_gun() -> void:
	if rig.gun_range <= 0:
		return
	if gun_cd > 0:
		gun_cd -= 1
		return
	var ex := entrance % W
	var ey := entrance / W
	var reach2 := rig.gun_range * rig.gun_range + rig.gun_range
	var best: Enemy = null
	for e in enemies:
		if e.hp <= 0:
			continue
		var dx := e.tile % W - ex
		var dy := e.tile / W - ey
		if dx * dx + dy * dy > reach2:
			continue
		if best == null or rig_all[e.tile] < rig_all[best.tile]:
			best = e
	if best == null:
		return
	_damage_enemy(best, rig.gun_damage, entrance)
	gun_cd = (rig.gun_fire_ticks * mods.gun_cd_pct) / 100
	gun_aim_x = pos_x(best)
	gun_aim_y = pos_y(best)
	gun_fired = tick
	if emit:
		events.append({"e": "shot", "from": entrance - W, "x": gun_aim_x, "y": gun_aim_y, "gun": true})


# ------------------------------------------------------------------- upgrades

func _roll_offer() -> Array[String]:
	var pool: Array[Content.UpgradeDef] = []
	for u in Content.upgrades:
		if not owned.has(u.id) and (u.needs == "" or owned.has(u.needs)) and (u.device == "" or can_use(u.device)) \
				and (upgrade_pool.is_empty() or upgrade_pool.has(u.id)) \
				and not u.not_on.has(asteroid.id) \
				and (rig.gun_range > 0 or not (u.add.has("gun_cd_pct") or u.put.has("gun_cd_pct"))):
			pool.append(u)
	# Relics are rare: at most one a hand, in about two hands of five.
	var relics: Array[Content.UpgradeDef] = []
	var rest: Array[Content.UpgradeDef] = []
	for u in pool:
		if u.family == "relic":
			relics.append(u)
		else:
			rest.append(u)
	var relic := ""
	if not relics.is_empty() and rng.chance(RELIC_PCT):
		relic = relics[rng.below(relics.size())].id
	var out: Array[String] = []
	while out.size() < (2 if relic != "" else 3) and not rest.is_empty():
		var u: Content.UpgradeDef = rest.pop_at(rng.below(rest.size()))
		out.append(u.id)
	if relic != "":
		out.append(relic)
	return out


func _open_offer() -> void:
	pending_offers -= 1
	offer = _roll_offer()
	if offer.is_empty():
		return
	phase = "pick"
	if emit:
		events.append({"e": "offer"})


func _close_offer() -> void:
	offer = []
	phase = "play"
	if pending_offers > 0:
		_open_offer()


func _pick(i: int, again: bool) -> void:
	if i < 0 or i >= offer.size():
		return
	_apply_upgrade(Content.upgrade(offer[i]))
	# Amber buys a second pick from the same hand.
	if again and amber >= 2 and offer.size() > 1:
		amber -= 2
		offer.remove_at(i)
		return
	_close_offer()


func _apply_upgrade(u: Content.UpgradeDef) -> void:
	var hull_pct := mods.hull_pct
	var window_ticks := mods.window_ticks
	var door_hp_pct := mods.door_hp_pct
	var lullaby := mods.lullaby
	for k: String in u.add:
		mods.set(k, int(mods.get(k)) + int(u.add[k]))
	for k: String in u.put:
		mods.set(k, int(u.put[k]))
	owned.append(u.id)

	if mods.hull_pct != hull_pct:
		var top_hull := (rig.hull * mods.hull_pct) / 100
		hull += top_hull - hull_max
		hull_max = top_hull
	window_left += mods.window_ticks - window_ticks
	if mods.lullaby != lullaby:
		lull += 1
	if u.id == "shockwave":
		shock_ready = true
	while bots.size() < rig.drill_bots + rig.haulers + mods.haulers:
		bots.append(_make_bot(false))
	for b in bots:
		var base := rig.drill_health if b.drill else rig.hauler_health
		var top_hp := (base * (mods.drill_hp_pct if b.drill else mods.haul_hp_pct)) / 100
		if top_hp != b.hp_max:
			b.hp += top_hp - b.hp_max
			b.hp_max = top_hp
	if mods.door_hp_pct != door_hp_pct:
		for d in devices:
			if d.def.kind != Content.KIND_DOOR:
				continue
			var top_hp := (d.def.health * mods.door_hp_pct) / 100
			d.hp += top_hp - d.hp_max
			d.hp_max = top_hp
	dirty_tiles = true  # Sentry lanes may have grown.
	if emit:
		events.append({"e": "upgrade", "id": u.id})


# ----------------------------------------------------------------------- misc

var _h: int


func _mix(v: int) -> void:
	_h = Rng.imul(_h ^ (v & 0xFFFF), 0x01000193)
	_h = Rng.imul(_h ^ ((v & 0xFFFFFFFF) >> 16), 0x01000193)


## A hash of the run state. Two runs with the same log must agree on it.
func state_hash() -> int:
	_h = 0x811C9DC5
	_mix(tick)
	_mix(hull)
	_mix(hold_centi)
	_mix(amber)
	_mix(tremor)
	_mix(rng.s)
	_mix(window_left)
	_mix(power_spent)
	_mix(plan.size())
	if rime_frozen > 0 or not rime.is_empty():
		_mix(rime_frozen)
		_mix(rime.size())
	if not fills.is_empty() or free_charges > 0 or shock_ready or lull > 0:
		_mix(fills.size())
		_mix(free_charges)
		_mix(1 if shock_ready else 0)
		_mix(lull)
	if asteroid.tide_ticks > 0:
		_mix(tide_row)
		_mix(tide_cd)
		_mix(drowned)
	if lava_bursts > 0:
		_mix(lava_bursts)
		_mix(hot.size())
		_mix(ore_burned)
	for i in N:
		_mix(tiles[i] | (loose[i] << 4) | (revealed[i] << 8))
	for e in enemies:
		_mix(e.id)
		_mix(e.tile)
		_mix(e.next)
		_mix(e.prog)
		_mix(e.hp)
		if e.def.loop_laps > 0:
			_mix(e.leg)
			_mix(e.dig)
		if e.def.magma_ticks > 0:
			_mix(e.magma_cd)
	for b in bots:
		_mix(b.tile)
		_mix(b.next)
		_mix(b.prog)
		_mix(b.hp)
		_mix(b.cargo.size())
	for d in devices:
		_mix(d.tile)
		_mix(d.hp)
		_mix(d.build)
		_mix(d.cd)
		if d.def.kind == Content.KIND_DECOY:
			_mix(d.live)
	for n in nests:
		_mix(n.state)
		_mix(n.alive)
		_mix(n.queue.size())
	return _h


## Rebuilds a run from its config and command log. With no tick given the run
## plays to its end; with one, it stops there (used to resume a saved run).
static func replay(cfg: Dictionary, entries: Array, until_tick: int = -1) -> RefCounted:
	var w := new(int(cfg.seed), String(cfg.asteroid), String(cfg.rig), cfg.get("loadout", {}), cfg.get("terms", {}))
	w.emit = false
	var i := 0
	while true:
		while i < entries.size() and int(entries[i].t) == w.tick:
			w.apply(entries[i].c)
			i += 1
		if w.phase == "over" or (until_tick >= 0 and w.tick >= until_tick):
			break
		if w.phase == "pick":
			break  # Waiting for a pick that the log does not hold.
		w.tick_once()
	w.emit = true
	return w
