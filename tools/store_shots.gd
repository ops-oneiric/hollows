extends SceneTree
## Makes the App Store screenshots: stages ten moments in the real game,
## takes each at the full size of the device, and frames it under its tagline.
##
##   xvfb-run -a -s "-screen 0 2100x2900x24" godot --path . --fixed-fps 30 \
##       --rendering-driver opengl3 --resolution 1320x2868 \
##       --script res://tools/store_shots.gd -- --fresh --safe-area 55,0,30,0 phone <folder> [numbers]
##
## For the 6.3" iPhone: `--resolution 1206x2622`, all else the same.
## For the iPad: `--resolution 2064x2752`, `--safe-area 8,0,7,0` and `pad`.
## `raw` as the last word saves the screens without the frame. The fixed
## frame rate makes every run of the tool give the same pictures.

const C = preload("res://sim/consts.gd")
const Bots = preload("res://sim/bots.gd")
const World = preload("res://sim/world.gd")
const Content = preload("res://sim/content.gd")
const Progress = preload("res://game/progress.gd")
const Storage = preload("res://game/storage.gd")
const Frame = preload("res://tools/store_frame.gd")

var _game: Control
var _out := ""
var _pad := false
var _raw := false
## Where the lens looks and sits, set by a scene (see Frame.make).
var _lens := {}


func _initialize() -> void:
	var words: Array[String] = []
	var args := OS.get_cmdline_user_args()
	for i in args.size():
		if not args[i].begins_with("--") and (i == 0 or args[i - 1] != "--safe-area"):
			words.append(args[i])
	_pad = words[0] == "pad"
	_out = words[1]
	_raw = words.has("raw")
	var only: Array[int] = []
	for word in words.slice(2):
		if word.is_valid_int():
			only.append(int(word))
	DirAccess.make_dir_recursive_absolute(_out)
	Storage._root = "user://store_shots_" + words[0]
	_run(only)


func _run(only: Array[int]) -> void:
	for i in Frame.SHOTS.size():
		var n := i + 1
		if not only.is_empty() and not only.has(n):
			continue
		seed(n * 1000)
		_game = load("res://main.tscn").instantiate()
		root.add_child(_game)
		await _frames(1)
		_lens = {}
		_game.settings.sound = false
		_game.settings.music = false
		_game._apply_settings()
		_player(_game.meta)
		for tip in ["plan", "device"]:
			_game.hints[tip] = true
		await _frames(4)
		await call("_stage_%d" % n)
		await _save(n)
		_game.queue_free()
		await _frames(2)
	quit()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


## A player well along: the full game, every rig and device, ore to spend.
func _player(m: Dictionary) -> void:
	m.runs = 42
	m.bank = 9120
	m.best = 512
	m.ore = 1240
	m.hazard = 4
	m.level = 2
	Progress.own_full_game(m)
	for a in Content.asteroids:
		if not m.asteroids.has(a.id):
			m.asteroids.append(a.id)
	for id: String in Progress.data().devices:
		if not m.devices.has(id):
			m.devices.append(id)
	for r in Content.rigs:
		for key: String in ["rigs", "feats"]:
			if not m[key].has(r.id):
				m[key].append(r.id)
	m.upgrades.append_array(Progress.locked_upgrades(m))
	m.mastery = {"iron": 4, "ice": 3, "lava": 2, "hollow": 2, "tide": 1, "hive": 1}


## Flies a scripted run up to a moment and puts it on the screen. `power` is
## what upgrades would have added by then, so there is more to see built.
func _fly(rock: String, seed_value: int, policy: String, until: Callable, terms := {}, power := 5, rig := "prospector") -> World:
	var begun := [false]
	var w := Bots.play_bot(seed_value, policy, 40, -1, rock, terms, rig, true, func(at: World) -> bool:
		if not begun[0]:
			begun[0] = true
			at.mods.power += power
		return until.call(at))
	w.emit = true
	_game.world = w
	_game._home.visible = false
	_game._begin(false)
	_game.settings.loupe = true
	return w


## Looks through the lens at a tile, from `at` on the device (0 to 1).
func _look(tile: Vector2, zoom: float, at: Vector2) -> void:
	var b: Control = _game.board
	_lens = {"from": b.get_global_transform_with_canvas().origin * b.dpr + b.origin + tile * b.tile_px, "zoom": zoom, "at": at}


func _spot(m: World.Mover) -> Vector2:
	return Vector2(m.tile % C.W + 0.5, m.tile / C.W + 0.5)


## The middle of the fight: where the most sleepers are up against the most
## devices.
func _fight() -> Vector2:
	var foes: Array = _game.world.enemies.map(_spot)
	var ours: Array = _game.world.devices.map(func(d: World.Device) -> Vector2: return Vector2(d.tile % C.W + 0.5, d.tile / C.W + 0.5))
	var best := Vector2.ZERO
	var most := 0
	for at: Vector2 in foes + ours:
		var near := func(p: Vector2) -> bool: return p.distance_to(at) < 4.5
		var them := foes.filter(near)
		var us := ours.filter(near)
		var score := mini(them.size(), 6) * (1 + 2 * mini(us.size(), 3))
		if score > most:
			most = score
			best = Vector2.ZERO
			for p: Vector2 in them + us:
				best += p / (them.size() + us.size())
	return best


## The most lava with sleepers about it.
func _hot() -> Vector2:
	var best := Vector2.ZERO
	var most := 0
	for t in C.N:
		var n := 0
		for y in range(-3, 4):
			for x in range(-3, 4):
				var tx := t % C.W + x
				var ty := t / C.W + y
				if tx >= 0 and tx < C.W and ty >= 0 and ty < C.H and _game.world.tiles[ty * C.W + tx] == C.LAVA:
					n += 1
		var at := Vector2(t % C.W + 0.5, t / C.W + 0.5)
		if n > 5:
			n += 3 * _game.world.enemies.filter(func(e: World.Enemy) -> bool: return _spot(e).distance_to(at) < 3.5).size()
		if n > most:
			most = n
			best = at
	return best


func _boss() -> Vector2:
	for e: World.Enemy in _game.world.enemies:
		if e.def.boss:
			return _spot(e)
	return _fight()


func _nest() -> Vector2:
	for n: World.Nest in _game.world.nests:
		if n.core:
			return Vector2(n.center % C.W + 0.5, n.center / C.W + 0.5)
	return _fight()


func _at(tick: int) -> Callable:
	return func(w: World) -> bool: return w.tick >= tick


func _save(n: int) -> void:
	await RenderingServer.frame_post_draw
	var shot := root.get_texture().get_image()
	if _raw:
		shot.save_png("%s/raw-%02d.png" % [_out, n])
	else:
		var picture: Image = await Frame.make(root, shot, n - 1, _pad, _lens)
		picture.convert(Image.FORMAT_RGB8)
		picture.save_png("%s/%02d-%s.png" % [_out, n, Frame.SHOTS[n - 1].file])
	print("saved ", n)


# ------------------------------------------------------------------ the shots

## A brood in the tunnels, with everything firing at it.
func _stage_1() -> void:
	_fly("iron", 6, "loop", _at(6900))
	await _frames(16)
	_look(_fight(), 2.4, Vector2(0.05, 0.80))


## A tunnel being drawn, the magnifier over the finger.
func _stage_2() -> void:
	var w := _fly("ice", 2, "comb", _at(1500))
	await _frames(10)
	var ex := w.entrance % C.W
	var ey := w.entrance / C.W
	_game.board.stroke = [w.entrance + 14 * C.W] as Array[int]
	for to: Array in [[ex - 5, ey + 14], [ex - 5, ey + 19], [ex + 4, ey + 19], [ex + 4, ey + 24]]:
		_game._extend_stroke(to[0], to[1])
	var b: Control = _game.board
	var tip := Vector2(ex + 4.5, ey + 24.5)
	b.loupe = {"tile": tip, "at": (b.origin + tip * b.tile_px) / b.dpr}
	await _frames(4)


## The one big nest stirring.
func _stage_3() -> void:
	_fly("hive", 2, "comb", func(w: World) -> bool:
		_game.world = w
		return w.tick > 5000 and w.tick % 10 == 0 and w.enemies.filter(func(e: World.Enemy) -> bool: return _spot(e).distance_to(_nest()) < 5.0).size() >= 9)
	await _frames(16)
	_look(_nest(), 2.2, Vector2(0.95, 0.38))


## The bore worm and its route.
func _stage_4() -> void:
	_fly("hollow", 2, "comb", func(w: World) -> bool:
		return w.enemies.any(func(e: World.Enemy) -> bool: return e.def.boss and e.tile / C.W < 36), {"hazard": 2})
	await _frames(16)
	_look(_boss(), 2.4, Vector2(0.95, 0.80))


## Lava let out into the tunnels.
func _stage_5() -> void:
	_fly("lava", 1, "loop", _at(13040), {"hazard": 2})
	await _frames(16)
	_look(_hot(), 2.2, Vector2(0.95, 0.80))


## The six rocks.
func _stage_6() -> void:
	_game._show_home()
	_game.meta.level = 2
	_game._show_drop()
	await _frames(10)


## The choice after a wave.
func _stage_7() -> void:
	var picks := [0]
	_fly("ice", 5, "spiral", func(w: World) -> bool:
		if w.phase == "pick":
			picks[0] += 1
		return picks[0] == 2, {"hazard": 2}).amber = 3
	await _frames(20)


## Seconds from lift-off, with company on the way.
func _stage_8() -> void:
	var w := _fly("iron", 4, "loop", _at(7640))
	w.apply({"k": "liftoff"})
	for i in 600:
		await process_frame
		if w.liftoff <= 85:
			break


## A new coat of paint.
func _stage_9() -> void:
	var m: Dictionary = _game.meta
	for id in ["hot_rod", "moo", "bubblegum", "checkmate"]:
		m.paints.append(id)
	m.paint = "hot_rod"
	_game._show_home()
	_game._show_paints(_game._show_home)
	await _frames(10)


## Today's rock and a streak.
func _stage_10() -> void:
	var m: Dictionary = _game.meta
	for ahead in 30:
		Progress.clock_shift = ahead * 86400
		var d := Progress.daily_for(Progress.today())
		if d.asteroid == "tide" and d.rig != "prospector":
			break
	m.daily = {"day": Progress.day_before(Progress.today()), "banked": 311, "result": "lifted", "streak": 6, "best_streak": 11}
	_game._show_home()
	_game._show_daily()
	await _frames(10)
