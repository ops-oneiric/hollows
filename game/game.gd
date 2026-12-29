extends Control
## The client: owns the screen, turns touches into simulation commands, and
## runs the fixed-rate simulation separately from drawing.
##
## The whole interface is built here in code: a status strip, the board, a
## device tray, the home screen, and one overlay card (settings, help, upgrade
## pick, results and the rest).

const C = preload("res://sim/consts.gd")
const Content = preload("res://sim/content.gd")
const World = preload("res://sim/world.gd")
const Board = preload("res://game/board.gd")
const Sound = preload("res://game/sound.gd")
const Voice = preload("res://game/voice.gd")
const Widgets = preload("res://game/widgets.gd")
const Haptics = preload("res://game/haptics.gd")
const Music = preload("res://game/music.gd")
const RunLog = preload("res://game/runlog.gd")
const Storage = preload("res://game/storage.gd")
const Progress = preload("res://game/progress.gd")
const Paint = preload("res://game/paint.gd")
const Contracts = preload("res://sim/contracts.gd")
const HomeArt = preload("res://game/home_art.gd")
const Store = preload("res://game/store.gd")
const Center = preload("res://game/center.gd")
const Credits = preload("res://game/credits.gd")

const INK := Color("#170d12")
const PANEL := Color("#1d1a36")
const PANEL_2 := Color("#2a2550")
const TEXT := Color("#f4efff")
const DIM := Color("#c3bce0")
const ORANGE := Color("#ff9a3c")
const YELLOW := Color("#ffd23f")
const CYAN := Color("#5ff0c0")
const RED := Color("#ff5a4d")
const FAMILY_COLORS := {
	"drill": ORANGE, "haul": YELLOW, "defense": RED, "rig": Color("#9fb4ff"), "relic": Color("#d59cff"),
}

const MAX_WIDTH := 640.0
const PlayArea = preload("res://game/play_area.gd")
const LIFT_HOLD := 0.65
## Seconds a card just redrawn ignores presses that would buy or pick.
const SETTLE := 0.3
const LONG_PRESS := 0.45
## A device comes off only after a deliberate hold: a ring fills round it
## from HOLD_SHOW on, and it goes at REMOVE_HOLD.
const HOLD_SHOW := 0.15
const REMOVE_HOLD := 0.8

var world: World
var board: Board
var sound: Sound
var voice := Voice.new()
var store := Store.new()
var center := Center.new()
## The store's last word to the player, shown on the unlock card.
var _store_note := ""
var _store_note_ok := true
var haptics := Haptics.new()
var music: Music
## The landing's engines have been heard; the last touch cut a landing short.
var _descending := false
var _cut_landing := false
var meta := Progress.fresh()
var settings := {
	"sound": true, "music": true, "haptics": true, "loupe": true, "slow": false, "lefty": false,
	"sticky": false, "calm": false, "contrast": false, "big_text": false,
}
## One-time tips already shown, by key, so each appears once per save.
var hints := {}
## Set from Help: the next drop is the guided one again.
var _guide_again := false
## The date of the daily rock this run is, or "" for an ordinary drop.
var _daily := ""

## "home", "play" or "over".
var screen := "home"
var speed := 1
var paused := false

var _now := 0.0
## When the screen was last touched, in `_now` seconds.
var _touched := -100.0
## Frames a second: the full rate while a run is live, the rig is flying or
## the screen is being touched, and half that once a menu, card or pause has
## sat untouched for a moment. Nothing on those screens needs more, and the
## phone runs cooler. Without a cap, a ProMotion screen may draw 120.
const FPS_LIVE := 60
const FPS_IDLE := 30
const IDLE_AFTER := 2.0
var _acc := 0.0
var _overlay_kind := ""
## What the last run opened up, for the results card.
var _news: Array[String] = []
## The contracts the player took for the current run, each an offer
## {id, cur, stake, back}; those already met, by id (kept even if a later loss
## would undo them); and what the last finished run's contracts paid.
var contracts: Array[Dictionary] = []
var _contracts_met := {}
## The contracts on the card at the start of a run, and the ids ticked.
var _offers: Array[Dictionary] = []
var _taking := {}
var _paid: Array[Dictionary] = []
## Amber from earlier contracts loaded into the current run, for its card.
var _amber_brought := 0
var _contract_check_at := 0.0
var _pick_two := false
## A tunnel being drawn when a wave ended, to plan once the pick is made.
var _held_stroke: Array = []
## Until when a card just redrawn ignores presses, so that the second half of
## a double tap does not land on something new.
var _settle_until := 0.0
## The day the home screen or the daily card on show was drawn for, when to
## look at the date again, and the line counting down to the next rock.
var _day_shown := ""
var _day_check_at := 0.0
var _day_left: Label = null
var _save_at := 0.0
var _lift_hold := -1.0
var _toast_until := -1.0
var _hit_flash := 0.0
var _saved_run: Variant = null
## Set when the save file was changed outside the game and was not loaded.
var _save_rejected := false
## Set when the run left on the home screen was from an older version.
var _run_voided := false
## With "-- --fresh" on the command line the save file is neither read nor
## written (used by the screenshot tool).
var _fresh := OS.get_cmdline_user_args().has("--fresh")
## `-- --safe-area 59,0,34,0` fakes a notch on a desktop: top, right, bottom, left.
var _fake_insets: Variant = null
## The finger or mouse button that is down on the board, or null.
var _ptr: Variant = null

var _column: PlayArea
## The strip's and tray's pieces, put together anew for each screen shape.
var _strip_rows: VBoxContainer
var _hull_group: Control
var _tremor_word: Label
var _actions_box: VBoxContainer
## Holds the rig's words and the prompts on a screen with room beside the board.
var _notes: Control
var _center: CenterContainer
var _pause_button: Button
var _strip_style: StyleBoxFlat
var _hull_bar: Widgets.Bar
var _tremor_bar: Widgets.Bar
var _ore_label: Label
var _amber_label: Label
var _power_label: Label
var _time_label: Label
var _says: Label
var _coach: PanelContainer
var _coach_label: Label
## What the HUD last showed behind a card: the world, the card and the size.
var _hud_for: Array = []
## Board width the prompt was last wrapped for.
var _coach_for := 0.0
## The saved run being played forward on a worker thread, the thread's task,
## and the world it makes.
var _ahead_run: Variant = null
var _ahead_task := -1
var _ahead_out: Array = []
var _toast: PanelContainer
var _toast_label: Label
var _pause_tag: PanelContainer
var _device_row: GridContainer
## Each device button's power icon and price label.
var _device_costs := {}
var _device_buttons := {}
var _remove_button: Button
var _remove_words: Label
var _remove_power: Label
var _actions := {}
var _overlay: Control
var _card: VBoxContainer
var _home: Control
var _home_ui: VBoxContainer
var _card_panel: PanelContainer
## Where the settings list was scrolled before a redraw.
var _settings_keep := 0
var _card_style: StyleBoxFlat
var _shade: ColorRect
var _sky: Widgets.Starfield
var _stage: Control
var _strip_box: Control
## Contracts taken for this run, under the meters: one short label each.
var _job_row: BoxContainer
var _job_labels: Array[Label] = []
var _tray: Control
var _tray_style: StyleBoxEmpty
var _count_label: Label
var _count_shown := -1
var _count_at := -10.0
var _results_due := false
var _hud_live := true
## The results count up once; coming back from the workshop shows them still.
var _counted := false
## Numbers on the results that count up, one after another.
var _tallies: Array[Dictionary] = []
var _tally_at := 0.0
## When the rig last called out over ore coming in (seconds of play), and
## the least time between two calls.
var _called_at := -100.0
var _home_art: Control
const CALL_GAP := 4.0
## Drag scrolling for the help and workshop lists: where the finger went
## down, the list's offset then, its last speed, and whether it has moved
## far enough to count as a drag (a drag presses no button).
var _drag_y := -1.0
var _drag_top := 0
var _drag_speed := 0.0
var _dragged := false
var _glide: Tween
## The workshop list, and where to put it back to after a purchase.
var _shop_scroll: ScrollContainer
var _shop_keep := 0


func _ready() -> void:
	Content.ensure()
	_load()
	var font: Font = load("res://fonts/Nunito-ExtraBold.ttf")
	theme = Theme.new()
	theme.default_font = font
	theme.default_font_size = 14
	theme.set_color("font_color", "Label", TEXT)

	sound = Sound.new()
	add_child(sound)
	music = Music.new()
	add_child(music)
	store.unlocked.connect(_on_unlocked)
	store.said.connect(func(text: String, good: bool) -> void:
		_store_note = text
		_store_note_ok = good
		_refresh_store_card())
	store.changed.connect(_refresh_store_card)
	add_child(store)
	center.changed.connect(_on_center)
	center.book_changed.connect(_save)
	add_child(center)
	big_text = settings.big_text
	world = World.new(randi())
	_build()
	board.world = world
	_apply_settings()
	_allow_turning()
	get_viewport().size_changed.connect(_layout)
	_layout()
	_show_home()
	center.add_streak(int(meta.daily.best_streak))
	center.check()
	# A first drop is not the moment for Apple's sign-in sheet.
	if int(meta.runs) > 0:
		center.sign_in()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_RESUMED:
		# Back from the Settings app, or back online.
		center.check()
		haptics.warm()
		_day_check_at = 0.0
		if not Progress.full_game(meta):
			store.check()
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_WM_GO_BACK_REQUEST:
		# A phone call must not end the run.
		_save()
		if what == NOTIFICATION_APPLICATION_PAUSED:
			_hold_run()
	elif what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_save()


## Stops a drop in progress at the pause menu, for something the player did
## not do in the game.
func _hold_run() -> void:
	if not _playing():
		return
	if board.landing >= 0.0:
		# Down at once, so its sound does not end without it.
		board.land_now()
		sound.hush("touchdown")
	_show_menu()


# ------------------------------------------------------------------ run state

func new_run(seed_value: int = -1, asteroid: String = "iron", terms: Dictionary = {}) -> void:
	# The guided drop flies the Prospector, whose sentry the steps name. It
	# comes round again until the player has lifted off once.
	var guided := _guide_again or _only_guided() or _still_learning(asteroid, int(terms.get("hazard", 1)))
	_guide_again = false
	_daily = ""
	var rig := String(meta.rig) if Progress.can_fly_rig(meta, String(meta.rig)) and not guided else "prospector"
	if guided:
		terms = {"gentle": true}
	world = World.new(randi() if seed_value < 0 else seed_value, asteroid, rig, Progress.loadout(meta), terms)
	# Contract amber is spent by loading it into this run.
	_amber_brought = int(meta.amber_next)
	meta.amber_next = 0
	# The guided first drop has no contracts. Only those the player can stake
	# are offered, and with none the card is skipped.
	contracts.clear()
	_offers.clear()
	_taking = {}
	if not guided:
		_offers = Progress.pick_contracts(meta, asteroid, world.amber)
	_contracts_met = {}
	music.expect(asteroid)
	_begin(guided)
	_land()
	_save()
	if not _offers.is_empty():
		_show_contracts()


## Asteroid types that exist in this build, in drop order.
const DROP_TYPES: Array[String] = ["iron", "ice", "lava", "hollow", "tide", "hive"]


## Types the player has unlocked.
func drop_types() -> Array[String]:
	var out: Array[String] = []
	for id in DROP_TYPES:
		if Progress.can_fly_rock(meta, id):
			out.append(id)
	if out.is_empty():
		out.append("iron")
	return out


## One rock of each type the player has opened, each with its own seed and
## two modifiers it would carry at a hazard level that has them. Fresh every
## time the drop opens; switching hazard or rig keeps them (`keep`), with any
## rock opened since added.
func drop_offers(keep: Array[Dictionary] = []) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for type in drop_types():
		var had := keep.filter(func(o: Dictionary) -> bool: return String(o.asteroid) == type)
		if not had.is_empty():
			out.append(had[0])
			continue
		var pool: Array = Content.modifiers_for(type)
		var a: String = pool.pop_at(randi() % pool.size())
		var b: String = pool.pop_at(randi() % pool.size())
		out.append({"asteroid": type, "seed": randi(), "pool": [a, b]})
	return out


## The next drop's rocks, made ahead of time so the card opens at once.
var _hand: Array[Dictionary] = []


func _hand_of_rocks() -> Array[Dictionary]:
	var types: Array = _hand.map(func(o: Dictionary) -> String: return String(o.asteroid))
	if _hand.is_empty() or types != Array(drop_types()):
		Widgets.RockPicture.forget()
		_hand = drop_offers()
	return _hand


## Makes the pictures the next cards will need, one a frame, while the player
## is on the home screen or reading the results.
func _make_ahead() -> void:
	var pic := Widgets.RockPicture
	if _overlay_kind == "" or _overlay_kind == "over":
		for offer in _hand_of_rocks():
			var mods: Array = offer_terms(offer, int(meta.level)).mods
			if not pic.made(int(offer.seed), String(offer.asteroid), mods):
				pic.of(int(offer.seed), String(offer.asteroid), mods)
				return
	for id in DROP_TYPES:
		if not pic.made(pic.SAMPLE, id):
			pic.of(pic.SAMPLE, id)
			return


## A few words for each rock on the drop card.
const ROCK_TAGS := {
	"iron": "Balanced. Learn here.",
	"ice": "Fast digging. Idle tunnels refreeze.",
	"hollow": "Caverns link every nest.",
	"hive": "One giant nest, five stages.",
	"lava": "Pockets flood the tunnels below.",
	"tide": "Water rises. Mine deep first.",
}


## The terms an offer would be dropped on at a hazard level.
static func offer_terms(offer: Dictionary, level: int) -> Dictionary:
	var count := int(Content.hazard(level).get("modifiers", 0))
	var mods: Array = offer.pool.slice(0, count)
	return {"hazard": level, "mods": mods}


## True while the next drop can only be the guided one: the very first, and
## after that until the first lift-off, as long as there is nothing to choose.
func _only_guided() -> bool:
	return int(meta.runs) == 0 or (Progress.learning(meta) and drop_types().size() == 1
		and Progress.open_rigs(meta).size() == 1 and int(meta.hazard) == 1)


## True when a drop still gets the guided prompts: a plain Iron rock with the
## Prospector, and no lift-off yet.
func _still_learning(asteroid: String, hazard: int) -> bool:
	return Progress.learning(meta) and asteroid == "iron" and hazard == 1 and String(meta.rig) == "prospector"


## The drop: pick a hazard level, a rig and one of the open rocks. A player's
## very first drop skips the choice and goes to the guided Iron rock, and so
## does every one after it until a lift-off opens a second rock.
var _dropping: Array[Dictionary] = []


func _show_drop(offers: Array[Dictionary] = []) -> void:
	if _only_guided():
		_give_up_first(func() -> void: _start_drop(-1, "iron"))
		return
	if offers.is_empty():
		offers = _hand_of_rocks()
		_hand = []
	else:
		# The full game may have been bought from this card.
		offers = drop_offers(offers)
	_dropping = offers
	var level := int(meta.level)
	_open_overlay("drop")
	_card.add_child(_centered("Pick a rock", 28, YELLOW))
	# The hazard picker. Levels not yet open show what opens them.
	var levels := _row(6)
	levels.alignment = BoxContainer.ALIGNMENT_CENTER
	levels.add_child(_label("Hazard", 13, DIM))
	for n in range(1, Content.hazards.size() + 1):
		var lock := Progress.level_lock(meta, n)
		var paywall := lock == "Full game"
		var b := _option(str(n), n == level, lock == "" or paywall)
		if paywall:
			b.modulate.a = 0.55
		b.custom_minimum_size = Vector2(44, 44)
		b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		b.add_theme_font_size_override("font_size", 16)
		b.set_meta("hazard", n)
		b.pressed.connect(func() -> void:
			sound.cue("beep")
			if paywall:
				_show_unlock(func() -> void: _show_drop(offers))
				return
			meta.level = n
			_save()
			_show_drop(offers))
		levels.add_child(b)
	_card.add_child(levels)
	var next_lock := Progress.level_lock(meta, level + 1) if level < Content.hazards.size() else ""
	var about := String(Content.hazard(level).text)
	if next_lock != "" and level == int(meta.hazard):
		about += ". %s to open hazard %d." % [next_lock, level + 1]
	var about_label := _centered(about, 12, ORANGE if level > 1 else DIM)
	_card.add_child(about_label)
	if _saved_run != null:
		_card.add_child(_centered("Picking a rock gives up the run you left.", 13, RED))
	# The rig picker, once there is more than one rig to fly.
	if Progress.open_rigs(meta).size() > 1:
		var rigs := _row(6)
		rigs.alignment = BoxContainer.ALIGNMENT_CENTER
		rigs.add_child(_label("Rig", 13, DIM))
		for rig in Content.rigs:
			if not Progress.can_fly_rig(meta, rig.id):
				continue
			var pick := _option(rig.name, rig.id == String(meta.rig))
			pick.set_meta("rig", rig.id)
			pick.pressed.connect(func() -> void:
				sound.cue("beep")
				meta.rig = rig.id
				_save()
				_show_drop(offers))
			rigs.add_child(pick)
		_card.add_child(rigs)
		var flying := Content.rig(String(meta.rig))
		var lines := _centered("%s. %s." % [flying.strength, flying.weakness], 12, DIM)
		lines.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_card.add_child(lines)
	# The rocks scroll once they are taller than the room left; the pickers
	# and Back stay put.
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.set_meta("rocks", true)
	var list := _stack(8)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	_card.add_child(scroll)
	for offer in offers:
		list.add_child(_rock_row(offer, offer_terms(offer, level)))
	var closed := DROP_TYPES.size() - offers.size()
	if closed > 0 and not Progress.full_game(meta):
		var more := _big_button("More rocks in the full game", true)
		more.add_theme_color_override("font_color", CYAN)
		more.pressed.connect(func() -> void:
			sound.cue("beep")
			_show_unlock(func() -> void: _show_drop(offers)))
		_card.add_child(more)
	var back := _big_button("Back", true)
	back.pressed.connect(func() -> void:
		sound.cue("beep")
		_show_home())
	_card.add_child(back)
	_drag_scroll(scroll, list)
	_fit_scroll(scroll)


## Sizes a scrolling list on the card: as tall as its content, or as the room
## the rest of the card leaves on the screen, whichever is less. Waits a
## frame, since wrapped text knows its height only once it has a width.
## `keep` is where to leave it scrolled.
func _fit_scroll(scroll: ScrollContainer, keep: int = 0) -> void:
	if scroll == null:
		return
	var list: Control = scroll.get_child(0)
	scroll.custom_minimum_size.y = 120.0
	await get_tree().process_frame
	if not is_instance_valid(scroll) or not is_instance_valid(list):
		return
	var sep := float(_card.get_theme_constant("separation"))
	var others := 0.0
	for c in _card.get_children():
		if c != scroll and c is Control and c.visible:
			others += c.get_combined_minimum_size().y + sep
	var style := _card_panel.get_theme_stylebox("panel")
	var chrome := style.get_margin(SIDE_TOP) + style.get_margin(SIDE_BOTTOM) + 16.0
	var room := safe_area().size.y - others - chrome
	# On a folding phone's short sides what is fixed above the list can leave
	# it next to nothing. Then that scrolls too, from the bottom up, all but
	# the title.
	while _folds() and room < 150.0 and scroll.get_index() > 1:
		var part: Control = _card.get_child(scroll.get_index() - 1)
		if part.visible:
			room += part.get_combined_minimum_size().y + sep
		_card.remove_child(part)
		list.add_child(part)
		list.move_child(part, 0)
		_pass_clicks(part)
	scroll.custom_minimum_size.y = maxf(120.0, minf(list.get_combined_minimum_size().y, room))
	if keep > 0:
		await get_tree().process_frame
		if is_instance_valid(scroll):
			scroll.scroll_vertical = keep


## One rock on the drop card: its outline, name, nests and richness on one
## line, a few words under it, and any hazard modifiers on a line of their
## own. Words and modifiers wrap rather than end in an ellipsis; the list
## scrolls when the rows get too tall for the screen.
func _rock_row(offer: Dictionary, terms: Dictionary, on_press: Callable = Callable()) -> Control:
	var def := Content.rock(offer.asteroid, terms.mods)
	var rock := Widgets.RockPicture.of(int(offer.seed), String(offer.asteroid), terms.mods)
	var row := PanelContainer.new()
	row.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	var b := Button.new()
	b.set_meta("offer", offer)
	b.set_meta("terms", terms)
	_style_button(b, PANEL_2, TEXT, 3, 16)
	b.pressed.connect(func() -> void:
		if _dragged:
			return  # The finger was scrolling the list.
		sound.cue("beep")
		if on_press.is_valid():
			on_press.call()
		else:
			_start_drop(int(offer.seed), String(offer.asteroid), terms))
	row.add_child(b)
	var pad := MarginContainer.new()
	for side: String in ["left", "right"]:
		pad.add_theme_constant_override("margin_" + side, 12)
	pad.add_theme_constant_override("margin_top", 5)
	pad.add_theme_constant_override("margin_bottom", 7)
	row.add_child(pad)
	var inside := _row(12)
	pad.add_child(inside)
	inside.add_child(Widgets.AsteroidThumb.new(rock, 32.0))
	var words := _stack(0)
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	inside.add_child(words)
	# Name, nests, then richness at the right as one to three gems.
	var head := _row(8)
	words.add_child(head)
	head.add_child(_label(def.name, 18, YELLOW))
	var nests := _row(2)
	nests.add_child(Widgets.Icon.new("nest", 18.0))
	nests.add_child(_label("%d" % (1 if def.stages > 1 else def.nests), 15, CYAN))
	head.add_child(nests)
	var space := Control.new()
	space.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(space)
	var gems := 1 if rock.ore_value < def.ore_hint[0] else (3 if rock.ore_value >= def.ore_hint[1] else 2)
	var gem_row := _row(0)
	gem_row.set_meta("richness", gems)
	gem_row.tooltip_text = ["Lean", "Fair", "Rich"][gems - 1]
	for g in 3:
		var gem := Widgets.Icon.new("ore", 18.0)
		gem.modulate = Color.WHITE if g < gems else Color(1, 1, 1, 0.2)
		gem_row.add_child(gem)
	head.add_child(gem_row)
	var tag := _label(String(ROCK_TAGS.get(def.id, "")), 13, TEXT)
	tag.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tag.custom_minimum_size.x = 30
	tag.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.add_child(tag)
	if not terms.mods.is_empty():
		var names: Array[String] = []
		for m: String in terms.mods:
			names.append(String(Content.modifier(m).name))
		var mods := _label("+ " + " + ".join(names), 13, ORANGE)
		mods.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		mods.custom_minimum_size.x = 30
		mods.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mods.set_meta("mods", true)
		words.add_child(mods)
	_ignore_mouse(pad)
	return row


## Lets touches through a node and everything in it, to a button beneath.
static func _ignore_mouse(node: Control) -> void:
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child in node.get_children():
		if child is Control:
			_ignore_mouse(child)


## Starts the chosen drop. A run left on the home screen is given up only now.
func _start_drop(seed_value: int, asteroid: String, terms: Dictionary = {}) -> void:
	_give_up_saved()
	new_run(seed_value, asteroid, terms)


## Asks before a drop that would give up the run left on the home screen. With
## none it goes straight ahead.
func _give_up_first(go: Callable) -> void:
	if _saved_run == null:
		go.call()
		return
	_open_overlay("give_up")
	_card.add_child(_centered("Give up your run?", 26, RED))
	var lost := "The run you left on the home screen will be lost, with anything staked on it."
	if String(_saved_run.get("daily", "")) != "":
		lost = "The daily rock you left on the home screen will be lost, and it cannot be tried again."
	_card.add_child(_centered(lost, 14, TEXT))
	var keep := _big_button("Keep my run")
	keep.pressed.connect(func() -> void:
		sound.cue("beep")
		_show_home())
	_card.add_child(keep)
	var drop := _big_button("Give it up", true)
	drop.pressed.connect(func() -> void:
		sound.cue("beep")
		go.call())
	_card.add_child(drop)


## Gives up the run left on the home screen, if any. A daily left that way
## counts as tried.
func _give_up_saved() -> void:
	if _saved_run == null:
		return
	if not _fresh:
		RunLog.save(RunLog.abandoned(_saved_run))
	var day := String(_saved_run.get("daily", ""))
	if day != "":
		Progress.daily_end(meta, day, 0, "abandoned")
	_saved_run = null


## Drops on today's daily rock: its one try is taken the moment it starts.
func _start_daily() -> void:
	var day := Progress.today()
	if not Progress.daily_open(meta, day) or not Progress.full_game(meta):
		return
	if _overlay_kind == "daily" and day != _day_shown:
		_show_daily()  # Midnight has passed: show the new rock first.
		return
	_give_up_saved()
	var d := Progress.daily_for(day)
	Progress.daily_begin(meta, day)
	world = World.new(int(d.seed), String(d.asteroid), String(d.rig), Progress.daily_loadout(),
		{"hazard": int(d.hazard), "mods": d.mods})
	_amber_brought = 0
	contracts.clear()
	_contracts_met = {}
	_daily = day
	_begin(false)
	_land()
	_save()


## A saved run is played forward from its start to resume it, which takes up to
## a second or so late in a run. That happens on a worker thread as soon as the
## home screen offers it, so it is usually ready by the time it is wanted.
func _replay_ahead() -> void:
	if _saved_run == null or is_same(_ahead_run, _saved_run):
		return
	_drop_ahead()
	_ahead_run = _saved_run
	var saved: Dictionary = _saved_run
	var out: Array = [null]
	_ahead_out = out
	_ahead_task = WorkerThreadPool.add_task(func() -> void:
		out[0] = World.replay(saved.cfg, saved.log, int(saved.tick)), false, "resume")


## Lets go of the run being played forward. A task must be waited for before
## it can be forgotten; giving up a run this soon after leaving it is rare.
func _drop_ahead() -> void:
	if _ahead_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_ahead_task)
	_ahead_task = -1
	_ahead_run = null
	_ahead_out = []


func _exit_tree() -> void:
	_drop_ahead()


## Resumes the run left on the home screen, once it is ready. Until then it
## stays saved, so closing the app here loses nothing.
func _resume_saved() -> void:
	_replay_ahead()
	if not WorkerThreadPool.is_task_completed(_ahead_task):
		_open_overlay("resuming")
		_card.add_child(_centered("Back to your run…", 20, YELLOW))
		while not WorkerThreadPool.is_task_completed(_ahead_task):
			await get_tree().process_frame
	var saved: Dictionary = _saved_run
	var ready_world: World = _ahead_out[0]
	_drop_ahead()
	_saved_run = null
	_home.visible = false
	_resume(saved, ready_world)


func _resume(saved: Dictionary, ready_world: World = null) -> void:
	world = ready_world if ready_world != null else World.replay(saved.cfg, saved.log, int(saved.tick)) as World
	_daily = String(saved.get("daily", ""))
	contracts = []
	# Saves from before stakes listed bare ids; those contracts were never
	# taken, so they are dropped.
	for o: Variant in saved.get("contracts", []):
		if o is Dictionary and not Contracts.find(String(o.get("id", ""))).is_empty():
			contracts.append({"id": String(o.id), "cur": String(o.get("cur", "ore")),
				"stake": int(o.get("stake", 0)), "back": int(o.get("back", 0))})
	_contracts_met = {}
	for id: Variant in saved.get("met", []):
		_contracts_met[String(id)] = true
	_amber_brought = int(saved.get("brought", 0))
	_begin(world.gentle, saved.get("said", []))
	paused = true


func _begin(guided: bool, said: Array = []) -> void:
	screen = "play"
	_run_voided = false
	speed = 1
	paused = false
	_acc = 0.0
	_lift_hold = -1.0
	_ptr = null
	_pick_two = false
	_held_stroke = []
	board.world = world
	board.reset()
	_hide_overlay()
	var marks := world.thresholds()
	var top := float(marks[marks.size() - 1])
	var spots: Array[float] = []
	for m in marks:
		spots.append(m / top)
	_tremor_bar.marks = spots
	_fit_tray()
	_show_jobs()
	voice.reset(guided, world, said)
	haptics.reset()


## Brings the rig down onto a new rock. The run's clock waits for it, and it
## waits behind the contracts card. A touch cuts it short.
func _land() -> void:
	_descending = false
	if settings.calm:
		return
	board.start_landing()
	for part: Control in [_strip_box, _tray]:
		part.modulate.a = 0.0


func _on_landed(cut: bool) -> void:
	if cut:
		sound.hush("descend")
	sound.cue("touchdown")
	haptics.pulse(60, 0.7)


## The run in progress as plain data, or null when there is none to keep.
func current_run() -> Variant:
	if screen == "home":
		return _saved_run
	if screen != "play" or world.phase == "over":
		return null
	return {"rules": World.RULES, "cfg": world.config(), "log": world.history, "tick": world.tick,
		"contracts": contracts, "met": _contracts_met.keys(), "daily": _daily,
		"brought": _amber_brought, "said": voice.said()}


func _cmd(c: Dictionary) -> void:
	world.apply(c)


func _load() -> void:
	Paint.worn = ""
	if _fresh:
		return
	Storage.migrate()
	var data := Storage.read_save()
	if data.get("rejected", false):
		_save_rejected = true
		return
	meta = Progress.read(data.get("meta"))
	Paint.worn = String(meta.paint)
	for k: String in settings:
		settings[k] = bool(data.get("settings", {}).get(k, settings[k]))
	var seen: Variant = data.get("hints")
	if seen is Array:
		for key: Variant in seen:
			if key is String:
				hints[key] = true
	center.book = Center.read_book(data.get("center"))
	var run: Variant = data.get("run")
	if run is Dictionary and run.has("cfg") and run.has("log") and run.has("tick"):
		if int(run.get("rules", 1)) == World.RULES:
			_saved_run = run
		else:
			Progress.void_run(meta, run)
			_run_voided = true


func _save() -> void:
	Paint.worn = String(meta.paint)
	if _fresh:
		return
	# If it cannot be written, play on without saving.
	Storage.write_save({"meta": meta, "settings": settings, "run": current_run(), "hints": hints.keys(), "center": center.book})


# ----------------------------------------------------------------------- loop

func _input(event: InputEvent) -> void:
	# A fresh touch is a tap until a list says it became a drag.
	var press := event as InputEventMouseButton
	if press != null and press.pressed and press.button_index == MOUSE_BUTTON_LEFT:
		_dragged = false
		# A touch while the rig is coming down lands it. A finger that goes on
		# to draw is drawing already; a tap does nothing more.
		_cut_landing = board.landing >= 0.0 and _overlay_kind == ""
		if _cut_landing:
			board.land_now()
		# A tap anywhere during the flight skips to the results.
		if screen == "over" and _results_due:
			board.skip_flight()
	if event is InputEventScreenTouch or event is InputEventScreenDrag or event is InputEventMouseButton \
			or event is InputEventMouseMotion and event.button_mask != 0:
		_touched = _now


func _process(dt: float) -> void:
	dt = minf(dt, 0.1)
	_now += dt
	var w := world

	if board.landing >= 0.0 and _overlay_kind == "" and not _descending:
		_descending = true
		sound.cue("descend")
	if screen == "play" and not paused and w.phase == "play" and _overlay_kind == "" and board.landing < 0.0:
		if speed > 1 and w.wave_active():
			speed = 1
		_acc += dt * C.TPS * speed * (SLOW_RATE if settings.slow else 1.0)
		var n := 0
		while _acc >= 1.0 and n < 6 and w.phase == "play" and not paused:
			w.tick_once()
			_acc -= 1.0
			n += 1
			_drain()
			if voice.stop_for_wake(w):
				# The first wake of a guided drop stops time, so there is as
				# long as it takes to build for it.
				paused = true
		if _acc > 3.0:
			_acc = 0.0
	_drain()
	haptics.update(dt, w if screen == "play" and _overlay_kind == "" else null)
	_listen(dt)

	if screen == "play":
		if _overlay_kind == "" and board.landing < 0.0:
			voice.update(w, dt, paused)
		if w.phase == "pick" and _overlay_kind != "pick":
			_hold_stroke()
			_settle()
			_show_pick()
		if w.phase == "over":
			_finish()
		if _now > _save_at:
			_save_at = _now + 5.0
			_save()
		if _lift_hold >= 0.0 and (_actions.lift.button as Button).get_draw_mode() != BaseButton.DRAW_PRESSED:
			_lift_hold = -1.0  # The finger slid off the button.
		if _lift_hold >= 0.0 and _now - _lift_hold >= LIFT_HOLD:
			_lift_hold = -1.0
			_cmd({"k": "liftoff"})
		if _now > _contract_check_at and w.phase == "play":
			_contract_check_at = _now + 0.5
			_check_contracts(true)
		if _ptr != null and not _ptr.moved and not _ptr.fired and not _ptr.cut:
			_hold(_now - float(_ptr.since))
		# The guided drop's first step: a ghost finger draws from the shaft
		# until the player's own finger touches down or a tunnel is planned.
		var show_demo := voice.step == 0 and _ptr == null and w.plan.is_empty() and _overlay_kind == "" and board.landing < 0.0
		if show_demo and board.demo.is_empty():
			board.demo = _demo_path(w)
		elif not show_demo and not board.demo.is_empty():
			board.demo = PackedVector2Array()
	elif screen == "over":
		if _results_due and board.flight_done():
			_results_due = false
			_count_at = -10.0  # The banner would lie over the results.
			_show_results()
	_update_tallies()
	if _now >= _day_check_at:
		_day_check_at = _now + 1.0
		_mind_the_day()
	if screen == "home" or (screen == "over" and _overlay_kind != "" and _tallies.is_empty()):
		_make_ahead()
	# Behind a card, on home, or once the flight is over, the board holds still.
	var flying := board.flight >= 0.0 and not board.flight_done()
	board.still = not flying and (screen != "play" or _overlay_kind != "")
	var live := (screen == "play" and not paused and _overlay_kind == "") or flying or not _tallies.is_empty()
	var fps := FPS_LIVE if live or _now - _touched < IDLE_AFTER else FPS_IDLE
	if Engine.max_fps != fps:
		Engine.max_fps = fps

	# A selection that no longer makes sense is dropped.
	if board.selected >= 0 and w.tiles[board.selected] != C.OPEN:
		board.selected = -1
	_update_hud(dt)


## Keeps the drill's motor, the music and the ambience in step with the game.
func _listen(dt: float) -> void:
	var going := screen == "play" and _overlay_kind == "" and not paused and world.phase == "play"
	var biting := -1
	if going:
		for b in world.bots:
			if b.drill and b.alive and b.dig >= 0:
				biting = maxi(biting, world.tiles[b.dig])
	sound.drill(biting, dt)
	# The home piece plays on over the contracts, and gives way as the rig
	# comes down. Later a card muffles the music, and Plan half does. Off the
	# rock the engines have the air to themselves until the results are up.
	if _overlay_kind == "contracts":
		music.follow(dt, "home", world, 0.0)
	elif screen == "play" and world.phase != "over":
		music.follow(dt, "dig", world, 1.0 if _overlay_kind != "" else (0.5 if paused else 0.0))
	elif screen == "home":
		music.follow(dt, "home", world, 0.0)
	else:
		music.follow(dt, "home" if _overlay_kind != "" else "", world, 0.0, 0.62)


## Passes simulation events to the board, the speaker and the assistant.
func _drain() -> void:
	var w := world
	if w.events.is_empty():
		return
	for ev in w.events:
		board.handle(ev)
		sound.play(ev)
		haptics.play(ev)
		if screen == "play":
			voice.on_event(ev, w)
			if ev.e == "bank":
				_rig_call()
		if ev.e == "hull":
			_hit_flash = 0.25
	w.events.clear()


## Ore in the hold: the rig caws about it, somewhere off across the rock.
## Never more than one call every few seconds, and not once lift-off starts.
func _rig_call() -> void:
	var now := board.time
	if world.liftoff >= 0 or now - _called_at < CALL_GAP:
		return
	_called_at = now
	sound.cue("call")
	board.rig_call(float(Sound.CALL[0]), int(Sound.CALL[1]))


func _finish() -> void:
	var w := world
	_pointer_up(true)
	screen = "over"
	paused = false
	voice.stop()
	_news = Progress.bank_run(meta, w.banked, w.result, w.hazard, w.core_cleared(),
		{"rock": w.asteroid_id, "dug": w.stat_dug, "waves": w.stat_waves, "woken": w.waves_woken})
	if _daily != "":
		Progress.daily_end(meta, _daily, w.banked, w.result)
	_check_contracts(false)
	_paid = Progress.pay_contracts(meta, contracts.filter(func(o: Dictionary) -> bool: return _contracts_met.has(o.id)))
	_saved_run = null
	if not _fresh:
		var path := RunLog.save(RunLog.finished(w))
		center.add_run(path, _daily)
		center.add_streak(int(meta.daily.best_streak))
	_save()
	center.check()
	# Off the rock: the rig itself, or after an ejection the escape pod.
	var pod := w.result == "ejected"
	board.start_flight("pod" if pod else "rig")
	if settings.calm:
		board.skip_flight()
	sound.cue("pod" if pod else "engine")
	haptics.pulse(450 if pod else 900, 0.7)
	_results_due = true
	_counted = false
	_count_shown = 0
	_count_at = _now
	_count_label.text = "Eject!" if pod else ("Lift off!" if w.result == "lifted" else "Launch!")
	_count_label.add_theme_font_size_override("font_size", 64)


# ------------------------------------------------------------------------ hud

func _update_hud(dt: float) -> void:
	var w := world
	# The status strip and tray belong to a run; they fade as the rig leaves.
	# They stay in the layout while faded: hiding them would resize the board,
	# which rescales and repaints the rock mid-flight.
	# On a new rock they come in once it has landed.
	var down := board.landing < 0.0
	var hud := 1.0 if screen == "play" and down else 0.0
	for part: Control in [_strip_box, _tray]:
		# The home screen has nothing to fade from: they are gone at once.
		part.modulate.a = 0.0 if screen == "home" else move_toward(part.modulate.a, hud, dt * 3.0)
	if (hud > 0.0) != _hud_live:
		_hud_live = hud > 0.0
		for part: Control in [_strip_box, _tray]:
			_set_touchable(part, _hud_live)
	_stage.clip_contents = board.flight < 0.0 and down
	_stage.visible = screen != "home"
	_home.visible = screen == "home"
	_sky.scroll = board.cam * board.tile_px / board.dpr * 0.35
	_update_count(w)
	_place_toast()
	_toast.modulate.a = move_toward(_toast.modulate.a, 0.95 if _now < _toast_until else 0.0, dt * 4.0)
	_says.modulate.a = move_toward(_says.modulate.a, 1.0 if voice.line != "" and screen == "play" and down else 0.0, dt * 2.5)
	if screen != "play":
		# Nothing below is on show, or it is fading as it was.
		_coach.visible = false
		_pause_tag.visible = false
		_hud_for = []
		return
	# Behind a card the numbers cannot change, so once is enough.
	var seen := [w, _overlay_kind, size]
	if _overlay_kind != "" and seen == _hud_for:
		return
	_hud_for = seen
	_hull_bar.frac = float(w.hull) / w.hull_max
	_hull_bar.color = RED if w.hull * 10 < w.hull_max * 3 else ORANGE
	_ore_label.text = str(w.hold_value())
	_amber_label.text = str(w.amber)
	_power_label.text = "%d/%d" % [w.power_used(), w.power_total()]
	var left := maxi(0, ceili(float(w.window_left) / C.TPS))
	_time_label.text = "%d:%02d" % [left / 60, left % 60]
	var beat := 0.72 + 0.28 * sin(_now * 10.0)
	_time_label.modulate = Color(RED, beat) if left <= 60 else TEXT

	var marks := w.thresholds()
	var top := marks[marks.size() - 1]
	_tremor_bar.frac = w.tremor / 100.0 / top
	_tremor_bar.done = w.threshold_idx
	var near := w.threshold_idx < marks.size() and w.tremor >= marks[w.threshold_idx] * 80
	_tremor_bar.modulate.a = beat if near else 1.0
	_hit_flash = maxf(0.0, _hit_flash - dt)
	_strip_style.bg_color = PANEL.lerp(RED, _hit_flash / 0.25)

	var sel := board.selected
	var on_device := sel >= 0 and w.device_at[sel] >= 0
	# The remove button takes the device row's place at exactly its height, so
	# the tray never changes size and the board never resizes and repaints.
	if _device_row.visible and _device_row.size.y > 0.0:
		_remove_button.custom_minimum_size.y = _device_row.size.y
	_device_row.visible = not on_device
	_remove_button.visible = on_device
	if on_device:
		var d := w.devices[w.device_at[sel]]
		_remove_words.text = "Remove %s  +" % d.def.name.to_lower()
		_remove_power.text = str(d.def.power)
	var free := w.power_total() - w.power_used()
	for id: String in _device_buttons:
		var b: Button = _device_buttons[id]
		var crated := id == "charge" and w.free_charges > 0
		b.modulate.a = 0.45 if Content.device(id).power > free and not crated else 1.0
		_set_lit(b, board.armed == id, ORANGE)
		# Charge crate: free charges in hand show instead of the price.
		var parts: Array = _device_costs[id]
		parts[0].visible = not crated
		parts[1].add_theme_color_override("font_color", CYAN if crated else YELLOW)
		parts[1].text = "×%d" % w.free_charges if crated else str(Content.device(id).power)

	var scan_total := maxf(1.0, 20.0 * C.TPS * w.mods.scan_cd_pct / 100.0)
	_set_action("scan", "Scan", w.scan_cd / scan_total, false, 0.5 if w.scan_cd > 0 else 1.0)
	_set_action("recall", "Resume" if w.recalled else "Recall", 0.0, w.recalled)
	_set_action("speed", _speed_word(), 0.0, false, 0.5 if w.wave_active() else 1.0)
	_set_action("plan", "Resume" if paused else "Plan", 0.0, paused)
	var lifting := w.liftoff >= 0
	var hold := clampf((_now - _lift_hold) / LIFT_HOLD, 0.0, 1.0) if _lift_hold >= 0.0 else 0.0
	_set_action("lift", "Lift %d" % ceili(float(w.liftoff) / C.TPS) if lifting else "Lift off", hold)
	_set_lit(_actions.lift.button, true, RED if lifting else ORANGE)
	_ink(_actions.lift, Color.WHITE if lifting else INK)

	_says.text = voice.line
	_coach.visible = voice.prompt != "" and down
	if _coach.visible:
		if _coach_label.text != voice.prompt or _coach_for != _coach.get_parent_control().size.x:
			_coach_for = _coach.get_parent_control().size.x
			_fit_pill(_coach, _coach_label, voice.prompt)
		var below := _says.size.y + 4.0 if _says.modulate.a > 0.05 and _says.text != "" else 0.0
		var bob := 0.0 if settings.calm else 2.0 * sin(_now * 5.0)
		_coach.position.y = _coach.get_parent_control().size.y - _coach.size.y - 8.0 - below - 2.0 - bob
		_coach.position.x = (_coach.get_parent_control().size.x - _coach.size.x) / 2.0
	_pause_tag.visible = paused


## Counts the last five seconds of a lift-off out large, with a beep, a tap
## and a shake that grow toward the end; then names the launch.
func _update_count(w: World) -> void:
	if screen == "play" and w.phase == "play" and w.liftoff >= 0:
		var n := ceili(float(w.liftoff) / C.TPS)
		if n <= 5 and n > 0 and n != _count_shown:
			_count_shown = n
			_count_at = _now
			_count_label.text = str(n)
			_count_label.add_theme_font_size_override("font_size", 96)
			var urgency := 6 - n
			sound.cue("count_last" if n == 1 else "count")
			haptics.pulse(18 + urgency * 6, 0.45 + urgency * 0.1)
			board.fx.shake = maxf(board.fx.shake, 0.07 * urgency)
			board.fx.ring(w.entrance % C.W + 0.5, w.entrance / C.W - 2.0, 1.5, 3.5 + urgency, YELLOW, 0.6, 0.15)
	elif screen == "play":
		_count_shown = -1
	var age := _now - _count_at
	var alpha := 0.0
	var grow := 1.0
	if _count_shown > 0 and screen == "play":
		# Each number lands big and settles, then fades before the next.
		alpha = clampf((1.0 - age) / 0.3, 0.0, 1.0)
		grow = 1.0 if settings.calm else 1.0 + 0.6 * exp(-age * 12.0)
	elif _count_shown == 0:
		alpha = clampf((1.7 - age) / 0.6, 0.0, 1.0)
		grow = 1.0 if settings.calm else 1.0 + 0.5 * exp(-age * 10.0) + age * 0.08
	_count_label.modulate.a = alpha
	_count_label.pivot_offset = _count_label.size / 2.0
	_count_label.scale = Vector2(grow, grow)


## Sets a results number counting up from zero. Each waits for the one
## before it; `end` is the cue it lands on.
func _tally(label: Label, to: int, seconds: float, end: String = "tally") -> void:
	if _counted:
		label.text = str(to)
		return
	label.text = "0"
	if _tallies.is_empty():
		_tally_at = _now + 0.35
	_tallies.append({"label": label, "to": to, "dur": seconds if to > 0 else 0.12, "end": end, "shown": 0})


func _update_tallies() -> void:
	if _tallies.is_empty():
		return
	var t: Dictionary = _tallies[0]
	var label: Label = t.label
	if not is_instance_valid(label):
		_tallies.clear()
		return
	var frac := clampf((_now - _tally_at) / float(t.dur), 0.0, 1.0)
	var eased := 1.0 - (1.0 - frac) * (1.0 - frac)
	var value := roundi(int(t.to) * eased)
	if value != int(t.shown):
		t.shown = value
		label.text = str(value)
		# Ticks climb in pitch as the count runs up.
		sound.cue("tick", "tick", 0.8 + 0.7 * eased)
	if frac >= 1.0:
		label.text = str(t.to)
		sound.cue(String(t.end))
		label.pivot_offset = label.size / 2.0
		label.scale = Vector2(1.25, 1.25)
		create_tween().tween_property(label, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_tallies.pop_front()
		_tally_at = _now + 0.12


## Lets a faded part of the interface ignore touches, or take them again.
static func _set_touchable(node: Node, on: bool) -> void:
	for child in node.get_children():
		if child is BaseButton:
			child.mouse_filter = Control.MOUSE_FILTER_STOP if on else Control.MOUSE_FILTER_IGNORE
		_set_touchable(child, on)


func _set_action(id: String, text: String, fill: float, lit: bool = false, alpha: float = 1.0) -> void:
	var a: Dictionary = _actions[id]
	var label: Label = a.label
	var bar: ColorRect = a.fill
	var button: Button = a.button
	label.text = text
	var mask: Panel = a.mask
	# Pressed, the face drops by the border's width; the mask follows it.
	mask.offset_top = 6.0 if button.get_draw_mode() == BaseButton.DRAW_PRESSED else 3.0
	mask.offset_bottom = -3.0 if mask.offset_top > 3.0 else -6.0
	bar.size = Vector2(mask.size.x * clampf(fill, 0.0, 1.0), mask.size.y)
	button.modulate.a = alpha
	if id != "lift":
		_set_lit(button, lit, CYAN)
		_ink(a, INK if lit else TEXT)


## Colors an action's label, only when it changes: setting a theme color lays
## the label and its containers out again, even with the color it has.
static func _ink(a: Dictionary, color: Color) -> void:
	if a.get("ink") != color:
		a["ink"] = color
		a.label.add_theme_color_override("font_color", color)


## Puts text in a pill over the board: as wide as its words, wrapped once it
## would come within 10 points of the board's sides.
func _fit_pill(pill: PanelContainer, label: Label, text: String) -> void:
	var font := label.get_theme_font("font")
	var px := label.get_theme_font_size("font_size")
	var pad := pill.get_theme_stylebox("panel").get_minimum_size().x
	var room := maxf(120.0, pill.get_parent_control().size.x - 20.0 - pad)
	var words := ceilf(font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x) + 2.0
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if words > room else TextServer.AUTOWRAP_OFF
	label.custom_minimum_size.x = minf(words, room)
	# A wrapped label only knows its height once it has its width.
	label.size.x = label.custom_minimum_size.x
	pill.reset_size()


## The tip sits in the middle of the board, two fifths of the way down.
func _place_toast() -> void:
	_toast.position = Vector2((_stage.size.x - _toast.size.x) / 2.0, _stage.size.y * 0.4)


func _toast_say(text: String, secs: float = 1.4) -> void:
	_fit_pill(_toast, _toast_label, text)
	_place_toast()
	_toast_until = _now + secs


## A tip shown once per save, the first time it is useful.
func _hint(key: String, text: String) -> void:
	if hints.has(key):
		return
	hints[key] = true
	_toast_say(text, 3.5)


# ---------------------------------------------------------------- building ui

static func _box(bg: Color, border: int = 3, radius: int = 14, heavy_bottom: bool = true) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = INK
	s.set_border_width_all(border)
	if heavy_bottom:
		s.border_width_bottom = border * 2
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(6)
	s.anti_aliasing = true
	return s


static func _style_button(b: Button, bg: Color, font_color: Color = TEXT, border: int = 3, radius: int = 14) -> void:
	var normal := _box(bg, border, radius)
	var down := _box(bg.darkened(0.18), border, radius)
	down.border_width_bottom = border
	down.expand_margin_top = -float(border)
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", normal)
	b.add_theme_stylebox_override("pressed", down)
	b.add_theme_stylebox_override("disabled", normal)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_disabled_color"]:
		b.add_theme_color_override(state, font_color)
	b.set_meta("bg", bg)
	b.set_meta("lit", false)
	b.focus_mode = Control.FOCUS_NONE


## Recolors a button while a mode is on (an armed device, a held toggle).
static func _set_lit(b: Button, lit: bool, color: Color) -> void:
	var want: Color = color if lit else b.get_meta("bg")
	var normal: StyleBoxFlat = b.get_theme_stylebox("normal")
	if normal.bg_color != want:
		normal.bg_color = want
		var down: StyleBoxFlat = b.get_theme_stylebox("pressed")
		down.bg_color = want.darkened(0.18)


## "Larger text": small text grows by a fifth, up to 20 px; titles stay.
static var big_text := false


static func _tx(px: int) -> int:
	if not big_text or px >= 20:
		return px
	return mini(20, roundi(px * 1.2))


## A label; `fixed` keeps its size when "Larger text" is on, for the play
## tray and status strip, which have no room to grow.
static func _label(text: String, px: int, color: Color = TEXT, fixed: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", px if fixed else _tx(px))
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func _centered(text: String, px: int, color: Color = TEXT) -> Label:
	var l := _label(text, px, color)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


static func _row(gap: int) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", gap)
	return h


static func _stack(gap: int) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", gap)
	return v


static func _tag(text: String, bg: Color, px: int) -> PanelContainer:
	var panel := PanelContainer.new()
	var style := _box(bg, 2, 10, false)
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 3
	style.content_margin_bottom = 3
	panel.add_theme_stylebox_override("panel", style)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(_label(text, px, INK))
	return panel


func _build() -> void:
	_sky = Widgets.Starfield.new()
	add_child(_sky)

	_column = PlayArea.new()
	add_child(_column)

	# Status strip: a card floating just below the notch or Dynamic Island.
	var strip_margin := MarginContainer.new()
	strip_margin.add_theme_constant_override("margin_top", 4)
	_column.add_child(strip_margin)
	_strip_box = strip_margin
	var strip := PanelContainer.new()
	_strip_style = _box(PANEL, 3, 18)
	_strip_style.content_margin_top = 7
	_strip_style.content_margin_bottom = 8
	strip.add_theme_stylebox_override("panel", _strip_style)
	strip_margin.add_child(strip)
	_strip_rows = _stack(3)
	strip.add_child(_strip_rows)
	_job_row = _flex(6)
	_job_row.visible = false
	for i in 3:
		var job := _label("", 12, DIM, true)
		job.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		job.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_job_row.add_child(job)
		_job_labels.append(job)
	_pause_button = Button.new()
	_pause_button.custom_minimum_size = Vector2(44, 44)
	_pause_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_pause_button.tooltip_text = "Pause"
	_style_button(_pause_button, PANEL_2, TEXT, 3, 12)
	var pause_icon := Widgets.Icon.new("pause", 22.0)
	pause_icon.position = Vector2(11, 11)
	_pause_button.add_child(pause_icon)
	_pause_button.pressed.connect(func() -> void:
		if _playing():
			sound.cue("beep")
		_show_menu())
	var hull := _row(4)
	hull.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hull.add_child(Widgets.Icon.new("hull"))
	_hull_bar = Widgets.Bar.new()
	_hull_bar.custom_minimum_size = Vector2(60, 14)
	_hull_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hull_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hull.add_child(_hull_bar)
	_hull_group = hull
	_ore_label = _stat("ore")
	_amber_label = _stat("amber")
	_power_label = _stat("power")
	_time_label = _label("10:00", 17, TEXT, true)
	_time_label.custom_minimum_size.x = 46
	_time_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_tremor_word = _label("TREMOR", 12, DIM, true)
	_tremor_bar = Widgets.Bar.new()
	_tremor_bar.color = Color("#4fe8c8")
	_tremor_bar.frac = 0.0
	_tremor_bar.custom_minimum_size = Vector2(60, 12)
	_tremor_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tremor_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER

	# Stage: the board, with the assistant's line, prompts and toasts over it.
	var stage := Control.new()
	stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stage.clip_contents = true
	_column.add_child(stage)
	_stage = stage
	_notes = Control.new()
	_notes.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_column.add_child(_notes)
	board = Board.new()
	board.landed.connect(_on_landed)
	board.set_anchors_preset(Control.PRESET_FULL_RECT)
	board.gui_input.connect(_on_board_input)
	stage.add_child(board)
	_says = _label("", 13, Color("#ffe9a3"))
	_says.set_meta("px_kind", "says")
	_says.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_says.add_theme_color_override("font_outline_color", INK)
	_says.add_theme_constant_override("outline_size", 5)
	# At the foot of the board, clear of the rig at the top.
	_says.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_says.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_says.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_says.offset_left = 14
	_says.offset_right = -14
	_says.offset_bottom = -4
	_says.modulate.a = 0.0
	stage.add_child(_says)
	_coach = _tag("", YELLOW, 14)
	_coach_label = _coach.get_child(0)
	_coach_label.set_meta("px_kind", "coach")
	_coach.get_theme_stylebox("panel").border_width_bottom = 5
	_coach.visible = false
	stage.add_child(_coach)
	# Its wrapped words can take a frame to settle on a height.
	_coach.minimum_size_changed.connect(func() -> void: _coach.reset_size.call_deferred())
	_toast = _tag("", INK, 14)
	_toast_label = _toast.get_child(0)
	_toast_label.set_meta("px_kind", "toast")
	_toast_label.add_theme_color_override("font_color", TEXT)
	_toast.modulate.a = 0.0
	stage.add_child(_toast)
	_pause_tag = _tag("PLAN PAUSE  ·  draw and build freely", CYAN, 11)
	_pause_tag.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_pause_tag.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_pause_tag.offset_top = 34
	_pause_tag.visible = false
	stage.add_child(_pause_tag)
	# The last five seconds of a lift-off, counted out large.
	_count_label = _label("", 96, YELLOW, true)
	_count_label.add_theme_color_override("font_outline_color", INK)
	_count_label.add_theme_constant_override("outline_size", 18)
	_count_label.add_theme_color_override("font_shadow_color", ORANGE)
	_count_label.add_theme_constant_override("shadow_offset_x", 0)
	_count_label.add_theme_constant_override("shadow_offset_y", 6)
	_count_label.add_theme_constant_override("shadow_outline_size", 18)
	_count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_count_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_count_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_count_label.anchor_top = 0.3
	_count_label.anchor_bottom = 0.3
	_count_label.offset_top = -70
	_count_label.offset_bottom = 70
	_count_label.modulate.a = 0.0
	stage.add_child(_count_label)

	# Tray: devices on top, actions below.
	# No panel behind the tray: the buttons float over the sky. The side margins
	# keep them clear of the screen's rounded corners.
	var tray := PanelContainer.new()
	var tray_style := StyleBoxEmpty.new()
	_tray_style = tray_style
	tray_style.content_margin_top = 6
	tray_style.content_margin_bottom = 8
	tray.add_theme_stylebox_override("panel", tray_style)
	_column.add_child(tray)
	_tray = tray
	var trays := _stack(8)
	tray.add_child(trays)
	# On a phone eight devices share one row, so each button is narrow: icon,
	# name, cost.
	_device_row = GridContainer.new()
	_device_row.add_theme_constant_override("h_separation", 3)
	_device_row.add_theme_constant_override("v_separation", 3)
	trays.add_child(_device_row)
	for def in Content.devices:
		_device_row.add_child(_device_button(def))
	_remove_button = Button.new()
	_remove_button.custom_minimum_size.y = 62
	_remove_button.add_theme_font_size_override("font_size", 14)
	_style_button(_remove_button, RED)
	var remove_words := _icon_words(_remove_button, "Remove  +", "power", 15.0, "")
	_remove_words = remove_words[0]
	_remove_power = remove_words[1]
	_remove_button.visible = false
	_remove_button.pressed.connect(func() -> void:
		if board.selected >= 0:
			_cmd({"k": "remove", "tile": board.selected})
		board.selected = -1)
	trays.add_child(_remove_button)
	_actions_box = _stack(4)
	trays.add_child(_actions_box)
	var actions := _actions_box
	_action(actions, "scan", PANEL_2, CYAN).pressed.connect(func() -> void:
		if _playing():
			if world.scan_cd > 0:
				_toast_say("Scanner recharging")
			else:
				_cmd({"k": "scan"}))
	_action(actions, "recall", PANEL_2, CYAN).pressed.connect(func() -> void:
		if _playing():
			sound.cue("beep")
			_cmd({"k": "recall"}))
	_action(actions, "speed", PANEL_2, CYAN).pressed.connect(func() -> void:
		if _playing():
			sound.cue("beep")
			if world.wave_active():
				_toast_say("Normal speed during a wave")
			else:
				speed = 2 if speed == 1 else 1)
	_action(actions, "plan", PANEL_2, CYAN).pressed.connect(func() -> void:
		if _playing():
			sound.cue("beep")
			paused = not paused)
	var lift := _action(actions, "lift", ORANGE, Color.WHITE)
	lift.button_down.connect(func() -> void:
		if _playing() and world.liftoff < 0:
			_lift_hold = _now)
	lift.button_up.connect(func() -> void:
		if _lift_hold >= 0.0:
			_toast_say("Hold to lift off")
		_lift_hold = -1.0)

	_column.strip = _strip_box
	_column.stage = _stage
	_column.tray = _tray
	_column.notes = _notes
	_arrange()

	# The home screen: its picture fills the screen; its buttons keep to the
	# safe area.
	_home = Control.new()
	_home.set_anchors_preset(Control.PRESET_FULL_RECT)
	_home.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_home)
	var art := HomeArt.new()
	_home_art = art
	art.on_caw = func(double: bool) -> void:
		sound.cue("caw2" if double else "caw")
	_home.add_child(art)
	_home_ui = _stack(4)
	_home.add_child(_home_ui)
	# Wrapped words are first measured far too tall, and the stack would keep
	# that height, with its buttons off the foot of the screen.
	_home_ui.minimum_size_changed.connect(func() -> void: _place_home.call_deferred())

	# One overlay card for settings, help, upgrade picks and results.
	_overlay = Control.new()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.visible = false
	add_child(_overlay)
	var shade := ColorRect.new()
	shade.color = Color(0.03, 0.02, 0.08, 0.72)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.add_child(shade)
	_shade = shade
	var center := CenterContainer.new()
	_center = center
	center.minimum_size_changed.connect(func() -> void: _place_center.call_deferred())
	_overlay.add_child(center)
	var card := PanelContainer.new()
	var card_style := _box(PANEL, 4, 22)
	card_style.border_width_bottom = 10
	card_style.set_content_margin_all(16)
	card_style.content_margin_top = 18
	card_style.content_margin_bottom = 20
	card.add_theme_stylebox_override("panel", card_style)
	center.add_child(card)
	_card_panel = card
	_card_style = card_style
	_card = _stack(8)
	card.add_child(_card)


func _stat(kind: String) -> Label:
	var group := _row(2)
	group.add_child(Widgets.Icon.new(kind))
	var label := _label("0", 15, TEXT, true)
	group.add_child(label)
	return label


## A row that can be turned into a column.
static func _flex(gap: int) -> BoxContainer:
	var b := BoxContainer.new()
	b.add_theme_constant_override("separation", gap)
	return b


## Puts the strip's and tray's pieces together for the screen's shape and the
## player's hand. Left-handed, the pause button and the action row swap sides,
## so the hold-to-lift button sits under the left thumb.
func _arrange() -> void:
	var shape: int = _column.shape
	var lefty: bool = settings.lefty
	var pieces: Array[Control] = [_pause_button, _hull_group, _ore_label.get_parent(), _amber_label.get_parent(),
		_power_label.get_parent(), _time_label, _tremor_word, _tremor_bar, _job_row]
	for id: String in _actions:
		pieces.append(_actions[id].button)
	for piece in pieces:
		if piece.get_parent() != null:
			piece.get_parent().remove_child(piece)
	for box: Control in [_strip_rows, _actions_box]:
		for old in box.get_children():
			box.remove_child(old)
			old.queue_free()

	var hull := pieces[1]
	var ore := pieces[2]
	var amber := pieces[3]
	var power := pieces[4]
	var head := _row(10)
	_strip_rows.add_child(head)
	var rail := shape == PlayArea.RAIL
	var split := shape == PlayArea.SPLIT
	# The tray in a slim column, two buttons across.
	var slim := rail or shape == PlayArea.CORNER
	if rail:
		# A column: the clock beside the pause button, then one thing a line.
		_put(head, [_time_label, _pause_button] if lefty else [_pause_button, _time_label])
		_put(_strip_rows, [hull, ore, amber, power, _tremor_word, _tremor_bar])
	else:
		var rows := _stack(5)
		rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_put(head, [rows, _pause_button] if lefty else [_pause_button, rows])
		var stats := _row(10)
		rows.add_child(stats)
		if split:
			_put(stats, [hull, _time_label])
			stats = _row(18)
			rows.add_child(stats)
			_put(stats, [ore, amber, power])
		else:
			_put(stats, [hull, ore, amber, power, _time_label])
		var tremor := _row(10)
		rows.add_child(tremor)
		_put(tremor, [_tremor_word, _tremor_bar])
	_strip_rows.add_child(_job_row)

	_time_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL if rail else Control.SIZE_FILL
	_time_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER if rail else HORIZONTAL_ALIGNMENT_RIGHT
	_strip_rows.add_theme_constant_override("separation", 5 if rail else 3)
	_strip_style.content_margin_left = 8
	_strip_style.content_margin_right = 8 if rail else 12
	for side: String in ["left", "right"]:
		_strip_box.add_theme_constant_override("margin_" + side, 0 if rail else 10)
	_job_row.vertical = rail
	for job in _job_labels:
		job.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if rail else TextServer.AUTOWRAP_OFF
	var roomy := split and _column.size.y > 500.0
	var edge := 0 if slim else 4 if split and not roomy else 12
	_tray_style.content_margin_left = edge
	_tray_style.content_margin_right = edge

	_device_row.columns = 2 if slim else 4 if split else 8
	for id: String in _device_buttons:
		_device_buttons[id].custom_minimum_size.y = 60 if slim else 78 if roomy else 66
	for id: String in _actions:
		_actions[id].button.custom_minimum_size.y = 56 if roomy else 44
	var order: Array[String] = ["scan", "recall", "speed", "plan", "lift"]
	var rows_of := [order.slice(0, 2), order.slice(2, 4), order.slice(4)] if slim else [order]
	for ids: Array in rows_of:
		var row := _row(4 if slim or edge == 4 else 6)
		_actions_box.add_child(row)
		if lefty:
			ids.reverse()
		_put(row, ids.map(func(id: String) -> Control: return _actions[id].button))

	# With room beside the board the words move off it.
	for part: Control in [_says, _coach]:
		var home := _notes if split else _stage
		if part.get_parent() != home:
			part.reparent(home, false)
	_coach_for = 0.0
	_hud_for = []


static func _put(box: Container, pieces: Array) -> void:
	for piece: Control in pieces:
		box.add_child(piece)


func _device_button(def: Content.DeviceDef) -> Button:
	var b := Button.new()
	b.custom_minimum_size.y = 66
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.tooltip_text = def.hint
	_style_button(b, PANEL_2)
	var inside := _stack(0)
	inside.set_anchors_preset(Control.PRESET_FULL_RECT)
	inside.offset_top = 5
	inside.offset_bottom = -8
	inside.alignment = BoxContainer.ALIGNMENT_CENTER
	inside.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(inside)
	inside.add_child(Widgets.DeviceIcon.new(def.id, 28.0))
	var short := def.name
	for cut: String in [" turret", "Seismic ", " emitter", "Blast ", "Arc ", " vent", " beacon", " station"]:
		short = short.replace(cut, "")
	var name_label := _label(short.capitalize(), 12, TEXT, true)
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	inside.add_child(name_label)
	var cost := _row(0)
	cost.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	cost.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	cost.offset_right = -5
	cost.offset_top = 3
	cost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bolt := Widgets.Icon.new("power", 12.0)
	cost.add_child(bolt)
	var price := _label(str(def.power), 12, YELLOW, true)
	cost.add_child(price)
	_device_costs[def.id] = [bolt, price]
	b.add_child(cost)
	b.pressed.connect(_pick_device.bind(def.id))
	_device_buttons[def.id] = b
	return b


## Devices the current run can place, in tray order.
func tray_ids() -> Array[String]:
	var out: Array[String] = []
	for def in Content.devices:
		if world.can_use(def.id):
			out.append(def.id)
	return out


## Shows only the devices the player has unlocked.
func _fit_tray() -> void:
	for id: String in _device_buttons:
		_device_buttons[id].visible = world.can_use(id)


func _action(parent: Control, id: String, bg: Color, fill_color: Color) -> Button:
	var b := Button.new()
	b.custom_minimum_size.y = 44
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_button(b, bg)
	# The fill sits inside a mask shaped like the button's face, so its square
	# corners are cut to the button's rounded ones.
	var mask := Panel.new()
	var face := StyleBoxFlat.new()
	face.bg_color = Color.WHITE
	face.set_corner_radius_all(11)
	face.anti_aliasing = true
	mask.add_theme_stylebox_override("panel", face)
	mask.clip_children = CanvasItem.CLIP_CHILDREN_ONLY
	mask.set_anchors_preset(Control.PRESET_FULL_RECT)
	mask.offset_left = 3
	mask.offset_top = 3
	mask.offset_right = -3
	mask.offset_bottom = -6
	mask.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(mask)
	var bar := ColorRect.new()
	bar.color = Color(fill_color, 0.4)
	bar.size = Vector2.ZERO
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mask.add_child(bar)
	var label := _label("", 13, INK if id == "lift" else TEXT, true)
	label.set_anchors_preset(Control.PRESET_FULL_RECT)
	label.offset_bottom = -3
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	b.add_child(label)
	parent.add_child(b)
	_actions[id] = {"button": b, "label": label, "fill": bar, "mask": mask}
	return b


## The part of the screen clear of the notch or Dynamic Island, the home
## indicator and the rounded corners, in interface units.
func safe_area() -> Rect2:
	var full := Rect2(Vector2.ZERO, size)
	if _fake_insets == null:
		var args := OS.get_cmdline_user_args()
		var i := args.find("--safe-area")
		_fake_insets = false
		if i >= 0 and i + 1 < args.size():
			var parts := args[i + 1].split(",")
			if parts.size() == 4:
				_fake_insets = [float(parts[0]), float(parts[1]), float(parts[2]), float(parts[3])]
	if _fake_insets is Array:
		var f: Array = _fake_insets
		return Rect2(f[3], f[0], size.x - f[1] - f[3], size.y - f[0] - f[2])
	var window := Vector2(get_window().size)
	var safe := _safe_pixels()
	if window.x > 0.0 and window.y > 0.0 and safe.size.x > 0.0:
		var k := size.x / window.x
		return Rect2(safe.position * k, safe.size * k).intersection(full)
	return full


## The safe area in the window's own pixels, or an empty one where there is
## no such thing.
func _safe_pixels() -> Rect2:
	if _fake_fold != null:
		var f: Array = _fake_fold
		var window := Vector2(get_window().size)
		return Rect2(f[3], f[0], window.x - f[1] - f[3], window.y - f[0] - f[2])
	return Rect2(DisplayServer.get_display_safe_area()) if OS.has_feature("mobile") else Rect2()


## Stands in for a folding phone where there is none: the margins the system
## keeps, in points, top, right, bottom, left. A point is then one pixel.
var _fake_fold: Variant = null


## True on a phone that folds. Both of its screens are squarer than any other
## iPhone's, the outer one and the inner one it opens to; an iPad's is too.
func _folds() -> bool:
	if _fake_fold != null:
		return true
	if not OS.has_feature("ios"):
		return false
	var model := OS.get_environment("SIMULATOR_MODEL_IDENTIFIER")
	if model == "":
		model = OS.get_model_name()
	var px := Vector2(DisplayServer.screen_get_size())
	return not model.begins_with("iPad") and maxf(px.x, px.y) < minf(px.x, px.y) * TABLET_ASPECT


## The window in points, the measure Apple's own buttons are laid out in.
func _points() -> Vector2:
	var k := 1.0 if _fake_fold != null else maxf(1.0, DisplayServer.screen_get_scale())
	return Vector2(get_window().size) / k


## The canvas the interface is laid out on is 390 wide and 844 tall, and grows
## to fill the screen. On a phone wider than that for its height (an iPhone SE)
## it would grow sideways and every word would shrink by a fifth, so there it
## is made shorter instead. Tablets keep the full height: their text is large.
const CANVAS := Vector2i(390, 844)
const TABLET_ASPECT := 1.6
## A folding phone is held either way up, so there the canvas follows the
## points of whichever screen it is on. The inner screen is over 600 points
## across and gets everything this much larger than Apple's standard size.
const OPEN_ACROSS := 600.0
const OPEN_SCALE := 1.125


func _fit_canvas() -> void:
	var window := get_window()
	var want := CANVAS
	if _folds():
		var points := _points()
		var k := OPEN_SCALE
		if minf(points.x, points.y) < OPEN_ACROSS:
			# Closed: standard size, or the little less that keeps the strip
			# and tray as wide as on any phone.
			var clear := _safe_pixels().size.x * points.x / maxf(1.0, window.size.x)
			k = clampf(clear / CANVAS.x, 0.9, 1.0)
		want = Vector2i((points / k).round())
	else:
		var aspect := float(window.size.y) / maxf(1.0, window.size.x)
		if aspect >= TABLET_ASPECT:
			want.y = mini(CANVAS.y, roundi(CANVAS.x * aspect))
	if window.content_scale_size != want:
		window.content_scale_size = want


## Keeps the interface inside the safe area: in a centered column, or on a
## folding phone's larger or wider screen beside the board (see PlayArea). The
## sky behind it fills the whole screen.
func _layout() -> void:
	_fit_canvas()
	var area := safe_area()
	# Phones with a home indicator already leave room at the bottom; others
	# get a little so the buttons do not touch the edge.
	if size.y - area.end.y < 6.0:
		area.size.y -= 6.0
	var shape := PlayArea.STACK
	var open := false
	if _folds():
		var points := _points()
		open = minf(points.x, points.y) >= OPEN_ACROSS
		shape = PlayArea.SPLIT if points.x > points.y else PlayArea.RAIL if open else PlayArea.CORNER
	# The room for the home screen's buttons and for cards.
	var page := area
	_home_art.middle = 0.5
	if shape == PlayArea.STACK:
		var width := minf(area.size.x, MAX_WIDTH)
		_column.position = Vector2(area.position.x + (area.size.x - width) / 2.0, area.position.y)
		_column.size = Vector2(width, area.size.y)
	else:
		_column.position = area.position
		_column.size = area.size
	_column.clock = 0.0
	if shape == PlayArea.CORNER or shape == PlayArea.RAIL:
		# A little air between the column of buttons and the edge of the glass.
		var left := maxf(area.position.x, 8.0)
		var right := size.x - 8.0
		if shape == PlayArea.CORNER:
			_column.clock = maxf(0.0, right - area.end.x)
		_column.position.x = left
		_column.size.x = right - left
	if shape == PlayArea.SPLIT:
		if open:
			# The pages meet at the fold, in the middle of the glass, and stay
			# clear of it.
			_column.gap = 20.0
			var fold := size.x / 2.0
			_column.page = (area.end.x - fold if settings.lefty else fold - area.position.x) - _column.gap / 2.0
		else:
			# As wide as the board can use, and the rest for the buttons.
			_column.gap = 6.0
			_column.page = ceilf(area.size.y * Board.W / Board.VIEW_ROWS)
		page = Rect2(area.position + Vector2(0.0 if settings.lefty else _column.page + _column.gap, 0.0),
			Vector2(area.size.x - _column.page - _column.gap, area.size.y))
		_home_art.middle = (area.position.x + _column.page / 2.0) / size.x
		if settings.lefty:
			_home_art.middle = 1.0 - (size.x - area.end.x + _column.page / 2.0) / size.x
	if shape != _column.shape or settings.lefty != _column.lefty:
		# A line being drawn would jump with the board.
		_pointer_up(true)
		_column.shape = shape
		_column.lefty = settings.lefty
		_arrange()
	_column.queue_sort()
	if shape == PlayArea.CORNER:
		# The clock keeps the buttons off the middle, and the picture follows.
		_home_art.middle = page.get_center().x / size.x
	var across := minf(page.size.x, MAX_WIDTH)
	_home_at = Rect2(page.position.x + (page.size.x - across) / 2.0 + 10.0, page.position.y + 6.0, across - 20.0, page.size.y - 6.0)
	_place_home()
	# A closed phone on its side has too narrow a page for a card.
	_center_at = area if page.size.x < CANVAS.x - 20.0 else page
	_place_center()
	_card.custom_minimum_size.x = minf(388.0, minf(_center_at.size.x, MAX_WIDTH) - 68.0)
	if _overlay_kind != "":
		_refit_card()
	if _open_was != null and _open_was != open:
		# Folded or opened in the middle of a drop: the rock has just moved
		# under the player's hands.
		_hold_run()
	_open_was = open


## Whether a folding phone was open when last laid out; null before that.
var _open_was: Variant = null


## Lets a folding phone turn its screen. Every other device stays upright, as
## the app's own settings say; tools/fold_hook.cpp makes this possible.
func _allow_turning() -> void:
	if OS.has_feature("ios") and _folds():
		DisplayServer.screen_set_orientation(DisplayServer.SCREEN_SENSOR)


## Where the home screen's buttons go.
var _home_at := Rect2()


func _place_home() -> void:
	_home_ui.position = _home_at.position
	_home_ui.size = _home_at.size


## The room a card is centered in.
var _center_at := Rect2()


## A card taller than the screen stretches the box it is centered in, and the
## box would keep that height, and so sit too low, once the card is made to
## scroll. So it is set again whenever the card's height changes.
func _place_center() -> void:
	_center.position = _center_at.position
	_center.size = _center_at.size


# ---------------------------------------------------------------------- input

func _playing() -> bool:
	return screen == "play" and world.phase == "play" and _overlay_kind == ""


## Tap a tile then a device, or a device then a tile. Both orders work.
func _pick_device(id: String) -> void:
	if screen != "play":
		return
	sound.cue("beep")
	var w := world
	var sel := board.selected
	if sel >= 0 and w.device_at[sel] < 0:
		var err := w.place_error(sel, id)
		if err != "":
			_toast_say(err)
			return
		_cmd({"k": "place", "tile": sel, "dev": id})
		board.selected = -1
		board.armed = ""
		return
	board.armed = "" if board.armed == id else id
	if board.armed != "":
		_toast_say("%s: tap a tunnel tile" % Content.device(id).name)


func _on_board_input(ev: InputEvent) -> void:
	if screen == "over":
		return
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		if ev.pressed:
			_pointer_down(ev.position)
		else:
			_pointer_up(false)
	elif ev is InputEventMouseMotion and _ptr != null:
		_pointer_move(ev.position)


func _unhandled_key_input(ev: InputEvent) -> void:
	if screen != "play" or not ev.pressed or ev.echo:
		return
	var key: int = ev.keycode
	if key == KEY_P:
		if _overlay_kind == "menu":
			_hide_overlay()
		elif _overlay_kind == "":
			_show_menu()
		return
	if _overlay_kind != "":
		return
	if board.landing >= 0.0:
		board.land_now()
		return
	if key == KEY_SPACE:
		paused = not paused
	elif key >= KEY_1 and key < KEY_1 + tray_ids().size():
		_pick_device(tray_ids()[key - KEY_1])
	elif key == KEY_S:
		_cmd({"k": "scan"})
	elif key == KEY_R:
		_cmd({"k": "recall"})
	elif key == KEY_ESCAPE:
		board.armed = ""
		board.selected = -1


func _pointer_down(at: Vector2) -> void:
	if not _playing() or _ptr != null:
		return
	_ptr = {
		"at": at, "moved": false, "fired": false, "dead": false, "since": _now, "cut": _cut_landing,
		"touch": DisplayServer.is_touchscreen_available(),
	}


func _pointer_move(at: Vector2) -> void:
	var ptr: Dictionary = _ptr
	if not ptr.moved and at.distance_to(ptr.at) > 7.0:
		ptr.moved = true
		board.hold_ring = {}
		if not ptr.fired:
			_start_stroke(ptr)
	if ptr.moved and not ptr.dead and not ptr.fired:
		var t := board.to_tile(at)
		_extend_stroke(floori(t.x), floori(t.y))
		board.loupe = null
		if ptr.touch and settings.loupe and not board.stroke.is_empty():
			var head: int = board.stroke[board.stroke.size() - 1]
			board.loupe = {"tile": Vector2(head % C.W + 0.5, head / C.W + 0.5), "at": at}


func _pointer_up(cancelled: bool) -> void:
	if _ptr == null:
		return
	var ptr: Dictionary = _ptr
	_ptr = null
	var drawn := board.stroke
	board.stroke = []
	board.loupe = null
	board.hold_ring = {}
	if cancelled or ptr.fired or (ptr.cut and not ptr.moved):
		return
	if ptr.moved:
		if drawn.size() > 1:
			_cmd({"k": "plan", "tiles": drawn})
			board.selected = -1
			board.armed = ""
			if not world.plan.is_empty():
				_hint("plan", "Tap a dotted tile to call it off")
	else:
		_tap(ptr.at)


## A stroke may start on a connected tunnel tile or on an existing plan.
func _is_anchor(tile: int) -> bool:
	return (world.tiles[tile] == C.OPEN and world.is_connected_tile(tile)) or world.planned[tile] > 0


## The tile nearest a point on the board that passes a test, or -1.
func _snap(at: Vector2, radius: float, ok: Callable) -> int:
	var p := board.to_tile(at)
	var best := -1
	var best_d := radius * radius
	var r := ceili(radius)
	for y in range(floori(p.y) - r, floori(p.y) + r + 1):
		for x in range(floori(p.x) - r, floori(p.x) + r + 1):
			if not C.in_bounds(x, y):
				continue
			var d := Vector2(x + 0.5, y + 0.5).distance_squared_to(p)
			if d < best_d and ok.call(y * C.W + x):
				best_d = d
				best = y * C.W + x
	return best


func _start_stroke(ptr: Dictionary) -> void:
	# Fingers are imprecise: begin from the nearest tunnel or plan tile.
	var anchor := _snap(ptr.at, 2.6, _is_anchor)
	if anchor < 0:
		ptr.dead = true
		_toast_say("Start from a tunnel")
		return
	board.stroke = [anchor]
	var p := board.to_tile(ptr.at)
	_extend_stroke(floori(p.x), floori(p.y))


## Grows the stroke one grid step at a time toward a target cell.
func _extend_stroke(tx: int, ty: int) -> void:
	var line := board.stroke
	var w := world
	if line.is_empty():
		return
	tx = clampi(tx, 0, C.W - 1)
	ty = clampi(ty, 0, C.H - 1)
	for guard in 120:
		var last := line[line.size() - 1]
		var dx := tx - last % C.W
		var dy := ty - last / C.W
		if dx == 0 and dy == 0:
			break
		var next := last + signi(dx) if absi(dx) >= absi(dy) else last + signi(dy) * C.W
		if line.size() >= 2 and next == line[line.size() - 2]:
			line.pop_back()  # Dragging back along the path erases it.
			continue
		var seen := line.find(next)
		if seen >= 0:
			line.resize(seen + 1)
			continue
		if next < 0 or next >= C.N or w.tiles[next] == C.VOID or (w.tiles[next] == C.NEST and w.revealed[next] != 0):
			break
		if line.size() >= 240:
			break
		line.append(next)


func _tap(at: Vector2) -> void:
	var w := world
	if board.armed != "":
		var dev := board.armed
		var tile := _snap(at, 1.6, func(t: int) -> bool: return w.place_error(t, dev) == "")
		if tile >= 0:
			_cmd({"k": "place", "tile": tile, "dev": dev})
			board.armed = ""
			board.selected = -1
			if world.device_at[tile] >= 0:
				_hint("device", "Hold a device to take it back, power and all")
		else:
			var p := board.to_tile(at)
			var why := "Needs an open tunnel"
			if C.in_bounds(floori(p.x), floori(p.y)):
				why = w.place_error(floori(p.y) * C.W + floori(p.x), dev)
			_toast_say(why if why != "" else "Needs an open tunnel")
		return
	var device := _snap(at, 1.1, func(t: int) -> bool: return w.device_at[t] >= 0)
	if device >= 0:
		board.selected = -1 if board.selected == device else device
		return
	var planned := _snap(at, 0.9, func(t: int) -> bool: return w.planned[t] > 0 or w.fills.has(t))
	if planned >= 0:
		_cmd({"k": "cancel", "tile": planned})
		return
	var open := _snap(at, 1.3, func(t: int) -> bool:
		return w.tiles[t] == C.OPEN and w.is_connected_tile(t) and w.nest_at[t] < 0 and t != w.entrance)
	board.selected = open if open >= 0 and open != board.selected else -1


## The ghost finger's path: down from the shaft through rock, then aside.
static func _demo_path(w: World) -> PackedVector2Array:
	var out := PackedVector2Array()
	var at := w.entrance
	out.append(Vector2(at % C.W + 0.5, at / C.W + 0.5))
	for d: int in [2, 2, 2, 2, 2, 2, 2, 2, 1, 1, 1, 1, 1]:
		var next := C.nb(at, d)
		if next < 0 or w.tiles[next] == C.VOID:
			break
		at = next
		out.append(Vector2(at % C.W + 0.5, at / C.W + 0.5))
	return out


## A finger held still. On a device, a ring fills round it and the device
## comes off once it is full; let go early and nothing happens. Elsewhere, a
## long press asks the drill to backfill the tunnel.
func _hold(held: float) -> void:
	var w := world
	var device := _snap(_ptr.at, 1.1, func(t: int) -> bool: return w.device_at[t] >= 0)
	if device < 0:
		board.hold_ring = {}
		if held >= LONG_PRESS:
			_long_press_fill()
		return
	if held < HOLD_SHOW:
		return
	if held < REMOVE_HOLD:
		board.hold_ring = {"tile": device, "frac": (held - HOLD_SHOW) / (REMOVE_HOLD - HOLD_SHOW)}
		return
	_ptr.fired = true
	board.hold_ring = {}
	_cmd({"k": "remove", "tile": device})
	board.selected = -1
	haptics.pulse(30, 0.6)
	_toast_say("Removed. Power refunded")


## Backfill: a long press on a tunnel has the drill fill it with rubble.
func _long_press_fill() -> void:
	var w := world
	if w.mods.backfill == 0:
		return
	var tile := _snap(_ptr.at, 1.1, func(t: int) -> bool: return w.fill_error(t) == "" and not w.fills.has(t))
	_ptr.fired = true
	if tile < 0:
		var p := board.to_tile(_ptr.at)
		var why := "Needs an open tunnel"
		if C.in_bounds(floori(p.x), floori(p.y)):
			var at := floori(p.y) * C.W + floori(p.x)
			if not w.fills.has(at):
				why = w.fill_error(at)
		_toast_say(why if why != "" else "Needs an open tunnel")
		return
	_cmd({"k": "fill", "tile": tile})
	board.selected = -1
	_toast_say("The drill will fill it with rubble")


# ------------------------------------------------------------------- overlays

func _open_overlay(kind: String) -> void:
	_overlay_kind = kind
	_keep_on_screen.call_deferred()
	for child in _card.get_children():
		_card.remove_child(child)
		child.queue_free()
	_tallies.clear()
	_overlay.visible = true
	# The results float straight over space, with no card or shade behind.
	var bare := kind == "over"
	_shade.visible = not bare
	_card_panel.add_theme_stylebox_override("panel", _bare_style() if bare else _card_style)


static func _bare_style() -> StyleBoxEmpty:
	var s := StyleBoxEmpty.new()
	s.set_content_margin_all(16)
	return s


func _hide_overlay() -> void:
	_overlay_kind = ""
	_overlay.visible = false


func _big_button(text: String, alt: bool = false) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size.y = 46 if alt else 56
	b.add_theme_font_size_override("font_size", _tx(15) if alt else 20)
	_style_button(b, PANEL_2 if alt else ORANGE, TEXT if alt else INK, 3, 16)
	return b


func _option(text: String, lit: bool, enabled: bool = true) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size.y = 44
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_size_override("font_size", _tx(14))
	_style_button(b, CYAN if lit else PANEL_2, INK if lit else TEXT, 2, 12)
	b.disabled = not enabled
	b.modulate.a = 1.0 if enabled else 0.4
	return b


## The home screen: the picture, the name, and what to do next.
func _show_home() -> void:
	screen = "home"
	_day_shown = Progress.today()
	board.reset()
	_hide_overlay()
	_home.visible = true
	for child in _home_ui.get_children():
		_home_ui.remove_child(child)
		child.queue_free()

	var top := _row(0)
	_home_ui.add_child(top)
	var gear := _round_button("gear", "Settings")
	gear.pressed.connect(func() -> void:
		sound.cue("beep")
		_show_settings())
	top.add_child(gear)
	if int(meta.runs) > 0:
		var between := Control.new()
		between.custom_minimum_size.x = 8
		between.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top.add_child(between)
		var medal := _round_button("medal", "Mastery")
		medal.pressed.connect(func() -> void:
			sound.cue("beep")
			_show_mastery(_show_home))
		top.add_child(medal)
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(gap)
	if center.present():
		var cup := _round_button("cup", "Game Center")
		cup.pressed.connect(func() -> void:
			sound.cue("beep")
			_open_center())
		top.add_child(cup)
		var space := Control.new()
		space.custom_minimum_size.x = 8
		space.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top.add_child(space)
	var help := _round_button("help", "How to play")
	help.pressed.connect(func() -> void:
		sound.cue("beep")
		_show_help())
	top.add_child(help)

	var logo := _centered("DRILLBOT", 54, YELLOW)
	logo.add_theme_color_override("font_outline_color", INK)
	logo.add_theme_constant_override("outline_size", 12)
	logo.add_theme_color_override("font_shadow_color", ORANGE)
	logo.add_theme_constant_override("shadow_offset_x", 0)
	logo.add_theme_constant_override("shadow_offset_y", 5)
	logo.add_theme_constant_override("shadow_outline_size", 12)
	_home_ui.add_child(logo)

	var room := Control.new()
	room.size_flags_vertical = Control.SIZE_EXPAND_FILL
	room.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_home_ui.add_child(room)

	var buttons := _stack(8)
	var pad := MarginContainer.new()
	for side: String in ["left", "right"]:
		pad.add_theme_constant_override("margin_" + side, 22)
	pad.add_child(buttons)
	_home_ui.add_child(pad)
	if _saved_run != null:
		var resume := _big_button("Resume run")
		resume.pressed.connect(func() -> void:
			sound.cue("beep")
			_resume_saved())
		_replay_ahead()
		buttons.add_child(resume)
		var drop := _big_button("New drop", true)
		drop.pressed.connect(func() -> void:
			sound.cue("beep")
			_show_drop())
		buttons.add_child(drop)
	else:
		var start := _big_button("Start run")
		start.pressed.connect(func() -> void:
			sound.cue("beep")
			_show_drop())
		buttons.add_child(start)
	if int(meta.runs) > 0:
		buttons.add_child(_workshop_button())
		var today := Progress.today()
		var daily_word := "Daily rock" if Progress.daily_open(meta, today) else "Daily rock  ·  done"
		if not Progress.full_game(meta):
			daily_word = "Daily rock  ·  full game"
		var daily := _big_button(daily_word, true)
		daily.set_meta("daily", true)
		daily.pressed.connect(func() -> void:
			sound.cue("beep")
			_show_daily())
		buttons.add_child(daily)
	var runs := int(meta.runs)
	_home_art.kind = String(meta.rig)
	var fine := "Dig for ore. Lift off before the rock wakes up."
	if runs > 0:
		fine = "{ore}%d banked over %d %s  ·  best haul {ore}%d" % [meta.bank, runs, "drop" if runs == 1 else "drops", meta.best]
	elif _save_rejected:
		fine = "The save file was changed outside the game, so progress starts again."
	if _run_voided:
		buttons.add_child(_centered("This update changed the rocks, so your unfinished run was called off. Any stakes are back.", 12, ORANGE))
	buttons.add_child(_icons(fine, 12, DIM))


func _round_button(icon: String, tip: String) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(46, 46)
	b.tooltip_text = tip
	b.set_meta("icon", icon)
	_style_button(b, PANEL_2, TEXT, 3, 23)
	var mark := Widgets.Icon.new(icon, 26.0)
	mark.position = Vector2(10, 7)
	b.add_child(mark)
	return b


## Settings: the switches, purchases, a fresh start and the credits.
func _show_settings() -> void:
	_open_overlay("settings")
	_card.add_child(_centered("Settings", 26, YELLOW))
	for group: Array in SETTING_GROUPS:
		_card.add_child(_label(String(group[0]), 13, DIM))
		_settings(_redraw_settings, group[1])
	var note := _label("What each one does is under ? on the home screen.", 12, DIM, true)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_card.add_child(note)
	_card.add_child(_label("Purchases", 13, DIM))
	var buys := _row(8)
	_card.add_child(buys)
	if not Progress.full_game(meta):
		var full := _option("Full game  ·  %s" % store.price, true)
		full.pressed.connect(func() -> void:
			if _dragged:
				return
			sound.cue("beep")
			_show_unlock(_show_settings))
		buys.add_child(full)
	var restore := _option("Restore purchases", false, not store.busy)
	restore.pressed.connect(func() -> void:
		if _dragged:
			return
		sound.cue("beep")
		_store_note = ""
		store.restore()
		_show_unlock(_show_settings))
	buys.add_child(restore)
	_card.add_child(_label("Progress", 13, DIM))
	var reset := _big_button("Reset progress", true)
	for state: String in ["font_color", "font_hover_color", "font_pressed_color"]:
		reset.add_theme_color_override(state, RED)
	reset.pressed.connect(func() -> void:
		if _dragged:
			return
		sound.cue("beep")
		_confirm_reset())
	_card.add_child(reset)
	_card.add_child(_label("About", 13, DIM))
	var about := _big_button("Credits and licenses", true)
	about.pressed.connect(func() -> void:
		if _dragged:
			return
		sound.cue("beep")
		_keep_scroll()
		_show_credits())
	_card.add_child(about)
	var back := _big_button("Back", true)
	back.pressed.connect(func() -> void:
		sound.cue("beep")
		_show_home())
	_card.add_child(back)
	_fit_scroll(_scroll_middle(), _settings_keep)
	_settings_keep = 0


## Redraws settings after a change, keeping the list where it was scrolled.
func _redraw_settings() -> void:
	_keep_scroll()
	_show_settings()


## Notes where settings are scrolled, for when they are drawn next.
func _keep_scroll() -> void:
	for sc in _card.find_children("*", "ScrollContainer", true, false):
		_settings_keep = (sc as ScrollContainer).scroll_vertical


## Who made the game and what it is built with. Each row opens the notice that
## must come with every copy.
func _show_credits() -> void:
	_open_overlay("credits")
	_card.add_child(_centered("Credits and licenses", 24, YELLOW))
	_card.add_child(_centered("DrillBot, an original game by wph", 15, TEXT))
	_card.add_child(_centered("Made with Godot Engine  ·  godotengine.org", 13, DIM))
	_card.add_child(_label("Tap for the full notice", 13, DIM))
	_notice_row("Godot Engine", func() -> Array: return [Credits.reflow(Engine.get_license_text())])
	_notice_row("Parts inside Godot", func() -> Array:
		var texts: Array = Credits.parts()
		var full := Credits.part_licenses()
		for id: String in full:
			texts.append(id + "\n\n" + Credits.reflow(String(full[id])))
		return texts)
	_notice_row("GodotApplePlugins", func() -> Array: return [Credits.reflow(Credits.license("plugins"))])
	_notice_row("SwiftGodot", func() -> Array: return [Credits.reflow(Credits.license("swiftgodot"))])
	_notice_row("Nunito, the lettering", func() -> Array: return [Credits.reflow(Credits.license("nunito"))])
	var back := _big_button("Back", true)
	back.pressed.connect(func() -> void:
		sound.cue("beep")
		_show_settings())
	_card.add_child(back)
	_fit_scroll(_scroll_middle())


func _notice_row(title: String, texts: Callable) -> void:
	var b := _big_button(title, true)
	b.set_meta("notice", title)
	b.pressed.connect(func() -> void:
		if _dragged:
			return
		sound.cue("beep")
		_show_notice(title, texts.call()))
	_card.add_child(b)


## One notice in full. The engine's is very long, so it is laid out a piece a
## frame; laid out at once, it would hold up the game.
func _show_notice(title: String, texts: Array) -> void:
	_open_overlay("notice")
	_card.add_child(_centered(title, 22, YELLOW))
	var list := _stack(16)
	_card.add_child(list)
	_notice_text(list, String(texts[0]))
	var back := _big_button("Back", true)
	back.pressed.connect(func() -> void:
		sound.cue("beep")
		_show_credits())
	_card.add_child(back)
	_fit_scroll(_scroll_middle())
	for text: String in texts.slice(1):
		await get_tree().process_frame
		if not is_instance_valid(list) or not list.is_inside_tree():
			return
		_notice_text(list, text)


func _notice_text(list: Control, text: String) -> void:
	var words := _label(text, 12, DIM)
	words.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	list.add_child(words)


## Gives a list that is always taller than the screen the height left by the
## rest of its card, which is `less`.
func _fill_scroll(scroll: ScrollContainer, less: float) -> void:
	scroll.set_meta("less", less)
	if _folds():
		less += 4.0
	scroll.custom_minimum_size.y = maxf(120.0, safe_area().size.y - less)


## Fits the open card to a screen that has just changed shape.
func _refit_card() -> void:
	for scroll: ScrollContainer in _card.find_children("*", "ScrollContainer", true, false):
		if scroll.has_meta("less"):
			_fill_scroll(scroll, float(scroll.get_meta("less")))
		else:
			_fit_scroll(scroll, scroll.scroll_vertical)
	_keep_on_screen()


## A card taller than a short, wide screen, with nothing on it that scrolls,
## is made to: all but its title and the buttons at its foot.
func _keep_on_screen() -> void:
	var kind := _overlay_kind
	await get_tree().process_frame
	await get_tree().process_frame
	if kind == "" or kind != _overlay_kind or _card_panel.get_combined_minimum_size().y <= safe_area().size.y:
		return
	if not _card.find_children("*", "ScrollContainer", true, false).is_empty():
		return
	var kids := _card.get_children()
	var foot := 0
	while foot < 2 and foot < kids.size() - 2 and kids[-1 - foot] is Button:
		foot += 1
	_fit_scroll(_scroll_middle(1, foot))


## Moves everything on the card between its title and its last button into a
## list that scrolls when the card is taller than the screen.
func _scroll_middle(top: int = 1, foot: int = 1) -> ScrollContainer:
	var kids := _card.get_children()
	if kids.size() <= top + foot:
		return null
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var list := _stack(8)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	for i in range(top, kids.size() - foot):
		_card.remove_child(kids[i])
		list.add_child(kids[i])
	_card.add_child(scroll)
	_card.move_child(scroll, top)
	_drag_scroll(scroll, list)
	return scroll


func _confirm_reset() -> void:
	_open_overlay("reset")
	_card.add_child(_centered("Start over?", 26, RED))
	_card.add_child(_centered(
		"This erases your banked ore, everything bought in the workshop, paint, mastery, unlocked rocks and hazard levels, contracts and any run in progress. Settings and the full game stay. It cannot be undone.",
		14, TEXT))
	var erase := _big_button("Erase all progress")
	_style_button(erase, RED, INK, 3, 16)
	erase.pressed.connect(func() -> void:
		sound.cue("lost")
		reset_progress()
		_show_home())
	_card.add_child(erase)
	var keep := _big_button("Keep my progress", true)
	keep.pressed.connect(func() -> void:
		sound.cue("beep")
		_show_settings())
	_card.add_child(keep)


## Back to a new player's state. Settings are kept.
func reset_progress() -> void:
	if _saved_run != null and not _fresh:
		RunLog.save(RunLog.abandoned(_saved_run))
	# The full game was paid for, so it outlives a fresh start.
	var owned := Progress.full_game(meta)
	meta = Progress.fresh()
	if owned:
		Progress.own_full_game(meta)
	_saved_run = null
	_save_rejected = false
	_save()


## How to play, in short sections. Long enough to scroll on a phone.
func _show_help() -> void:
	_open_overlay("help")
	_card.add_child(_centered("How to play", 26, YELLOW))
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_fill_scroll(scroll, 190.0)
	_card.add_child(scroll)
	var body := _stack(6)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(body)
	var lift_secs := 15
	var sections := [
		["The job", [
			"Dig ore out of the asteroid and [color=#ffd23f]lift off[/color] with it before the window closes. Ore counts once a hauler carries it into the rig's hold.",
		]],
		["The daily rock", [
			"Each day brings one rock, rig and twist, the same for everyone, flown with every device and no workshop parts. You get one try; the ore banks as usual. Fly it on days in a row to build a streak. A new rock arrives at midnight UTC, the same moment everywhere.",
			"Signed in to Game Center, your haul goes on that day's leaderboard. The trophy on the home screen opens it.",
		]],
		["Digging", [
			"[color=#ffd23f]Drag[/color] from the shaft or any tunnel to plan a tunnel. The drill digs it, and the hauler fetches the ore behind it.",
			"Drag back along a plan to erase it. Hard rock is slow. [color=#ffd23f]Scan[/color] shows the ore, gas and nests around your tunnels.",
		]],
		["Tremor and nests", [
			"Every tile dug shakes the rock. At each mark on the [color=#5ff0c0]tremor[/color] meter the nest nearest your drill wakes, and its brood climbs your tunnels to the rig.",
			"Sleepers walk only where you dug, so your tunnels are their roads. Make the roads long, and make them pass your devices.",
			"Sleepers run 50% faster down long straight tunnels. A bend in the road slows them again.",
			"Borers dig their own way in. A brood guard stays in its nest unless you go near it.",
			"The broken ring marks the core, which holds the boss. It wakes last, or when you dig into it. On a Hollow rock it is a [color=#ff8cc6]bore worm[/color]: it digs wide loops before it comes up, and a pink line shows its way. Put devices on that line.",
			"On an [color=#cfe4ff]Ice[/color] rock it is the [color=#8af7ea]rime queen[/color]: every tunnel she walks freezes shut behind her. Bots cut off from the rig are lost, so give your far tunnels a second way back.",
			"On a [color=#ff8a4a]Lava[/color] rock it is the [color=#ff7a3a]cinder mother[/color]: every few seconds she bursts a lava pocket beside a tunnel near her, and the tunnels below it flood. Lava does not burn her. Scan, keep bots and devices out from under pockets on her way, or open those pockets yourself before she comes.",
			"On a [color=#ff8a4a]Lava[/color] rock, scan before you dig. Opening a lava pocket floods a few tiles of tunnel below it: loose ore there is lost, a bot there is lost, sleepers there burn. The lava cools after 12 seconds.",
			"On a [color=#a9d4ff]Tide[/color] rock, water rises from the bottom a row at a time and surges at every tremor mark. Bots and devices it reaches are lost, and rock under it cannot be dug, so mine deep first and climb. Sleepers wade through it at half speed.",
			"Its core holds the [color=#4fc8ff]undertow[/color]: slow on rock, fast in water, and the water heals it. Meet it high, on dry rock.",
			"A [color=#ffd27a]Hive[/color] rock has one giant nest. It wakes a stage at every tremor mark and goes back to sleep when that brood is dead; its boss comes out in the last stage.",
		]],
		["Devices", [
			"[color=#ffd23f]Tap a tunnel tile, then a device.[/color] Each device costs power. Tap a placed device to remove it and get its power back.",
			"Your own bots pass through a [color=#ffd23f]blast door[/color]; most sleepers have to chew through it.",
		]],
		["Waves and upgrades", [
			"Clear a nest's wave to pick an upgrade. Amber from cleared nests rerolls the offer or takes two.",
			"[color=#d59cff]Relics[/color] are rare and change a rule; at most one turns up in a hand. With [color=#ffd23f]Backfill[/color], long-press a tunnel and the drill fills it with rubble; tap the mark to call it off.",
		]],
		["Leaving", [
			"[color=#ffd23f]Hold Lift off[/color]. The rig needs %d seconds to launch and must survive them." % lift_secs,
			"If the hull breaks, the escape pod keeps a quarter of the hold. If the window closes, an emergency launch keeps the same. At hazard 5 both keep only a tenth.",
		]],
		["Buttons", [
			"[color=#ffd23f]Recall[/color] calls the drill home. [color=#ffd23f]2×[/color] speeds up quiet stretches. [color=#ffd23f]Plan[/color] stops time so you can draw and build.",
		]],
		["Between drops", [
			"Spend banked ore in the [color=#ffd23f]workshop[/color]. Take a [color=#ffd23f]contract[/color] by staking ore or amber; meet it and win back more. Clear a core nest to open the next hazard level; hazard 2 also opens if you clear 3 nests and lift off.",
			"Clearing a rock's core also fills its row on the [color=#ffd23f]mastery[/color] card, up to that hazard level. A full row earns that rock's paint job, and a full card earns one more. Other paint costs ore in the workshop's [color=#ffd23f]paint shop[/color]. Paint is only for looks.",
		]],
		["Rigs", _rig_help()],
		["Settings", [
			"[color=#ffd23f]Sound[/color] is the effects and the rock around you; [color=#ffd23f]Music[/color] is on its own switch. The music tells you things: drums come in while a brood is out, brass while the core is awake.",
			"[color=#ffd23f]Magnifier[/color] shows the tiles under your finger while you draw. [color=#ffd23f]Slower game[/color] runs the rock at three quarters of its speed, so the window lasts longer in real time; double speed then runs at one and a half. [color=#ffd23f]Left-handed[/color] puts Lift off on the left and the pause button on the right.",
			"[color=#ffd23f]Steady routes[/color] keeps a waking nest's road on screen instead of flashing it. [color=#ffd23f]Less motion[/color] stops the shaking and skips the landing and the flight off the rock. [color=#ffd23f]High contrast[/color] draws plain dark rock, hatched hard rock, brighter tunnels, ringed ore and a pale halo under every sleeper. [color=#ffd23f]Larger text[/color] makes the cards' small text bigger.",
		]],
	]
	for section: Array in sections:
		body.add_child(_label(String(section[0]), 15, ORANGE))
		for line: String in section[1]:
			body.add_child(_rich(line))
	body.add_child(_label("The devices", 15, ORANGE))
	for def in Content.devices:
		var row := _row(10)
		row.add_child(Widgets.DeviceIcon.new(def.id, 30.0))
		var owned: bool = meta.devices.has(def.id)
		var about := _rich("[color=#ffd23f]%s[/color]  " % def.name)
		about.add_image(Widgets.icon_texture("power"), 16, 16, Color.WHITE, INLINE_ALIGNMENT_CENTER)
		about.append_text("%d. %s%s" % [def.power, def.hint, "" if owned else " [color=#a79fc9](in the workshop)[/color]"])
		row.add_child(about)
		body.add_child(row)
	_drag_scroll(scroll, body)
	var guide := _big_button("Play the guided drop", true)
	guide.pressed.connect(func() -> void:
		sound.cue("beep")
		_give_up_first(func() -> void:
			_guide_again = true
			_start_drop(-1, "iron")))
	_card.add_child(guide)
	var back := _big_button("Back", true)
	back.pressed.connect(func() -> void:
		sound.cue("beep")
		_show_home())
	_card.add_child(back)


## Lets a list scroll by dragging anywhere on it, rows and buttons included.
## A ScrollContainer only drags from its bare background, and the rows cover
## that, so the list does it here; the container then only clips and shows
## the bar.
func _drag_scroll(scroll: ScrollContainer, list: Control) -> void:
	scroll.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pass_clicks(list)
	list.gui_input.connect(_on_list_drag.bind(scroll))


## Rows and buttons still take their taps, and pass them on to the list.
func _pass_clicks(c: Control) -> void:
	if c.mouse_filter == Control.MOUSE_FILTER_STOP:
		c.mouse_filter = Control.MOUSE_FILTER_PASS
	for k in c.get_children():
		if k is Control:
			_pass_clicks(k)


func _on_list_drag(ev: InputEvent, scroll: ScrollContainer) -> void:
	var mb := ev as InputEventMouseButton
	if mb != null:
		if mb.pressed and (mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			scroll.scroll_vertical += 48 if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN else -48
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				if _glide != null:
					_glide.kill()
				_drag_y = mb.global_position.y
				_drag_top = scroll.scroll_vertical
				_drag_speed = 0.0
				_dragged = false
			else:
				_drag_y = -1.0
				# A flick keeps the list gliding for a moment.
				if _dragged and absf(_drag_speed) > 150.0:
					_glide = create_tween()
					_glide.tween_property(scroll, "scroll_vertical", scroll.scroll_vertical - int(_drag_speed * 0.3), 0.5) \
						.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		return
	var mm := ev as InputEventMouseMotion
	if mm == null or _drag_y < 0.0 or (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0:
		return
	var dy := mm.global_position.y - _drag_y
	if not _dragged:
		if absf(dy) < 12.0:
			return
		# Far enough to be a drag, not a tap. The list follows from the
		# threshold on, so it neither jumps nor lags the finger.
		_dragged = true
		# The button it began on is let go, and will not count as tapped.
		for b: Button in scroll.find_children("*", "Button", true, false):
			if b.get_draw_mode() == BaseButton.DRAW_PRESSED or b.get_draw_mode() == BaseButton.DRAW_HOVER_PRESSED:
				b.disabled = true
				b.disabled = false
		_drag_y += signf(dy) * 12.0
		dy -= signf(dy) * 12.0
	_drag_speed = mm.velocity.y
	scroll.scroll_vertical = _drag_top - int(dy)


## One help line per rig, from the data, and how the others open.
func _rig_help() -> Array:
	var out := ["Every rig after the Prospector opens in the workshop once you have done its feat, then costs ore. Once you own two, pick one on the drop card."]
	for rig in Content.rigs:
		out.append("[color=#ffd23f]%s[/color]: %s. %s." % [rig.name, rig.strength, rig.weakness])
	return out


## Quantities of ore, amber and power written as "{ore}12" in place of
## "12 ore": the picture goes right before the number, as a currency sign.
static func _iconize(text: String) -> String:
	var re := RegEx.new()
	re.compile("(\\d[\\d,]*) (ore|amber|power)\\b")
	return re.sub(text, "{$2}$1", true)


## Text with icons inline: "{ore}", "{amber}", "{power}" and "{hull}" become
## their pictures, sized to the text. Wraps like a centered label.
static func _icons(text: String, px: int, color: Color, center: bool = true) -> RichTextLabel:
	var label := RichTextLabel.new()
	label.bbcode_enabled = true
	label.fit_content = true
	label.scroll_active = false
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_color_override("default_color", color)
	label.add_theme_font_size_override("normal_font_size", _tx(px))
	set_icon_text(label, text, _tx(px), center)
	return label


static func set_icon_text(label: RichTextLabel, text: String, px: int, center: bool = true) -> void:
	label.clear()
	if center:
		label.push_paragraph(HORIZONTAL_ALIGNMENT_CENTER)
	var parts := text.split("{")
	label.append_text(parts[0])
	for i in range(1, parts.size()):
		var close := parts[i].find("}")
		if close < 0:
			label.append_text("{" + parts[i])
			continue
		var size := px + 3
		label.add_image(Widgets.icon_texture(parts[i].substr(0, close)), size, size, Color.WHITE, INLINE_ALIGNMENT_CENTER)
		label.append_text(parts[i].substr(close + 1))
	if center:
		label.pop()


## A button whose amount carries its picture as a currency sign: `before`
## (may be empty), then the icon, then `amount` right against it, centered
## together. Returns the two labels, [before, amount], so either can change.
## The button's own text is empty.
static func _icon_words(b: Button, before: String, kind: String, px: float, amount: String) -> Array[Label]:
	b.text = ""
	var middle := CenterContainer.new()
	middle.set_anchors_preset(Control.PRESET_FULL_RECT)
	middle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(middle)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 1)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	middle.add_child(row)
	var size := b.get_theme_font_size("font_size")
	var color := b.get_theme_color("font_color")
	var words := _label(before, size, color, true)
	words.visible = before != ""
	row.add_child(words)
	var mark := Widgets.Icon.new(kind, px)
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var holder := CenterContainer.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(mark)
	row.add_child(holder)
	var count := _label(amount, size, color, true)
	row.add_child(count)
	return [words, count]


func _rich(text: String) -> RichTextLabel:
	var label := RichTextLabel.new()
	label.bbcode_enabled = true
	label.fit_content = true
	label.scroll_active = false
	label.text = text
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	label.add_theme_color_override("default_color", TEXT)
	label.add_theme_font_size_override("normal_font_size", _tx(14))
	return label


## Switches for the player's settings, two to a row, each a whole button with
## its name on the left and a switch on the right. `redraw` rebuilds the card
## they sit on.
const SETTING_NAMES := {
	"sound": "Sound", "music": "Music", "haptics": "Haptics", "loupe": "Magnifier", "slow": "Slower game", "lefty": "Left-handed",
	"sticky": "Steady routes", "calm": "Less motion", "contrast": "High contrast", "big_text": "Larger text",
}
## How the settings card groups them.
const SETTING_GROUPS := [
	["Play", ["sound", "music", "haptics", "loupe", "slow", "lefty"]],
	["Seeing", ["sticky", "calm", "contrast", "big_text"]],
]
## The ones the pause menu offers mid-run.
const PAUSE_SETTINGS: Array[String] = ["sound", "music", "haptics", "loupe", "slow", "sticky", "calm"]
## "Slower game": the rock runs at this fraction of its speed.
const SLOW_RATE := 0.75


func _settings(redraw: Callable, keys: Array = SETTING_NAMES.keys()) -> void:
	var opts: HBoxContainer
	for key: String in keys:
		if opts == null or opts.get_child_count() == 2:
			opts = _row(8)
			_card.add_child(opts)
		var on: bool = settings[key]
		var b := Button.new()
		b.tooltip_text = SETTING_NAMES[key]
		b.custom_minimum_size = Vector2(0, 56 if big_text else 48)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.size_flags_stretch_ratio = 1.0
		_style_button(b, PANEL_2, TEXT, 2, 12)
		b.set_meta("setting", key)
		var switch := Widgets.Switch.new(on)
		switch.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
		switch.offset_left = -52
		switch.offset_right = -8
		switch.offset_top = -13
		switch.offset_bottom = 13
		b.add_child(switch)
		# The name wraps beside the switch rather than running under it.
		var name := _label(SETTING_NAMES[key], 14)
		name.set_anchors_preset(Control.PRESET_FULL_RECT)
		name.offset_left = 10
		name.offset_right = -52
		name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.add_child(name)
		b.pressed.connect(func() -> void:
			if _dragged:
				return
			sound.cue("beep")
			settings[key] = not settings[key]
			_apply_settings()
			_save()
			redraw.call())
		opts.add_child(b)
	# An odd one out keeps half the width, like the rest.
	if opts.get_child_count() == 1:
		var gap := Control.new()
		gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		opts.add_child(gap)


func _apply_settings() -> void:
	sound.on = settings.sound
	music.sound_on = settings.sound
	music.music_on = settings.music
	haptics.on = settings.haptics
	board.sticky_routes = settings.sticky
	board.calm = settings.calm
	board.set_contrast(settings.contrast)
	if _column.lefty != settings.lefty:
		_layout()
	_coach_for = 0.0
	if big_text != settings.big_text:
		big_text = settings.big_text
	for label: Label in [_says, _coach_label, _toast_label]:
		label.add_theme_font_size_override("font_size", _tx(_BOARD_TEXT[label.get_meta("px_kind")]))


## Text over the board, by kind, before "Larger text".
const _BOARD_TEXT := {"says": 13, "coach": 14, "toast": 14}


## The speed button's word: double speed, and "Slower game" scaling either.
func _speed_word() -> String:
	if not settings.slow:
		return "%d×" % speed
	return "¾×" if speed == 1 else "1½×"


## Stops everything until the player resumes. Unlike plan pause, nothing can
## be drawn or placed.
func _show_menu() -> void:
	if not _playing():
		return
	_lift_hold = -1.0
	_pointer_up(true)
	_save()
	_open_overlay("menu")
	var w := world
	_card.add_child(_centered("Paused", 28))
	var left := maxi(0, ceili(float(w.window_left) / C.TPS))
	_card.add_child(_icons("%d:%02d left in the window  ·  {ore}%d in the hold" % [left / 60, left % 60, w.hold_value()], 14, DIM))
	for o in contracts:
		_card.add_child(_contract_row(o, _contract_status(o.id), {}))
	var resume := _big_button("Resume")
	resume.pressed.connect(func() -> void:
		sound.cue("beep")
		_hide_overlay())
	_card.add_child(resume)
	_settings(_show_menu_again, PAUSE_SETTINGS)
	var quit := _big_button("Quit to home", true)
	quit.pressed.connect(func() -> void:
		sound.cue("beep")
		_quit_to_home())
	_card.add_child(quit)
	var saved := _label("The run is saved. Resume it from the home screen.", 12, DIM, true)
	saved.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_card.add_child(saved)
	# With large text, contracts and a short screen it can be too tall: then
	# Resume moves up under the title, and what is between it and Quit scrolls.
	await get_tree().process_frame
	if _overlay_kind == "menu" and is_instance_valid(resume) and _card_panel.get_combined_minimum_size().y > safe_area().size.y:
		_card.move_child(resume, 2)
		_fit_scroll(_scroll_middle(3, 2))


func _show_menu_again() -> void:
	_hide_overlay()
	_show_menu()


func _quit_to_home() -> void:
	_saved_run = JSON.parse_string(JSON.stringify(current_run()))
	board.reset()
	_show_home()
	_save()


func _show_pick() -> void:
	var w := world
	_pick_two = _pick_two and w.amber >= 2 and w.offer.size() >= 2
	_open_overlay("pick")
	_card.add_child(_centered("Wave cleared", 26))
	_card.add_child(_icons("Pick one upgrade%s  ·  {amber}%d" % [", then a second" if _pick_two else "", w.amber], 14, DIM))
	for i in w.offer.size():
		var u := Content.upgrade(w.offer[i])
		# The row is as tall as its words need: a button fills it from behind.
		var row := PanelContainer.new()
		row.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
		row.custom_minimum_size.y = 64
		row.mouse_filter = Control.MOUSE_FILTER_PASS
		var b := Button.new()
		_style_button(b, PANEL_2, TEXT, 3, 16)
		b.set_meta("upgrade", u.id)
		row.add_child(b)
		var pad := MarginContainer.new()
		pad.add_theme_constant_override("margin_left", 12)
		pad.add_theme_constant_override("margin_right", 12)
		pad.add_theme_constant_override("margin_top", 8)
		pad.add_theme_constant_override("margin_bottom", 11)
		row.add_child(pad)
		var inside := _row(10)
		pad.add_child(inside)
		var family := Panel.new()
		family.custom_minimum_size.x = 12
		family.add_theme_stylebox_override("panel", _box(FAMILY_COLORS.get(u.family, DIM), 2, 6, false))
		family.mouse_filter = Control.MOUSE_FILTER_IGNORE
		inside.add_child(family)
		var words := _stack(0)
		words.alignment = BoxContainer.ALIGNMENT_CENTER
		words.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# The family is named as well as coloured.
		var head := _row(8)
		head.mouse_filter = Control.MOUSE_FILTER_IGNORE
		head.add_child(_label(u.name, 16))
		var kin := _label(String(u.family).to_upper(), 12, FAMILY_COLORS.get(u.family, DIM))
		kin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		kin.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		head.add_child(kin)
		words.add_child(head)
		var about := _label(u.text, 13, DIM)
		about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		words.add_child(about)
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		inside.add_child(words)
		b.pressed.connect(func() -> void:
			if _dragged or _settling():
				return  # The finger was scrolling the list, or came too soon.
			_cmd({"k": "pick", "i": i, "again": _pick_two})
			_pick_two = false
			_settle()
			_after_pick())
		_ignore_mouse(pad)
		_card.add_child(row)
	var opts := _row(8)
	_card.add_child(opts)
	var reroll := _option("", false, w.amber >= 1)
	_icon_words(reroll, "Reroll  ", "amber", 13.0, "1")
	reroll.pressed.connect(func() -> void:
		sound.cue("beep")
		_cmd({"k": "reroll"})
		_settle()
		_after_pick())
	opts.add_child(reroll)
	var two := _option("", _pick_two, w.amber >= 2 and w.offer.size() >= 2)
	_icon_words(two, "Take two  ", "amber", 13.0, "2")
	two.pressed.connect(func() -> void:
		sound.cue("beep")
		_pick_two = not _pick_two
		_after_pick())
	opts.add_child(two)
	# Skip sits apart and quiet, so a slip of the thumb does not lose the pick.
	var gap := Control.new()
	gap.custom_minimum_size.y = 10
	_card.add_child(gap)
	var skip := Button.new()
	skip.text = "Skip, take nothing"
	skip.custom_minimum_size.y = 44
	skip.add_theme_font_size_override("font_size", _tx(14))
	_style_button(skip, Color(PANEL_2, 0.0), DIM, 0, 12)
	skip.pressed.connect(func() -> void:
		if _settling():
			return
		sound.cue("beep")
		_pick_two = false
		_settle()
		_cmd({"k": "skip"})
		_after_pick())
	_card.add_child(skip)
	# With large text on a short screen the upgrades scroll; the rest stays.
	await get_tree().process_frame
	if _overlay_kind == "pick" and is_instance_valid(skip) and _card_panel.get_combined_minimum_size().y > safe_area().size.y:
		_fit_scroll(_scroll_middle(2, 3))


func _after_pick() -> void:
	_drain()
	if world.phase == "pick":
		_show_pick()
	else:
		_hide_overlay()
		if _held_stroke.size() > 1:
			_cmd({"k": "plan", "tiles": _held_stroke})
		_held_stroke = []


## Keeps a tunnel half drawn as the upgrade card comes up, and lets go of the
## finger drawing it.
func _hold_stroke() -> void:
	if _ptr == null:
		return
	if _ptr.moved and not _ptr.fired:
		_held_stroke = board.stroke.duplicate()
	_pointer_up(true)


func _settle() -> void:
	_settle_until = _now + SETTLE


func _settling() -> bool:
	return _now < _settle_until


## The next rock of the kind just flown, as the drop card would offer it, or
## an empty dictionary when it cannot simply be flown again.
func _same_rock() -> Dictionary:
	if _daily != "" or _only_guided():
		return {}
	for offer in _hand_of_rocks():
		if String(offer.asteroid) == world.asteroid.id:
			return offer
	return {}


## "Iron again", with the next rock's modifiers named under it.
func _same_button(offer: Dictionary) -> Button:
	var terms := offer_terms(offer, int(meta.level))
	var b := _big_button("%s again" % Content.rock(offer.asteroid, []).name)
	b.set_meta("same", offer)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if not terms.mods.is_empty():
		var names: Array[String] = []
		for m: String in terms.mods:
			names.append(String(Content.modifier(m).name))
		var words := _stack(-4)
		words.set_anchors_preset(Control.PRESET_FULL_RECT)
		words.offset_bottom = -5
		words.alignment = BoxContainer.ALIGNMENT_CENTER
		words.mouse_filter = Control.MOUSE_FILTER_IGNORE
		words.add_child(_centered(b.text, 18, INK))
		words.add_child(_centered("+ " + " + ".join(names), 12, INK))
		b.text = ""
		b.add_child(words)
	b.pressed.connect(func() -> void:
		sound.cue("beep")
		_hand = []
		_start_drop(int(offer.seed), String(offer.asteroid), terms))
	return b


func _show_results() -> void:
	var w := world
	_open_overlay("over")
	var keep := w.mods.eject_keep_pct
	var title := "Window closed"
	var sub := "The rock drifted out of range. Emergency launch kept %d%%." % keep
	if w.result == "lifted":
		title = "Lifted off"
		sub = "The whole hold made it out."
	elif w.result == "ejected":
		title = "Rig ejected"
		sub = "Hull gone. The escape pod kept %d%% of the hold." % keep
	_card.add_child(_centered(title, 26))
	_card.add_child(_centered(sub, 14, DIM))
	var score := _centered("0", 54, YELLOW)
	score.add_theme_color_override("font_shadow_color", INK)
	score.add_theme_constant_override("shadow_offset_x", 0)
	score.add_theme_constant_override("shadow_offset_y", 4)
	_card.add_child(score)
	_tally(score, w.banked, clampf(0.6 + w.banked / 150.0, 0.6, 1.8), "ding")
	_card.add_child(_icons("{ore} banked", 14, DIM))
	var goal := Progress.next_unlock(meta)
	if goal != "":
		var line := _icons("Next: %s, {ore}%d more" % [Progress.shop_name(goal), Progress.price(meta, goal) - int(meta.ore)], 13, TEXT)
		line.set_meta("goal", goal)
		_card.add_child(line)
	if _daily != "":
		var streak := Progress.daily_streak(meta, Progress.today())
		_card.add_child(_centered("Daily rock done  ·  %d-day streak" % streak if streak > 1 else "Daily rock done", 14, CYAN))
		_add_rank_line()
	if not contracts.is_empty():
		_card.add_child(_label("Contracts", 13, DIM))
		for o in contracts:
			var paid: Dictionary = {}
			for p: Dictionary in _paid:
				if p.id == o.id:
					paid = p
			_card.add_child(_contract_row(o, _contract_status(o.id), paid))
	if _news.has("hazard"):
		var how := "Core cleared." if w.core_cleared() else "%d nests cleared." % w.stat_waves
		var opened := "%s Hazard %d is open: %s." % [how, int(meta.hazard), String(Content.hazard(int(meta.hazard)).text).to_lower()]
		if Progress.level_lock(meta, int(meta.hazard)) != "":
			opened = "%s Hazard %d is next, in the full game." % [how, int(meta.hazard)]
		_card.add_child(_centered(opened, 13, ORANGE))
	if _news.has("ice"):
		_card.add_child(_centered("New in range: Ice asteroids. Fast to dig, and quiet tunnels freeze shut.", 13, CYAN))
	for item: String in _news:
		if item.begins_with("feat/"):
			var rig := Content.rig(item.substr(5))
			var feat := _centered("Feat done: %s. The %s is in the workshop." % [
				String(Progress.rig_unlock(rig.id).feat.text).to_lower(), rig.name], 13, YELLOW)
			feat.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_card.add_child(feat)
	for item: String in _news:
		if item.begins_with("mastery/"):
			var rock := item.substr(8)
			_card.add_child(_centered("Mastery: %s core at hazard %d. %d of %d." % [Content.asteroid(rock).name,
				Progress.mastery(meta, rock), Progress.mastery_count(meta), Progress.mastery_total()], 13, YELLOW))
		elif item.begins_with("paint/"):
			_card.add_child(_centered("New paint: %s. It is in the paint shop." % Progress.paint(item.substr(6)).name, 13, YELLOW))
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	_card.add_child(grid)
	var cells := [
		[w.hold_count[1], C.ORE_NAME[1]], [w.hold_count[2], C.ORE_NAME[2]], [w.hold_count[3], C.ORE_NAME[3]],
		[w.stat_waves, "nests cleared"], [w.stat_dug, "tiles dug"], [w.stat_kills, "sleepers"],
	]
	for cell: Array in cells:
		var panel := PanelContainer.new()
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		panel.add_theme_stylebox_override("panel", _box(PANEL_2, 2, 12, false))
		var inside := _stack(0)
		var number := _centered("0", 18)
		inside.add_child(number)
		_tally(number, int(cell[0]), 0.4)
		inside.add_child(_centered(cell[1], 12, DIM))
		panel.add_child(inside)
		grid.add_child(panel)
	# Straight back to the same kind of rock, or to the list for another.
	# After a daily, or when the next drop is the guided one, there is only
	# the one button.
	var same := _same_rock()
	if same.is_empty():
		var again := _big_button("Drop again")
		again.pressed.connect(func() -> void:
			sound.cue("beep")
			_show_drop())
		_card.add_child(again)
	else:
		var drops := _row(8)
		_card.add_child(drops)
		drops.add_child(_same_button(same))
		var others := _big_button("Other rocks", true)
		others.custom_minimum_size = Vector2(118, 56)
		others.pressed.connect(func() -> void:
			sound.cue("beep")
			_show_drop())
		drops.add_child(others)
	var row := _row(8)
	_card.add_child(row)
	var shop := _workshop_button()
	shop.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(shop)
	var home := _big_button("Home", true)
	home.custom_minimum_size.x = 96
	home.pressed.connect(func() -> void:
		sound.cue("beep")
		board.reset()
		_show_home())
	row.add_child(home)
	# The title and score stay put above, and the buttons below.
	_fit_scroll(_scroll_middle(4, 2))
	_counted = true


# ------------------------------------------------------------------- workshop

## The full game: what it holds, its price, Buy and Restore. `back` returns
## to the screen it was opened from.
var _unlock_back := Callable()


func _show_unlock(back: Callable) -> void:
	# Opening the card (not redrawing it) asks again for a price not yet known.
	if _overlay_kind != "unlock":
		store.refresh()
		if not Progress.full_game(meta):
			store.check()
	_unlock_back = back
	_open_overlay("unlock")
	var owned := Progress.full_game(meta)
	_card.add_child(_centered("Full game", 28, YELLOW))
	if owned:
		_card.add_child(_centered("You own the full game. Thank you!", 15, CYAN))
	else:
		_card.add_child(_centered("One purchase. No ads, no timers, nothing else to buy.", 13, DIM))
	# What opens at once, then what the purchase lets the player earn, so
	# nobody pays expecting everything on the spot.
	var gift := Progress.full_game_rocks()
	var gift_names: Array[String] = []
	for id: String in gift:
		gift_names.append(Content.rock(id, []).name)
	var now_lines := [
		["rock", "The %s rocks, ready to fly" % _and_list(gift_names)],
		["daily", "The daily rock, with a streak"],
		["hazard", "Hazards 3 to 5 and rock modifiers, as you clear cores"],
	]
	var earn_lines := [
		["rigs", "Mole, Bastion and Ghost rigs: do each one's feat, then buy it with ore you dig"],
		["paint", "A paint job for mastering each rock"],
	]
	for part: Array in [["Yours" if owned else "Yours at once", now_lines], ["Yours to earn" if owned else "Then earned as you play", earn_lines]]:
		_card.add_child(_label(String(part[0]), 13, DIM))
		var list := _stack(6)
		_card.add_child(list)
		for line: Array in part[1]:
			var row := _row(10)
			var mark: Control
			match String(line[0]):
				"rock":
					mark = Widgets.AsteroidThumb.new(Widgets.RockPicture.of(Widgets.RockPicture.SAMPLE, gift[0]), 26.0)
				"rigs":
					mark = Widgets.RigIcon.new("ghost", 26.0)
				"paint":
					mark = Widgets.RigIcon.new("prospector", 26.0, "magma")
				"daily":
					mark = Widgets.Icon.new("ore", 22.0)
				_:
					mark = Widgets.Icon.new("hull", 22.0)
			var hold := CenterContainer.new()
			hold.custom_minimum_size.x = 30
			hold.add_child(mark)
			row.add_child(hold)
			var words := _label(String(line[1]), 15, TEXT)
			words.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			words.custom_minimum_size.x = 60
			row.add_child(words)
			list.add_child(row)
	if not owned:
		var buy := _big_button("Waiting for the App Store…" if store.busy else "Unlock for %s" % store.price)
		buy.set_meta("buy_full", true)
		buy.disabled = not store.can_buy() and store.mode != "storekit"
		if store.busy:
			buy.disabled = true
			buy.modulate.a = 0.6
		buy.pressed.connect(func() -> void:
			if _dragged:
				return
			sound.cue("beep")
			_store_note = ""
			store.buy()
			_refresh_store_card())
		_card.add_child(buy)
		var restore := _big_button("Restore purchases", true)
		restore.disabled = store.busy
		restore.pressed.connect(func() -> void:
			if _dragged:
				return
			sound.cue("beep")
			_store_note = ""
			store.restore()
			_refresh_store_card())
		_card.add_child(restore)
	if _store_note != "":
		_card.add_child(_centered(_store_note, 13, CYAN if _store_note_ok else RED))
	if store.mode == "none" and not owned:
		_card.add_child(_centered("The App Store is not available on this device.", 12, DIM))
	var leave := _big_button("Back", true)
	leave.pressed.connect(func() -> void:
		sound.cue("beep")
		_store_note = ""
		_leave_unlock())
	_card.add_child(leave)
	_fit_scroll(_scroll_middle())


func _leave_unlock() -> void:
	if _unlock_back.is_valid():
		_unlock_back.call()
	else:
		_show_home()


## "A, B and C".
static func _and_list(names: Array[String]) -> String:
	if names.size() < 2:
		return "".join(names)
	return "%s and %s" % [", ".join(names.slice(0, -1)), names[-1]]


## Redraws the unlock card when the store has news, if it is showing.
func _refresh_store_card() -> void:
	if _overlay_kind == "unlock":
		_show_unlock(_unlock_back)


func _on_unlocked(_asked: bool) -> void:
	if Progress.full_game(meta):
		return
	Progress.own_full_game(meta)
	_save()
	sound.cue("ding")
	haptics.pulse(60, 0.8)
	# A purchase can land at any moment (Ask to Buy, another device), so
	# redraw whatever card shows what it opens.
	if _overlay_kind == "drop":
		_show_drop(_dropping)
	elif _overlay_kind == "workshop":
		_shop_keep = _shop_scroll.scroll_vertical if is_instance_valid(_shop_scroll) else 0
		_show_workshop(_shop_back)
	elif _overlay_kind == "unlock":
		_show_unlock(_unlock_back)
	elif _overlay_kind == "settings":
		_show_settings()
	elif _overlay_kind == "daily":
		_show_daily()
	elif screen == "home" and _overlay_kind == "":
		_show_home()


## Today's daily rock: the same rock, rig and twist for everyone, one try,
## and a streak for days in a row.
func _show_daily() -> void:
	var day := Progress.today()
	_day_shown = day
	_day_left = null
	var d := Progress.daily_for(day)
	var owned := Progress.full_game(meta)
	var open := Progress.daily_open(meta, day) and owned
	_open_overlay("daily")
	_card.add_child(_centered("Daily rock", 28, YELLOW))
	_card.add_child(_centered("The same for everyone today. One try.", 13, DIM))
	var terms := {"hazard": int(d.hazard), "mods": d.mods}
	var row_press := _start_daily if open else (_show_daily if owned else _show_unlock.bind(_show_daily))
	_card.add_child(_rock_row({"asteroid": d.asteroid, "seed": d.seed, "pool": d.mods}, terms, row_press))
	var rig := Content.rig(String(d.rig))
	var rig_row := _row(8)
	rig_row.alignment = BoxContainer.ALIGNMENT_CENTER
	rig_row.add_child(Widgets.RigIcon.new(rig.id, 30.0))
	rig_row.add_child(_label("%s rig" % rig.name, 16, TEXT))
	_card.add_child(rig_row)
	var kit := _centered("Hazard %d. Every device, no workshop parts. %s." % [int(d.hazard), rig.strength], 12, DIM)
	_card.add_child(kit)
	var streak := Progress.daily_streak(meta, day)
	var best := int(meta.daily.best_streak)
	_card.add_child(_centered("Streak: %d %s  ·  best %d" % [streak, "day" if streak == 1 else "days", best], 14, CYAN))
	if not owned:
		var unlock := _big_button("Unlock the full game")
		unlock.pressed.connect(func() -> void:
			sound.cue("beep")
			_show_unlock(_show_daily))
		_card.add_child(unlock)
	elif open:
		var go := _big_button("Drop on it")
		go.pressed.connect(func() -> void:
			sound.cue("beep")
			if not _settling():
				_start_daily())
		_card.add_child(go)
		if _saved_run != null:
			_card.add_child(_centered("Dropping gives up the run you left.", 13, RED))
	else:
		var how := {"lifted": "Lifted off with", "ejected": "Ejected with", "stranded": "Window closed with",
			"abandoned": "Given up with", "flying": "Still on the rock with"}
		_card.add_child(_icons("%s {ore}%d" % [how.get(String(meta.daily.result), "Done with"), int(meta.daily.banked)], 16, TEXT))
		_add_rank_line()
		center.ask_rank()
		_day_left = _centered(_countdown(), 13, DIM)
		_card.add_child(_day_left)
	var back := _big_button("Back", true)
	back.pressed.connect(func() -> void:
		sound.cue("beep")
		_show_home())
	_card.add_child(back)


func _countdown() -> String:
	var left := _until_tomorrow()
	return "A new rock in %d h %02d min." % [left / 3600, (left % 3600) / 60]


## Once a second: redraws the home screen or the daily card when the day has
## changed under it, and keeps the countdown going.
func _mind_the_day() -> void:
	if _overlay_kind == "daily" and is_instance_valid(_day_left):
		_day_left.text = _countdown()
	if _day_shown == "" or _day_shown == Progress.today():
		return
	if _overlay_kind == "daily":
		_settle()
		_show_daily()
	elif screen == "home" and _overlay_kind == "":
		_show_home()


## Seconds to midnight UTC, when the daily rock and its board turn over.
static func _until_tomorrow() -> int:
	return 86400 - (int(Time.get_unix_time_from_system()) + Progress.clock_shift) % 86400


# ---------------------------------------------------------------- game center

## A line that says how today's daily score stands on its leaderboard, kept
## up to date by _on_center() while the card is open.
func _add_rank_line() -> void:
	if not center.signed_in:
		return
	var line := _centered(center.daily_line(), 14, YELLOW)
	line.set_meta("rank", true)
	line.visible = line.text != ""
	_card.add_child(line)


## Game Center has news: redraw only what shows it.
func _on_center() -> void:
	if _overlay_kind == "center":
		_show_center()
		return
	for label in _card.find_children("*", "Label", true, false):
		if label.has_meta("rank"):
			(label as Label).text = center.daily_line()
			label.visible = center.daily_line() != ""


func _open_center() -> void:
	if center.signed_in:
		center.open()
	else:
		_show_center()


## What Game Center adds, and a way in. Signed in, the button on the home
## screen goes straight to Apple's own screen instead.
func _show_center() -> void:
	_open_overlay("center")
	_card.add_child(_centered("Game Center", 28, YELLOW))
	if center.signed_in:
		_card.add_child(_centered("Signed in", 15, CYAN))
	else:
		_card.add_child(_centered("Optional. The game plays the same without it.", 13, DIM))
	var list := _stack(8)
	_card.add_child(list)
	for line: String in [
		"A new daily rock leaderboard every day.",
		"A leaderboard for the best haul from a single drop.",
		"%d achievements." % Center.data().achievements.size(),
		"Drops you fly offline or signed out count when you sign in. A daily rock counts only on its own day.",
	]:
		var words := _label(line, 14)
		words.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		list.add_child(words)
	if center.note != "":
		_card.add_child(_centered(center.note, 13, ORANGE))
	var go := _big_button("Open Game Center" if center.signed_in else ("Signing in…" if center.signing_in else "Sign in"))
	go.set_meta("center_go", true)
	go.disabled = center.signing_in
	go.pressed.connect(func() -> void:
		sound.cue("beep")
		if center.signed_in:
			center.open()
		else:
			center.sign_in())
	_card.add_child(go)
	var back := _big_button("Back", true)
	back.pressed.connect(func() -> void:
		sound.cue("beep")
		_show_home())
	_card.add_child(back)


func _workshop_button() -> Button:
	var sale := Progress.for_sale(meta)
	var b := _big_button("", true)
	b.set_meta("workshop", true)
	if sale.y > 0:
		# Something is affordable: a brighter label, not a second orange button.
		b.add_theme_color_override("font_color", YELLOW)
		b.add_theme_color_override("font_hover_color", YELLOW)
		b.add_theme_color_override("font_pressed_color", YELLOW)
	_icon_words(b, "Workshop  ·  ", "ore", 16.0, "%d" % int(meta.ore))
	var back := _show_results if screen == "over" else _show_home
	b.pressed.connect(func() -> void:
		sound.cue("beep")
		_show_workshop(back))
	return b


## Spend banked ore: new devices, and small rig bonuses. `back` redraws the
## card the player came from.
var _shop_back := Callable()


func _show_workshop(back: Callable) -> void:
	_shop_back = back
	_open_overlay("workshop")
	_card.add_child(_centered("Workshop", 26, YELLOW))
	var purse := _row(1)
	purse.alignment = BoxContainer.ALIGNMENT_CENTER
	purse.add_child(Widgets.Icon.new("ore", 18.0))
	purse.add_child(_label("%d to spend" % int(meta.ore), 15, TEXT))
	_card.add_child(purse)
	var paints := _option("Paint shop", false)
	paints.add_theme_color_override("font_color", YELLOW)
	paints.set_meta("paints", true)
	paints.pressed.connect(func() -> void:
		sound.cue("beep")
		_show_paints(_show_workshop.bind(back)))
	_card.add_child(paints)
	# The list scrolls once it is taller than the screen; title and Back stay.
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_fill_scroll(scroll, 282.0)
	_card.add_child(scroll)
	_shop_scroll = scroll
	var list := _stack(6)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)

	list.add_child(_label("Devices", 13, DIM))
	for def in Content.devices:
		if Progress.device_price(def.id) <= 0:
			continue
		list.add_child(_shop_row(Widgets.DeviceIcon.new(def.id, 30.0), def.name, def.hint, "device/" + def.id, back))

	list.add_child(_label("Rigs", 13, DIM))
	for rig in Content.rigs:
		var unlock := Progress.rig_unlock(rig.id)
		if unlock.is_empty():
			continue
		var line := "%s. %s." % [rig.strength, rig.weakness]
		if not meta.rigs.has(rig.id) and not meta.feats.has(rig.id):
			line = "Feat: %s." % String(unlock.feat.text)
		list.add_child(_shop_row(Widgets.RigIcon.new(rig.id, 32.0), rig.name, line, "rig/" + rig.id, back))

	list.add_child(_label("Fittings", 13, DIM))
	for item: Dictionary in Progress.data().workshop:
		var lv := Progress.level(meta, item.id)
		var tiers: Array = item.tiers
		var next := Progress.next_tier(meta, item.id)
		var text := ""
		if lv == 0:
			text = String(next.text)
		elif next.is_empty():
			text = "%s. Fully fitted" % tiers[lv - 1].text
		else:
			text = "%s now. Next: %s" % [tiers[lv - 1].text, next.text]
		var name := "%s  %d/%d" % [item.name, lv, tiers.size()] if tiers.size() > 1 else String(item.name)
		list.add_child(_shop_row(Widgets.Icon.new(String(item.icon), 26.0), name, text, "workshop/" + String(item.id), back))

	var pool := _centered("Upgrade pool: %d of %d. Contracts add the rest." % [meta.upgrades.size(), Content.upgrades.size()], 12, DIM)
	list.add_child(pool)
	_drag_scroll(scroll, list)
	# After a purchase the list is rebuilt: put it back where it was, once
	# it has been laid out.
	var keep := _shop_keep
	_shop_keep = 0
	if keep > 0:
		get_tree().process_frame.connect(func() -> void:
			if is_instance_valid(scroll):
				scroll.scroll_vertical = keep, CONNECT_ONE_SHOT)
	var done := _big_button("Back", true)
	done.pressed.connect(func() -> void:
		sound.cue("beep")
		back.call())
	_card.add_child(done)


func _shop_row(icon: Control, title: String, text: String, key: String, back: Callable) -> PanelContainer:
	var panel := PanelContainer.new()
	var style := _box(PANEL_2, 2, 12, false)
	style.content_margin_left = 10
	style.content_margin_right = 8
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	panel.add_theme_stylebox_override("panel", style)
	var row := _row(10)
	panel.add_child(row)
	var holder := CenterContainer.new()
	holder.custom_minimum_size.x = 34
	holder.add_child(icon)
	row.add_child(holder)
	var words := _stack(0)
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.add_child(_label(title, 14, YELLOW))
	words.add_child(_icons(_iconize(text), 12, DIM, false))
	row.add_child(words)
	var cost := Progress.price(meta, key)
	if cost <= 0:
		var lock := ""
		if key.begins_with("rig/"):
			lock = Progress.rig_lock(meta, key.substr(4))
		if lock == "Full game":
			var unlock := Button.new()
			unlock.text = "Full game"
			unlock.custom_minimum_size = Vector2(80, 44)
			unlock.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			unlock.add_theme_font_size_override("font_size", _tx(13))
			_style_button(unlock, PANEL, CYAN, 2, 10)
			unlock.set_meta("unlock", key)
			unlock.pressed.connect(func() -> void:
				if _dragged:
					return
				sound.cue("beep")
				_show_unlock(func() -> void: _show_workshop(back)))
			row.add_child(unlock)
			return panel
		var owned := _label(lock if lock != "" else "Owned", 13, DIM if lock != "" else CYAN)
		owned.custom_minimum_size.x = 76
		owned.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		owned.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(owned)
		return panel
	var afford := cost <= int(meta.ore)
	var b := Button.new()
	b.custom_minimum_size = Vector2(80, 44)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.add_theme_font_size_override("font_size", 14)
	_style_button(b, ORANGE if afford else PANEL, INK if afford else DIM, 2, 10)
	_icon_words(b, "", "ore", 13.0, "%d" % cost)
	b.disabled = not afford
	b.set_meta("buy", key)
	b.pressed.connect(func() -> void:
		if _dragged:
			return  # The finger was scrolling the list, not buying.
		if _settling():
			return  # The second half of a double tap.
		if Progress.buy(meta, key):
			_shop_keep = _shop_scroll.scroll_vertical if is_instance_valid(_shop_scroll) else 0
			sound.cue("upgrade")
			haptics.play({"e": "buy"})
			_save()
			_settle()
			_show_workshop(back))
	row.add_child(b)
	return panel


# ---------------------------------------------------------- mastery and paint

## Every rock against every hazard level: a square fills when that rock's core
## is cleared there or at a harder level, and a full row earns the paint shown
## at its end. `back` redraws the card the player came from.
func _show_mastery(back: Callable) -> void:
	_open_overlay("mastery")
	_card.add_child(_centered("Mastery", 26, YELLOW))
	_card.add_child(_centered("%d of %d" % [Progress.mastery_count(meta), Progress.mastery_total()], 16, CYAN))
	_card.add_child(_centered("Clear a rock's core to fill its squares up to that hazard level.", 13, DIM))
	var levels := Content.hazards.size()
	var grid := GridContainer.new()
	grid.columns = levels + 2
	grid.add_theme_constant_override("h_separation", 5)
	grid.add_theme_constant_override("v_separation", 4)
	grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_card.add_child(grid)
	grid.add_child(_label("Hazard", 12, DIM))
	for n in range(1, levels + 1):
		grid.add_child(_centered(str(n), 13, DIM))
	var prize := _label("Paint", 12, DIM)
	prize.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	grid.add_child(prize)
	for id in DROP_TYPES:
		var row := _row(4)
		var pic := Widgets.RockPicture.of(Widgets.RockPicture.SAMPLE, id)
		row.add_child(Widgets.AsteroidThumb.new(pic, 24.0))
		row.add_child(_label(Content.asteroid(id).name, 14, TEXT))
		grid.add_child(row)
		for n in range(1, levels + 1):
			var mark := Widgets.Icon.new("check" if n <= Progress.mastery(meta, id) else "box", 30.0)
			mark.set_meta("square", "%s/%d" % [id, n])
			grid.add_child(mark)
		grid.add_child(_prize(Progress.mastery_paint(id)))
	var whole := Progress.mastery_paint("all")
	var last := _row(8)
	last.alignment = BoxContainer.ALIGNMENT_CENTER
	last.add_child(_prize(whole))
	last.add_child(_label("Fill the whole card: %s" % whole.name, 13, TEXT))
	_card.add_child(last)
	if not Progress.full_game(meta):
		var more := _big_button("Every rock and hazard: full game", true)
		more.add_theme_color_override("font_color", CYAN)
		more.pressed.connect(func() -> void:
			if _dragged:
				return
			sound.cue("beep")
			_show_unlock(func() -> void: _show_mastery(back)))
		_card.add_child(more)
	var shop := _option("Paint shop", false)
	shop.set_meta("paints", true)
	shop.pressed.connect(func() -> void:
		if _dragged:
			return
		sound.cue("beep")
		_show_paints(_show_mastery.bind(back)))
	_card.add_child(shop)
	var done := _big_button("Back", true)
	done.pressed.connect(func() -> void:
		sound.cue("beep")
		back.call())
	_card.add_child(done)
	_fit_scroll(_scroll_middle())


## A mastery paint, shown faint until it is earned.
func _prize(paint: Dictionary) -> Control:
	var icon := Widgets.RigIcon.new("prospector", 34.0, paint.id)
	icon.modulate.a = 1.0 if Progress.owns_paint(meta, paint.id) else 0.4
	return icon


## The paint being looked at in the paint shop, and where its list was.
var _paint_seen := ""
var _paint_keep := 0


## Paint jobs, for ore or for mastery. Tapping one shows it on the rig; the
## button under it buys it or puts it on. One paint covers every rig.
func _show_paints(back: Callable) -> void:
	if _overlay_kind != "paints":
		_paint_seen = String(meta.paint)
		_paint_keep = 0
	_open_overlay("paints")
	_card.add_child(_centered("Paint shop", 26, YELLOW))
	var purse := _row(1)
	purse.alignment = BoxContainer.ALIGNMENT_CENTER
	purse.add_child(Widgets.Icon.new("ore", 18.0))
	purse.add_child(_label("%d to spend" % int(meta.ore), 15, TEXT))
	_card.add_child(purse)
	var seen := Progress.paint(_paint_seen)
	_card.add_child(Widgets.RigIcon.new(String(meta.rig), 104.0, _paint_seen))
	_card.add_child(_centered(String(seen.get("name", "Factory colors")), 18, YELLOW))
	var owned := Progress.owns_paint(meta, _paint_seen)
	var cost := Progress.price(meta, "paint/" + _paint_seen)
	var act := _big_button("")
	act.set_meta("paint_act", _paint_seen)
	if owned:
		var on := _paint_seen == String(meta.paint)
		act.text = "On your rigs" if on else "Paint my rigs"
		act.disabled = on
		act.modulate.a = 0.6 if on else 1.0
	elif cost > 0:
		_icon_words(act, "Buy  ·  ", "ore", 18.0, "%d" % cost)
		act.disabled = cost > int(meta.ore)
		act.modulate.a = 0.5 if act.disabled else 1.0
	else:
		var rock := String(seen.rock)
		act.text = "Fill the mastery card" if rock == "all" else "%s core at hazard %d" % [Content.asteroid(rock).name, Content.hazards.size()]
		act.disabled = true
		act.modulate.a = 0.6
	act.pressed.connect(func() -> void:
		if not Progress.owns_paint(meta, _paint_seen):
			if not Progress.buy(meta, "paint/" + _paint_seen):
				return
		sound.cue("upgrade")
		haptics.play({"e": "buy"})
		meta.paint = _paint_seen
		_save()
		_show_paints(back))
	_card.add_child(act)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_card.add_child(scroll)
	var list := _stack(6)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	for part: Array in [["For ore", false], ["For mastering a rock", true]]:
		list.add_child(_label(String(part[0]), 13, DIM))
		var grid := GridContainer.new()
		grid.columns = 4
		grid.add_theme_constant_override("h_separation", 6)
		grid.add_theme_constant_override("v_separation", 6)
		list.add_child(grid)
		if not part[1]:
			grid.add_child(_paint_tile("", scroll, back))
		for p: Dictionary in Progress.paints():
			if p.has("rock") == part[1]:
				grid.add_child(_paint_tile(p.id, scroll, back))
	var done := _big_button("Back", true)
	done.pressed.connect(func() -> void:
		sound.cue("beep")
		back.call())
	_card.add_child(done)
	_drag_scroll(scroll, list)
	_fit_scroll(scroll, _paint_keep)


## One paint in the shop: the rig in it, and its price, a tick if it is the
## player's, or a medal if it is for mastery.
func _paint_tile(id: String, scroll: ScrollContainer, back: Callable) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(66, 72)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_button(b, PANEL if id == _paint_seen else PANEL_2, TEXT, 3 if id == _paint_seen else 2, 12)
	if id == _paint_seen:
		for state: String in ["normal", "hover", "pressed"]:
			var box: StyleBoxFlat = b.get_theme_stylebox(state).duplicate()
			box.border_color = CYAN
			b.add_theme_stylebox_override(state, box)
	b.set_meta("paint", id)
	var inside := _stack(0)
	inside.set_anchors_preset(Control.PRESET_FULL_RECT)
	inside.alignment = BoxContainer.ALIGNMENT_CENTER
	b.add_child(inside)
	inside.add_child(Widgets.RigIcon.new(String(meta.rig), 42.0, id))
	var cost := Progress.price(meta, "paint/" + id)
	var tag := _row(1)
	tag.alignment = BoxContainer.ALIGNMENT_CENTER
	tag.custom_minimum_size.y = 18
	inside.add_child(tag)
	if Progress.owns_paint(meta, id):
		tag.add_child(Widgets.Icon.new("check", 15.0))
	elif cost > 0:
		tag.add_child(Widgets.Icon.new("ore", 13.0))
		tag.add_child(_label("%d" % cost, 12, TEXT if cost <= int(meta.ore) else DIM, true))
	else:
		tag.add_child(Widgets.Icon.new("medal", 17.0))
	_ignore_mouse(inside)
	b.pressed.connect(func() -> void:
		if _dragged:
			return
		sound.cue("beep")
		_paint_seen = id
		_paint_keep = scroll.scroll_vertical
		_show_paints(back))
	return b


# ------------------------------------------------------------------ contracts

## Where a contract of the current run stands. Once met it stays met, even
## if, say, a device is lost after the second nest was cleared.
func _contract_status(id: String) -> Dictionary:
	var st := Contracts.status(world, Contracts.find(id))
	if _contracts_met.has(id):
		st.state = "done"
	return st


## Latches newly met contracts; with `say`, tells the player.
func _check_contracts(say: bool) -> void:
	for o in contracts:
		var id := String(o.id)
		if _contracts_met.has(id):
			continue
		var c := Contracts.find(id)
		if Contracts.status(world, c).state == "done":
			_contracts_met[id] = true
			if say:
				_toast_say("Contract done: %s" % Contracts.goal(c))
				sound.cue("cleared")
	if screen == "play":
		_show_jobs()


## Shows the run's contracts in the status strip, or hides the line when
## there are none. The line is there for the whole run, so the board keeps
## its size.
func _show_jobs() -> void:
	_job_row.visible = not contracts.is_empty()
	for i in _job_labels.size():
		var job := _job_labels[i]
		job.visible = i < contracts.size()
		if not job.visible:
			continue
		var id := String(contracts[i].id)
		var c := Contracts.find(id)
		var st := _contract_status(id)
		var text := Contracts.short(c)
		# Said in words as well as colour. "Ready" counts on lift-off.
		if st.state != "open":
			text = String({"done": "Done: %s", "failed": "Lost: %s", "ready": "Ready: %s"}[st.state]) % text
		elif st.counted:
			text = "%d/%d %s" % [mini(int(st.have), int(st.need)), int(st.need), text]
		job.text = text
		job.add_theme_color_override("font_color", {"done": CYAN, "failed": RED, "ready": YELLOW, "open": TEXT}[st.state])


## What the player has left to stake in a currency: banked ore, or the amber
## this run starts with, less what the ticked contracts already stake.
func _stake_left(cur: String) -> int:
	var have := int(meta.ore) if cur == "ore" else world.amber
	for o in _offers:
		if _taking.has(o.id) and o.cur == cur:
			have -= int(o.stake)
	return have


## The card at the start of a run: contracts to take or leave. A tap ticks
## one; Start digging stakes the ticked ones.
func _show_contracts() -> void:
	_open_overlay("contracts")
	_card.add_child(_centered("Contracts", 26, YELLOW))
	var purse := "{ore}%d" % _stake_left("ore")
	if world.amber > 0:
		purse += "   {amber}%d" % _stake_left("amber")
	_card.add_child(_icons("Tap to take one. Left to stake:  " + purse, 13, DIM))
	for o in _offers:
		var ticked := _taking.has(o.id)
		_card.add_child(_contract_row(o, {}, {}, ticked, ticked or int(o.stake) <= _stake_left(o.cur)))
	if _amber_brought > 0:
		_card.add_child(_icons("{amber}%d won last drop is in the hold" % _amber_brought, 12, CYAN))
	var go := _big_button("Start digging")
	go.pressed.connect(func() -> void:
		sound.cue("beep")
		_take_contracts()
		_hide_overlay())
	_card.add_child(go)
	var quit := _big_button("Quit to home", true)
	quit.pressed.connect(func() -> void:
		sound.cue("beep")
		_call_off())
	_card.add_child(quit)


## Leaves from the contracts card. Nothing has been staked or dug, so it is as
## if the drop was never chosen: no run is kept, and amber loaded into it goes
## back to wait for the next.
func _call_off() -> void:
	meta.amber_next = _amber_brought
	_amber_brought = 0
	_offers.clear()
	_taking = {}
	_saved_run = null
	board.reset()
	_show_home()
	_save()


## Ticks or unticks an offered contract, if its stake can be covered.
func _toggle_contract(id: String) -> void:
	if _taking.has(id):
		_taking.erase(id)
	else:
		for o in _offers:
			if o.id == id and int(o.stake) <= _stake_left(o.cur):
				_taking[id] = true
	sound.cue("beep")
	_show_contracts()


## Stakes the ticked contracts: ore leaves the bank, amber leaves the run's
## starting hold. The run has not begun, so its saved loadout is changed to
## match, and a replay starts with the same amber.
func _take_contracts() -> void:
	var picked: Array[Dictionary] = []
	for o in _offers:
		if _taking.has(o.id):
			picked.append(o)
	_offers.clear()
	_taking = {}
	if picked.is_empty():
		return
	var amber := Progress.take_contracts(meta, picked, world.amber if world.tick == 0 else 0)
	if amber > 0:
		world.amber -= amber
		var left := int(world.loadout.get("amber", 0)) - amber
		if left > 0:
			world.loadout["amber"] = left
		else:
			world.loadout.erase("amber")
	contracts = picked
	_show_jobs()
	_save()


## One contract. On the offer card (`ticked` given) it is a button with a tick
## box, dimmed when its stake cannot be covered; with a status it shows
## progress; with a payout, what it paid.
func _contract_row(o: Dictionary, st: Dictionary, paid: Dictionary, ticked: Variant = null, can: bool = true) -> Control:
	var c := Contracts.find(String(o.id))
	var choice := ticked != null
	var root := PanelContainer.new()
	root.set_meta("contract", c.id)
	var holder: Control = root
	if choice:
		root.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
		var b := Button.new()
		_style_button(b, PANEL_2, TEXT, 2, 12)
		b.disabled = not can
		b.pressed.connect(func() -> void: _toggle_contract(String(c.id)))
		root.add_child(b)
		var pad := MarginContainer.new()
		pad.add_theme_constant_override("margin_left", 10)
		pad.add_theme_constant_override("margin_right", 10)
		pad.add_theme_constant_override("margin_top", 6)
		pad.add_theme_constant_override("margin_bottom", 7)
		root.add_child(pad)
		holder = pad
		if not can:
			root.modulate.a = 0.45
	else:
		var style := _box(PANEL_2, 2, 12, false)
		style.content_margin_left = 10
		style.content_margin_right = 10
		style.content_margin_top = 5
		style.content_margin_bottom = 6
		root.add_theme_stylebox_override("panel", style)
	var line := _row(10)
	holder.add_child(line)
	if choice:
		var box := Widgets.Icon.new("check" if ticked else "box", 22.0)
		box.set_meta("ticked", bool(ticked))
		line.add_child(box)
	var words := _stack(1)
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(words)
	var head := _row(6)
	head.add_child(_icons(_iconize(Contracts.goal(c)), 14, TEXT, false))
	var state := String(st.get("state", ""))
	if state == "":
		var hue: Color = [CYAN, YELLOW, ORANGE][clampi(int(c.tier), 1, 3) - 1]
		head.add_child(_label(String(Contracts.tier(c).name), 12, hue))
	else:
		var tag := {"done": "Done", "failed": "Missed", "ready": "On liftoff", "open": ""}[state] as String
		if state == "open" and st.counted:
			tag = "%d/%d" % [mini(int(st.have), int(st.need)), int(st.need)]
		var hue := {"done": CYAN, "failed": RED, "ready": YELLOW, "open": DIM}[state] as Color
		head.add_child(_label(tag, 12, hue))
	words.add_child(head)
	var cur := "{%s}" % String(o.cur)
	var pays := ""
	var color := DIM
	if not paid.is_empty():
		pays = "Won %s%d" % [cur, int(paid.get(o.cur, 0))]
		if paid.has("upgrade"):
			pays += " and %s" % Content.upgrade(paid.upgrade).name
		color = CYAN
	elif state == "failed":
		pays = "Lost the stake: %s%d" % [cur, int(o.stake)]
		color = RED
	else:
		pays = "Stake %s%d  ·  wins %s%d" % [cur, int(o.stake), cur, int(o.back)]
		if Contracts.pays_upgrade(c) and not Progress.locked_upgrades(meta).is_empty():
			pays += " and an upgrade"
	words.add_child(_icons(pays, 12, color, false))
	if choice:
		_ignore_mouse(holder)
	return root
