extends "res://tests/ui_test.gd"
## The guided drop from the first tap to the first lift-off, and text that must
## fit: the pills over the board, and a full results card.
##
##   godot --headless --path . --script res://tests/guide_test.gd -- --fresh [--shots <folder>]
##
## Exits with status 1 if any check fails.

const Voice = preload("res://game/voice.gd")
const Contracts = preload("res://sim/contracts.gd")

## Screens to lay out, in points: the smallest and largest phones, and an iPad.
const SIZES: Array[Vector2i] = [Vector2i(320, 568), Vector2i(375, 667), Vector2i(390, 844), Vector2i(440, 956), Vector2i(820, 1180)]

var _shots := ""


func _save_folder() -> String:
	return "user://guide_test"


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.has("--shots"):
		_shots = args[args.find("--shots") + 1]
		DirAccess.make_dir_recursive_absolute(_shots)
	await _frames(4)
	await _guided_drop()
	await _until_a_lift_off()
	await _pills()
	await _picks_and_jobs()
	await _results()
	await _center()
	await _credits()
	print("\n%d checks, %d failed" % [_checks, _failed])
	quit(1 if _failed > 0 else 0)


func _shot(name: String) -> void:
	if _shots != "":
		await _frames(3)
		root.get_texture().get_image().save_png("%s/%s.png" % [_shots, name])


func _resize(size: Vector2i) -> void:
	root.size = size
	await _frames(4)


## Ends the run in progress as if it had gone this way, and waits for its card.
func _end(result: String) -> void:
	var w = _game.world
	w._end(result)
	for i in 200:
		await _wait(0.05)
		if _game._overlay_kind == "over":
			break
		if _game.board.flight >= 0.0:
			await _click(root.size / 2.0)


## Has the rig down at once, so what follows can press the run's buttons.
func _land() -> void:
	_game.board.land_now()
	await _frames(3)


func _guided_drop() -> void:
	print("the guided drop")
	await _press(_find(_game._home, "Start run"))
	await _land()
	var w = _game.world
	var e: int = w.entrance
	ok(_game.voice.step == 0, "a new player's first drop is guided")
	var plan: Array[int] = []
	for i in range(1, 30):
		plan.append(e + i * C.W)
	w.apply({"k": "plan", "tiles": plan})
	_advance(3000, func() -> bool: return w.hold_value() > 0 or w.stat_dug > 25)
	w.hold_centi = maxi(100, w.hold_centi)
	await _frames(6)
	ok(_game.voice.prompt.contains("Sentry") and w.threshold_idx == 0, "it asks for a sentry before the first tremor mark")
	await _shot("sentry")
	await _click(_tile(e + 3 * C.W))
	await _press(_game._device_buttons.sentry)
	await _frames(4)
	ok(w.devices.size() == 1 and _game.voice.prompt.contains("tremor meter"), "then says what the marks do")
	w.tremor = w.thresholds()[0] * 100
	# By the clock, not by frames: a headless run draws hundreds between ticks.
	for i in 40:
		await _wait(0.05)
		if _game.paused:
			break
	await _frames(3)
	ok(w.waves_woken == 1 and _game.paused and not w.breaches.is_empty(), "the first wake stops the clock, once its route shows")
	ok(_game.voice.prompt == Voice.STEPS[Voice.WAKE], "and asks for a sentry on the route")
	await _shot("wake")
	var tick: int = w.tick
	await _wait(0.3)
	ok(w.tick == tick, "nothing moves while the player builds")
	await _click(_tile(e + 6 * C.W))
	await _press(_game._device_buttons.sentry)
	await _frames(3)
	ok(w.devices.size() == 2 and _game.voice.prompt == Voice.RESUME, "with it down, it points at Resume")
	await _shot("built")
	await _press(_game._actions.plan.button)
	await _wait(0.3)
	ok(not _game.paused and w.tick > tick and _game.voice.prompt == "", "which starts the clock again")
	w.hull = w.hull_max * 4 / 10
	await _frames(3)
	ok(_game.voice.prompt.contains("LIFT OFF"), "a hull below half brings the lift-off prompt, wave or no wave")
	w.hull = w.hull_max


func _until_a_lift_off() -> void:
	print("until a lift-off")
	await _end("ejected")
	ok(int(_game.meta.runs) == 1 and Progress.learning(_game.meta), "an ejection does not end the lessons")
	await _press(_find(_game._card, "Drop again"))
	ok(_game.screen == "play" and _game._overlay_kind == "" and _game.voice.step == 0,
		"the next drop is guided again, with no one-rock list to choose from")
	var saved: Variant = JSON.parse_string(JSON.stringify(_game.current_run()))
	_game._resume(saved)
	ok(_game.world.gentle and _game.voice.step >= 0, "and so is one resumed from a save")
	_game.paused = false
	# Something to choose from: the list comes back, the lessons stay on Iron.
	Progress.own_full_game(_game.meta)
	_game._show_drop()
	ok(_game._overlay_kind == "drop", "with a second rock open the player picks")
	_game.new_run(5, "hollow")
	ok(_game.voice.step < 0, "and other rocks are not guided")
	Progress.disown_full_game(_game.meta)
	_game._show_drop()
	await _end("lifted")
	ok(not Progress.learning(_game.meta) and _game.meta.asteroids.has("ice"), "lifting off ends them and opens Ice")
	await _press(_find(_game._card, "Other rocks"))
	ok(_game._overlay_kind == "drop", "so the next drop offers a choice")
	_game.new_run(5, "iron")
	ok(_game.voice.step < 0, "without prompts")
	_game._hide_overlay()


func _pills() -> void:
	print("text over the board")
	var lines: Array[String] = ["Scanner recharging", "Normal speed during a wave", "The drill will fill it with rubble",
		"Hold a device to take it back, power and all"]
	for c: Dictionary in Contracts.all():
		lines.append("Contract done: %s" % Contracts.goal(c))
	var prompts: Array[String] = Voice.STEPS.duplicate()
	prompts.append(Voice.RESUME)
	for big: bool in [false, true]:
		_game.settings.big_text = big
		_game._apply_settings()
		for size in SIZES:
			await _resize(size)
			var bad: Array[String] = []
			for text in lines:
				_game._toast_say(text)
				await process_frame
				if not _centered_in_stage(_game._toast):
					bad.append(text)
			ok(bad.is_empty(), "every tip sits centered inside %dx%d%s %s" % [size.x, size.y, " with larger text" if big else "", bad])
			if size.x == 390:
				_game._toast_say(lines[lines.size() - 1], 5.0)
				await _wait(0.4)
				await _shot("toast-big" if big else "toast")
			bad.clear()
			for text in prompts:
				_game.voice.step = 0
				_game._fit_pill(_game._coach, _game._coach_label, text)
				await process_frame
				var need: Vector2 = _game._coach.size
				if need.x > _game._stage.size.x - 16.0 or _game._coach_label.get_minimum_size().y > _game._coach_label.size.y + 0.5:
					bad.append(text)
			ok(bad.is_empty(), "and so does every prompt %s" % [bad])
	_game.settings.big_text = false
	_game._apply_settings()
	await _resize(Vector2i(390, 844))


func _centered_in_stage(pill: Control) -> bool:
	var at := pill.get_global_rect()
	var stage: Rect2 = _game._stage.get_global_rect()
	return at.position.x >= stage.position.x + 8.0 and at.end.x <= stage.end.x - 8.0 \
		and absf(at.get_center().x - stage.get_center().x) <= 1.5


## The upgrade card and the contract line in the status strip, at every size.
func _picks_and_jobs() -> void:
	print("upgrade rows and the contract line")
	_game.new_run(5, "iron")
	_game._hide_overlay()
	_game.paused = true
	var w = _game.world
	var long: Array = Content.upgrades.duplicate()
	long.sort_custom(func(a, b) -> bool: return a.text.length() > b.text.length())
	var words: Array = Contracts.all().duplicate()
	# The longest together first: the worst three a run could hold.
	words.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return Contracts.short(x).length() + str(int(x.get("m", x.get("n", 0)))).length() * 2 > Contracts.short(y).length() + str(int(y.get("m", y.get("n", 0)))).length() * 2)
	for big: bool in [false, true]:
		_game.settings.big_text = big
		_game._apply_settings()
		for size in SIZES:
			await _resize(size)
			w.phase = "pick"
			w.offer.assign([long[0].id, long[1].id, long[2].id])
			_game._show_pick()
			await _frames(5)
			var clipped := false
			for b in _game._card.find_children("*", "Button", true, false):
				if b.has_meta("upgrade"):
					for l in b.get_parent().find_children("*", "Label", true, false):
						clipped = clipped or l.get_global_rect().end.y > b.get_global_rect().end.y - 5.0 or l.get_line_count() > l.get_visible_line_count()
			var skip := _find(_game._card, "Skip, take nothing")
			ok(not clipped and skip.get_global_rect().end.y <= _game.safe_area().end.y,
				"the longest upgrades show whole on %dx%d%s" % [size.x, size.y, " with larger text" if big else ""])
			await _shot("pick-%d%s" % [size.x, "-big" if big else ""])
			w.phase = "play"
			w.offer.clear()
			_game._hide_overlay()
	_game.settings.big_text = false
	_game._apply_settings()
	await _resize(Vector2i(390, 844))
	# Every contract's words, three abreast, in every state.
	var wide: Array[String] = []
	for i in range(0, words.size(), 3):
		_game.contracts.clear()
		for c: Dictionary in words.slice(i, i + 3):
			_game.contracts.append({"id": c.id, "cur": "ore", "stake": 25, "back": 50})
		for worded: bool in [false, true]:
			_game._show_jobs()
			# At its longest: the count full, or a word before it.
			for j in _game.contracts.size():
				var c := Contracts.find(_game.contracts[j].id)
				var st := Contracts.status(w, c)
				_game._job_labels[j].text = ("Ready: %s" % Contracts.short(c)) if worded \
					else ("%d/%d %s" % [st.need, st.need, Contracts.short(c)]) if st.counted else Contracts.short(c)
			await _frames(3)
			if _game._job_row.get_global_rect().end.x > _game._pause_button.get_parent().get_global_rect().end.x + 0.5 or _game._column.size.x > 390.5:
				for l in _game._job_labels:
					wide.append(l.text)
		if i == 0:
			await _shot("jobs")
	ok(wide.is_empty(), "three contracts fit the status strip %s" % [wide])
	_game.contracts.clear()
	_game._contracts_met.clear()
	w.free_charges = 2
	_game.paused = false
	await _frames(3)
	var crate: Label = _game._device_costs["charge"][1]
	var at := crate.get_global_rect()
	var face: Rect2 = _game._device_buttons["charge"].get_global_rect()
	ok(at.position.x >= face.position.x and at.end.x <= face.end.x, "free charges stay inside their button")
	await _shot("crate")


func _results() -> void:
	print("a full results card")
	# Three contracts, every news line: the tallest it gets.
	_game.contracts.clear()
	for id: String in ["light_touch", "haulers_home", "big_dig"]:
		var offer: Dictionary = {"id": id, "cur": "ore", "stake": 50, "back": 125}
		_game.contracts.append(offer)
	await _end("lifted")
	_game._news.assign(["hazard", "ice", "feat/mole", "feat/ghost"])
	for big: bool in [false, true]:
		_game.settings.big_text = big
		_game._apply_settings()
		for size in SIZES:
			await _resize(size)
			_game._show_results()
			await _frames(4)
			ok(_game.world.core_cleared() or _find_label_in(_game._card, "nests cleared. Hazard") != null, "it says what opened the hazard level")
			var again := _find(_game._card, "Other rocks")
			var home := _find(_game._card, "Home")
			var bottom: float = _game.safe_area().end.y
			ok(again.get_global_rect().end.y <= bottom and home.get_global_rect().end.y <= bottom
				and _game._card_panel.get_global_rect().position.y >= -0.5 and _find_label(_game._card, "Lifted off").get_global_rect().position.y >= 0.0,
				"the title and both button rows stay on %dx%d%s" % [size.x, size.y, " with larger text" if big else ""])
			await _shot("results-%d%s" % [size.x, "-big" if big else ""])
	await _resize(Vector2i(390, 844))
	_game._show_results()
	await _frames(4)
	await _press(_find(_game._card, "Home"))
	ok(_game.screen == "home", "and the buttons under the list still work")


func _center() -> void:
	print("the Game Center card, the home screen and the daily's rank")
	var apple := FakeApple.new()
	var today := Progress.today()
	_game.center.apple = apple
	_game.meta.full = true
	for big: bool in [false, true]:
		_game.settings.big_text = big
		_game._apply_settings()
		for size in SIZES:
			await _resize(size)
			var safe: Rect2 = _game.safe_area()
			var where := "%dx%d%s" % [size.x, size.y, " with larger text" if big else ""]
			_game.center.signed_in = false
			_game.center.note = "Not signed in. Game Center can be turned on in the Settings app."
			_game._show_home()
			await _frames(4)
			var cup := _find_meta(_game._home, "icon", "cup").get_global_rect()
			var help := _find_meta(_game._home, "icon", "help").get_global_rect()
			ok(cup.position.x >= safe.position.x and not cup.intersects(help) and help.end.x <= safe.end.x + 0.5, "the trophy sits beside the ? on %s" % where)
			await _shot("home-%d%s" % [size.x, "-big" if big else ""])
			_game._show_center()
			await _frames(4)
			var card: Rect2 = _game._card_panel.get_global_rect()
			ok(card.position.y >= -0.5 and card.position.x >= -0.5 and card.end.x <= safe.end.x + 0.5
				and _find(_game._card, "Back").get_global_rect().end.y <= safe.end.y, "the Game Center card fits %s" % where)
			await _shot("center-%d%s" % [size.x, "-big" if big else ""])
			# The daily, flown and ranked, at its widest.
			_game.center.signed_in = true
			_game.center.rank = {"day": today, "rank": 123456, "total": 1234567}
			_game.meta.daily = {"day": today, "banked": 188, "result": "lifted", "streak": 7, "best_streak": 30}
			_game._show_daily()
			await _frames(4)
			card = _game._card_panel.get_global_rect()
			var line := _find_label(_game._card, "Rank 123456 of 1234567 today")
			ok(line != null and line.get_global_rect().end.x <= card.end.x and card.end.x <= safe.end.x + 0.5 and card.position.y >= -0.5
				and _find(_game._card, "Back").get_global_rect().end.y <= safe.end.y, "the daily card with its rank fits %s" % where)
			await _shot("daily-%d%s" % [size.x, "-big" if big else ""])
	_game.settings.big_text = false
	_game._apply_settings()


## The credits and their notices, on every screen.
func _credits() -> void:
	print("credits and licenses")
	_game._show_home()
	await _frames(3)
	_game._show_settings()
	await _frames(4)
	var about := _find(_game._card, "Credits and licenses")
	ok(about != null, "Settings has the credits")
	await _press(about)
	ok(_game._overlay_kind == "credits", "which open")
	for big: bool in [false, true]:
		_game.settings.big_text = big
		_game._apply_settings()
		for size in SIZES:
			await _resize(size)
			var where := "%dx%d%s" % [size.x, size.y, " with larger text" if big else ""]
			_game._show_credits()
			await _frames(5)
			_fits("the credits fit %s" % where)
			await _shot("credits-%d%s" % [size.x, "-big" if big else ""])
			await _press(_find_meta(_game._card, "notice", "Parts inside Godot"))
			await _frames(5)
			ok(_game._overlay_kind == "notice", "a notice opens")
			_fits("and fits %s" % where)
			await _frames(30)
			ok(_find_label_holding("Zstandard") and _find_label_holding("Unlicense\n"), "down to its last piece")
			await _shot("notice-%d%s" % [size.x, "-big" if big else ""])
	_game.settings.big_text = false
	_game._apply_settings()
	await _press(_find(_game._card, "Back"))
	ok(_game._overlay_kind == "credits", "Back goes to the credits")
	for title: String in ["Godot Engine", "GodotApplePlugins", "SwiftGodot", "Nunito, the lettering"]:
		await _press(_find_meta(_game._card, "notice", title))
		ok(_game._overlay_kind == "notice" and _find_label(_game._card, "Copyright" if title != "Godot Engine" else "Godot Engine") != null, "%s has its notice" % title)
		await _shot("notice-" + title.get_slice(",", 0).replace(" ", ""))
		await _press(_find(_game._card, "Back"))
	await _press(_find(_game._card, "Back"))
	ok(_game._overlay_kind == "settings", "and then to settings")


func _fits(what: String) -> void:
	var card: Rect2 = _game._card_panel.get_global_rect()
	var safe: Rect2 = _game.safe_area()
	var wide := 0.0
	for l in _game._card.find_children("*", "Label", true, false):
		wide = maxf(wide, l.get_global_rect().end.x)
	ok(card.position.y >= -0.5 and card.position.x >= -0.5 and card.end.x <= safe.end.x + 0.5 and wide <= card.end.x
		and _find(_game._card, "Back").get_global_rect().end.y <= safe.end.y, what)


func _find_label_holding(text: String) -> bool:
	return _game._card.find_children("*", "Label", true, false).any(func(l: Label) -> bool: return l.text.contains(text))
