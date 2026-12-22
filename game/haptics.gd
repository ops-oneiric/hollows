extends RefCounted
## Touch cues from the design document's table. Each has a sound and a visual
## twin elsewhere, so nothing depends on touch alone; iPads have no vibration
## motor and simply get none of these.

const C = preload("res://sim/consts.gd")

## Apple's haptic engine stops itself after about two minutes without a tap,
## and starting it again disturbs whatever sound is playing: the first dig of a
## new tunnel came out late and on one side. So it is started ahead of time,
## and nudged this often during a run, and is never started by a tap.
const WARM_EVERY := 20.0

var on := true:
	set(v):
		if v and not on:
			_warm_in = 0.0
		on = v
## Godot's own handle on the engine, on iPhones; null elsewhere.
var _apple: Object = null
var _warm_in := 0.0
var _queue: Array[Array] = []  # [seconds from now, duration ms, amplitude]
var _last_dig := -1.0
var _last_devhit := -1.0
var _last_count := -1
var _now := 0.0


func _init() -> void:
	if Engine.has_singleton("AppleEmbedded"):
		var apple := Engine.get_singleton("AppleEmbedded")
		if apple.has_method("start_haptic_engine") and apple.call("supports_haptic_engine"):
			_apple = apple


## Starts the engine if it has stopped. Does nothing if it is running.
func warm() -> void:
	_warm_in = WARM_EVERY
	if on and _apple != null:
		_apple.call("start_haptic_engine")


func _tap(ms: int, amplitude: float) -> void:
	if on and OS.has_feature("mobile"):
		Input.vibrate_handheld(ms, amplitude)


## One tap of the given length and strength, for the game's own moments.
func pulse(ms: int, amplitude: float) -> void:
	_tap(ms, clampf(amplitude, 0.0, 1.0))


func play(ev: Dictionary) -> void:
	match ev.e:
		"dig":
			# A faint tick per tile, no more than four a second.
			if _now - _last_dig >= 0.25:
				_last_dig = _now
				_tap(8, 0.15)
		"wake", "roused", "lava":
			_tap(60, 1.0)
		"tide":
			if ev.surge:
				_tap(45, 0.7)
		"drown":
			_tap(25, 0.5)
		"hull":
			_tap(30, 0.8)
		"buy":
			_tap(20, 0.6)
		"devhit":
			if _now - _last_devhit >= 1.5:
				_last_devhit = _now
				_tap(18, 0.4)
				_queue.append([0.11, 18, 0.4])


## Plays queued taps and the countdown: one tap every ten seconds in the last minute.
func update(dt: float, w: RefCounted) -> void:
	_now += dt
	_warm_in -= dt
	if w != null and _warm_in <= 0.0:
		warm()
	var i := 0
	while i < _queue.size():
		_queue[i][0] -= dt
		if _queue[i][0] <= 0.0:
			_tap(_queue[i][1], _queue[i][2])
			_queue.remove_at(i)
		else:
			i += 1
	if w == null or w.phase != "play" or w.liftoff >= 0:
		_last_count = -1
		return
	var left := ceili(float(w.window_left) / C.TPS)
	if left <= 60 and left % 10 == 0 and left != _last_count and left > 0:
		_last_count = left
		_tap(25, 0.6)


func reset() -> void:
	_queue.clear()
	_last_count = -1
	warm()
