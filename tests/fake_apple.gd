extends RefCounted
## Stands in for game/center_apple.gd in the tests: a Game Center in memory.
## Answers come back at once.

const Progress = preload("res://game/progress.gd")

## What the player's account would answer to a sign-in.
var lets_in := true
## No connection: every request fails.
var offline := false
var has: Array = []
var scores := {}
## Other players' scores, by board.
var others := {}
## The date the daily board started on; "" for today.
var board_day := ""
var shown := 0
## A daily board that is not running: takes scores, and keeps none.
var asleep := false
## Each thing sent, in order.
var sent: Array = []


func sign_in(done: Callable) -> void:
	done.call(lets_in, "" if lets_in else "cancelled")


func show() -> void:
	shown += 1


func achievements(done: Callable) -> void:
	done.call([] if offline else has.duplicate(), "offline" if offline else "")


func report(ids: Array, done: Callable) -> void:
	if not offline:
		has.append_array(ids)
		sent.append(["achievements", ids.duplicate()])
	done.call("offline" if offline else "")


func submit(board: String, score: int, done: Callable) -> void:
	if not offline:
		if not asleep:
			scores[board] = maxi(score, int(scores.get(board, 0)))
		sent.append([board, score])
	done.call("offline" if offline else "")


func place(board: String, done: Callable) -> void:
	if offline:
		done.call({}, "offline")
		return
	var rivals: Array = others.get(board, [])
	var out := {"rank": 0, "score": 0, "total": rivals.size(), "day": board_day if board_day != "" else Progress.today()}
	if scores.has(board):
		out.score = scores[board]
		out.rank = 1 + rivals.filter(func(s: int) -> bool: return s > scores[board]).size()
		out.total += 1
	done.call(out, "")
