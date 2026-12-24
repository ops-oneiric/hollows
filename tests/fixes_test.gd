extends "res://tests/ui_test.gd"
## Slips of the finger, interruptions and the clock: things that go wrong
## between the player and the game rather than in the rock.
##
##   godot --headless --path . --script res://tests/fixes_test.gd -- --fresh
##
## Exits with status 1 if any check fails.

const Sound = preload("res://game/sound.gd")
const Voice = preload("res://game/voice.gd")
const Music = preload("res://game/music.gd")


func _save_folder() -> String:
	return "user://fixes_test"


func _run() -> void:
	await _frames(4)
	_game.meta.runs = 3
	_game.meta.ore = 100000
	_game.meta.asteroids = ["iron", "ice"]
	_game.settings.calm = true
	_game._apply_settings()
	await _pick_card()
	await _buttons_sound()
	await _lift_and_flight()
	await _interrupted()
	await _giving_up()
	await _midnight()
	await _shop()
	await _the_rest()
	print("\n%d checks, %d failed" % [_checks, _failed])
	quit(1 if _failed > 0 else 0)


## A run under way, with nothing on top of it.
func _start(rock: String = "iron", number: int = 5) -> World:
	_game._saved_run = null
	_game.new_run(number, rock)
	_game._take_contracts()
	_game._hide_overlay()
	_game.board.land_now()
	await _frames(3)
	return _game.world


func _offer(w: World) -> void:
	w.pending_offers = 1
	w._open_offer()
	await _frames(3)


## What was played since the last look, as cue names.
func _heard() -> int:
	var n := 0
	for p in _game.sound._players:
		if p.playing and p.stream == Music.file(Sound._paths("beep")[0]):
			n += 1
		p.stop()
	return n


func _pick_card() -> void:
	var w: World = await _start()
	# A finger drawing down the shaft as the card comes up.
	var tiles: Array[int] = []
	for i in range(1, 7):
		tiles.append(w.entrance + i * C.W)
	_button(_tile(w.entrance), true)
	await _frames(1)
	var last := _tile(w.entrance)
	for t in tiles:
		_motion(_tile(t), last)
		last = _tile(t)
		await _frames(1)
	var drawn: int = _game.board.stroke.size()
	ok(drawn > 3, "a tunnel is being drawn (%d tiles)" % drawn)
	await _offer(w)
	ok(_game._overlay_kind == "pick" and _game.board.stroke.is_empty(), "the upgrade card takes the finger off the board")
	_button(last, false)
	await _frames()
	ok(w.plan.is_empty(), "nothing is planned behind the card")
	await _wait(0.4)
	w.amber = 5
	_game._show_pick()
	await _frames()
	await _press(_two())
	ok(_game._pick_two, "Take two is on")
	await _press(_find(_game._card, "Skip, take nothing"))
	ok(_game._overlay_kind == "" and not _game._pick_two, "Skip turns it off")
	ok(w.plan.size() >= 3, "and the tunnel being drawn is planned (%d tiles)" % w.plan.size())

	await _offer(w)
	await _wait(0.4)
	w.amber = 2
	_game._show_pick()
	await _frames()
	await _press(_two())
	await _press(_reroll())
	ok(w.amber == 1 and not _game._pick_two, "Take two goes off when a reroll leaves too little amber")
	await _wait(0.4)

	# Two taps on the same spot, faster than anyone reads a card.
	w.amber = 5
	w.offer = w._roll_offer()
	_game._pick_two = true
	_game._show_pick()
	await _frames()
	var cards: Array[Button] = []
	_pick_buttons(_game._card, cards)
	ok(cards.size() >= 2, "upgrades to tap (%d)" % cards.size())
	var owned: int = w.owned.size()
	var spot: Vector2 = cards[0].get_global_rect().get_center()
	await _click(spot)
	await _click(spot)
	ok(w.owned.size() == owned + 1 and _game._overlay_kind == "pick", "a double tap takes one upgrade, not two")
	await _wait(0.4)
	cards.clear()
	_pick_buttons(_game._card, cards)
	await _click(cards[0].get_global_rect().get_center())
	ok(w.owned.size() == owned + 2 and _game._overlay_kind == "", "a moment later the second can be taken")


func _two() -> Button:
	return _options()[1]


func _reroll() -> Button:
	return _options()[0]


## Reroll and Take two, side by side.
func _options() -> Array:
	for row in _game._card.get_children():
		if row is HBoxContainer and row.get_child_count() == 2 and row.get_child(0) is Button and row.get_child(1) is Button:
			return row.get_children()
	return []


func _pick_buttons(node: Node, out: Array[Button]) -> void:
	for child in node.get_children():
		if child is Button and child.get_global_rect().size.y > 50.0 and child.get_global_rect().size.x > 250.0:
			out.append(child)
		_pick_buttons(child, out)


func _buttons_sound() -> void:
	var w: World = await _start("iron", 6)
	for id: String in ["recall", "speed", "plan"]:
		_heard()
		await _press(_game._actions[id].button)
		ok(_heard() == 1, "%s makes a sound" % id)
	_game.paused = false
	_heard()
	await _press(_game._device_buttons.sentry)
	ok(_heard() == 1, "a device button makes a sound")
	await _offer(w)
	await _wait(0.4)
	w.amber = 9
	_game._show_pick()
	await _frames()
	_heard()
	await _press(_two())
	ok(_heard() == 1, "Take two makes a sound")
	await _press(_reroll())
	ok(_heard() == 1, "Reroll makes a sound")
	await _wait(0.4)
	await _press(_find(_game._card, "Skip, take nothing"))
	ok(_heard() == 1, "Skip makes a sound")
	await _press(_game._pause_button)
	ok(_heard() == 1 and _game._overlay_kind == "menu", "the pause button makes a sound")
	await _press(_find(_game._card, "Quit to home"))
	ok(_heard() == 1 and _game.screen == "home", "Quit to home makes a sound")


func _lift_and_flight() -> void:
	var w: World = await _start("iron", 7)
	var lift: Control = _game._actions.lift.button
	var at := lift.get_global_rect().get_center()
	_button(at, true)
	await _wait(0.2)
	_motion(at - Vector2(0, 300), at)
	await _wait(0.9)
	_button(at - Vector2(0, 300), false)
	await _frames()
	ok(w.liftoff < 0, "a finger that slides off Lift off calls it off")
	_button(at, true)
	await _wait(0.9)
	_button(at, false)
	await _frames()
	ok(w.liftoff >= 0, "held, it lifts off")

	# The rig leaves with a finger still drawing.
	_game.settings.calm = false
	_game._apply_settings()
	w = await _start("iron", 8)
	_button(_tile(w.entrance), true)
	await _frames(1)
	_motion(_tile(w.entrance + 3 * C.W), _tile(w.entrance))
	await _frames(1)
	ok(not _game.board.stroke.is_empty(), "a stroke is on the board")
	w.liftoff = 1
	await _frames(6)
	ok(_game.screen == "over" and _game.board.stroke.is_empty(), "it is gone as the rig takes off")
	_button(_tile(w.entrance + 3 * C.W), false)
	await _frames()
	ok(_game._results_due, "the flight is on")
	await _click(_game._tray.get_global_rect().get_center())
	await _frames(4)
	ok(_game._overlay_kind == "over", "a tap on the tray skips it")
	_rock_is_gone("after a tap")
	await _wait(0.3)
	await _press(_find(_game._card, "Home") if _find(_game._card, "Home") != null else _game._pause_button)
	_game._show_home()
	await _frames(3)
	ok(_game.board.cam == 0.0 and absf(_game._sky.scroll) < 0.01, "the home screen's sky is back in place")

	w = await _start("iron", 9)
	w.liftoff = 1
	await _frames(6)
	await _click(_game._strip_box.get_global_rect().get_center())
	await _frames(4)
	ok(_game._overlay_kind == "over", "and so does one on the status strip")
	_game.settings.calm = true
	_game._apply_settings()
	w = await _start("iron", 10)
	w.liftoff = 1
	await _wait(0.4)
	_rock_is_gone("with Less motion")
	await _frames(2)
	ok(_game._overlay_kind == "over" and _game._count_label.modulate.a < 0.01, "and no banner lies over them")
	_game.board.fx.ring(5.0, 5.0, 1.0, 2.0, Color.WHITE, 60.0)
	w = await _start("iron", 11)
	ok(_game.board.fx.rings.is_empty(), "effects do not carry over to the next rock")


func _rock_is_gone(when: String) -> void:
	var y: float = _game.board._terrain_view.position.y
	ok(_game.board.cam > 10.0 and absf(y - _game.board.cam * _game.board.tile_px) < 2.0,
		"the rock is drawn far below the results, %s (%.0f px)" % [when, y])


func _interrupted() -> void:
	_game.settings.calm = false
	_game._apply_settings()
	_game._saved_run = null
	_game.new_run(12, "iron")
	_game._take_contracts()
	_game._hide_overlay()
	await _frames(6)
	ok(_game.board.landing >= 0.0, "the rig is coming down")
	_game._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	ok(_game.board.landing < 0.0 and _game._overlay_kind == "menu", "leaving the app puts it down before the menu shows")
	var going := 0
	for p in _game.sound._players:
		if p.playing and p.stream == Music.file(Sound._paths("descend")[0]):
			going += 1
	ok(going == 0, "and its engines are quiet")
	_game._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	_game.settings.calm = true
	_game._apply_settings()
	_game._hide_overlay()

	# A long cue is not cut off by a run of short ones.
	for p in _game.sound._players:
		p.stop()
	_game.sound.cue("engine")
	await _frames(2)
	for i in 40:
		_game.sound.cue("tick")
	var roaring := 0
	for p in _game.sound._players:
		if p.playing and p.stream == Music.file(Sound._paths("engine")[0]):
			roaring += 1
	ok(roaring == 1, "forty ticks do not cut off the engine")

	# Three quick changes of place: each ambience fades.
	var music = _game.music
	music._start_bed("iron")
	music._bed_level[music._bed] = 1.0
	var first: int = music._bed
	music._beds[first].play()
	music._start_bed("ice")
	music._bed_level[music._bed] = 0.5
	var second: int = music._bed
	music._beds[second].play()
	music._start_bed("lava")
	ok(music._bed != first and music._bed != second and music._beds[first].stream != null and music._beds[second].stream != null,
		"two quick changes of place leave both old ambiences to fade")
	music._start_bed("iron")
	ok(music._bed == first and music._bed_level[first] > 0.9, "and going back picks up the one still fading")
	_game._show_menu()
	await _wait(0.5)
	ok(not music._filters.is_empty(), "music is filtered behind a card")
	for f in music._filters:
		f.cutoff_hz = 60.0
	music._rate = 1.0
	await _wait(0.2)
	ok(music._rate == AudioServer.get_mix_rate() and music._filters[0].cutoff_hz > 100.0, "and the filters follow the output's rate")
	_game._hide_overlay()


func _giving_up() -> void:
	await _start("iron", 13)
	for i in 40:
		_game.world.tick_once()
	_game._quit_to_home()
	await _frames(3)
	_game._show_help()
	await _frames(3)
	await _press(_find(_game._card, "Play the guided drop"))
	ok(_game._overlay_kind == "give_up" and _game._saved_run != null, "the guided drop asks before giving up a run")
	await _press(_find(_game._card, "Keep my run"))
	ok(_game.screen == "home" and _find(_game._home, "Resume run") != null, "which can be kept")
	_game._show_help()
	await _frames(3)
	await _press(_find(_game._card, "Play the guided drop"))
	await _press(_find(_game._card, "Give it up"))
	ok(_game.screen == "play" and _game.world.gentle and _game._saved_run == null, "or given up")
	_game.board.land_now()
	await _frames(2)

	# A player who has not lifted off yet goes straight to the guided rock.
	var kept: Dictionary = _game.meta
	_game.meta = Progress.fresh()
	_game.meta.runs = 1
	_game._quit_to_home()
	await _frames(3)
	ok(_game._only_guided(), "still learning")
	await _press(_find(_game._home, "New drop"))
	ok(_game._overlay_kind == "give_up", "New drop asks too")
	await _press(_find(_game._card, "Keep my run"))
	_game._saved_run = null
	_game._show_home()
	await _frames(3)
	await _press(_find(_game._home, "Start run"))
	ok(_game.screen == "play", "with no run to lose there is nothing to ask")
	_game.meta = kept
	_game._saved_run = null


func _midnight() -> void:
	Progress.own_full_game(_game.meta)
	_game._quit_to_home()
	_game._saved_run = null
	_game._show_home()
	await _frames(3)
	var before := Progress.today()
	Progress.daily_begin(_game.meta, before)
	_game._show_home()
	await _frames(3)
	ok(_find(_game._home, "Daily rock  ·  done") != null, "today's daily is done")
	Progress.clock_shift += 86400
	_game._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	await _frames(4)
	ok(_find(_game._home, "Daily rock") != null and _find(_game._home, "Daily rock  ·  done") == null, "the home screen notices a new day")
	_game._show_daily()
	await _frames(3)
	var shown: String = _game._day_shown
	Progress.clock_shift += 86400
	_game._day_check_at = INF
	_game._start_daily()
	ok(_game.screen == "home" and _game._overlay_kind == "daily" and _game._day_shown != shown,
		"a card left open past midnight shows the new rock instead of dropping on it")
	Progress.clock_shift += 86400
	_game._day_check_at = 0.0
	await _frames(4)
	ok(_game._day_shown == Progress.today() and _game._overlay_kind == "daily", "and turns over by itself")
	await _wait(0.4)
	_game._start_daily()
	await _frames(2)
	ok(_game.screen == "play" and _game._daily == Progress.today(), "the rock flown is the one shown")
	Progress.clock_shift = 0
	_game._quit_to_home()
	_game._saved_run = null


func _shop() -> void:
	_game._show_home()
	_game._show_workshop(_game._show_home)
	await _frames(3)
	var part := ""
	for item: Dictionary in Progress.data().workshop:
		if item.tiers.size() > 1 and _find_meta(_game._card, "buy", "workshop/" + String(item.id)) != null:
			part = String(item.id)
			break
	ok(part != "", "a workshop part with more than one tier is for sale")
	if part == "":
		return
	var had := int(_game.meta.workshop.get(part, 0))
	var b := _find_meta(_game._card, "buy", "workshop/" + part)
	_game._shop_scroll.ensure_control_visible(b)
	await _frames(3)
	var at := b.get_global_rect().get_center()
	await _click(at)
	await _click(at)
	ok(int(_game.meta.workshop.get(part, 0)) == had + 1, "a double tap buys one tier, not two")
	await _wait(0.4)
	await _press(_find_meta(_game._card, "buy", "workshop/" + part))
	ok(int(_game.meta.workshop.get(part, 0)) == had + 2, "a moment later the next can be bought")


func _the_rest() -> void:
	# Amber won earlier travels with the run, and so do the lines said.
	_game.meta.amber_next = 4
	var w: World = await _start("iron", 14)
	_game.voice._say("connect")
	for i in 40:
		w.tick_once()
	var saved: Dictionary = JSON.parse_string(JSON.stringify(_game.current_run()))
	ok(int(saved.brought) == 4 and saved.said.has("connect"), "both are saved with it")
	_game._amber_brought = 0
	_game._resume(saved)
	await _frames(2)
	ok(_game._amber_brought == 4 and _game.voice._said.has("connect") and _game.voice.line == "",
		"and come back with it, without the welcome")
	_game.paused = false

	# Hazard 3 needs the full game: a free player is not told it is open.
	_game.meta = Progress.fresh()
	_game.meta.runs = 5
	_game.meta.hazard = 3
	_game._news.assign(["hazard"])
	_game._show_results()
	await _frames(3)
	ok(_find_label_with(_game._card, "Hazard 3 is next, in the full game") != null, "the results say hazard 3 needs the full game")
	Progress.own_full_game(_game.meta)
	_game._show_results()
	await _frames(3)
	ok(_find_label_with(_game._card, "Hazard 3 is open") != null, "or that it is open, once it is")


func _find_label_with(node: Node, text: String) -> Label:
	for child in node.get_children():
		if child is Label and child.text.contains(text):
			return child
		var found := _find_label_with(child, text)
		if found != null:
			return found
	return null
