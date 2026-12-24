extends Node
## The music and the sound of the place. The home screen has one piece, and each
## rock has its own: five layers of one length playing in step so any of them
## can come and go. A slow bed is always there, with the rock's tune over it; a
## low sequence joins as the rock stirs, drums while a brood is out, and brass
## while the core is awake. Under it lies the rock's own ambience, with small
## noises from far off now and then.
##
## All of it is rendered by tools/make_audio.py into audio/. The game says what
## is going on each frame with `follow()`; `mix_for()` turns that into levels.

const World = preload("res://sim/world.gd")
const C = preload("res://sim/consts.gd")

const LAYERS: Array[String] = ["base", "groove", "danger", "boss", "color"]
## Seconds each piece takes to come and go. Home gives way slowly, and a rock's
## music waits a moment before rising under it, so the two never jostle.
const HOME_IN := 3.5
const HOME_OUT := 5.0
const DIG_IN := 4.0
const DIG_OUT := 2.5
const DIG_WAIT := 0.8
const BED_FADE := 4.0
## Seconds a layer takes to come all the way in, and to go.
const FADE_IN := {"base": 2.0, "groove": 4.0, "danger": 1.0, "boss": 1.0, "color": 3.0}
const FADE_OUT := {"base": 1.5, "groove": 5.0, "danger": 4.0, "boss": 3.0, "color": 4.0}
## The tune rests now and then: it is dealt in or out every eight bars.
const SECTION := 19.2
const TUNE_ODDS := 0.8
## Which far-off noises each rock makes, and how often, in seconds.
const FAR := {
	"iron": ["creak", "pebbles"], "ice": ["ice", "creak"], "lava": ["blub", "creak"],
	"hollow": ["drip", "pebbles"], "tide": ["drip", "blub"], "hive": ["chitter", "creak"],
}
const FAR_KINDS := 3
const FAR_GAP := Vector2(7.0, 17.0)
## Behind a card the music sounds as if through a thin wall, which it takes a
## moment to go behind.
const WALL_HZ := 1700.0
const OPEN_HZ := 20000.0
## The highest the filter may be set, as a share of the output's sample rate.
## Set above half of it, Godot's filter runs away to infinity at once and its
## bus, then the whole output, goes silent. Phones do drop their rate, for a
## headset or a call, to well under what OPEN_HZ needs.
const TOP_SHARE := 0.45
const WALL_DB := -3.75
const WALL_SECS := 0.7
## Quieter than this is silence.
const FLOOR := 0.001

## The Music switch, and the Sound switch, which has the ambience.
var music_on := true:
	set(v):
		music_on = v
		AudioServer.set_bus_mute(AudioServer.get_bus_index("Music"), not v)
var sound_on := true:
	set(v):
		sound_on = v
		AudioServer.set_bus_mute(AudioServer.get_bus_index("Ambience"), not v)

var _home := AudioStreamPlayer.new()
var _dig := AudioStreamPlayer.new()
## The ambiences: the place's own, and up to two others still fading out.
var _beds: Array[AudioStreamPlayer] = [AudioStreamPlayer.new(), AudioStreamPlayer.new(), AudioStreamPlayer.new()]
## Which one is the place's own, or -1.
var _bed := -1
var _far := AudioStreamPlayer.new()
var _sync: AudioStreamSynchronized
var _rock := ""
## The rock whose layers are read, or being read, from storage.
var _held := ""
## Seconds until the rock's music may start, once it is wanted.
var _wait := 0.0
var _place := ""
## Each layer's level now, 0 to 1, and the two pieces' own.
var level := {"base": 0.0, "groove": 0.0, "danger": 0.0, "boss": 0.0, "color": 0.0}
var _home_level := 0.0
var _dig_level := 0.0
var _bed_level: Array[float] = [0.0, 0.0, 0.0]
var _wall := 0.0
## The output's sample rate the filters were last set for.
var _rate := 0.0
var _section := -1
var _tune := true
var _far_in := 10.0
## The filters on the Music and Ambience buses, there only behind a card.
var _filters: Array[AudioEffectLowPassFilter] = []


## The buses, made once: Music, Ambience and Effects, and a limiter over all
## of them so a loud moment never crackles.
static func set_up_buses() -> void:
	if AudioServer.get_bus_index("Effects") >= 0:
		return
	for name: String in ["Music", "Ambience", "Effects"]:
		AudioServer.add_bus()
		var i := AudioServer.bus_count - 1
		AudioServer.set_bus_name(i, name)
		AudioServer.set_bus_send(i, "Master")
	var limit := AudioEffectHardLimiter.new()
	limit.ceiling_db = -0.5
	AudioServer.add_bus_effect(0, limit)


func _ready() -> void:
	set_up_buses()
	_log("sound output at %d Hz" % AudioServer.get_mix_rate())
	for p: AudioStreamPlayer in [_home, _dig]:
		p.bus = "Music"
		add_child(p)
	for p: AudioStreamPlayer in [_beds[0], _beds[1], _beds[2], _far]:
		p.bus = "Ambience"
		add_child(p)
	music_on = music_on
	sound_on = sound_on
	# Read from storage off the main thread, so the first run starts smoothly.
	ask(_song("home"))
	for rock: String in FAR:
		ask(_place_sound(rock))
	ask(_place_sound("space"))


static func _song(id: String) -> String:
	return "res://audio/music/%s.ogg" % id


## One layer of a rock's music.
static func _layer(rock: String, id: String) -> String:
	return _song("%s_%s" % [rock, id])


static func _place_sound(id: String) -> String:
	return "res://audio/ambience/%s.ogg" % id


## Every sound file read so far, by path.
static var _read := {}


## Starts reading a sound file, for file() to hand over later.
static func ask(path: String) -> void:
	if not _read.has(path):
		_read[path] = null
		ResourceLoader.load_threaded_request(path)


## A sound file, waiting for it if it is still being read.
static func file(path: String) -> AudioStream:
	if _read.get(path) == null:
		_read[path] = ResourceLoader.load_threaded_get(path) if _read.has(path) else load(path)
	return _read[path]


## Whether a sound file asked for can be had without waiting.
static func has_read(path: String) -> bool:
	return _read.get(path) != null or ResourceLoader.load_threaded_get_status(path) != ResourceLoader.THREAD_LOAD_IN_PROGRESS


## What the dig sounds like now: how far each layer is in, 0 to 1.
static func mix_for(w: World) -> Dictionary:
	var stirring := false
	var out := false
	var boss := false
	for nest in w.nests:
		stirring = stirring or nest.state == World.STIRRING
		if nest.state == World.AWAKE:
			out = true
			boss = boss or nest.core
	# The bass creeps in on the way to the first wake, and then stays.
	var first := float(w.thresholds()[0])
	var groove := 1.0 if w.waves_woken > 0 else clampf((w.tremor / 100.0 / first - 0.25) / 0.75, 0.0, 1.0) * 0.7
	var danger := 1.0 if out else (0.35 if stirring else 0.0)
	# Leaving, or running out of time, is trouble too.
	if w.liftoff >= 0 or w.window_left < 30 * C.TPS:
		groove = 1.0
		danger = maxf(danger, 0.6)
	return {"base": 1.0, "groove": groove, "danger": danger, "boss": 1.0 if boss else 0.0, "color": 0.55 if out else 1.0}


## Called every frame. `place` is "home", "dig" or "" for neither; `loud` is
## how loud the home piece should be; `wall` is how far behind a card things
## are, 0 to 1.
func follow(dt: float, place: String, w: World, wall: float, loud: float = 1.0) -> void:
	if place == "dig" and (_place != "dig" or w.asteroid.id != _rock):
		_start_dig(w.asteroid.id)
	elif place == "home" and _place != "home":
		_start_bed("space")
	elif place == "" and _place != "":
		_start_bed("")
	_place = place
	if place == "dig" and _sync == null:
		_wait -= dt
		# Not before the last rock's music has faded, nor until all is read.
		if _wait <= 0.0 and _dig_level <= FLOOR and LAYERS.all(func(id: String) -> bool: return has_read(_layer(_rock, id))):
			_line_up()
	_home_level = move_toward(_home_level, loud if place == "home" else 0.0, dt / (HOME_IN if place == "home" else HOME_OUT))
	var digging := place == "dig" and _sync != null
	_dig_level = move_toward(_dig_level, 1.0 if digging else 0.0, dt / (DIG_IN if digging else DIG_OUT))
	_run(_home, _home_level, func() -> AudioStream: return file(_song("home")))
	_run(_dig, _dig_level, func() -> AudioStream: return _sync)
	if place == "dig":
		if _sync != null:
			_layers(dt, w)
		_noises(dt, wall)
	for i in _beds.size():
		_bed_level[i] = move_toward(_bed_level[i], 1.0 if i == _bed else 0.0, dt / BED_FADE)
		_run(_beds[i], _bed_level[i], func() -> AudioStream: return _beds[i].stream)
	_set_wall(move_toward(_wall, wall, dt / WALL_SECS))


## Keeps a player going while it can be heard, at its level. The level is eased
## at both ends, so nothing is heard to start or stop.
func _run(p: AudioStreamPlayer, at: float, stream: Callable) -> void:
	if at <= FLOOR:
		if p.playing:
			p.stop()
		return
	p.volume_db = linear_to_db(maxf(at * at * (3.0 - 2.0 * at), FLOOR * 0.1))
	if not p.playing:
		var s: AudioStream = stream.call()
		if s != null:
			p.stream = s
			p.play()


## Starts reading a rock's music, off the main thread, and lets go of the last
## rock's: only one is kept.
func expect(rock: String) -> void:
	if rock == _held:
		return
	for id in LAYERS:
		if _held != "":
			_read.erase(_layer(_held, id))
		ask(_layer(rock, id))
	_held = rock


func _start_dig(rock: String) -> void:
	expect(rock)
	_rock = rock
	_sync = null
	# Straight in when there is nothing to follow.
	_wait = DIG_WAIT if _home_level > FLOOR else 0.0
	_far_in = randf_range(FAR_GAP.x, FAR_GAP.y)
	_start_bed(rock)


## Sets the rock's layers going together: the bed at once, as the whole piece
## is fading in anyway, and the rest silent.
func _line_up() -> void:
	_dig.stop()
	_sync = AudioStreamSynchronized.new()
	_sync.stream_count = LAYERS.size()
	for i in LAYERS.size():
		_sync.set_sync_stream(i, file(_layer(_rock, LAYERS[i])))
		level[LAYERS[i]] = 1.0 if LAYERS[i] == "base" else 0.0
		_sync.set_sync_stream_volume(i, linear_to_db(maxf(level[LAYERS[i]], FLOOR * 0.1)))
	_section = -1
	_tune = true


## Brings in a place's ambience, and lets the last one fade out. One still
## fading is simply brought back.
func _start_bed(id: String) -> void:
	_bed = -1
	if id == "":
		return
	var stream := file(_place_sound(id))
	var quietest := 0
	for i in _beds.size():
		if _beds[i].stream == stream and _beds[i].playing:
			_bed = i
			return
		if _bed_level[i] < _bed_level[quietest]:
			quietest = i
	_bed = quietest
	_beds[_bed].stop()
	_bed_level[_bed] = 0.0
	_beds[_bed].stream = stream


func _layers(dt: float, w: World) -> void:
	var section := int(_dig.get_playback_position() / SECTION)
	if section != _section:
		# Never silent for two sections running.
		_tune = _section < 0 or not _tune or randf() < TUNE_ODDS
		_section = section
	var mix := mix_for(w)
	if not _tune:
		mix.color = 0.0
	for i in LAYERS.size():
		var id := LAYERS[i]
		var to: float = mix[id]
		var secs: float = FADE_IN[id] if to > level[id] else FADE_OUT[id]
		var now := move_toward(float(level[id]), to, dt / secs)
		if now != level[id]:
			level[id] = now
			_sync.set_sync_stream_volume(i, linear_to_db(maxf(now, FLOOR * 0.1)))


## Now and then something shifts, drips or skitters a long way off.
func _noises(dt: float, wall: float) -> void:
	if wall > 0.0 or not sound_on:
		return
	_far_in -= dt
	if _far_in > 0.0:
		return
	_far_in = randf_range(FAR_GAP.x, FAR_GAP.y)
	var kinds: Array = FAR.get(_rock, FAR.iron)
	_far.stream = file("res://audio/sfx/far_%s_%d.ogg" % [kinds.pick_random(), randi() % FAR_KINDS])
	_far.pitch_scale = randf_range(0.88, 1.12)
	_far.volume_db = randf_range(-5.0, 0.0)
	_far.play()


func _set_wall(to: float) -> void:
	# The output's rate can change behind a card too, as a call comes in.
	var rate := AudioServer.get_mix_rate()
	if to == _wall and (rate == _rate or _filters.is_empty()):
		return
	_wall = to
	_rate = rate
	if to <= 0.0:
		_take_filters()
	elif _filters.is_empty():
		_put_filters()
	# Eased at both ends, so it neither snaps shut nor springs open.
	to = to * to * (3.0 - 2.0 * to)
	for i in 2:
		var bus := AudioServer.get_bus_index(["Music", "Ambience"][i])
		if not _filters.is_empty():
			_filters[i].cutoff_hz = cutoff(to, rate)
		AudioServer.set_bus_volume_db(bus, WALL_DB * to)


## Where the filter sits `to` of the way behind a card, 0 to 1, for an output
## running at `rate` samples a second.
static func cutoff(to: float, rate: float) -> float:
	return minf(OPEN_HZ * pow(WALL_HZ / OPEN_HZ, to), rate * TOP_SHARE)


## New filters each time, so whatever went wrong in one ends with its card.
func _put_filters() -> void:
	for name: String in ["Music", "Ambience"]:
		var filter := AudioEffectLowPassFilter.new()
		filter.cutoff_hz = cutoff(0.0, AudioServer.get_mix_rate())
		filter.resonance = 0.3
		AudioServer.add_bus_effect(AudioServer.get_bus_index(name), filter, 0)
		_filters.append(filter)
	_log("behind a card at %d Hz" % AudioServer.get_mix_rate())


func _take_filters() -> void:
	for i in _filters.size():
		var bus := AudioServer.get_bus_index(["Music", "Ambience"][i])
		for at in AudioServer.get_bus_effect_count(bus):
			if AudioServer.get_bus_effect(bus, at) == _filters[i]:
				AudioServer.remove_bus_effect(bus, at)
				break
	_filters.clear()


## Notes the output's sample rate, on a debug build on a phone, in the game's
## Documents folder (sound_log.txt), to read off a test phone.
func _log(text: String) -> void:
	if not OS.is_debug_build() or OS.get_name() != "iOS":
		return
	var f := FileAccess.open("user://sound_log.txt", FileAccess.READ_WRITE)
	if f == null:
		f = FileAccess.open("user://sound_log.txt", FileAccess.WRITE)
	if f != null:
		f.seek_end()
		f.store_line("%s  %s" % [Time.get_datetime_string_from_system(true), text])


func _exit_tree() -> void:
	for p: AudioStreamPlayer in [_home, _dig, _beds[0], _beds[1], _beds[2], _far]:
		p.stop()
		p.stream = null
	_sync = null
	_read.clear()
	_set_wall(0.0)
