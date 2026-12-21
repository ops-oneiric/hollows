extends RefCounted
## The rig's onboard assistant: dry one-line comments, and the guided prompts
## of a player's first drop. Tone is blue-collar and wry.

const World = preload("res://sim/world.gd")
const C = preload("res://sim/consts.gd")
const Content = preload("res://sim/content.gd")

const LINES := {
	"start": "Rig down. The rock is yours for ten minutes. Try not to wake it.",
	"first_ore": "Ore in the hold. That is the whole job, really.",
	"wake": "Something woke up. It heard the drilling. So did I.",
	"breached": "You dug into a nest. Bold. Wrong, but bold.",
	"core": "The core is awake. That is the big one.",
	"connect": "They are in your tunnels now. Technically, you built them a road.",
	"cleared": "Nest is quiet. There is amber in the chamber, if you want it.",
	"hull_half": "Hull at half. I would like to file a complaint.",
	"hull_low": "Hull critical. I am pointing at the lift-off button.",
	"late": "Sixty seconds of window left. The rock does not wait.",
	"gas": "That was a gas pocket. Scans are free, you know.",
	"lava": "Lava. It runs downhill, and so does everything it lands on.",
	"rig_mole": "Mole rig. Two drills, one thin hull. Every tile still shakes the rock, and now twice as often.",
	"rig_bastion": "Bastion rig. Thick hull, big gun, and a slow drill that shakes the rock like a dropped toolbox.",
	"rig_ghost": "Ghost rig. Quiet digging, a thin skin, and no gun. If anything reaches us, it is just us and our feelings.",
	"start_tide": "Tide rock. Water comes up from below, a row at a time, and jumps at every mark. Dig the deep ore first, then climb.",
	"surge": "The tide jumped. Anything we left down there is swimming now.",
	"drown": "The water took one of ours. Keep everything above the line.",
	"undertow": "Undertow. Slow on rock, fast in water, and the water heals it. Meet it high, on dry rock.",
	"start_lava": "Lava rock. Scan before you dig. The orange seams are lava, and lava does not care whose tunnel it is.",
	"drill": "Drill bot is gone. A new one in ten seconds. Be nicer to it.",
	"hauler": "We lost a hauler. And whatever it was carrying.",
	"tremor": "Tremor is climbing. The next nest is a light sleeper.",
	"liftoff": "Lift-off sequence started. Anything still in the tunnels stays there.",
	"collapse": "Tunnel collapsed. On purpose, I assume.",
	"shock": "Shockwave. Everything near the rig is seeing stars. Use the next three seconds well.",
	"lull": "That mark passed and nothing woke. The lullaby worked. Do not get used to it.",
	"fill": "Tunnel filled. Rubble is a door that nobody can open, including us.",
	"devlost": "They ate one of your devices. It was not cheap.",
	"start_ice": "Ice rock. Digs like butter. Unused tunnels freeze over, so keep traffic moving.",
	"freeze": "A tunnel froze shut. Nothing gets through there now. Nothing.",
	"borer": "That one is digging its own way in. Straight at us. A sentry likes a straight line.",
	"guard": "Something big is sitting in that nest. It has not moved. Let us keep it that way for now.",
	"roused": "The brood guard is up. You went near its nest.",
	"start_hive": "Hive rock. One nest, and it is the size of a house. It wakes a bit more at every mark.",
	"hive_first": "The hive is awake. That was the first stage. There are four more.",
	"hive_stage": "The hive is stirring again. Bigger brood this time.",
	"hive_last": "Last stage. Whatever runs that hive is coming out.",
	"hive_rest": "The hive is settling. It will not stay settled.",
	"start_hollow": "Hollow rock. The caverns already join every nest. Less digging, more company.",
	"queen": "Rime queen. Every tunnel she walks freezes shut behind her. Give everything down there a second way home.",
	"worm": "Bore worm. It loops before it comes for us. The pink line is where it is going. Be there first.",
	"mother": "Cinder mother. She bursts every lava pocket she walks past. Keep our things out from under them, or pop them first.",
}

## The five prompts of the guided first drop.
const STEPS: Array[String] = [
	"Drag from the glowing shaft to draw a tunnel",
	"Dig through ore. The hauler carries it home",
	"Each mark on the tremor meter wakes a nest",
	"Tap a tunnel tile, then tap Sentry to defend",
	"Hold LIFT OFF to leave with your haul",
]

## Line to show, or "" to show nothing.
var line := ""
## Prompt to show, or "".
var prompt := ""
var step := -1
var _said := {}
var _hide_in := 0.0


func reset(guided: bool, w: World) -> void:
	_said.clear()
	if w.hazard == 1 and w.modifiers.is_empty():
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


func stop() -> void:
	step = -1
	prompt = ""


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


func update(w: World, dt: float) -> void:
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
	# The lift-off prompt waits until there is something worth leaving with.
	if step == 4 and w.stat_waves < 1:
		return
	if _step_done(w):
		step += 1
	if step < STEPS.size():
		prompt = STEPS[step]


func _step_done(w: World) -> bool:
	match step:
		0:
			return w.stat_dug >= 4
		1:
			return w.hold_value() > 0
		2:
			return w.threshold_idx > 0 or w.waves_woken > 0
		3:
			return not w.devices.is_empty() or w.stat_waves > 0
	return w.liftoff >= 0
