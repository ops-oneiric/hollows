extends SceneTree
## Drives the real game with synthetic pointer events and checks that the
## controls do what a finger would expect.
##
##   godot --headless --path . --script res://tests/ui_test.gd -- --fresh
##
## Exits with status 1 if any check fails.

const C = preload("res://sim/consts.gd")
const FakeApple = preload("res://tests/fake_apple.gd")
const Storage = preload("res://game/storage.gd")
const Progress = preload("res://game/progress.gd")
const Paint = preload("res://game/paint.gd")
const World = preload("res://sim/world.gd")
const Content = preload("res://sim/content.gd")
const Widgets = preload("res://game/widgets.gd")

var _game: Control
var _checks := 0
var _failed := 0


## Its own save folder, so tests that build on this one can run beside it.
func _save_folder() -> String:
	return "user://ui_test"


func _initialize() -> void:
	seed(20261)  # The Drop button rolls a random asteroid; pin it.
	# A save folder of its own, emptied first, so a save left on this machine
	# (a run in progress, totals) cannot change what the title card shows.
	Storage._root = _save_folder()
	DirAccess.make_dir_recursive_absolute(Storage._root)
	for name in DirAccess.get_files_at(Storage._root):
		DirAccess.remove_absolute(Storage._root.path_join(name))
	_game = load("res://main.tscn").instantiate()
	root.add_child(_game)
	_run()


var _runs_before := 0
var _bank_before := 0


func ok(cond: bool, what: String) -> void:
	_checks += 1
	if cond:
		print("  ok    ", what)
	else:
		_failed += 1
		print("  FAIL  ", what)


func _frames(n: int = 2) -> void:
	for i in n:
		await process_frame


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _button(at: Vector2, pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	ev.position = at
	ev.global_position = at
	root.push_input(ev, true)


func _motion(at: Vector2, from: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT
	ev.position = at
	ev.global_position = at
	ev.relative = at - from
	root.push_input(ev, true)


func _click(at: Vector2) -> void:
	_button(at, true)
	await _frames()
	_button(at, false)
	await _frames()


func _drag(points: Array[Vector2]) -> void:
	_button(points[0], true)
	await _frames()
	var last := points[0]
	for i in range(1, points.size()):
		for s in range(1, 5):
			var at := points[i - 1].lerp(points[i], s / 4.0)
			_motion(at, last)
			last = at
			await process_frame
	_button(last, false)
	await _frames()


func _press(control: Control) -> void:
	# Scroll it into view first, as a player would.
	var up := control.get_parent()
	while up != null:
		if up is ScrollContainer:
			(up as ScrollContainer).ensure_control_visible(control)
			await _frames(2)
			break
		up = up.get_parent()
	await _click(control.get_global_rect().get_center())


## Where a tile's center is on screen.
func _tile(tile: int) -> Vector2:
	var b: Control = _game.board
	var px: Vector2 = b.origin + Vector2(tile % C.W + 0.5, tile / C.W + 0.5) * b.tile_px
	return b.global_position + px / b.dpr


func _find_label_in(node: Node, start: String) -> Label:
	for child in node.get_children():
		if child is Label and String(child.text).contains(start):
			return child
		var deeper := _find_label_in(child, start)
		if deeper != null:
			return deeper
	return null


func _find_richness(node: Node) -> Node:
	for child in node.get_children():
		if child.has_meta("richness"):
			return child
		var deeper := _find_richness(child)
		if deeper != null:
			return deeper
	return null


func _offers(node: Node, out: Array[Button]) -> void:
	for child in node.get_children():
		if child is Button and child.has_meta("offer"):
			out.append(child)
		_offers(child, out)


func _find_meta(node: Node, key: String, value: Variant = true) -> Button:
	for child in node.get_children():
		if child is Button and child.has_meta(key) and child.get_meta(key) == value:
			return child
		var deeper := _find_meta(child, key, value)
		if deeper != null:
			return deeper
	return null


func _find_label(node: Node, start: String) -> Label:
	for child in node.get_children():
		if child is Label and child.text.begins_with(start):
			return child
		var deeper := _find_label(child, start)
		if deeper != null:
			return deeper
	return null


## Any label or rich text whose words contain `text`.
func _find_meta_any(node: Node, key: String) -> Control:
	for child in node.find_children("*", "Control", true, false):
		if child.has_meta(key):
			return child
	return null


func _find_text(node: Node, text: String) -> Control:
	for child in node.get_children():
		if (child is Label or child is RichTextLabel) and text in (child.get_parsed_text() if child is RichTextLabel else child.text):
			return child
		var deeper := _find_text(child, text)
		if deeper != null:
			return deeper
	return null


func _find_icon(node: Node, kind: String) -> Control:
	for child in node.get_children():
		if child.get_class() == "Control" and "kind" in child and child.kind == kind:
			return child
		var deeper := _find_icon(child, kind)
		if deeper != null:
			return deeper
	return null


func _find(node: Node, text: String) -> Button:
	for child in node.get_children():
		if child is Button and child.text == text:
			return child
		var deeper := _find(child, text)
		if deeper != null:
			return deeper
	return null


## Has the rig down at once, so what follows can press the run's buttons.
func _land() -> void:
	_game.board.land_now()
	await _frames(3)


## Runs the world ahead until a test passes or the tick budget runs out.
func _advance(max_ticks: int, done: Callable) -> bool:
	var w = _game.world
	for i in max_ticks:
		if done.call():
			return true
		if w.phase != "play":
			break
		w.tick_once()
	return done.call()


func _planned() -> int:
	var n := 0
	for v in _game.world.planned:
		if v > 0:
			n += 1
	return n


static func _kinds(offers: Array) -> Array:
	return offers.map(func(o: Dictionary) -> String: return String(o.asteroid))


## The rock must be drawn where the bots, ore and fingers are after the board
## changes size: the picture may not differ from one drawn afresh.
## The paint shop and the mastery card, opened from the workshop, by touch.
func _check_paint() -> void:
	print("paint")
	_game.meta.ore = int(_game.meta.ore) + 200
	var ore := int(_game.meta.ore)
	await _press(_find_meta(_game._card, "paints", true))
	ok(_game._overlay_kind == "paints", "the workshop opens the paint shop")
	var tiles := 0
	var big := true
	for b: Button in _game._card.find_children("*", "Button", true, false):
		if b.has_meta("paint"):
			tiles += 1
			var on_glass: Vector2 = b.get_global_transform_with_canvas().basis_xform(b.size)
			big = big and on_glass.x >= 44.0 and on_glass.y >= 44.0
	ok(tiles == Progress.paints().size() + 1, "every paint and the factory colors are on show (%d)" % tiles)
	ok(big, "each at least 44 points across")
	await _press(_find_meta(_game._card, "paint", "rustbucket"))
	await _frames(3)
	ok(int(_game.meta.ore) == ore and _game.meta.paint == "", "tapping a paint only shows it")
	await _press(_find_meta(_game._card, "paint_act", "rustbucket"))
	await _frames(3)
	ok(int(_game.meta.ore) == ore - 200 and _game.meta.paint == "rustbucket" and Paint.worn == "rustbucket",
		"the button buys it and puts it on")
	ok(Progress.read(Storage.read_save().get("meta")).paint == "rustbucket", "and saves it")
	var honey := _find_meta(_game._card, "paint", "honeycomb")
	(_game._card.find_children("*", "ScrollContainer", true, false)[0] as ScrollContainer).ensure_control_visible(honey)
	await _frames(2)
	await _press(honey)
	await _frames(3)
	var act := _find_meta(_game._card, "paint_act", "honeycomb")
	ok(act != null and act.disabled and act.text.contains("Hive"), "a mastery paint says which core earns it, and is not sold")
	var plain := _find_meta(_game._card, "paint", "")
	(_game._card.find_children("*", "ScrollContainer", true, false)[0] as ScrollContainer).ensure_control_visible(plain)
	await _frames(2)
	await _press(plain)
	await _frames(3)
	await _press(_find_meta(_game._card, "paint_act", ""))
	ok(_game.meta.paint == "" and Paint.worn == "", "the factory colors go back on for nothing")
	await _press(_find(_game._card, "Back"))
	ok(_game._overlay_kind == "workshop", "Back returns to the workshop")
	var had: Dictionary = _game.meta.mastery.duplicate()
	_game.meta.mastery = {"iron": 5, "ice": 2}
	_game._show_mastery(_game._show_workshop.bind(_game._show_results))
	await _frames(3)
	var squares := 0
	var filled := 0
	for c in _game._card.find_children("*", "Control", true, false):
		if c.has_meta("square"):
			squares += 1
			filled += int(c.kind == "check")
	ok(squares == 30 and filled == 7, "the mastery card has 30 squares, the cleared ones filled (%d, %d)" % [squares, filled])
	_game.meta.mastery = had
	await _press(_find(_game._card, "Back"))
	ok(_game._overlay_kind == "workshop", "and Back returns from it")


func _check_resize() -> void:
	if DisplayServer.get_name() == "headless":
		# It compares pictures of the screen, and there is no screen.
		print("  skip  the resize check, which needs a window")
		return
	# On a plain sheet over the whole screen, so nothing behind it moves.
	var sheet := CanvasLayer.new()
	sheet.layer = 100
	root.add_child(sheet)
	var plain := ColorRect.new()
	plain.color = Color.BLACK
	plain.size = Vector2(2000, 2000)
	sheet.add_child(plain)
	var b: Control = load("res://game/board.gd").new()
	b.position = Vector2(0, 100)
	b.size = Vector2(390, 600)
	b.calm = true
	b.world = World.new(7, "iron", "prospector", {}, {})
	sheet.add_child(b)
	await _frames(6)
	b.size = Vector2(390, 560)
	await _frames(6)
	b.still = true
	await _frames(2)
	var got := root.get_texture().get_image().get_region(Rect2i(0, 100, 390, 560))
	b._terrain_view.queue_redraw()
	await _frames(3)
	var want := root.get_texture().get_image().get_region(Rect2i(0, 100, 390, 560))
	ok(got.get_data() == want.get_data(), "the rock stays in line with everything on it when the board changes size")
	sheet.free()


func _run() -> void:
	await _frames(4)
	# The game keeps its totals between launches, so compare against these.
	_runs_before = int(_game.meta.runs)
	_bank_before = int(_game.meta.bank)
	print("home")
	ok(_game.screen == "home" and _game._home.visible and not _game._overlay.visible, "the home screen is showing")
	ok(_game._strip_box.modulate.a == 0.0 and _game._tray.modulate.a == 0.0, "from the first frame there is no trace of the status strip or tray")
	ok(_find_meta(_game._home, "icon", "gear") != null and _find_meta(_game._home, "icon", "help") != null,
		"it has settings and help buttons")
	await _press(_find_meta(_game._home, "icon", "help"))
	ok(_game._overlay_kind == "help" and _find_label(_game._card, "How to play") != null, "help opens the instructions")
	ok(_find(_game._card, "Play the guided drop") != null, "and offers the guided drop again")
	await _press(_find(_game._card, "Back"))
	ok(_game._overlay_kind == "" and _game._home.visible, "Back returns home")
	await _press(_find_meta(_game._home, "icon", "gear"))
	ok(_game._overlay_kind == "settings", "the gear opens settings")
	var restore := _find(_game._card, "Restore purchases")
	ok(restore != null and not restore.disabled, "settings offers Restore purchases")
	ok(_find(_game._card, "Full game  ·  %s" % _game.store.price) != null and _find_meta(_game._card, "test_full", true) != null \
		and _find_meta(_game._card, "test_all", true) != null,
		"and, before the purchase, the full game, a test switch for it and a test unlock of everything")
	var sound_on: bool = _game.settings.sound
	await _press(_find_meta(_game._card, "setting", "sound"))
	var flipped := _find_meta(_game._card, "setting", "sound")
	ok(_game.settings.sound != sound_on and _game._overlay_kind == "settings", "a toggle flips and stays in settings")
	ok(flipped != null and (flipped.get_child(0) as Widgets.Switch).on == _game.settings.sound, "and its switch shows the new state")
	await _press(flipped)
	await _press(_find_meta(_game._card, "setting", "music"))
	ok(AudioServer.is_bus_mute(AudioServer.get_bus_index("Music")) and not AudioServer.is_bus_mute(AudioServer.get_bus_index("Ambience")) \
		and _game.sound.on, "music turns off by itself")
	await _press(_find_meta(_game._card, "setting", "music"))
	ok(not _game.board.calm, "less motion starts off")
	await _press(_find_meta(_game._card, "setting", "calm"))
	ok(_game.settings.calm and _game.board.calm, "less motion stills the rock")
	await _press(_find_meta(_game._card, "setting", "calm"))
	# The other accessibility switches.
	await _press(_find_meta(_game._card, "setting", "slow"))
	ok(_game.settings.slow and _game._speed_word() == "¾×", "slower game runs at three quarters, and the speed button says so")
	await _press(_find_meta(_game._card, "setting", "lefty"))
	var lift_b: Button = _game._actions.lift.button
	ok(lift_b.get_index() == 0 and _game._pause_button.get_index() == _game._pause_button.get_parent().get_child_count() - 1,
		"left-handed puts Lift off and the pause button on the left")
	await _press(_find_meta(_game._card, "setting", "contrast"))
	var plain: Dictionary = _game.board.world.asteroid.palette
	ok(_game.board.contrast and Color(_game.board._palette().rock) != Color(plain.rock), "high contrast recolors the rock")
	await _press(_find_meta(_game._card, "setting", "big_text"))
	ok(_game.get_script().big_text and _find_label(_game._card, "Play").get_theme_font_size("font_size") > 13, "larger text makes the card's small text bigger")
	var kept: Dictionary = Storage.read_save().get("settings", {})
	ok(kept.get("slow") == true and kept.get("lefty") == true and kept.get("contrast") == true and kept.get("big_text") == true,
		"and all four are saved")
	for key: String in ["slow", "lefty", "contrast", "big_text"]:
		await _press(_find_meta(_game._card, "setting", key))
	ok(lift_b.get_index() == 4 and _game._pause_button.get_index() == 0 and not _game.board.contrast and not _game.get_script().big_text
		and _game._speed_word() == "1×", "and each switches back off")
	await _press(_find(_game._card, "Reset progress"))
	ok(_game._overlay_kind == "reset", "Reset progress asks first")
	await _press(_find(_game._card, "Keep my progress"))
	ok(_game._overlay_kind == "settings", "and can be called off")
	await _press(_find(_game._card, "Back"))
	var drop := _find(_game._home, "Start run")
	ok(drop != null, "the home screen has a Start run button")
	await _press(drop)
	ok(_game.screen == "play" and not _game._overlay.visible and not _game._home.visible, "tapping Start run starts a run")
	var w = _game.world
	await _frames(2)
	ok(_game.board.landing >= 0.0 and _game.board.cam > 4.0 and _game.board._drop() > 4.0, "the rig starts above the rock, coming down")
	ok(_game._strip_box.modulate.a < 0.1, "with the status strip out of the way")
	await _wait(1.0)
	ok(_game.board.landing > 0.5 and w.tick == 0 and w.window_left == w.mods.window_ticks, "the clock waits while it lands")
	await _wait(2.0)
	ok(_game.board.landing < 0.0 and _game.board.cam == 0.0 and w.tick > 0, "and starts once it is down")
	ok(w.window_left + w.tick == w.mods.window_ticks and w.tick < 60, "with nothing lost off it (%d ticks run)" % w.tick)
	ok(_game.tray_ids() == ["sentry", "door", "charge"] and _game._device_buttons.sentry.visible
		and not _game._device_buttons.coil.visible, "a new player's tray has the three starting devices")
	var e: int = w.entrance
	await _frames(3)
	ok(_game.board.demo.size() >= 4 and _game.board.demo[0] == Vector2(e % C.W + 0.5, e / C.W + 0.5),
		"the guided drop shows a ghost finger drawing from the shaft")

	print("drawing")
	var before := _planned()
	var line: Array[Vector2] = [_tile(e), _tile(e + 7 * C.W)]
	await _drag(line)
	ok(_planned() >= before + 5, "dragging down from the shaft plans a tunnel (%d tiles)" % (_planned() - before))
	ok(w.history.size() == 1 and w.history[0].c.k == "plan", "one stroke is one logged command")
	await _frames(2)
	ok(_game.board.demo.is_empty(), "and the ghost finger goes once a tunnel is planned")
	ok(_game.hints.has("plan") and _game._toast_label.text.contains("Tap a dotted tile"), "the first plan brings a one-time tip on calling it off")

	# The drill is heard from its first bite, before a tile breaks, and in
	# both ears alike.
	var ears := AudioEffectCapture.new()
	ears.buffer_length = 2.0
	AudioServer.add_bus_effect(AudioServer.get_bus_index("Effects"), ears)
	var biting := func() -> bool: return w.bots.any(func(b: Object) -> bool: return b.drill and b.dig >= 0)
	ok(_advance(600, biting), "the drill gets to work")
	var dug: int = w.stat_dug
	await _frames(2)
	ok(_game.sound._motor.playing and w.stat_dug == dug, "its motor runs from the first bite")
	await _wait(0.6)
	var peak := 0.0
	var apart := 0.0
	for v in ears.get_buffer(ears.get_frames_available()):
		peak = maxf(peak, absf(v.x))
		apart = maxf(apart, absf(v.x - v.y))
	ok(peak > 0.02 and apart < 0.0001, "and is as loud on the left as on the right (peak %.3f, apart %.6f)" % [peak, apart])
	AudioServer.remove_bus_effect(AudioServer.get_bus_index("Effects"), AudioServer.get_bus_effect_count(AudioServer.get_bus_index("Effects")) - 1)
	for i in 300:
		if _game.music._dig.playing and _game.music.level.base > 0.0:
			break
		await _frames(1)
	ok(_game.music._dig.playing and _game.music.level.base > 0.0 and _game.music._rock == w.asteroid.id, "the rock's music plays")

	# Ore coming into the hold: the rig calls out, beak open, but a second
	# load straight after does not set it off again.
	_game._called_at = -100.0
	w.events.append({"e": "bank", "kind": 1})
	await _frames(3)
	var first: float = _game._called_at
	ok(first > -100.0 and _game.board._call_gape(_game.board._call_at + _game.board._call_len * 0.25) > 0.3,
		"a deposit makes the rig call out, beak open")
	w.events.append({"e": "bank", "kind": 2})
	await _frames(3)
	ok(_game._called_at == first, "but not twice in a row")

	# A stroke that starts in solid rock far from any tunnel is refused.
	# (The drill may finish a planned tile meanwhile, so count commands.)
	var count := _planned()
	var sent: int = w.history.size()
	var far: Array[Vector2] = [_tile(e + 20 * C.W + 6), _tile(e + 24 * C.W + 6)]
	await _drag(far)
	ok(w.history.size() == sent and _planned() <= count, "a stroke that starts in solid rock is ignored")

	print("speed and pause")
	await _press(_game._actions.speed.button)
	ok(_game.speed == 2, "the speed button switches to 2x")
	await _press(_game._actions.speed.button)
	ok(_game.speed == 1, "and back to 1x")
	var tick_before: int = w.tick
	await _wait(0.4)
	ok(w.tick > tick_before, "the simulation advances on its own (%d ticks in 0.4 s)" % (w.tick - tick_before))
	await _press(_game._actions.plan.button)
	ok(_game.paused, "the Plan button stops time for planning")
	tick_before = w.tick
	await _wait(0.3)
	ok(w.tick == tick_before, "no ticks pass while paused")

	# Dig the planned shaft without waiting for real time.
	ok(_dig_to(e + 6 * C.W), "the drill digs the planned shaft")

	print("planning during the pause")
	count = _planned()
	var side: Array[Vector2] = [_tile(e + 4 * C.W), _tile(e + 4 * C.W + 5)]
	await _drag(side)
	ok(_planned() >= count + 4, "tunnels can be drawn while paused")
	var mid := e + 4 * C.W + 3
	ok(w.planned[mid] > 0, "the side tunnel is planned where it was drawn")
	await _click(_tile(mid))
	ok(w.planned[mid] == 0, "tapping a planned tile cancels the plan from there")

	print("devices")
	var a := e + 2 * C.W
	await _click(_tile(a))
	ok(_game.board.selected == a, "tapping a tunnel tile selects it")
	await _press(_game._device_buttons.sentry)
	ok(w.device_at[a] >= 0 and w.devices[w.device_at[a]].def.id == "sentry", "then tapping Sentry places one there")
	ok(_game.board.selected == -1, "and clears the selection")

	var b := e + 5 * C.W
	await _press(_game._device_buttons.door)
	ok(_game.board.armed == "door", "tapping Door first arms it")
	await _click(_tile(b))
	ok(w.device_at[b] >= 0 and w.devices[w.device_at[b]].def.id == "door", "then tapping a tile places it")
	ok(_game.board.armed == "", "and disarms")

	var board_size: Vector2 = _game.board.size
	var board_tile: float = _game.board.tile_px
	await _click(_tile(a))
	await _frames()
	ok(_game.board.selected == a and _game._remove_button.visible, "tapping a device shows the Remove button")
	await _frames(2)
	ok(_game.board.size == board_size and _game.board.tile_px == board_tile, "and the board keeps its size, so the rock is not repainted")
	await _press(_game._remove_button)
	ok(w.device_at[a] < 0, "Remove takes the device away")

	var used: int = w.power_used()
	_button(_tile(b), true)
	await _wait(0.4)
	ok(not _game.board.hold_ring.is_empty() and w.device_at[b] >= 0, "holding a device fills a ring round it first")
	_button(_tile(b), false)
	await _frames()
	ok(w.device_at[b] >= 0 and _game.board.hold_ring.is_empty(), "letting go early keeps it")
	_button(_tile(b), true)
	await _wait(1.0)
	_button(_tile(b), false)
	await _frames()
	ok(w.device_at[b] < 0 and w.power_used() < used, "a full hold removes a device and refunds its power")

	# Backfill: a long press on a bare tunnel queues a fill; a tap calls it off.
	_button(_tile(b), true)
	await _wait(0.7)
	_button(_tile(b), false)
	await _frames()
	ok(w.fills.is_empty(), "no fill without the upgrade")
	w._apply_upgrade(Content.upgrade("backfill"))
	var fill := -1
	for k in range(2, 8):
		if w.fill_error(e + k * C.W) == "":
			fill = e + k * C.W
			break
	_button(_tile(fill), true)
	await _wait(0.7)
	_button(_tile(fill), false)
	await _frames()
	ok(fill >= 0 and w.fills == ([fill] as Array[int]), "with backfill a long press queues a fill")
	await _click(_tile(fill))
	ok(w.fills.is_empty(), "and a tap on the mark calls it off")
	w.free_charges = 2
	await _frames(2)
	var crate_label: Label = _game._device_costs["charge"][1]
	ok(crate_label.text == "×2", "free charges show on the charge button (%s)" % crate_label.text)
	w.free_charges = 0

	# Too little power: the button explains instead of placing.
	var spare: int = w.power_total() - w.power_used()
	var placed := 0
	for i in 12:
		var t := e + (1 + i % 6) * C.W
		if w.place_error(t, "sentry") == "":
			w.apply({"k": "place", "tile": t, "dev": "sentry"})
			placed += 1
	var blocked := -1
	for i in range(1, 7):
		if w.device_at[e + i * C.W] < 0:
			blocked = e + i * C.W
	if blocked >= 0:
		var devices_before: int = w.devices.size()
		await _click(_tile(blocked))
		await _press(_game._device_buttons.sentry)
		ok(w.devices.size() == devices_before, "no device is placed without the power for it (had %d spare)" % spare)

	print("scan, recall, resume")
	await _press(_game._actions.plan.button)
	ok(not _game.paused, "Plan toggles back to play")
	await _press(_game._actions.scan.button)
	ok(w.scan_cd > 0, "Scan starts the scanner")
	await _press(_game._actions.recall.button)
	ok(w.recalled, "Recall calls the drill home")
	await _press(_game._actions.recall.button)
	ok(not w.recalled, "and sends it back out")

	print("save and resume")
	await _press(_game._actions.plan.button)
	var saved: Variant = JSON.parse_string(JSON.stringify(_game.current_run()))
	var hash_before: int = w.state_hash()
	var tick_saved: int = w.tick
	_game._resume(saved)
	w = _game.world
	ok(w.tick == tick_saved and w.state_hash() == hash_before, "a saved run resumes to the identical state")
	ok(_game.paused, "a resumed run starts paused")
	await _press(_game._actions.plan.button)

	print("pause menu")
	await _press(_game._pause_button)
	ok(_game._overlay_kind == "menu" and _game._overlay.visible, "the pause button opens the menu")
	var tick_menu: int = w.tick
	await _wait(0.3)
	ok(w.tick == tick_menu, "nothing moves while the menu is open")
	# Behind the menu the board holds its last picture; a change to the rock
	# still repaints it once.
	var clock_was: float = _game.board.time
	await _wait(0.2)
	ok(_game.board.still and _game.board.time == clock_was, "the board holds still behind the menu")
	w.gfx += 1
	await _frames(2)
	ok(_game.board.time > clock_was and _game.board._gfx_seen == w.gfx, "but repaints once when the rock changes")
	clock_was = _game.board.time
	await _frames(3)
	ok(_game.board.time == clock_was, "and holds still again")
	var plans_menu := _planned()
	var under: Array[Vector2] = [_tile(e + 3 * C.W), _tile(e + 3 * C.W - 5)]
	await _drag(under)
	ok(_planned() == plans_menu, "the board ignores the finger behind the menu")
	await _press(_find(_game._card, "Resume"))
	ok(_game._overlay_kind == "" and not _game._overlay.visible, "Resume closes the menu")
	await _wait(0.3)
	ok(_game.board.time > clock_was, "the board moves again")
	ok(w.tick > tick_menu, "and time runs again")

	await _press(_game._pause_button)
	var hash_quit: int = w.state_hash()
	var tick_quit: int = w.tick
	await _press(_find(_game._card, "Quit to home"))
	ok(_game.screen == "home" and _find(_game._home, "Resume run") != null and _find(_game._home, "New drop") != null,
		"Quit to home offers to resume the run, or a new drop")
	ok(_game._strip_box.modulate.a == 0.0 and _game._tray.modulate.a == 0.0, "with nothing of the run's strip or tray over it")
	await _press(_find(_game._home, "Resume run"))
	for i in 100:
		if _game.screen == "play":
			break
		await _wait(0.05)
	w = _game.world
	ok(_game.screen == "play" and w.tick == tick_quit and w.state_hash() == hash_quit, "Resume run continues where it left off")
	ok(_game.paused, "in plan pause")
	await _press(_game._actions.plan.button)

	await _press(_game._actions.plan.button)
	clock_was = _game.board.time
	await _frames(3)
	ok(_game.paused and _game.board.time > clock_was, "the planning pause keeps the board live, to draw and build on")
	await _press(_game._actions.plan.button)

	print("lift off")
	var lift: Button = _game._actions.lift.button
	await _click(lift.get_global_rect().get_center())
	ok(w.liftoff < 0, "a short tap on Lift off does nothing")
	_button(lift.get_global_rect().get_center(), true)
	await _wait(0.9)
	_button(lift.get_global_rect().get_center(), false)
	await _frames()
	ok(w.liftoff >= 0, "holding Lift off starts the countdown")
	var lift_size: Vector2 = _game.board.size
	_advance(2000, func() -> bool: return w.liftoff <= 4 * C.TPS)
	await _frames(2)
	ok(_game._count_label.text == "4" and _game._count_label.modulate.a > 0.5, "the last five seconds are counted out")
	_advance(2000, func() -> bool: return w.phase == "over")
	ok(w.phase == "over" and w.result == "lifted", "the rig lifts off")
	await _frames(3)
	ok(_game.board.flight >= 0.0 and _game.board.flight_kind == "rig", "and flies off the rock")
	await _wait(1.6)
	ok(_game.board.cam > 5.0 and _game._tray.modulate.a < 0.5, "the camera follows it up, and the tray fades")
	ok(_game._actions.scan.button.mouse_filter == Control.MOUSE_FILTER_IGNORE, "the faded tray ignores touches")
	ok(_game.board.size == lift_size, "the board keeps its size through the flight")
	var again: Button = null
	for i in 80:
		await _wait(0.1)
		again = _find(_game._card, "Other rocks")
		if again != null and _game._overlay.visible:
			break
	ok(again != null, "the results card appears")
	ok(not _game._shade.visible and _game.board.cam > 20.0, "over open space, with the rock out of sight")
	# About three seconds of counting; allow five.
	for i in 50:
		if _game._tallies.is_empty():
			break
		await _wait(0.1)
	ok(_game._tallies.is_empty(), "its numbers finish counting up")
	ok(int(_game.meta.runs) == _runs_before + 1 and int(_game.meta.bank) == _bank_before + w.banked,
		"the haul is banked (%d ore)" % w.banked)
	ok(_game.meta.asteroids.has("ice") and _find_label(_game._card, "New in range: Ice") != null,
		"the first lift-off brings Ice asteroids in range")
	ok(_find_text(_game._card, "seed") == null, "the results card names no seed")
	ok(_find(_game._card, "Iron again") != null, "the results offer the same rock again")
	var aim := _find_meta_any(_game._card, "goal")
	ok(aim != null and String(aim.get_meta("goal")) == Progress.next_unlock(_game.meta), "and say what the ore is building toward")
	var priced := _find_meta(_game._card, "workshop")
	ok(priced != null and _find_icon(priced, "ore") != null, "the workshop button shows ore as its picture")

	print("workshop")
	_game.meta.ore = int(_game.meta.ore) + 2000
	var ore_before := int(_game.meta.ore)
	var shop := _find_meta(_game._card, "workshop")
	ok(shop != null, "the results card has a Workshop button")
	if shop != null:
		await _press(shop)
	ok(_game._overlay_kind == "workshop", "it opens the workshop")
	var coil := _find_meta(_game._card, "buy", "device/coil")
	var flame := _find_meta(_game._card, "buy", "device/flame")
	ok(coil != null and not coil.disabled and flame != null, "the coil is for sale")
	# Drag the list up by a buy button, as a thumb would: it scrolls, and
	# lifting the thumb buys nothing.
	var list: ScrollContainer = _game._shop_scroll
	if flame != null and list != null:
		var from := flame.get_global_rect().get_center()
		await _drag([from, from + Vector2(0, -110), from + Vector2(0, -220)])
		await _frames(2)
		# As far as the drag went, or to the end of the list if that is nearer:
		# how much the list can scroll depends on the window.
		var bar := list.get_v_scroll_bar()
		var room := int(bar.max_value - bar.page)
		ok(list.scroll_vertical >= mini(150, room - 2) and list.scroll_vertical > 0,
			"dragging on a row scrolls the list (%d px of %d)" % [list.scroll_vertical, room])
		ok(int(_game.meta.ore) == ore_before and not _game.meta.devices.has("flame"), "a drag buys nothing")
		var now := list.get_global_rect().get_center()
		await _drag([now, now + Vector2(0, 220)])
		await _frames(2)
		ok(list.scroll_vertical <= 70, "and drags back down (%d px)" % list.scroll_vertical)
	if coil != null:
		await _press(coil)
	ok(_game.meta.devices.has("coil") and int(_game.meta.ore) == ore_before - Progress.device_price("coil"),
		"buying the coil spends its price")
	ok(_find_meta(_game._card, "buy", "device/coil") == null, "and it shows as owned")
	ok(Progress.read(Storage.read_save().get("meta")).devices.has("coil"), "the purchase is saved")
	ok(_find_meta(_game._card, "buy", "rig/mole") == null, "the Mole waits on its feat")
	# Its feat done (as a run would), the list redraws after the next buy.
	_game.meta.feats.append("mole")
	var rig_lock := _find_meta(_game._card, "unlock", "rig/ghost")
	ok(rig_lock != null and _find_label(_game._card, "Rocks") == null, "the rigs' rows offer the full game, and no rocks are sold")
	if rig_lock != null:
		_game._shop_scroll.ensure_control_visible(rig_lock)
		await _frames(2)
		await _press(rig_lock)
	ok(_game._overlay_kind == "unlock", "which opens the unlock card")
	var buy_full := _find_meta(_game._card, "buy_full", true)
	ok(buy_full != null and not buy_full.disabled and buy_full.text.contains(_game.store.price), "with its price on the buy button")
	if buy_full != null:
		await _press(buy_full)
	ok(Progress.full_game(_game.meta) and Progress.read(Storage.read_save().get("meta")).full,
		"buying it (a stand-in store here) unlocks the full game and saves it")
	ok(_find_meta(_game._card, "buy_full", true) == null and _game._overlay_kind == "unlock", "the card then shows it owned")
	await _press(_find(_game._card, "Back"))
	ok(_game._overlay_kind == "workshop" and _find_meta(_game._card, "unlock", "rig/ghost") == null,
		"Back returns to the workshop, the lock gone")
	ok(_game.drop_types().size() == _game.DROP_TYPES.size(), "the full game brought every rock in range, with nothing to pay")
	var foam := _find_meta(_game._card, "buy", "device/foam")
	if foam != null:
		_game._shop_scroll.scroll_vertical = 60
		await _frames(2)
		await _press(foam)
	ok(_game.meta.devices.has("foam"), "another device is bought with the list scrolled")
	await _frames(3)
	ok(_game._shop_scroll.scroll_vertical > 0, "after a purchase the list stays where it was (%d px)" % _game._shop_scroll.scroll_vertical)
	await _wait(0.4)
	var mole := _find_meta(_game._card, "buy", "rig/mole")
	ok(mole != null and not mole.disabled, "with its feat done, the Mole is for sale under Rigs")
	if mole != null:
		_game._shop_scroll.ensure_control_visible(mole)
		await _frames(2)
		await _press(mole)
	ok(_game.meta.rigs.has("mole"), "and bought with ore")
	await _check_paint()
	await _press(_find(_game._card, "Back"))
	again = _find(_game._card, "Other rocks")
	ok(_game._overlay_kind == "over" and again != null, "Back returns to the results")
	if again != null:
		await _press(again)
		var pick_mole := _find_meta(_game._card, "rig", "mole")
		ok(pick_mole != null, "the drop offers a choice of rig")
		if pick_mole != null:
			await _press(pick_mole)
		ok(String(_game.meta.rig) == "mole", "picking the Mole keeps it for the drop")
		var offers: Array[Button] = []
		_offers(_game._card, offers)
		var kinds := {}
		for ob in offers:
			kinds[ob.get_meta("offer").asteroid] = true
		ok(offers.size() == _game.drop_types().size() and kinds.size() == offers.size() and offers.size() >= 2,
			"Other rocks offers each open rock once (%d)" % offers.size())
		var other: Button = null
		for ob in offers:
			if ob.get_meta("offer").asteroid != "iron" and other == null:
				other = ob
		var kind := String(other.get_meta("offer").asteroid) if other != null else ""
		# Sleepers drawn on the old rock must not follow the rig to the new one.
		w._spawn(Content.enemies[0], w.entrance, -1)
		_game.board._update_poses()
		ok(_game.board._poses.size() > 0, "a sleeper is drawn on the old rock")
		if other != null:
			await _press(other)
		await _frames(3)
		var stale: bool = _game.board._poses.size() != _game.world.enemies.size()
		for drawn in _game.board._order:
			stale = stale or not _game.world.enemies.has(drawn)
		ok(not stale, "and none of the old rock's sleepers are drawn on the new one")
		ok(_game.screen == "play" and _game.world != w and _game.world.tick < 30 and _game.world.asteroid_id == kind,
			"picking the %s rock drops on it" % kind)
		ok(_game._device_buttons.coil.visible and _game.world.can_use("coil"), "the bought coil is in the next run's tray")
		ok(_game.world.rig_id == "mole" and _game.world.bots.filter(func(b): return b.drill).size() == 2,
			"and the run flies the Mole, with its two drills")

	print("contracts")
	# With nothing to stake there is no card and no contract.
	_game.meta.ore = 0
	_game.meta.amber_next = 0
	_game.new_run(55, "iron")
	var broke: bool = _game.world.amber == 0
	ok(not broke or (_game._overlay_kind != "contracts" and _game._offers.is_empty() and _game.contracts.is_empty()),
		"with nothing to stake the drop skips the contract card")
	_game._hide_overlay()
	_game.meta.ore = 60
	_game.new_run(56, "iron")
	await _frames(3)
	ok(_game._overlay_kind == "contracts" and _game._offers.size() >= 1 and _game._offers.size() <= 3,
		"with ore to stake a drop opens with contracts (%d)" % _game._offers.size())
	var rows: Array[Control] = []
	for child in _game._card.get_children():
		if child.has_meta("contract"):
			rows.append(child)
	ok(rows.size() == _game._offers.size(), "each shown on the card")
	# The rig and the rock wait out of sight, and the home piece plays on.
	var view = _game.board
	var ground: float = view.get_global_rect().position.y + (view.origin.y + (view.cam + _game.world.entrance / view.W) * view.tile_px) / view.dpr
	ok(view.landing >= 0.0 and view.landing < 0.1 and ground > _game.size.y and ground - view._drop() * view.tile_px / view.dpr < 0.0,
		"behind it the rock is below the screen (%d of %d) and the rig above" % [ground, _game.size.y])
	ok(_game.music._place == "home" and _game.music._held == "iron", "the home music plays on while the rock's is read")
	var fair := true
	for o: Dictionary in _game._offers:
		fair = fair and int(o.stake) <= (60 if o.cur == "ore" else _game.world.amber)
	ok(fair, "and none stakes more than the player has")
	ok(_find_text(_game._card, "Halvorsen") == null and _find_text(_game._card, "\u201c") == null, "no client names or quotes")
	var pick := -1
	for i in _game._offers.size():
		if _game._offers[i].cur == "ore":
			pick = i
			break
	var staked := 0
	if pick >= 0:
		var id := String(_game._offers[pick].id)
		staked = int(_game._offers[pick].stake)
		await _press(rows[pick].get_child(0))
		await _frames(2)
		ok(_game._taking.has(id), "a tap ticks a contract")
		var box: Control = null
		for child in _game._card.get_children():
			if child.has_meta("contract") and child.get_meta("contract") == id:
				box = child
		var ticked := false
		if box != null:
			for icon in box.find_children("*", "Control", true, false):
				if icon.has_meta("ticked"):
					ticked = icon.get_meta("ticked")
		ok(ticked, "and shows its tick")
		var fits := true
		for child in _game._card.get_children():
			if not child.has_meta("contract") or child.get_meta("contract") == id:
				continue
			for o: Dictionary in _game._offers:
				if o.id == child.get_meta("contract") and o.cur == "ore":
					fits = fits and (child.get_child(0) as Button).disabled == (int(o.stake) > 60 - staked)
		ok(fits, "a contract the rest of the ore cannot cover can no longer be ticked")
		for child in _game._card.get_children():
			if child.has_meta("contract") and child.get_meta("contract") == id:
				await _press(child.get_child(0))
				break
		await _frames(2)
		ok(not _game._taking.has(id), "a second tap unticks it")
		for child in _game._card.get_children():
			if child.has_meta("contract") and child.get_meta("contract") == id:
				await _press(child.get_child(0))
				break
		await _frames(2)
	# Quitting here is as if the drop was never chosen; then the same again.
	_game._amber_brought = 7
	await _press(_find(_game._card, "Quit to home"))
	ok(_game.screen == "home" and _game._overlay_kind == "" and _game.current_run() == null and int(_game.meta.ore) == 60
		and int(_game.meta.amber_next) == 7 and _game.contracts.is_empty(), "Quit to home keeps no run and gives everything back")
	_game.meta.amber_next = 0
	_game.new_run(56, "iron")
	await _frames(3)
	pick = -1
	for i in _game._offers.size():
		if _game._offers[i].cur == "ore":
			pick = i
			break
	if pick >= 0:
		staked = int(_game._offers[pick].stake)
		_game._toggle_contract(String(_game._offers[pick].id))
		await _frames(2)
	var go := _find(_game._card, "Start digging")
	if go != null:
		await _press(go)
	ok(_game._overlay_kind == "" and _game.screen == "play", "Start digging closes the card")
	ok(pick < 0 or (_game.contracts.size() == 1 and int(_game.meta.ore) == 60 - staked),
		"and takes only the ticked contract, staking its ore (%d left)" % int(_game.meta.ore))
	var cw = _game.world
	ok(_game.current_run().contracts == _game.contracts, "the run in progress keeps its contracts")
	# Meet one by hand, a dig count, and miss another.
	_game.contracts.assign([{"id": "big_dig", "cur": "ore", "stake": 25, "back": 50},
		{"id": "core_job", "cur": "ore", "stake": 90, "back": 360}])
	cw.stat_dug = 500
	await _wait(0.7)
	ok(_game._contracts_met.has("big_dig"), "a met contract is noticed during the run")
	ok(_game._job_row.visible and _game._job_labels[0].text == "Done: tiles" and _game._job_labels[1].text == "core" and not _game._job_labels[2].visible,
		"and the status strip follows both contracts")
	var saved_c: Variant = JSON.parse_string(JSON.stringify(_game.current_run()))
	_game._resume(saved_c)
	cw = _game.world
	ok(_game._contracts_met.has("big_dig") and _game.contracts[0].id == "big_dig" and int(_game.contracts[0].back) == 50,
		"and survives a save and resume, stake and all")
	await _press(_game._actions.plan.button)
	_game._cmd({"k": "liftoff"})
	_advance(3000, func() -> bool: return cw.phase == "over")
	var again2: Button = null
	for i in 80:
		await _wait(0.1)
		again2 = _find(_game._card, "Other rocks")
		if again2 != null and _game._overlay.visible:
			break
	ok(again2 != null, "the results card appears")
	var home := _find(_game._card, "Home")
	ok(home != null, "the results have a Home button")
	var paid_dig: Array = _game._paid.filter(func(p: Dictionary) -> bool: return p.id == "big_dig")
	ok(paid_dig.size() == 1 and int(paid_dig[0].get("ore", 0)) == 50, "the met contract pays its stake back and more")
	ok(_game._paid.filter(func(p: Dictionary) -> bool: return p.id == "core_job").is_empty(), "the missed one pays nothing")
	ok(_find_text(_game._card, "Won") != null and _find_text(_game._card, "Lost the stake") != null,
		"the results say what was won and lost")
	if home != null:
		await _press(home)
	ok(_game.screen == "home" and _game._home.visible and _game.board.cam == 0.0, "Home goes back to the home screen")
	_game.meta.amber_next = 3
	var amber_before := int(Progress.loadout(_game.meta).get("amber", 0))
	_game.new_run(77, "iron")
	ok(_game.world.amber == amber_before and int(_game.meta.amber_next) == 0, "amber won on contracts arrives with the next drop (%d)" % amber_before)
	_game._hide_overlay()

	print("daily")
	# Without the full game the daily is shown, but locked.
	_game.meta.full = false
	_game._quit_to_home()
	await _frames(3)
	var locked_daily := _find_meta(_game._home, "daily", true)
	ok(locked_daily != null and locked_daily.text.contains("full game"), "the daily rock is marked as part of the full game")
	if locked_daily != null:
		await _press(locked_daily)
	ok(_game._overlay_kind == "daily" and _find(_game._card, "Drop on it") == null
		and _find(_game._card, "Unlock the full game") != null, "and its card offers the unlock, not a drop")
	_game._start_daily()
	ok(_game.screen == "home", "the daily cannot be started without the full game")
	var to_unlock := _find(_game._card, "Unlock the full game")
	if to_unlock != null:
		await _press(to_unlock)
	ok(_game._overlay_kind == "unlock" and _find_meta(_game._card, "buy_full", true) != null, "which opens the unlock card")
	await _press(_find(_game._card, "Back"))
	ok(_game._overlay_kind == "daily", "Back on it returns to the daily card")
	await _press(_find(_game._card, "Back"))
	_game.meta.full = true
	_game._show_home()
	await _frames(3)
	var daily_b := _find_meta(_game._home, "daily", true)
	ok(daily_b != null, "the home screen offers the daily rock")
	if daily_b != null:
		await _press(daily_b)
	ok(_game._overlay_kind == "daily", "which opens today's daily")
	var today := Progress.today()
	var dd := Progress.daily_for(today)
	var drop_daily := _find(_game._card, "Drop on it")
	ok(drop_daily != null and _find_richness(_game._card) != null, "it shows the rock and a Drop button")
	if drop_daily != null:
		await _press(drop_daily)
	var dw = _game.world
	ok(_game.screen == "play" and dw.asteroid_id == dd.asteroid and dw.rig_id == dd.rig and dw.modifiers == dd.mods
		and _game.contracts.is_empty(), "it drops on today's %s with the %s and its twist, no contracts" % [dd.asteroid, dd.rig])
	ok(not Progress.daily_open(_game.meta, today) and int(_game.meta.daily.streak) == 1, "and takes the day's one try")
	# A tap has the landing over with, and does nothing else.
	await _frames(3)
	ok(_game.board.landing >= 0.0, "the rig is on its way down")
	await _click(_tile(dw.entrance + C.W))
	await _frames(3)
	ok(_game.board.landing < 0.0 and _game.board.cam == 0.0 and _game.board.selected < 0 and dw.history.is_empty(), "a tap lands it at once and does no more")
	await _press(_game._pause_button)
	await _press(_find(_game._card, "Quit to home"))
	daily_b = _find_meta(_game._home, "daily", true)
	ok(daily_b != null and daily_b.text.contains("done"), "the home button shows today's try as done")
	if daily_b != null:
		await _press(daily_b)
	ok(_find(_game._card, "Drop on it") == null, "and the card offers no second try")
	await _press(_find(_game._card, "Back"))
	await _check_resize()

	print("hazard")
	_game.meta.hazard = 3
	# Hazard 3 earned but the full game not owned: its chip offers the unlock.
	_game.meta.full = false
	var level_was := int(_game.meta.level)
	_game._show_drop()
	await _frames(3)
	var h3_locked := _find_meta(_game._card, "hazard", 3)
	ok(h3_locked != null and not h3_locked.disabled and _find(_game._card, "More rocks in the full game") != null,
		"without the full game, hazard 3 and the other rocks point to the unlock")
	if h3_locked != null:
		await _press(h3_locked)
	ok(_game._overlay_kind == "unlock" and int(_game.meta.level) == level_was, "the hazard 3 chip opens the unlock card and keeps the level")
	await _press(_find(_game._card, "Back"))
	ok(_game._overlay_kind == "drop", "Back returns to the drop")
	# The test lock holds against what the App Store account owns, and the
	# rocks and rigs bought with ore are shut with it.
	var rocks_were: Array = _game.meta.asteroids.duplicate()
	var rigs_were: Array = _game.meta.rigs.duplicate()
	_game.meta.asteroids = ["iron", "ice", "lava"]
	_game.meta.rigs = ["prospector", "mole"]
	_game.meta.test_closed = true
	_game.store.unlocked.emit(false)
	ok(not Progress.full_game(_game.meta), "locked for testing, the App Store does not open the game by itself")
	_game._show_drop()
	await _frames(3)
	ok(_kinds(_game._dropping) == ["iron", "ice"] and _find_meta(_game._card, "rig", "mole") == null, "locked, only the free rocks and rig are offered")
	var seed_was := int(_game._dropping[0].seed)
	await _press(_find(_game._card, "More rocks in the full game"))
	await _press(_find_meta(_game._card, "buy_full", true))
	ok(Progress.full_game(_game.meta) and not _game.meta.has("test_closed"), "buying it opens the game")
	await _press(_find(_game._card, "Back"))
	ok(_kinds(_game._dropping) == _game.DROP_TYPES and int(_game._dropping[0].seed) == seed_was,
		"back on the drop card its rocks are there at once, the others unchanged")
	Progress.disown_full_game(_game.meta)
	_game._show_drop()
	await _frames(2)
	_game.store.unlocked.emit(false)
	await _frames(2)
	ok(_kinds(_game._dropping).size() == _game.DROP_TYPES.size() and _find(_game._card, "More rocks in the full game") == null,
		"a purchase approved elsewhere opens them on the card that is showing")
	_game.meta.asteroids = rocks_were
	_game.meta.rigs = rigs_were
	_game.meta.full = true
	_game._show_drop()
	await _frames(3)
	var h3 := _find_meta(_game._card, "hazard", 3)
	var h4 := _find_meta(_game._card, "hazard", 4)
	ok(h3 != null and not h3.disabled and h4 != null and h4.disabled, "the drop offers the open hazard levels and shows the rest locked")
	if h3 != null:
		await _press(h3)
		await _frames(3)
	ok(int(_game.meta.level) == 3, "picking hazard 3 remembers it")
	# Every rock and rig open: six rows, the pickers and Back, all on screen.
	var had_rocks: Array = _game.meta.asteroids.duplicate()
	var had_rigs: Array = _game.meta.rigs.duplicate()
	_game.meta.asteroids = _game.DROP_TYPES.duplicate()
	_game.meta.rigs = ["prospector", "mole", "bastion", "ghost"]
	_game._show_drop()
	await _frames(3)
	var all_picks: Array[Button] = []
	_offers(_game._card, all_picks)
	var screen := _game.get_viewport().get_visible_rect()
	var rock_list: ScrollContainer = null
	for sc in _game._card.find_children("*", "ScrollContainer", true, false):
		if sc.has_meta("rocks"):
			rock_list = sc
	var on_screen: bool = all_picks.size() == _game.DROP_TYPES.size() and rock_list != null and screen.encloses(rock_list.get_global_rect())
	for pb in all_picks:
		if rock_list != null:
			rock_list.ensure_control_visible(pb)
			await _frames(1)
			on_screen = on_screen and rock_list.get_global_rect().grow(1.0).encloses(pb.get_global_rect())
	var back_btn: Button = null
	for b2 in _game._card.find_children("*", "Button", true, false):
		if b2.text == "Back":
			back_btn = b2
	ok(on_screen and back_btn != null and screen.encloses(back_btn.get_global_rect()), "all %d rocks can be scrolled to on the drop card, with the pickers and Back on screen" % _game.DROP_TYPES.size())
	# A thumb drag on a rock scrolls the list and drops on nothing.
	if rock_list != null and not all_picks.is_empty():
		rock_list.scroll_vertical = 0
		await _frames(2)
		var bar2 := rock_list.get_v_scroll_bar()
		var room2 := int(bar2.max_value - bar2.page)
		var from2 := all_picks[1].get_global_rect().get_center()
		await _drag([from2, from2 + Vector2(0, -60), from2 + Vector2(0, -120)])
		await _frames(2)
		ok(room2 > 0 and rock_list.scroll_vertical >= mini(80, room2 - 2) and _game._overlay_kind == "drop" and _game.screen != "play",
			"dragging on a rock scrolls the list (%d px of %d) and drops on nothing" % [rock_list.scroll_vertical, room2])
	# At hazard 5, with two modifiers a rock, no words are cut short.
	_game.meta.level = 5
	_game.meta.hazard = 5
	_game._show_drop()
	await _frames(3)
	var whole := true
	for l in _game._card.find_children("*", "Label", true, false):
		whole = whole and (l.text_overrun_behavior == TextServer.OVERRUN_NO_TRIMMING or l.autowrap_mode != TextServer.AUTOWRAP_OFF)
	var two_mods := 0
	for l in _game._card.find_children("*", "Label", true, false):
		if l.has_meta("mods") and l.text.count(" + ") >= 1:
			two_mods += 1
	ok(whole and two_mods == _game.DROP_TYPES.size(), "at hazard 5 every rock names both its modifiers in full")
	_game.meta.level = 3
	_game.meta.hazard = 3
	_game.meta.asteroids = had_rocks
	_game.meta.rigs = had_rigs
	_game._show_drop()
	await _frames(3)
	var picks: Array[Button] = []
	_offers(_game._card, picks)
	var terms: Dictionary = picks[0].get_meta("terms") if not picks.is_empty() else {}
	ok(picks.size() >= 1 and int(terms.get("hazard", 0)) == 3 and terms.mods.size() == 1, "each rock at hazard 3 carries one modifier")
	var mod_name := String(Content.modifier(terms.mods[0]).name) if not terms.is_empty() else "?"
	ok(not picks.is_empty() and _find_label_in(picks[0].get_parent(), mod_name) != null, "and its card names it (%s)" % mod_name)
	var gems_ok := not picks.is_empty()
	var fits := not picks.is_empty()
	for pb in picks:
		var holder := _find_richness(pb.get_parent())
		var row: Control = pb.get_parent()
		fits = fits and holder != null and row.get_global_rect().grow(0.5).encloses(holder.get_global_rect()) and _game._card_panel.get_global_rect().grow(0.5).encloses(row.get_global_rect())
		gems_ok = gems_ok and holder != null and int(holder.get_meta("richness")) in [1, 2, 3]
	ok(gems_ok, "every rock card shows its richness as one to three gems")
	ok(fits, "and everything on it sits inside it, and inside the card")
	if not picks.is_empty():
		await _press(picks[0])
	var hw = _game.world
	ok(_game.screen == "play" and hw.hazard == 3 and hw.modifiers == terms.mods, "the run starts with those terms")
	ok(hw.window_left <= 540 * 30, "with at most nine minutes")
	ok(hw.config().terms.hazard == 3, "and saves them with the run")
	ok(String(_game.meta.daily.result) == "abandoned", "giving up the daily left on the home screen counts its try")

	print("rock pictures")
	_game._show_home()
	await _frames(20)
	var hand: Array = _game._hand
	var ready_made := not hand.is_empty()
	for o: Dictionary in hand:
		ready_made = ready_made and Widgets.RockPicture.made(int(o.seed), String(o.asteroid), _game.offer_terms(o, int(_game.meta.level)).mods)
	ok(ready_made, "the next drop's rocks are pictured before the card opens (%d)" % hand.size())
	_game._show_drop()
	await _frames(3)
	var thumbs: Array = _game._card.find_children("*", "Control", true, false).filter(func(c: Control) -> bool: return c is Widgets.AsteroidThumb)
	ok(thumbs.size() == hand.size() and thumbs[0].pic == Widgets.RockPicture.of(int(hand[0].seed), String(hand[0].asteroid), _game.offer_terms(hand[0], int(_game.meta.level)).mods),
		"and the card shows those very pictures")
	_game._show_home()
	await _frames(3)
	ok(not _game._hand.is_empty() and _game._hand[0].seed != hand[0].seed, "the drop after that gets fresh rocks")

	_game._run_voided = true
	_game._show_home()
	await _frames(3)
	var notice := _find_label_in(_game._home, "called off")
	ok(notice != null and notice.get_global_rect().position.x >= 0.0 and notice.get_global_rect().end.x <= _game.size.x,
		"home says when an update called off the unfinished run")
	_game._run_voided = false

	print("short phone")
	var tall_was: Vector2i = root.size
	root.size = Vector2i(375, 667)
	await _frames(4)
	ok(absf(_game.size.x - 390.0) < 1.0, "a short phone keeps the canvas 390 wide, so text keeps its size (%d)" % _game.size.x)
	root.size = Vector2i(820, 1180)
	await _frames(4)
	ok(absf(_game.size.y - 844.0) < 1.0 and _game.size.x > 500.0, "a tablet keeps the full height")
	root.size = Vector2i(375, 667)
	await _frames(4)
	_game.settings.big_text = true
	_game._apply_settings()
	_game.new_run(5, "iron")
	_game._hide_overlay()
	_game.contracts.assign([
		{"id": "light_touch", "cur": "ore", "stake": 90, "back": 360},
		{"id": "haulers_home", "cur": "ore", "stake": 50, "back": 125},
		{"id": "hull_proud", "cur": "ore", "stake": 25, "back": 50}])
	_game._show_menu()
	await _frames(5)
	var card_box: Rect2 = _game._card_panel.get_global_rect()
	ok(card_box.position.y >= 0.0 and card_box.end.y <= _game.size.y + 0.5, "the pause menu fits a short phone with larger text and three contracts (%d of %d)" % [card_box.size.y, _game.size.y])
	ok(absf(card_box.get_center().y - _game.safe_area().get_center().y) < 4.0, "centered on the screen")
	ok(_find(_game._card, "Resume").get_global_rect().end.y < _game.size.y and _find(_game._card, "Quit to home").get_global_rect().end.y < _game.size.y,
		"with Resume and Quit both on screen")
	_game.settings.big_text = false
	_game._apply_settings()
	_game._hide_overlay()
	root.size = tall_was
	await _frames(4)

	print("game center")
	_game._quit_to_home()
	_game._saved_run = null
	_game.meta.full = true
	_game._show_home()
	await _frames(3)
	var center = _game.center
	ok(_find_meta(_game._home, "icon", "cup") == null, "without the library nothing mentions Game Center")
	var apple := FakeApple.new()
	var boards: Dictionary = center.data()
	apple.others[boards.daily] = [900, 800]
	apple.lets_in = false
	center.apple = apple
	_game._show_home()
	await _frames(3)
	var cup := _find_meta(_game._home, "icon", "cup")
	ok(cup != null and cup.get_global_rect().size.x >= 44.0, "with it, the home screen has a Game Center button")
	await _press(cup)
	ok(_game._overlay_kind == "center" and apple.shown == 0, "signed out, it opens a card that explains")
	await _press(_find(_game._card, "Sign in"))
	await _frames(3)
	ok(_find_label(_game._card, "Not signed in.") != null and _find(_game._card, "Sign in") != null, "a declined sign-in says so and can be tried again")
	apple.lets_in = true
	await _press(_find(_game._card, "Sign in"))
	await _frames(3)
	ok(center.signed_in and _find(_game._card, "Open Game Center") != null, "signing in works from the card")
	await _press(_find(_game._card, "Open Game Center"))
	ok(apple.shown == 1, "and leads to Apple's screen")
	await _press(_find(_game._card, "Back"))
	await _press(_find_meta(_game._home, "icon", "cup"))
	ok(apple.shown == 2 and _game._overlay_kind == "", "signed in, the button goes straight there")
	# A whole daily, to its place on the board.
	_game._saved_run = null
	_game.meta.daily = Progress.fresh_daily()
	_game._start_daily()
	await _frames(3)
	_game.world.apply({"k": "liftoff"})
	_advance(2000, func() -> bool: return _game.world.phase == "over")
	for i in 100:
		await _wait(0.1)
		if _game._overlay_kind == "over" and not center.rank.is_empty():
			break
	ok(apple.sent.has([boards.daily, _game.world.banked]), "a finished daily is checked and sent")
	ok(_find_label(_game._card, "Rank 3 of 3 today") != null, "and the results card shows its rank")
	ok(apple.has.has("com.helix.drillbot.first_liftoff"), "the lift-off's achievement goes too")
	ok(Storage.read_save().center == JSON.parse_string(JSON.stringify(center.book)) and center.book.check.is_empty(), "what was sent is saved as sent")
	await _wait(2.0)
	_game.board.reset()
	_game._show_home()
	await _frames(3)
	await _press(_find_meta(_game._home, "daily", true))
	ok(_find_label(_game._card, "Rank 3 of 3 today") != null, "as does the daily card")
	await _press(_find(_game._card, "Back"))
	# What the test unlock opens does not count.
	var waiting: int = center.book.check.size()
	Progress.test_unlock(_game.meta)
	_game.new_run(5, "iron")
	_game._hide_overlay()
	_game.world.apply({"k": "liftoff"})
	_advance(2000, func() -> bool: return _game.world.phase == "over")
	await _frames(3)
	ok(_game.screen == "over" and center.book.check.size() == waiting, "a run with everything unlocked for testing is not sent")
	Progress.test_lock(_game.meta)
	_game.board.reset()
	_game._show_home()
	await _frames(3)

	print("reset")
	_game._quit_to_home()
	await _frames(2)
	await _press(_find_meta(_game._home, "icon", "gear"))
	var owned_before := Progress.full_game(_game.meta)
	await _press(_find(_game._card, "Reset progress"))
	await _press(_find(_game._card, "Erase all progress"))
	ok(_game.screen == "home" and int(_game.meta.runs) == 0 and int(_game.meta.bank) == 0 and _game._saved_run == null,
		"erasing progress starts over, run and all")
	ok(_find(_game._home, "Start run") != null and _find_meta(_game._home, "workshop") == null, "home is a new player's again")
	ok(owned_before and Progress.full_game(_game.meta) and _game.meta.asteroids.has("hollow"), "but the full game was paid for, so it stays, with its rock")
	ok(int(Progress.read(Storage.read_save().get("meta")).runs) == 0, "and the fresh start is saved")

	print("\n%d checks, %d failed" % [_checks, _failed])
	quit(1 if _failed > 0 else 0)


func _dig_to(tile: int) -> bool:
	var w = _game.world
	return _advance(3000, func() -> bool: return w.tiles[tile] == C.OPEN)
