extends Container
## Places a run's parts for the screen's shape: the status strip, the board
## (the stage), the buttons (the tray), and on a wide screen the notes: the
## rig's words and the prompts, which there have room of their own.
##
##   STACK   strip, board and tray one above the other: phones and iPads
##   CORNER  the strip on top, and the tray in a slim column beside the board:
##           a folding phone folded and upright
##   RAIL    the board as tall as the screen, everything else in that column:
##           a folding phone open and upright
##   SPLIT   the board on one page, everything else on the other: a folding
##           phone held sideways

enum {STACK, CORNER, RAIL, SPLIT}

## The column's width in CORNER and RAIL: two devices side by side.
const RAIL_W := 116.0

var shape := STACK
## The buttons are on the left, in every shape but STACK.
var lefty := false
## In SPLIT, the width of the board's page, and the bare space between the
## pages. An open phone's fold runs down the middle of that space.
var page := 0.0
var gap := 0.0
## In CORNER, the width at the right of the strip that belongs to the system's
## clock and camera. The tray's column may use what is below them.
var clock := 0.0

var strip: Control
var stage: Control
var tray: Control
var notes: Control


func _notification(what: int) -> void:
	if what != NOTIFICATION_SORT_CHILDREN:
		return
	var top := strip.get_combined_minimum_size().y
	var foot := tray.get_combined_minimum_size().y
	# The column or page of buttons, and the board's own.
	var side := size.x
	var board := size.x
	match shape:
		CORNER, RAIL:
			side = RAIL_W
			board = size.x - RAIL_W - 6.0
		SPLIT:
			side = size.x - page - gap
			board = page
	var side_x := 0.0 if lefty else size.x - side
	var board_x := size.x - board if lefty else 0.0
	var whole := shape == STACK or shape == CORNER
	fit_child_in_rect(strip, Rect2(0.0, 0.0, size.x - clock, top) if whole else Rect2(side_x, 0.0, side, top))
	fit_child_in_rect(tray, Rect2(side_x, size.y - foot, side, foot))
	fit_child_in_rect(notes, Rect2(side_x, top, side, maxf(0.0, size.y - top - foot)))
	match shape:
		STACK:
			fit_child_in_rect(stage, Rect2(0.0, top, size.x, maxf(0.0, size.y - top - foot)))
		CORNER:
			fit_child_in_rect(stage, Rect2(board_x, top, board, maxf(0.0, size.y - top)))
		_:
			fit_child_in_rect(stage, Rect2(board_x, 0.0, board, size.y))
