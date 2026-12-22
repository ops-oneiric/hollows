extends Node
## Game Center: two leaderboards (the daily rock, the best haul) and the
## achievements in data/center.json.
##
## Nothing is sent on the game's word alone. When a run ends its recorded
## seed and moves are played again from the start, off the main thread, and
## the score and achievements are read from that second playing. What it earns
## waits in the save (`book`) until the player is signed in and Apple has
## taken it, so runs flown offline or signed out count later.
##
## The daily board belongs to one UTC day, so a daily score that has not been
## sent when the day ends is dropped.
##
## `apple` speaks to GameKit (game/center_apple.gd). It is null where the
## library is missing (desktop, simulator, a build without it), and the tests
## put a stand-in there.

const Progress = preload("res://game/progress.gd")
const RunLog = preload("res://game/runlog.gd")
const Storage = preload("res://game/storage.gd")
const World = preload("res://sim/world.gd")
const Apple = preload("res://game/center_apple.gd")

## Signed in or out, or a rank or note to redraw.
signal changed
## `book` was written to, so the save should be.
signal book_changed

## Runs waiting for their check are capped here; the oldest go first.
const CHECK_CAP := 20

var apple: Object = null
## The part of the save this keeps: see fresh_book().
var book := fresh_book()
var signed_in := false
## Asked Apple to sign in and not heard back.
var signing_in := false
## Why the last sign-in did not work, for the Game Center card.
var note := ""
## Today's place on the daily board: {day, rank, total}, or {}.
var rank := {}
## How today's daily score stands: "" (nothing to say), "sending", "sent"
## (Apple took it, but the board does not show it yet), "waiting" (no answer;
## it goes later) or "closed" (its day ended first).
var daily_state := ""

var _task := -1
var _task_out: Array = []
## Achievements this Apple account already has; null until Apple has said.
var _have: Variant = null
var _best_sent := 0
var _sending := {}
var _asked_rank := -1000000

static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/center.json"))
		assert(parsed is Dictionary, "Could not read res://data/center.json")
		_data = parsed
	return _data


static func fresh_book() -> Dictionary:
	# check: [{file, day}] runs still to be played again.
	# best: the best checked haul. daily: {day, score} not yet sent, or {}.
	# earned: achievement ids.
	return {"check": [], "best": 0, "daily": {}, "earned": []}


## Reads a saved book, dropping anything it should not hold.
static func read_book(raw: Variant) -> Dictionary:
	var out := fresh_book()
	if not raw is Dictionary:
		return out
	if raw.get("check") is Array:
		for c: Variant in raw.check:
			if c is Dictionary and _is_run_name(String(c.get("file", ""))) and out.check.size() < CHECK_CAP:
				var day := String(c.get("day", ""))
				out.check.append({"file": String(c.file), "day": day if Progress._is_day(day) else ""})
	out.best = maxi(0, int(raw.get("best", 0)))
	var d: Variant = raw.get("daily")
	if d is Dictionary and Progress._is_day(String(d.get("day", ""))):
		out.daily = {"day": String(d.day), "score": maxi(0, int(d.get("score", 0)))}
	if raw.get("earned") is Array:
		for a: Dictionary in data().achievements:
			if raw.earned.has(a.id):
				out.earned.append(String(a.id))
	return out


static func _is_run_name(name: String) -> bool:
	return name.ends_with(".json") and name == name.get_file() and name.is_valid_filename()


func _ready() -> void:
	set_process(false)
	if apple == null and Apple.present():
		apple = Apple.new()
	_log("Game Center: %s" % ("present" if apple != null else "not in this build"))


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


## Whether to show anything about Game Center at all.
func present() -> bool:
	return apple != null


# --------------------------------------------------------------- signing in

## Asks Apple to sign the player in. It is silent for a player who uses Game
## Center already; anyone else gets Apple's own sheet, which can be declined.
func sign_in() -> void:
	if apple == null or signed_in or signing_in:
		return
	signing_in = true
	note = ""
	changed.emit()
	apple.call("sign_in", _on_signed)


func _on_signed(good: bool, error: String) -> void:
	_log("sign-in: %s %s" % [good, error])
	signing_in = false
	if good != signed_in:
		# Another account may have come in, so ask again what it has.
		_have = null
		_best_sent = 0
		rank = {}
	signed_in = good
	note = "" if good else "Not signed in. Game Center can be turned on in the Settings app."
	changed.emit()
	if good:
		if OS.is_debug_build() and OS.get_name() == "iOS":
			for board: String in [data().daily, data().best]:
				apple.call("place", board, func(place: Dictionary, trouble: String) -> void:
					_log("%s: %s %s" % [board, place, trouble]))
		send()


## Apple's own Game Center screen.
func open() -> void:
	if apple != null and signed_in:
		apple.call("show")


# ------------------------------------------------------------ checking runs

## A run has ended and been recorded in `path`. `day` is the daily rock's
## date, or "".
func add_run(path: String, day: String) -> void:
	if path == "":
		return
	book.check.append({"file": path.get_file(), "day": day})
	while book.check.size() > CHECK_CAP:
		book.check.pop_front()
	if day != "":
		daily_state = "sending" if signed_in else ""
		rank = {}


## Facts that need no run to prove them: a streak already flown.
func add_streak(best: int) -> void:
	for a: Dictionary in data().achievements:
		if String(a.need) == "streak" and best >= int(a.count):
			_earn(String(a.id))


## Plays the waiting runs again, one at a time. Calls send() at the end.
func check() -> void:
	if _task >= 0:
		return
	if book.check.is_empty():
		send()
		return
	var next: Dictionary = book.check[0]
	var path := Storage.runs_dir().path_join(String(next.file))
	var day := String(next.day)
	var out: Array = [{}]
	_task_out = out
	# Loaded here, so the worker does not race the main thread to read it.
	data()
	_task = WorkerThreadPool.add_task(func() -> void:
		out[0] = judge(RunLog.load_run(path), day), false, "check")
	set_process(true)


func _process(_dt: float) -> void:
	if _task < 0:
		set_process(false)
		return
	if not WorkerThreadPool.is_task_completed(_task):
		return
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	var done: Dictionary = book.check.pop_front()
	_take(_task_out[0], String(done.day))
	_task_out = []
	book_changed.emit()
	check()


## Plays a recorded run again and says what it is worth: {} when the record
## does not hold together, else {score, daily, gentle, earned}. `daily` is
## true only if it was that day's rock, flown with the daily kit.
static func judge(rec: Dictionary, day: String) -> Dictionary:
	if rec.is_empty():
		return {}
	var w := World.replay(rec.cfg, rec.log)
	if w.phase != "over" or w.result != String(rec.get("result", "")) or w.banked != int(rec.get("banked", -1)):
		return {}
	var earned: Array[String] = []
	for a: Dictionary in data().achievements:
		var got := false
		match String(a.need):
			"lift": got = w.result == "lifted"
			"core": got = w.core_cleared()
			"kill": got = int(w.kills_by.get(String(a.kind), 0)) > 0
			"hazard": got = w.result == "lifted" and w.hazard >= int(a.count)
			"ore": got = w.banked >= int(a.count)
		if got:
			earned.append(String(a.id))
	return {"score": w.banked, "gentle": w.gentle, "earned": earned, "daily": day != "" and _is_daily(w, day)}


static func _is_daily(w: World, day: String) -> bool:
	var d := Progress.daily_for(day)
	var kit := World.new(int(d.seed), String(d.asteroid), String(d.rig), Progress.daily_loadout(), {"hazard": d.hazard, "mods": d.mods})
	return JSON.stringify(w.config(), "", true) == JSON.stringify(kit.config(), "", true)


func _take(facts: Dictionary, day: String) -> void:
	if facts.is_empty():
		_log("a run did not check out, so nothing from it is sent")
		daily_state = ""
		changed.emit()
		return
	# The guided drop's broods are smaller, so it does not compete.
	if not facts.gentle:
		book.best = maxi(int(book.best), int(facts.score))
	for id: String in facts.earned:
		_earn(id)
	if day != "" and facts.daily:
		book.daily = {"day": day, "score": int(facts.score)}


func _earn(id: String) -> void:
	if not book.earned.has(id):
		book.earned.append(id)


# ------------------------------------------------------------------ sending

## Sends whatever Apple does not have yet. Safe to call at any time.
func send() -> void:
	if apple == null or not signed_in:
		return
	if _have == null:
		if _start("have"):
			apple.call("achievements", _on_have)
	else:
		_send_earned()
	if int(book.best) > _best_sent and _start("best"):
		var score := int(book.best)
		apple.call("submit", String(data().best), score, _on_best.bind(score))
	if not book.daily.is_empty():
		if String(book.daily.day) != Progress.today():
			_drop_daily()
		elif _start("daily"):
			daily_state = "sending"
			changed.emit()
			# One try is one score, on every device: if the account already has
			# one today, it stands.
			apple.call("place", String(data().daily), _on_place_before.bind(book.daily.duplicate()))


## Claims a kind of request, so that two never overlap.
func _start(what: String) -> bool:
	if _sending.has(what):
		return false
	_sending[what] = true
	return true


func _on_have(ids: Variant, error: String) -> void:
	_sending.erase("have")
	_log("achievements held: %s %s" % [ids, error])
	if ids is Array and error == "":
		_have = ids
		_send_earned()


func _send_earned() -> void:
	var due: Array = book.earned.filter(func(id: String) -> bool: return not _have.has(id))
	if due.is_empty() or not _start("earned"):
		return
	apple.call("report", due, _on_reported.bind(due))


func _on_reported(error: String, ids: Array) -> void:
	_sending.erase("earned")
	_log("achievements sent: %s %s" % [ids, error])
	if error == "" and _have is Array:
		_have.append_array(ids)


func _on_best(error: String, score: int) -> void:
	_sending.erase("best")
	_log("best haul %d: %s" % [score, error if error != "" else "sent"])
	if error == "":
		_best_sent = maxi(_best_sent, score)


func _on_place_before(place: Dictionary, error: String, entry: Dictionary) -> void:
	_log("daily board before: %s %s" % [place, error])
	var board_day := String(place.get("day", ""))
	if String(entry.day) != Progress.today():
		# A new day began while Apple answered.
		_sending.erase("daily")
		_drop_daily()
		return
	# Without a board there was no answer at all. And a phone with its date
	# moved flies another day's rock, but the board knows what day it is: the
	# score waits, and goes only if that day comes.
	if place.is_empty() or (board_day != "" and board_day != String(entry.day)):
		_sending.erase("daily")
		daily_state = "waiting"
		changed.emit()
		return
	if int(place.get("rank", 0)) > 0:
		_sending.erase("daily")
		_set_rank(place, String(entry.day))
		return
	apple.call("submit", String(data().daily), int(entry.score), _on_daily.bind(entry))


func _on_daily(error: String, entry: Dictionary) -> void:
	_sending.erase("daily")
	_log("daily %s: %s" % [entry, error if error != "" else "sent"])
	if error != "":
		daily_state = "waiting"
		changed.emit()
		return
	# Apple also says yes to a score for a board that is not running, and
	# keeps nothing. So it stays in the book, to be sent again, until the
	# board shows it. Apple takes a moment to place a new score.
	daily_state = "sent"
	changed.emit()
	_ask_rank_in(1.5)


func _drop_daily() -> void:
	_log("the daily's board has closed: %s" % book.daily)
	book.daily = {}
	daily_state = "closed"
	book_changed.emit()
	changed.emit()


# --------------------------------------------------------------------- rank

func _ask_rank_in(seconds: float) -> void:
	if is_inside_tree():
		await get_tree().create_timer(seconds).timeout
	ask_rank(true)


## Asks where the player stands today, at most once a minute unless `now`.
func ask_rank(now: bool = false) -> void:
	if apple == null or not signed_in:
		return
	if not now and Time.get_ticks_msec() - _asked_rank < 60000:
		return
	if not _start("rank"):
		return
	_asked_rank = Time.get_ticks_msec()
	apple.call("place", String(data().daily), _on_rank.bind(Progress.today()))


func _on_rank(place: Dictionary, error: String, day: String) -> void:
	_sending.erase("rank")
	_log("daily place: %s %s" % [place, error])
	if error == "" and int(place.get("rank", 0)) > 0 and String(place.get("day", day)) == day:
		_set_rank(place, day)


## The board shows a score for the day, so that day's is done with.
func _set_rank(place: Dictionary, day: String) -> void:
	if not book.daily.is_empty() and String(book.daily.day) == day:
		book.daily = {}
		book_changed.emit()
	rank = {"day": day, "rank": int(place.rank), "total": maxi(int(place.rank), int(place.get("total", 0)))}
	daily_state = "sent"
	changed.emit()


## One line about today's daily score, or "" when there is nothing to say.
func daily_line() -> String:
	if apple == null or not signed_in:
		return ""
	if not rank.is_empty() and String(rank.day) == Progress.today():
		return "Rank %d of %d today" % [rank.rank, rank.total]
	match daily_state:
		"sending":
			return "Sending to today's leaderboard…"
		"sent":
			return "Sent. Your rank shows once Game Center has it."
		"waiting":
			return "Not sent yet. It goes when Game Center answers."
		"closed":
			return "Finished after midnight UTC, so it is not ranked."
	return ""


## Debug builds keep a log of what Game Center says, in the app's data folder
## (center_log.txt), to read off a test phone.
func _log(text: String) -> void:
	if not OS.is_debug_build() or OS.get_name() != "iOS":
		return
	var f := FileAccess.open("user://center_log.txt", FileAccess.READ_WRITE)
	if f == null:
		f = FileAccess.open("user://center_log.txt", FileAccess.WRITE)
	if f == null:
		return
	f.seek_end()
	f.store_line("%s  %s" % [Time.get_datetime_string_from_system(true), text])
