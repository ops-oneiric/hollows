extends SceneTree
## Plays a short scripted run in the real game and saves screenshots, to check
## the art and layout without a device.
##
##   xvfb-run -a godot --path . --rendering-driver opengl3 --resolution 390x844 \
##       --script res://tools/shots.gd -- --fresh <output folder> [seed] [asteroid]
##
## Add `--safe-area 59,0,34,0` (top, right, bottom, left) to see the layout
## around a Dynamic Island and home indicator.

const C = preload("res://sim/consts.gd")
const Bots = preload("res://sim/bots.gd")
const Content = preload("res://sim/content.gd")

var _game: Control
var _time := 0.0
var _step := 0
var _out := "user://shots"
var _seed := 3
var _asteroid := "iron"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var plain: Array[String] = []
	for i in args.size():
		if not args[i].begins_with("--") and (i == 0 or args[i - 1] != "--safe-area"):
			plain.append(args[i])
	if plain.size() > 0:
		_out = plain[0]
	if plain.size() > 1:
		_seed = int(plain[1])
	if plain.size() > 2:
		_asteroid = plain[2]
	DirAccess.make_dir_recursive_absolute(_out)
	_game = load("res://main.tscn").instantiate()
	root.add_child(_game)


func _shot(name: String) -> void:
	root.get_texture().get_image().save_png("%s/%s.png" % [_out, name])
	print("saved ", name)


## Runs the simulation ahead without drawing every tick.
func _skip(ticks: int) -> void:
	var w = _game.world
	w.emit = false
	for i in ticks:
		if w.phase != "play":
			break
		w.tick_once()
	w.emit = true


## Each step runs once, a moment after the one before it.
func _process(dt: float) -> bool:
	_time += dt
	if _time < 0.7:
		return false
	_time = 0.0
	_step += 1
	var w = _game.world
	match _step:
		1:
			_shot("1-home")
			# Every device unlocked, so all of them show up in the shots.
			for def in Content.devices:
				if not _game.meta.devices.has(def.id):
					_game.meta.devices.append(def.id)
			_game.meta.asteroids = ["iron", "ice"]
			# Not a first drop, and ore to stake, so the run offers contracts.
			_game.meta.runs = 1
			_game.meta.ore = 200
			_game.new_run(_seed, _asteroid)
		2:
			_shot("1b-contracts")
			_game._hide_overlay()
			w.apply({"k": "scan"})
			w.apply({"k": "plan", "tiles": Bots.plan_tiles(w, Bots.layout("comb", w.entrance % C.W, w.entrance / C.W))})
			_skip(600)
		3:
			_shot("2-digging")
			_game._show_menu()
		4:
			_shot("2b-menu")
			_game._hide_overlay()
			w.apply({"k": "place", "tile": w.entrance + 2 * C.W, "dev": "sentry"})
			w.apply({"k": "place", "tile": w.entrance + 5 * C.W, "dev": "coil"})
			_game.board.selected = w.entrance + 4 * C.W
			_game.board.armed = "sentry"
			_skip(1500)
		5:
			_shot("3-midgame")
			_game.board.selected = -1
			_game.board.armed = ""
			# Extra power so every kind of device shows up in the shots.
			w.mods.power += 6
			w.apply({"k": "place", "tile": w.entrance + 12 * C.W, "dev": "flame"})
			w.apply({"k": "place", "tile": w.entrance + 8 * C.W, "dev": "repair"})
			w.apply({"k": "place", "tile": w.entrance + 5 * C.W - 9, "dev": "decoy"})
			for i in 60:
				_skip(150)
				if w.wave_active() or w.phase != "play":
					break
			# Let the brood reach the tunnels.
			for i in 80:
				if w.enemies.size() >= 3 or w.phase != "play":
					break
				_skip(15)
		6:
			_shot("4-wave")
			for i in 200:
				_skip(60)
				if w.phase != "play":
					break
		7:
			_shot("5-pick")
			if w.phase == "pick":
				w.apply({"k": "pick", "i": 0})
				_game._after_pick()
			var line: Array[int] = [w.entrance + 3 * C.W, w.entrance + 3 * C.W + 1, w.entrance + 3 * C.W + 2]
			_game.board.stroke = line
			_game.board.loupe = {"tile": Vector2(20.5, 9.5), "at": Vector2(200, 260)}
		8:
			_shot("6-loupe")
			var none: Array[int] = []
			_game.board.stroke = none
			_game.board.loupe = null
			w.apply({"k": "liftoff"})
			_skip(370)
		9:
			_shot("7-countdown")
			_skip(80)
		10:
			_shot("7b-flight")
		11:
			_shot("7c-flight")
		12:
			_shot("7d-flight")
		13:
			# Wait for the flight to end and the numbers to finish counting.
			if _game._overlay_kind != "over" or not _game._tallies.is_empty():
				_step -= 1
				return false
			_shot("8-results")
			_game.meta.hazard = 3
			_game.meta.level = 3
			_game._show_drop()
		14:
			_shot("9-drop")
			# A player part way along the tracks.
			_game.meta.devices = ["sentry", "door", "charge", "coil"]
			_game.meta.workshop = {"hull": 1}
			_game.meta.ore = 640
			_game._show_workshop(_game._show_home)
		15:
			_shot("10-workshop")
			_game._show_home()
		16:
			_shot("11-home-later")
			_game._show_settings()
		17:
			_shot("12-settings")
			_game._show_help()
		18:
			_shot("13-help")
			return true
	return false
