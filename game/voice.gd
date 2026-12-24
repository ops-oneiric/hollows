extends RefCounted
## The rig's onboard assistant: dry one-line comments, and the guided prompts
## of a player's first drop. Tone is blue-collar and wry.

const World = preload("res://sim/world.gd")
const C = preload("res://sim/consts.gd")
const Content = preload("res://sim/content.gd")

const LINES := {
	"start": "DrillBot down. The rock is yours for ten minutes. Try not to wake it.",
	"first_ore": "Deposit received.",
	"wake": "Something is stirring.",
	"breached": "You dug into a nest. Bold move.",
	"core": "The core is awake.",
	"connect": "They're in your tunnels now.",
	"cleared": "Nest is quiet. Amber in the chamber, if you want it.",
	"hull_half": "Hull at half strength.",
	"hull_low": "Hull critical. Lift off now!!",
	"late": "Sixty seconds left. The rock will be gone soon.",
	"gas": "That was a gas pocket. Scans are free, you know.",
	"lava": "Lava scorches everything it touches.",
	"rig_mole": "Mole rig. Two drills, one thin hull. Every tile still shakes the rock, and now twice as often.",
	"rig_bastion": "Bastion rig. Thick hull, big gun, and a slow drill that shakes the rock like a dropped toolbox.",
	"rig_ghost": "Ghost rig. Quiet digging, a thin skin, and no gun. If anything reaches us, it is just us and our feelings.",
	"start_tide": "Tide rock. Water comes up from below, a row at a time, and jumps at every mark. Dig the deep ore first, then climb.",
	"surge": "The tide jumped. Anything we left down there is drowning.",
	"drown": "The water took one of ours. Keep everything above the line.",
	"undertow": "Undertow. Slow on rock, fast in water, and the water heals it.",
	"start_lava": "Lava rock. Scan before you dig. The orange seams are lava, and lava does not care whose tunnel it is.",
	"drill": "Drill destroyed. Back in a few seconds.",
	"hauler": "Hauler down!",
	"tremor": "Tremor is climbing. Be prepared!",
	"liftoff": "Liftoff sequence initiated.",
	"collapse": "Tunnel collapsed. On purpose, I assume.",
	"shock": "Shockwave. Everything near the rig is seeing stars. Use the next three seconds well.",
	"lull": "That mark passed and nothing woke. The lullaby worked.",
	"fill": "Tunnel filled. Rubble is a door that nobody can open, including us.",
	"devlost": "Defender down!",
	"start_ice": "Ice rock. Digs like butter. Unused tunnels freeze over.",
	"freeze": "A tunnel froze shut.",
	"borer": "That one is digging its own way in.",
	"guard": "Something big is sleeping in that nest.",
	"roused": "The brood guard is up. You went near its nest.",
	"start_hive": "Hive rock. One nest, the size of a house. It wakes a bit more at every mark.",
	"hive_first": "The hive's awake. That was the first stage. There are four more.",
	"hive_stage": "The hive's stirring again. Bigger brood this time.",
	"hive_last": "Last stage. Whatever runs that hive is coming out.",
	"hive_rest": "The hive is settling. For now…",
	"start_hollow": "Hollow rock. The caverns already join every nest. Less digging, more company.",
	"queen": "Rime queen. Every tunnel she walks freezes shut behind her.",
	"worm": "Bore worm. It loops before it comes for us.",
	"mother": "Cinder mother. She bursts every lava pocket she walks past.",
}

## The prompts of the guided drop, which runs until the first lift-off. The
## sentry comes before the first tremor mark, and the wake stops time.
const STEPS: Array[String] = [
	"Drag from the glowing shaft to draw a tunnel",
	"Dig through ore. The hauler carries it home",
	"Tap a tunnel tile, then tap Sentry to defend",
	"Each mark on the tremor meter wakes a nest",
	"Sleepers coming! Put a sentry on their route",
	"Hold LIFT OFF to leave with your haul",
]
## Shown in the wake's pause once the new sentry is down.
const RESUME := "Tap Resume to start the clock again"
## The steps the code names: the wake, and the way out.
const WAKE := 4
const LEAVE := 5

## Line to show, or "" to show nothing.
var line := ""
## Prompt to show, or "".
var prompt := ""
var step := -1
## Sentries and other devices standing when the first nest woke, or -1.
var _had := -1
var _said := {}
var _hide_in := 0.0


## The lines said so far this run, to save with it.
func said() -> Array:
	return _said.keys()


## `before` lists the lines a resumed run has already heard.
func reset(guided: bool, w: World, before: Array = []) -> void:
	_said.clear()
	for key: Variant in before:
		_said[String(key)] = true
	if w.tick > 0:
		# Back on a rock already begun: no welcome.
		line = ""
		_hide_in = 0.0
	elif w.hazard == 1 and w.modifiers.is_empty():
		var key := "start_" + w.asteroid_id if LINES.has("start_" + w.asteroid_id) else "start"
		# On a plain Iron rock, a rig other than the Prospector says what it is.
		if w.asteroid_id == "iron" and LINES.has("rig_" + w.rig_id):
			key = "rig_" + w.rig_id
		_say(key)
	else:
		# Harder rocks: say what is different, not the usual welcome.
		var names: Array[String] = []
		for m in w.modifiers:
			names.append(String(Content.modifier(m).name).to_lower())
		var minutes := w.mods.window_ticks / (60 * C.TPS)
		line = "Hazard %d %s rock%s. %d minutes on the clock." % [
			w.hazard, w.asteroid_id, (", " + " and ".join(names)) if not names.is_empty() else "", minutes]
		_hide_in = 6.0
	step = 0 if guided else -1
	# A run resumed after its first wake has had its stop already.
	_had = 0 if w.waves_woken > 0 else -1


func stop() -> void:
	step = -1
	prompt = ""


## True once on a guided drop, when the first nest to wake has picked its way
## out: the game should stop time there, with the route on show, while the
## player builds. Not while lifting off.
func stop_for_wake(w: World) -> bool:
	if step < 0 or step >= LEAVE or _had >= 0 or w.waves_woken == 0 or w.liftoff >= 0:
		return false
	if w.breaches.is_empty() and not w.nests.any(func(n: World.Nest) -> bool: return n.state == World.AWAKE):
		return false
	step = WAKE
	_had = w.devices.size()
	return true


func _say(key: String, repeat: bool = false) -> void:
	if not repeat and _said.has(key):
		return
	_said[key] = true
	line = LINES[key]
	_hide_in = 5.0


func on_event(ev: Dictionary, w: World) -> void:
	match ev.e:
		"bank":
			_say("first_ore")
		"freeze":
			if not ev.get("rime", false):
				_say("freeze")
		"wake":
			var stages := int(ev.get("stages", 1))
			if stages > 1:
				var key := "hive_stage"
				if int(ev.stage) >= stages:
					key = "hive_last"
				elif int(ev.stage) == 1:
					key = "hive_first"
				_say(key, true)
			else:
				_say("core" if w.nests[ev.nest].core else ("breached" if ev.breached else "wake"), true)
		"connect":
			_say("connect")
		"cleared":
			_say("cleared")
		"rested":
			_say("hive_rest", true)
		"gas":
			_say("gas")
		"lava":
			_say("lava")
		"tide":
			if ev.surge:
				_say("surge")
		"drown":
			_say("drown")
		"botlost":
			_say("drill" if ev.drill else "hauler", true)
		"liftoff":
			_say("liftoff")
		"collapse":
			_say("collapse")
		"shock":
			_say("shock")
		"lull":
			_say("lull", true)
		"fill":
			_say("fill")
		"devlost":
			_say("devlost")
		"spawn":
			if ev.def == "borer":
				_say("borer")
			elif ev.def == "brood_guard":
				_say("guard")
			elif ev.def == "bore_worm":
				_say("worm")
			elif ev.def == "rime_queen":
				_say("queen")
			elif ev.def == "cinder_mother":
				_say("mother")
			elif ev.def == "undertow":
				_say("undertow")
		"roused":
			_say("roused", true)


func update(w: World, dt: float, paused: bool = false) -> void:
	if w.hull * 4 < w.hull_max:
		_say("hull_low")
	elif w.hull * 2 < w.hull_max:
		_say("hull_half")
	if w.window_left < 60 * 30:
		_say("late")
	var marks := w.thresholds()
	if w.threshold_idx < marks.size() and w.tremor >= marks[w.threshold_idx] * 80 and not w.wave_active():
		_say("tremor")
	if _hide_in > 0.0:
		_hide_in -= dt
		if _hide_in <= 0.0:
			line = ""

	prompt = ""
	if step < 0 or step >= STEPS.size():
		return
	if w.liftoff >= 0:
		step = STEPS.size()  # On the way out; nothing left to teach.
		return
	# A hull below half is the time to go, whatever was being taught.
	if step < LEAVE and w.hull * 2 < w.hull_max:
		step = LEAVE
	# The lift-off prompt waits until there is something worth leaving with.
	if step == LEAVE and w.stat_waves < 1 and w.hull * 2 >= w.hull_max:
		return
	if step == WAKE and paused and _built(w):
		prompt = RESUME
		return
	if _step_done(w):
		step += 1
	if step < STEPS.size():
		prompt = STEPS[step]


## A device added since the wake, or no power left for one.
func _built(w: World) -> bool:
	return w.devices.size() > maxi(0, _had) or w.power_total() - w.power_used() < Content.device("sentry").power


func _step_done(w: World) -> bool:
	match step:
		0:
			return w.stat_dug >= 4
		1:
			return w.hold_value() > 0
		2:
			return not w.devices.is_empty() or w.waves_woken > 0
		3:
			# Not on the wake itself: frames are drawn between it and the stop,
			# which waits for the route.
			return _had >= 0 or w.stat_waves > 0
		WAKE:
			return _built(w) or w.stat_waves > 0
	return w.liftoff >= 0
