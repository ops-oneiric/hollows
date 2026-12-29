extends "res://tests/ui_test.gd"
## A folding phone: every card and a drop in progress on its two screens, each
## held both ways, and folding, opening and turning it in the middle of a drop.
##
##   godot --headless --path . --script res://tests/fold_test.gd -- --fresh [--shots <folder>]
##
## Exits with status 1 if any check fails.

const PlayArea = preload("res://game/play_area.gd")

## The screens in points and the margins the system keeps on each (top, right,
## bottom, left), from Apple's iPhone Duo simulator; the last is an estimate.
const SHAPES := {
	"open, sideways": [Vector2i(951, 669), [20.0, 0.0, 20.0, 0.0], PlayArea.SPLIT],
	"open, upright": [Vector2i(669, 951), [82.0, 0.0, 20.0, 0.0], PlayArea.RAIL],
	"shut, upright": [Vector2i(466, 678), [0.0, 84.0, 34.0, 0.0], PlayArea.CORNER],
	"shut, sideways": [Vector2i(678, 466), [0.0, 84.0, 21.0, 0.0], PlayArea.SPLIT],
}

var _shots := ""


func _save_folder() -> String:
	return "user://fold_test"


func _to(shape: String) -> void:
	var s: Array = SHAPES[shape]
	_game._fake_fold = s[1]
	root.size = s[0]
	await _frames(1)
	# The window may have had this size already, with other margins.
	_game._layout()
	await _frames(4)


func _shot(name: String) -> void:
	if _shots != "":
		await _frames(4)
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("%s/%s.png" % [_shots, name.replace(", ", "-")])


func _start(asteroid: String = "iron", seed_value: int = 5) -> World:
	_game.new_run(seed_value, asteroid)
	_game._hide_overlay()
	_game.board.land_now()
	await _frames(4)
	return _game.world


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.has("--shots"):
		_shots = args[args.find("--shots") + 1]
		DirAccess.make_dir_recursive_absolute(_shots)
	await _frames(4)
	ok(_game._column.shape == PlayArea.STACK, "an ordinary phone keeps its one column")
	# A player with everything, so every card is at its fullest.
	var m: Dictionary = _game.meta
	m.full = true
	m.runs = 9
	m.ore = 12345
	m.bank = 23456
	m.best = 1234
	m.hazard = 3
	m.level = 2
	for d in Content.devices:
		if not m.devices.has(d.id):
			m.devices.append(d.id)
	for r in Content.rigs:
		if not m.rigs.has(r.id):
			m.rigs.append(r.id)
	for id: String in _game.DROP_TYPES:
		if not m.asteroids.has(id):
			m.asteroids.append(id)
	_game.settings.calm = true
	_game.center.apple = FakeApple.new()
	for shape: String in SHAPES:
		await _drop_on(shape)
		await _cards_on(shape)
	await _folding()
	print("\n%d checks, %d failed" % [_checks, _failed])
	quit(1 if _failed > 0 else 0)


## Units to a point, for what a finger has to hit.
func _per_point() -> float:
	return _game.size.x / _game._points().x


func _drop_on(shape: String) -> void:
	print("a drop, ", shape)
	await _to(shape)
	ok(_game._column.shape == SHAPES[shape][2], "the drop is laid out for it")
	for lefty: bool in [false, true]:
		_game.settings.lefty = lefty
		_game._apply_settings()
		var w: World = await _start()
		_game.contracts.assign([
			{"id": "light_touch", "cur": "ore", "stake": 90, "back": 360},
			{"id": "haulers_home", "cur": "ore", "stake": 50, "back": 125},
			{"id": "hull_proud", "cur": "ore", "stake": 25, "back": 50}])
		_game._show_jobs()
		w.amber = 24
		await _frames(6)
		var safe: Rect2 = _game.safe_area()
		var strip: Rect2 = _game._strip_box.get_global_rect()
		var tray: Rect2 = _game._tray.get_global_rect()
		var stage: Rect2 = _game._stage.get_global_rect()
		var hand := ", left-handed" if lefty else ""
		ok(safe.grow(0.5).encloses(strip) and strip.size.x > 100.0, "the status strip is clear of the system's margins%s" % hand)
		ok(tray.end.y <= safe.end.y + 0.5 and tray.position.x >= -0.5 and tray.end.x <= _game.size.x + 0.5, "the buttons are on the screen%s" % hand)
		ok(not strip.intersects(tray) and not stage.intersects(tray) and not stage.grow(-1.0).intersects(strip), "and nothing lies over the rock%s" % hand)
		if _game._column.shape == PlayArea.CORNER:
			# The clock and camera: the top 174 points of the margin.
			ok(tray.position.y > 174.0 * _per_point(), "they stay below the clock and camera%s" % hand)
		ok((tray.get_center().x < stage.get_center().x) == lefty, "the buttons are under the %s thumb" % ("left" if lefty else "right"))
		var small := []
		var cut := []
		var buttons: Array = _game._actions.values().map(func(a: Dictionary) -> Button: return a.button)
		buttons.append(_game._pause_button)
		buttons.append_array(_game._device_buttons.values())
		for b: Button in buttons:
			if not tray.grow(0.5).encloses(b.get_global_rect()) and b != _game._pause_button:
				cut.append(b.tooltip_text)
			if b.size.y / _per_point() < 43.0 or b.size.x / _per_point() < 43.0:
				small.append(b.size / _per_point())
		ok(small.is_empty() and cut.is_empty(), "every button is big enough for a finger %s%s%s" % [small, cut, hand])
		var tight := []
		for id: String in _game._actions:
			var l: Label = _game._actions[id].label
			for text: String in ["Resume", "1½×"] if id != "lift" else ["Lift off"]:
				if l.get_theme_font("font").get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x > l.size.x - 4.0:
					tight.append(text)
		ok(tight.is_empty(), "with its word inside it %s%s" % [tight, hand])
		ok(_game._job_row.get_global_rect().end.x <= strip.end.x + 0.5, "three contracts fit the strip%s" % hand)
		if shape == "open, sideways":
			var fold: float = _game.size.x / 2.0
			var over := [stage, strip, tray].filter(func(r: Rect2) -> bool: return r.position.x < fold + 6.0 and r.end.x > fold - 6.0)
			ok(over.is_empty(), "nothing lies across the fold%s" % hand)
		var say: String = _game.voice.prompt
		ok(say == "" or (_game._coach.size.y < 80.0 and Rect2(Vector2.ZERO, _game.size).encloses(_game._coach.get_global_rect())
			and not _game._coach.get_global_rect().intersects(tray)), "the prompt fits too (%d high)%s" % [_game._coach.size.y, hand])
		await _shot("drop-%s%s" % [shape, "-left" if lefty else ""])
		var before := _planned()
		var at: int = w.entrance
		await _drag([_tile(at), _tile(at + 2 * C.W), _tile(at + 5 * C.W)] as Array[Vector2])
		ok(_planned() > before or w.tiles[at + C.W] != World.new(5, "iron").tiles[at + C.W], "a drag on the rock plans a tunnel%s" % hand)
		await _press(_game._pause_button)
		ok(_game._overlay_kind == "menu", "and pause pauses%s" % hand)
		_game._hide_overlay()
	print("        the rock is %.1f points a tile" % (_game.board.tile_px / (root.size.x / _game._points().x)))
	_game.settings.lefty = false
	_game._apply_settings()


func _cards_on(shape: String) -> void:
	print("every card, ", shape)
	var today := Progress.today()
	for big: bool in [false, true]:
		_game.settings.big_text = big
		_game._apply_settings()
		var w: World = await _start("tide", 6)
		w.amber = 24
		var jobs: Array[Dictionary] = [
			{"id": "light_touch", "cur": "ore", "stake": 90, "back": 360},
			{"id": "haulers_home", "cur": "ore", "stake": 50, "back": 125},
			{"id": "hull_proud", "cur": "ore", "stake": 25, "back": 50}]
		var fails := []
		var cards := {
			"menu": func() -> void:
				_game.contracts.assign(jobs)
				_game._show_menu(),
			"contracts": func() -> void:
				_game._offers.assign(jobs)
				_game._show_contracts(),
			"pick": func() -> void:
				w.offer.assign(Content.upgrades.slice(0, 3).map(func(u: Variant) -> String: return u.id))
				_game._show_pick(),
			"over": func() -> void:
				if w.phase != "over":
					w._end("lifted")
				_game._news.assign(["hazard", "ice", "feat/mole", "feat/ghost"])
				_game._show_results(),
			"home": func() -> void: _game._show_home(),
			"drop": func() -> void: _game._show_drop(),
			"settings": func() -> void: _game._show_settings(),
			"credits": func() -> void: _game._show_credits(),
			"notice": func() -> void: _game._show_notice("Nunito, the lettering", ["Some words. ".repeat(200)]),
			"reset": func() -> void: _game._confirm_reset(),
			"help": func() -> void: _game._show_help(),
			"unlock": func() -> void:
				_game.meta.full = false
				_game._show_unlock(_game._show_home),
			"daily": func() -> void:
				_game.meta.full = true
				_game.center.signed_in = true
				_game.center.rank = {"day": today, "rank": 123456, "total": 1234567}
				_game.meta.daily = {"day": today, "banked": 188, "result": "lifted", "streak": 7, "best_streak": 30}
				_game._show_daily(),
			"daily, unflown": func() -> void:
				_game.meta.daily = {"day": "", "banked": 0, "result": "", "streak": 7, "best_streak": 30}
				_game._show_daily(),
			"center": func() -> void: _game._show_center(),
			"workshop": func() -> void: _game._show_workshop(_game._show_home),
			"mastery": func() -> void: _game._show_mastery(_game._show_home),
			"paints": func() -> void: _game._show_paints(_game._show_home),
		}
		for kind: String in cards:
			cards[kind].call()
			await _frames(8)
			var why := _home_fits() if kind == "home" else _card_fits(shape)
			if why != "":
				fails.append("%s: %s" % [kind, why])
			await _shot("card-%s-%s%s" % [shape, kind, "-big" if big else ""])
		ok(fails.is_empty(), "%d cards fit%s %s" % [cards.size(), " with larger text" if big else "", fails])
	_game.settings.big_text = false
	_game._apply_settings()


func _home_fits() -> String:
	for b: Button in _game._home_ui.find_children("*", "Button", true, false):
		if not _game.safe_area().grow(0.5).encloses(b.get_global_rect()):
			return "%s is off the screen at %s" % [b.text if b.text != "" else b.tooltip_text, b.get_global_rect()]
	if _game.size.y > _game.size.x and absf(_game._home_art.middle * _game.size.x - _game._home_ui.get_global_rect().get_center().x) > 1.0:
		return "the rig is not above the middle of the buttons"
	return ""


func _card_fits(shape: String) -> String:
	var card: Rect2 = _game._card_panel.get_global_rect()
	var safe: Rect2 = _game.safe_area()
	if not safe.grow(0.5).encloses(card):
		return "%s is outside %s" % [card, safe]
	if shape == "open, sideways" and card.position.x < _game.size.x / 2.0:
		return "it lies across the fold"
	for l: Label in _game._card.find_children("*", "Label", true, false):
		if l.is_visible_in_tree() and l.get_global_rect().end.x > card.end.x + 0.5:
			return "\"%s\" runs off it" % l.text
	var lists: Array = _game._card.find_children("*", "ScrollContainer", true, false)
	for s: ScrollContainer in lists:
		if s.size.y < 110.0 and s.get_child(0).size.y > s.size.y + 1.0:
			return "its list is only %d high" % s.size.y
	return ""


func _folding() -> void:
	print("folding and turning in the middle of a drop")
	await _to("shut, upright")
	var w: World = await _start("iron", 7)
	await _wait(0.3)
	ok(w.tick > 0 and _game._overlay_kind == "", "a drop is under way")
	var at: int = w.entrance
	_button(_tile(at), true)
	await _frames(1)
	_motion(_tile(at + 3 * C.W), _tile(at))
	await _frames(1)
	ok(not _game.board.stroke.is_empty(), "with a tunnel half drawn")
	await _to("open, sideways")
	ok(_game._overlay_kind == "menu" and _game.board.stroke.is_empty(), "opened, it waits at the pause menu and lets the line go")
	_button(_tile(at + 3 * C.W), false)
	var tick: int = w.tick
	await _wait(0.3)
	ok(w.tick == tick and _game.world == w, "the same drop, stopped")
	ok(_card_fits("open, sideways") == "", "with the menu on the buttons' page")
	await _press(_find(_game._card, "Resume"))
	await _wait(0.3)
	ok(w.tick > tick, "and Resume goes on")
	await _to("open, upright")
	ok(_game._overlay_kind == "" and _game._column.shape == PlayArea.RAIL, "only turned, it plays on")
	await _to("shut, upright")
	ok(_game._overlay_kind == "menu", "shut, it waits again")
	await _to("open, upright")
	ok(_game._overlay_kind == "menu" and _card_fits("open, upright") == "", "and still does, opened again")
	_game._hide_overlay()

	# While landing, leaving, and with a long card open.
	_game.settings.calm = false
	_game._apply_settings()
	_game.new_run(8, "iron")
	_game._hide_overlay()
	await _frames(4)
	ok(_game.board.landing >= 0.0, "a landing")
	await _to("shut, upright")
	ok(_game.board.landing < 0.0 and _game._overlay_kind == "menu", "is over at once, and waits")
	_game._hide_overlay()
	w = await _start("iron", 9)
	w.liftoff = 1
	await _wait(0.6)
	ok(_game.board.flight >= 0.0, "a flight")
	await _to("open, sideways")
	await _wait(0.2)
	await _click(_game.size / 2.0 if root.size.x == int(_game.size.x) else Vector2(root.size) / 2.0)
	for i in 100:
		if _game._overlay_kind == "over":
			break
		await _frames(3)
	ok(_game._overlay_kind == "over" and _card_fits("open, sideways") == "", "ends at its results on the new screen")
	_game.settings.calm = true
	_game._apply_settings()
	_game.board.reset()
	_game._show_help()
	await _frames(4)
	for shape: String in ["shut, sideways", "open, upright", "shut, upright", "open, sideways"]:
		await _to(shape)
		await _frames(4)
		ok(_card_fits(shape) == "", "help fits again once it is %s %s" % [shape, _card_fits(shape)])
	print("a drag that begins on a button")
	await _to("shut, sideways")
	_game._show_drop()
	await _frames(6)
	var heads := ["Hazard", "Rig"].map(func(t: String) -> float: return _find_label(_game._card, t).get_global_rect().position.y)
	ok(heads[0] < heads[1] and heads[1] < _find_label(_game._card, "Iron").get_global_rect().position.y, "hazard, rig and rocks stay in that order on a short screen")
	_game._show_mastery(_game._show_home)
	await _frames(6)
	var list: ScrollContainer = _game._card.find_children("*", "ScrollContainer", true, false)[0]
	list.scroll_vertical = 10000
	await _frames(2)
	var shop := _find(_game._card, "Paint shop")
	var was := list.scroll_vertical
	var from: Vector2 = shop.get_global_rect().get_center()
	_button(from, true)
	for i in 6:
		await _frames(1)
		_motion(from + Vector2(0, 8 * (i + 1)), from + Vector2(0, 8 * i))
	await _frames(1)
	ok(list.is_ancestor_of(shop) and list.scroll_vertical < was - 10, "a drag that begins on it scrolls the list (%d to %d)" % [was, list.scroll_vertical])
	_button(from + Vector2(0, 48), false)
	await _frames(2)
	ok(_game._overlay_kind == "mastery", "and presses nothing")
	await _wait(0.6)
	list.scroll_vertical = 10000
	await _frames(2)
	await _click(shop.get_global_rect().get_center())
	ok(_game._overlay_kind == "paints", "while a tap still does")
	_game._show_home()
	await _frames(3)

	_game._fake_fold = null
	root.size = Vector2i(390, 844)
	await _frames(6)
	ok(_game._column.shape == PlayArea.STACK and absf(_game.size.x - 390.0) < 1.0, "back on an ordinary phone, one column")
