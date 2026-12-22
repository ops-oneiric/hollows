extends Node
## Placeholder sound: a few synthesized cues so the prototype can be played by
## ear. Every cue has a visual twin, so the game is fully playable muted.
## Final audio is a contracted job (about 80 effects); this is a stand-in.

const C = preload("res://sim/consts.gd")

const RATE := 22050
const VOICES := 10
## Overall loudness of the placeholder cues.
const GAIN := 3.0
## Least time between two plays of the same cue, in milliseconds.
const GAPS := {"spark": 150, "tick": 35, "dig": 60, "bank": 50, "shot": 70, "zap": 120, "die": 40, "hull": 150, "flame": 250, "mend": 900, "freeze": 500, "tide": 400, "drown": 300}

## The rig's calls when ore comes in: seconds long, and how many times its
## beak opens. They play in turn, from a shuffled bag.
const CALLS := {
	"call_caw": [0.32, 1], "call_caw2": [0.7, 2], "call_chirp": [0.26, 2], "call_trill": [0.38, 7],
	"call_coo": [0.62, 2], "call_whistle": [0.5, 1], "call_squawk": [0.26, 1], "call_chitter": [0.34, 5],
}

var on := true
## Cues made so far, by id. The rest are made on worker threads after launch,
## or on the spot if one is wanted before its turn.
var _cues := {}
## Every cue's recipe: [tones, far, robot].
var _recipes := {}
var _order: Array[String] = []
var _lock := Mutex.new()
var _making := -1
var _bag: Array[String] = []
var _last_call := ""
var _players: Array[AudioStreamPlayer] = []
var _next := 0
var _last := {}


func _ready() -> void:
	for i in VOICES:
		var player := AudioStreamPlayer.new()
		add_child(player)
		_players.append(player)
	# Each tone is [frequency, seconds, wave, volume, slide to, delay].
	_cue("dig_hard", [[90, 0.07, "square", 0.03, 60]])
	_cue("dig_soft", [[220, 0.07, "square", 0.03, 60]])
	_cue("dig_rock", [[150, 0.07, "square", 0.03, 60]])
	_cue("ore", [[660, 0.08, "triangle", 0.05]])
	for kind in range(1, 4):
		# Higher for rarer ore.
		_cue("bank%d" % kind, [[520 + kind * 220, 0.14, "triangle", 0.07, 880 + kind * 260]])
	_cue("wake", [[140, 0.5, "sawtooth", 0.09, 50], [900, 0.25, "square", 0.04, 300, 0.12]])
	_cue("connect", [[300, 0.3, "sawtooth", 0.05, 600]])
	_cue("cleared", [[523, 0.12, "triangle", 0.07], [659, 0.12, "triangle", 0.07, 0, 0.1], [784, 0.2, "triangle", 0.07, 0, 0.2]])
	_cue("shot_gun", [[500, 0.05, "square", 0.025, 200]])
	_cue("shot", [[720, 0.05, "square", 0.025, 200]])
	_cue("zap", [[1200, 0.1, "sawtooth", 0.03, 300]])
	_cue("flame", [[110, 0.3, "noise", 0.06, 70]])
	_cue("lure", [[990, 0.08, "square", 0.04], [990, 0.08, "square", 0.04, 0, 0.16], [990, 0.08, "square", 0.04, 0, 0.32]])
	_cue("freeze", [[1800, 0.25, "triangle", 0.025, 2600], [2400, 0.2, "triangle", 0.02, 3200, 0.08]])
	_cue("mend", [[700, 0.12, "sine", 0.03, 900]])
	_cue("die", [[400, 0.09, "sine", 0.05, 90]])
	_cue("hull", [[180, 0.18, "square", 0.07, 120]])
	_cue("boom", [[80, 0.5, "sawtooth", 0.12, 30]])
	_cue("lava", [[55, 1.1, "sawtooth", 0.1, 35], [300, 0.9, "noise", 0.05, 120, 0.05, "swell"]])
	_cue("lost", [[300, 0.3, "square", 0.06, 60]])
	# The tide: a low swell for a row, a bigger one and a slosh for a surge,
	# and a gurgle as something goes under.
	_cue("tide", [[70, 0.9, "noise", 0.04, 140, 0.0, "swell"]])
	_cue("surge", [[48, 1.4, "noise", 0.09, 160, 0.0, "swell"], [65, 1.2, "sine", 0.08, 40, 0.1, "swell"]])
	_cue("drown", [[420, 0.12, "sine", 0.05, 220], [360, 0.12, "sine", 0.045, 180, 0.12], [300, 0.18, "sine", 0.04, 120, 0.24]])
	_cue("scan", [[500, 0.4, "sine", 0.05, 1500]])
	_cue("upgrade", [[660, 0.1, "triangle", 0.06], [990, 0.2, "triangle", 0.06, 0, 0.09]])
	_cue("liftoff", [[60, 1.5, "sawtooth", 0.08, 200]])
	_cue("beep", [[880, 0.08, "square", 0.04]])
	_cue("fill", [[130, 0.2, "noise", 0.06, 60]])
	_cue("shock", [[90, 0.6, "sawtooth", 0.1, 40], [1400, 0.35, "square", 0.03, 200, 0.02]])
	_cue("spark", [[1600, 0.05, "square", 0.018, 900]])
	_cue("lull", [[392, 0.3, "sine", 0.05], [330, 0.3, "sine", 0.05, 0, 0.28], [262, 0.5, "sine", 0.05, 0, 0.56]])
	# The last five seconds of a lift-off, then the engines at full burn.
	_cue("count", [[660, 0.12, "square", 0.05], [1320, 0.05, "sine", 0.02]])
	_cue("count_last", [[990, 0.22, "square", 0.06], [1980, 0.08, "sine", 0.03]])
	_cue("engine", [[48, 3.6, "noise", 0.2, 140, 0.0, "swell"], [62, 3.4, "sawtooth", 0.07, 260, 0.0, "swell"],
		[31, 3.0, "sine", 0.12, 45, 0.0, "swell"]])
	_cue("pod", [[160, 1.6, "noise", 0.12, 420, 0.0, "swell"]])
	# The rig on the home screen, squawking like a robotic crow somewhere off
	# across the rock: soft, dulled and with a faint echo.
	var kraa := [[760, 0.3, "rasp", 0.075, 470, 0.0, "swell"], [1520, 0.28, "square", 0.012, 900, 0.0, "swell"],
		[420, 0.3, "noise", 0.022, 300, 0.0, "swell"]]
	_cue("caw", kraa, true)
	var twice := kraa.duplicate(true)
	for tone: Array in kraa:
		var again: Array = tone.duplicate()
		again[0] = float(again[0]) * 0.92
		again[4] = float(again[4]) * 0.9
		again[5] = 0.38
		twice.append(again)
	_cue("caw2", twice, true)
	# The same crow, further off still, for ore coming in mid-run, and the
	# rest of its repertoire. All of it crunched down like an old speaker.
	_cue("call_caw", _softer(kraa, 0.7), true, true)
	_cue("call_caw2", _softer(twice, 0.7), true, true)
	_cue("call_chirp", [[1700, 0.07, "square", 0.05, 2600], [1800, 0.08, "square", 0.05, 2800, 0.13],
		[3400, 0.06, "sine", 0.018, 5200, 0.0]], true, true)
	var trill: Array = []
	for k in 7:
		trill.append([2300 if k % 2 == 0 else 1850, 0.045, "triangle", 0.09, 0, k * 0.052])
	_cue("call_trill", trill, true, true)
	_cue("call_coo", [[520, 0.24, "sine", 0.028, 470, 0.0, "swell"], [1040, 0.24, "square", 0.005, 940, 0.0, "swell"],
		[470, 0.32, "sine", 0.028, 390, 0.3, "swell"], [940, 0.32, "square", 0.005, 780, 0.3, "swell"]], true, true)
	_cue("call_whistle", [[1150, 0.2, "sine", 0.042, 2200, 0.0, "swell"], [2200, 0.3, "sine", 0.042, 950, 0.2, "swell"]], true, true)
	_cue("call_squawk", [[980, 0.2, "rasp", 0.07, 620, 0.0, "swell"], [500, 0.2, "noise", 0.025, 320, 0.0, "swell"]], true, true)
	var chitter: Array = []
	for k in 5:
		chitter.append([2600 - k * 220, 0.035, "square", 0.06, 2200 - k * 220, k * 0.065])
	_cue("call_chitter", chitter, true, true)
	# Results: a counter ticking up, a line finished, the total landing.
	_cue("tick", [[1500, 0.022, "square", 0.022]])
	_cue("tally", [[784, 0.09, "triangle", 0.06], [1175, 0.12, "triangle", 0.05, 0, 0.06]])
	_cue("ding", [[988, 0.3, "triangle", 0.08], [1319, 0.5, "triangle", 0.07, 0, 0.1], [1976, 0.6, "sine", 0.03, 0, 0.18]])
	_making = WorkerThreadPool.add_group_task(_make_nth, _order.size(), 2, false, "sound cues")


func _exit_tree() -> void:
	_wait_made()


## Waits for the worker threads to finish making cues.
func _wait_made() -> void:
	if _making >= 0:
		WorkerThreadPool.wait_for_group_task_completion(_making)
		_making = -1


func _make_nth(i: int) -> void:
	_made(_order[i])


## A cue's sound, made now if it is not there yet.
func _made(id: String) -> AudioStreamWAV:
	_lock.lock()
	var got: AudioStreamWAV = _cues.get(id)
	_lock.unlock()
	if got != null:
		return got
	var recipe: Array = _recipes[id]
	got = _synth(recipe[0], recipe[1], recipe[2])
	_lock.lock()
	_cues[id] = got
	_lock.unlock()
	return got


## The same tones, quieter.
static func _softer(tones: Array, by: float) -> Array:
	var out := tones.duplicate(true)
	for tone: Array in out:
		tone[3] = float(tone[3]) * by
	return out


## `far` makes a cue sound distant: its highs rolled off and two faint echoes
## behind it. `robot` crunches it first: fewer samples, fewer levels.
func _cue(id: String, tones: Array, far: bool = false, robot: bool = false) -> void:
	_recipes[id] = [tones, far, robot]
	_order.append(id)


## Runs on worker threads: touches nothing but its arguments.
static func _synth(tones: Array, far: bool, robot: bool) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var length := 0.0
	for tone: Array in tones:
		length = maxf(length, float(tone[1]) + (float(tone[5]) if tone.size() > 5 else 0.0))
	if far:
		length += 0.3
	var samples := PackedFloat32Array()
	samples.resize(int(length * RATE) + 1)
	for tone: Array in tones:
		var freq := float(tone[0])
		var dur := float(tone[1])
		var wave: String = tone[2]
		var vol := float(tone[3])
		var slide := float(tone[4]) if tone.size() > 4 else 0.0
		var start := int((float(tone[5]) if tone.size() > 5 else 0.0) * RATE)
		# "swell": rises fast, holds, then fades, like an engine; otherwise
		# the volume falls away like a plucked string.
		var swell: bool = tone.size() > 6 and tone[6] == "swell"
		var count := int(dur * RATE)
		var phase := 0.0
		for i in count:
			var f := float(i) / count
			var hz := freq * pow(slide / freq, f) if slide > 0.0 else freq
			phase = fmod(phase + hz / RATE, 1.0)
			var v := 0.0
			match wave:
				"square":
					v = 1.0 if phase < 0.5 else -1.0
				"sawtooth":
					v = 2.0 * phase - 1.0
				"triangle":
					v = 4.0 * absf(phase - 0.5) - 1.0
				"rasp":
					# A sawtooth chopped at 70 Hz: the robot's crow-like croak.
					var chop := 1.0 if fmod(float(i) / RATE * 70.0, 1.0) < 0.55 else 0.25
					v = (2.0 * phase - 1.0) * chop
				"noise":
					# A roar: noise shaped by a low tone.
					v = (rng.randf() * 2.0 - 1.0) * (0.6 + 0.4 * sin(phase * TAU))
				_:
					v = sin(phase * TAU)
			var env := minf(1.0, f * 6.0) * pow(1.0 - f, 0.8) if swell else pow(0.0001 / vol, f)
			samples[start + i] += v * vol * env
	if robot:
		# Hold every fourth sample (about 5.5 kHz) and round to 24 levels.
		var held := 0.0
		for i in samples.size():
			if i % 4 == 0:
				held = roundf(samples[i] * GAIN * 24.0) / (24.0 * GAIN)
			samples[i] = held
	if far:
		# A one-pole low-pass near 900 Hz, then echoes at 110 and 230 ms.
		var a := 1.0 - exp(-TAU * 900.0 / RATE)
		var y := 0.0
		for i in samples.size():
			y += a * (samples[i] - y)
			samples[i] = y
		var dry := samples.duplicate()
		for echo: Array in [[0.11, 0.3], [0.23, 0.12]]:
			var lag := int(float(echo[0]) * RATE)
			for i in range(lag, samples.size()):
				samples[i] += dry[i - lag] * float(echo[1])
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i] * GAIN, -1.0, 1.0) * 32767.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.stereo = false
	stream.data = data
	return stream


func cue(id: String, gate: String = "", pitch: float = 1.0) -> void:
	if not on:
		return
	if gate != "":
		var now := Time.get_ticks_msec()
		if now - int(_last.get(gate, -100000)) < int(GAPS[gate]):
			return
		_last[gate] = now
	var player := _players[_next]
	_next = (_next + 1) % VOICES
	player.stream = _made(id)
	player.pitch_scale = pitch
	player.play()


## The rig's next call, in turn: plays it (unless muted) and returns its
## [seconds, beak openings] so the rig can be drawn calling either way.
func rig_call() -> Array:
	if _bag.is_empty():
		for id: String in CALLS:
			_bag.append(id)
		_bag.shuffle()
		if _bag[_bag.size() - 1] == _last_call:
			_bag.reverse()  # Never the same call twice running.
	var id: String = _bag.pop_back()
	_last_call = id
	if on:
		cue(id)
	return CALLS[id]


## Plays the cue for a simulation event, if it has one.
func play(ev: Dictionary) -> void:
	if not on:
		return
	match ev.e:
		"dig":
			# Pitch changes with rock type.
			cue("dig_hard" if ev.was == C.HARD else ("dig_soft" if ev.was == C.REGOLITH or ev.was == C.FROST else "dig_rock"), "dig")
		"ore":
			cue("ore")
		"bank":
			cue("bank%d" % ev.kind, "bank")
		"wake", "roused":
			cue("wake")
		"connect":
			cue("connect")
		"cleared", "rested":
			cue("cleared")
		"shot":
			cue("shot_gun" if ev.gun else "shot", "shot")
		"zap":
			cue("zap", "zap")
		"flame":
			cue("flame", "flame")
		"lure":
			cue("lure")
		"mend":
			cue("mend", "mend")
		"freeze":
			cue("freeze", "freeze")
		"die":
			cue("die", "die")
		"hull":
			cue("hull", "hull")
		"gas", "collapse":
			cue("boom")
		"lava":
			cue("lava")
		"tide":
			cue("surge" if ev.surge else "tide", "tide")
		"drown":
			cue("drown", "drown")
		"devlost", "botlost":
			cue("lost")
		"scan":
			cue("scan")
		"fill":
			cue("fill")
		"shock":
			cue("shock")
		"spark":
			cue("spark", "spark")
		"lull":
			cue("lull")
		"upgrade":
			cue("upgrade")
		"liftoff":
			cue("liftoff")
