extends Node
## The effects. All but the rig's caws are rendered by tools/make_audio.py into
## audio/sfx/; the caws are synthesized here on worker threads after launch.
## Every cue has a visual twin, so the game is fully playable muted. Music and
## ambience are game/music.gd's.

const C = preload("res://sim/consts.gd")
const Music = preload("res://game/music.gd")

const RATE := 22050
const VOICES := 16
## Overall loudness of the caws.
const GAIN := 3.0
## Least time between two plays of the same cue, in milliseconds.
const GAPS := {"spark": 150, "tick": 35, "dig": 60, "shot": 70, "zap": 120, "die": 40, "hull": 150, "flame": 250, "mend": 900, "freeze": 1500, "tide": 400, "drown": 300,
	"devhit": 500, "spit": 150, "amber": 300}

## The rig's caw when ore comes in: seconds long, and how many times its beak
## opens.
const CALL: Array = [0.32, 1]
## Cues played below full volume, as a share of it.
const VOLUME := {"call": 0.75}

## The cues kept in audio/sfx/. Those heard over and over have several takes.
const FILES: Array[String] = ["dig_rock", "dig_soft", "dig_hard", "ore", "amber", "wake", "connect", "cleared", "shot", "shot_gun",
	"zap", "flame", "lure", "freeze", "mend", "die", "hull", "devhit", "spit", "boom", "lava", "lost", "tide", "surge", "drown",
	"scan", "upgrade", "liftoff", "beep", "built", "fill", "shock", "spark", "lull", "count", "count_last", "engine", "pod", "descend", "touchdown",
	"tick", "tally", "ding"]
const TAKES := {"dig_rock": 4, "dig_soft": 4, "dig_hard": 4}
## How far a cue's pitch wanders from one play to the next.
const WANDER := {"dig_rock": 0.07, "dig_soft": 0.07, "dig_hard": 0.05, "shot": 0.05, "shot_gun": 0.05, "zap": 0.06, "die": 0.12,
	"flame": 0.06, "devhit": 0.06, "spit": 0.08, "spark": 0.1, "hull": 0.04, "drown": 0.08, "freeze": 0.08, "ore": 0.03, "tide": 0.06}

## The drill's motor: runs while a drill bites, so a new tunnel is heard from
## its first moment, not when its first tile breaks. Its pitch follows the rock.
const MOTOR := "res://audio/sfx/drill.wav"
const MOTOR_PITCH := {C.HARD: 0.82, C.REGOLITH: 1.16, C.FROST: 1.2}
## Seconds it idles on after a bite, which carries it from tile to tile.
const MOTOR_IDLE := 0.22

var on := true:
	set(v):
		on = v
		if not v:
			_motor.stop()
## Cues made so far, by id. The rest are made on worker threads after launch,
## or on the spot if one is wanted before its turn.
var _cues := {}
## Every cue's recipe: [tones, far, robot].
var _recipes := {}
var _order: Array[String] = []
var _lock := Mutex.new()
var _making := -1
var _players: Array[AudioStreamPlayer] = []
var _next := 0
var _last := {}
var _motor := AudioStreamPlayer.new()
var _motor_level := 0.0
var _motor_for := 0.0


func _ready() -> void:
	Music.set_up_buses()
	for i in VOICES:
		var player := AudioStreamPlayer.new()
		player.bus = "Effects"
		add_child(player)
		_players.append(player)
	_motor.bus = "Effects"
	add_child(_motor)
	for id in FILES:
		for path in _paths(id):
			Music.ask(path)
	Music.ask(MOTOR)
	# The caws are made here. Each tone is [frequency, seconds, wave, volume,
	# slide to, delay].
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
	# The same crow, further off still and crunched down like an old speaker,
	# for ore coming in mid-run. It is the only sound a deposit makes.
	_cue("call", _softer(kraa, 0.7), true, true)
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


static func _paths(id: String) -> Array[String]:
	var out: Array[String] = []
	for i in int(TAKES.get(id, 1)):
		out.append("res://audio/sfx/%s.wav" % (id + "_%d" % i if TAKES.has(id) else id))
	return out


## Called every frame with the kind of tile a drill is biting, or -1 for none.
func drill(kind: int, dt: float) -> void:
	if not on:
		return
	if kind >= 0:
		_motor_for = MOTOR_IDLE
		var pitch: float = MOTOR_PITCH.get(kind, 1.0)
		if not _motor.playing:
			_motor.stream = Music.file(MOTOR)
			_motor.pitch_scale = pitch
			# In at once: a slow start would sound late.
			_motor_level = 0.7
			_motor.volume_db = linear_to_db(_motor_level)
			_motor.play()
		_motor.pitch_scale = move_toward(_motor.pitch_scale, pitch, dt * 2.0)
	else:
		_motor_for -= dt
	if not _motor.playing:
		return
	_motor_level = move_toward(_motor_level, 1.0 if _motor_for > 0.0 else 0.0, dt / 0.12)
	if _motor_level <= 0.0:
		_motor.stop()
	else:
		_motor.volume_db = linear_to_db(_motor_level)


## Cuts a cue short, wherever it is playing.
func hush(id: String) -> void:
	var stream := Music.file(_paths(id)[0])
	for player in _players:
		if player.playing and player.stream == stream:
			player.stop()


func cue(id: String, gate: String = "", pitch: float = 1.0) -> void:
	if not on:
		return
	if gate != "":
		var now := Time.get_ticks_msec()
		if now - int(_last.get(gate, -100000)) < int(GAPS[gate]):
			return
		_last[gate] = now
	var player := _free_voice()
	player.stream = _made(id) if _recipes.has(id) else Music.file(_paths(id).pick_random())
	var wander: float = WANDER.get(id, 0.0)
	player.pitch_scale = pitch * randf_range(1.0 - wander, 1.0 + wander)
	player.volume_db = linear_to_db(float(VOLUME.get(id, 1.0)))
	player.play()


## A voice with nothing to play, or else the one nearest the end of its cue,
## so a run of short ticks never cuts off a long roar.
func _free_voice() -> AudioStreamPlayer:
	var best: AudioStreamPlayer = null
	var least := INF
	for i in VOICES:
		var player := _players[(_next + i) % VOICES]
		var left := 0.0
		if player.playing and player.stream != null:
			left = player.stream.get_length() / player.pitch_scale - player.get_playback_position()
		if left < least:
			least = left
			best = player
		if not player.playing:
			break
	_next = (_players.find(best) + 1) % VOICES
	return best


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
		"amber":
			cue("amber", "amber")
		"built":
			cue("built")
		"devhit":
			cue("devhit", "devhit")
		"spit":
			cue("spit", "spit")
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
