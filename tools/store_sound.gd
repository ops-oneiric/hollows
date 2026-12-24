extends "res://game/sound.gd"
## The game's sounds for the App Store video. The game spaces repeated sounds
## by the clock on the wall, which runs far ahead of a video being made frame
## by frame; here they are spaced by the video's own time.

## Set each frame, in milliseconds.
var clock := 0

var _said := {}


func cue(id: String, gate: String = "", pitch: float = 1.0) -> void:
	if gate != "":
		if clock - int(_said.get(gate, -100000)) < int(GAPS[gate]):
			return
		_said[gate] = clock
	super.cue(id, "", pitch)
