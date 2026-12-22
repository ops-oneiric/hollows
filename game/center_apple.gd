extends RefCounted
## The few GameKit calls the game makes, through the Game Center half of
## GodotApplePlugins (built into addons/ on a Mac by tools/build_apple.sh; not
## kept in the repository). Every answer comes back on the main thread, with
## an error text that is "" when all went well.
##
## Class names are looked up as text because the library, and so its classes,
## exist only in the iPhone build.

## GKLeaderboard's PlayerScope and TimeScope. A daily board starts again each
## day, so its "all time" is today.
const GLOBAL := 0
const ALL_TIME := 2
## GKGameCenterViewController's whole Game Center screen.
const DASHBOARD := 4

var _kit: Object = null
var _signed := Callable()
var _error := ""


static func present() -> bool:
	return ClassDB.class_exists("GameCenterManager") and ClassDB.class_exists("GKLeaderboard")


func _init() -> void:
	_kit = ClassDB.instantiate("GameCenterManager")
	_kit.connect("authentication_error", func(message: String) -> void: _error = message)
	_kit.connect("authentication_result", func(good: bool) -> void:
		var why := _error
		_error = ""
		if _signed.is_valid():
			_signed.call_deferred(good, why))


## done(signed_in: bool, error: String). Apple calls again if the player
## signs in or out later.
func sign_in(done: Callable) -> void:
	_signed = done
	_error = ""
	_kit.call("authenticate")


func show() -> void:
	ClassDB.class_call_static("GKGameCenterViewController", "show_type", DASHBOARD)


## done(ids: Array, error): the achievements this account has completed.
func achievements(done: Callable) -> void:
	ClassDB.class_call_static("GKAchievement", "load_achievements", func(list: Variant, error: Variant) -> void:
		var ids: Array = []
		if list is Array:
			for a: Object in list:
				if a != null and bool(a.get("is_completed")):
					ids.append(String(a.get("identifier")))
		done.call_deferred(ids, _text(error)))


## done(error)
func report(ids: Array, done: Callable) -> void:
	var list := []
	for id: String in ids:
		var a: Object = ClassDB.class_call_static("GKAchievement", "make", id)
		a.set("percent_complete", 100.0)
		a.set("shows_completion_banner", true)
		list.append(a)
	ClassDB.class_call_static("GKAchievement", "report_achievement", list, func(error: Variant) -> void:
		done.call_deferred(_text(error)))


## done(error)
func submit(board: String, score: int, done: Callable) -> void:
	_board(board, func(b: Object, error: String) -> void:
		if b == null:
			done.call(error)
			return
		b.call("submit_score", score, 0, _kit.get("local_player"), func(e: Variant) -> void:
			done.call_deferred(_text(e))))


## done(place, error): {rank, total, score, day, about}. Rank 0 is no score
## there yet; day is the UTC date a daily board started on, "" for a plain
## board or one that is not running; about is the board's own account of
## itself, for the log.
func place(board: String, done: Callable) -> void:
	_board(board, func(b: Object, error: String) -> void:
		if b == null:
			done.call({}, error)
			return
		var from := float(b.get("start_date"))
		var day := Time.get_date_string_from_unix_time(int(from)) if from > 0.0 else ""
		var about := "%s, type %s, from %s, next %s, lasts %s s" % [b.get("title"), b.get("type"),
			_when(from), _when(float(b.get("next_start_date"))), b.get("duration")]
		b.call("load_local_player_entries", GLOBAL, ALL_TIME, 1, 1, func(mine: Variant, _list: Variant, total: Variant, e: Variant) -> void:
			var out := {"rank": 0, "score": 0, "total": int(total) if total != null else 0, "day": day, "about": about}
			if mine is Object and mine != null:
				out.rank = int(mine.get("rank"))
				out.score = int(mine.get("score"))
			done.call_deferred(out, _text(e))))


## Finds a leaderboard, always afresh: a daily one is a new board each day.
func _board(id: String, then: Callable) -> void:
	ClassDB.class_call_static("GKLeaderboard", "load_leaderboards", PackedStringArray([id]), func(list: Variant, error: Variant) -> void:
		var found: Object = null
		if list is Array:
			for b: Object in list:
				if b != null and String(b.get("base_leaderboard_id")) == id:
					found = b
		var why := _text(error)
		if found == null and why == "":
			why = "no leaderboard %s" % id
		then.call_deferred(found, why))


static func _when(unix: float) -> String:
	return Time.get_datetime_string_from_unix_time(int(unix)) if unix > 0.0 else "never"


## An error as text; "" for none.
static func _text(error: Variant) -> String:
	if error == null:
		return ""
	if error is Object:
		return "%s (%s %s)" % [error.get("message"), error.get("domain"), error.get("code")]
	return str(error)
