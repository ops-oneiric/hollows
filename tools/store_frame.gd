extends Node2D
## Puts a screen from the game into an App Store picture: the tagline in the
## game's font, the screen in a plain device frame, a lens on the action and
## a few of the game's own characters along the top edge.

const Pen = preload("res://game/pen.gd")
const S = preload("res://game/sprites.gd")
const Content = preload("res://sim/content.gd")
const FONT := preload("res://fonts/Nunito-ExtraBold.ttf")

const TEXT := Color("#f4efff")
const YELLOW := Color("#ffd23f")
const SPACE := Color("#0c0e22")
const BEZEL := Color("#0a0810")
const EDGE := Color("#8d86a8")

## `line` is white and `loud` yellow. `rock` gives the colors behind. `full`:
## what it shows comes with the full game, which Apple wants said.
const SHOTS: Array[Dictionary] = [
	{"file": "tunnels", "line": "Your tunnels", "loud": "are their roads", "rock": "iron"},
	{"file": "draw", "line": "You draw it.", "loud": "The bots dig it.", "rock": "ice"},
	{"file": "wake", "line": "Dig too loud", "loud": "and they wake", "rock": "hive", "full": true},
	{"file": "boss", "line": "Every core", "loud": "hides a boss", "rock": "hollow", "full": true},
	{"file": "lava", "line": "Careful", "loud": "where you dig", "rock": "lava", "full": true},
	{"file": "rocks", "line": "Six rocks,", "loud": "six puzzles", "rock": "tide", "full": true, "note": "Iron and Ice are free, four more with a one-time in-app purchase"},
	{"file": "upgrades", "line": "Clear a wave,", "loud": "grab an upgrade", "rock": "ice"},
	{"file": "liftoff", "line": "Grab the ore.", "loud": "Get out alive.", "rock": "iron"},
	{"file": "paint", "line": "Make the rig", "loud": "your own", "rock": "hollow"},
	{"file": "daily", "line": "One rock a day.", "loud": "One try.", "rock": "tide", "full": true},
]
const FULL_NOTE := "Part of the full game, a one-time in-app purchase"

var _shot: Texture2D
var _i := 0
var _pad := false
var _lens := {}
var _size := Vector2.ZERO
var _pen := Pen.new()


## `lens`: {"from": a point on the screen in pixels, "zoom", "at": where the
## lens sits, as a fraction of the device's screen}, or empty.
static func make(root: Window, shot: Image, i: int, pad: bool, lens: Dictionary) -> Image:
	var view := SubViewport.new()
	view.size = shot.get_size()
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	view.msaa_2d = Viewport.MSAA_4X
	var frame: Node2D = new()
	shot.generate_mipmaps()
	frame._shot = ImageTexture.create_from_image(shot)
	frame._i = i
	frame._pad = pad
	frame._lens = lens
	frame._size = Vector2(shot.get_size())
	frame.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	view.add_child(frame)
	root.add_child(view)
	for n in 3:
		await root.get_tree().process_frame
	await RenderingServer.frame_post_draw
	var out := view.get_texture().get_image()
	view.queue_free()
	return out


func _draw() -> void:
	var about := SHOTS[_i]
	var look: Dictionary = Content.asteroid(about.rock).palette
	_sky(look)
	# The device, under the words and clear of the bottom.
	var top := _size.y * (0.24 if _pad else 0.232)
	var foot := _size.y * (0.045 if about.has("full") else 0.03)
	var bezel := _size.y * (0.0125 if _pad else 0.0085)
	var high := _size.y - top - foot - bezel * 2.0
	var screen := Rect2(0, top + bezel, high * _size.x / _size.y, high)
	screen.position.x = (_size.x - screen.size.x) / 2.0
	var round := high * (0.022 if _pad else 0.062)
	_box(screen.grow(bezel + 5.0), round + bezel + 5.0, EDGE)
	_box(screen.grow(bezel), round + bezel, BEZEL)
	_picture(screen, round)
	if not _pad:
		# The Dynamic Island, where the game leaves room for it.
		var k := high / 956.0
		_box(Rect2(screen.get_center().x - 62.0 * k, screen.position.y + 14.0 * k, 124.0 * k, 36.0 * k), 17.8 * k, Color.BLACK)
	_cast(screen.grow(bezel + 5.0))
	if not _lens.is_empty():
		_draw_lens(screen)
	_words(about, top)
	if about.has("full"):
		var px := int(_size.y * 0.0125)
		_line(about.get("note", FULL_NOTE), _size.y - foot * 0.5 + px * 0.36, px, Color("#c3bce0"), 0.0)


## The words fill the width as far as the longest line allows.
func _words(about: Dictionary, top: float) -> void:
	var px := int(_size.y * (0.062 if _pad else 0.057))
	for words: String in [about.line, about.loud]:
		var wide := FONT.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		px = mini(px, int(px * _size.x * 0.9 / wide))
	var first := top * (0.36 if _pad else 0.325)
	_line(about.line, first, px, TEXT, px * 0.055)
	_line(about.loud, first + px * 1.08, px, YELLOW, px * 0.055)


func _line(words: String, base: float, px: int, color: Color, drop: float) -> void:
	var wide := FONT.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var at := Vector2((_size.x - wide) / 2.0, base)
	if drop > 0.0:
		draw_string_outline(FONT, at + Vector2(0, drop), words, HORIZONTAL_ALIGNMENT_LEFT, -1, px, int(px * 0.12), Pen.OUTLINE)
		draw_string_outline(FONT, at, words, HORIZONTAL_ALIGNMENT_LEFT, -1, px, int(px * 0.12), Pen.OUTLINE)
	draw_string(FONT, at, words, HORIZONTAL_ALIGNMENT_LEFT, -1, px, color)


## Space, warmed by the rock's color, with the rock's own edge rising behind
## the device.
func _sky(look: Dictionary) -> void:
	var rock := Color(look.rock)
	var rim := Color(look.rim)
	var w := _size.x
	var h := _size.y
	var high := SPACE.lerp(rim, 0.16)
	var low := SPACE.lerp(rim, 0.34)
	draw_polygon(PackedVector2Array([Vector2.ZERO, Vector2(w, 0), Vector2(w, h), Vector2(0, h)]), PackedColorArray([high, high, low, low]))
	var dice := RandomNumberGenerator.new()
	dice.seed = 7 + _i
	for n in 130:
		var r := w * (0.0032 if n % 9 == 0 else 0.0016)
		Pen.disc_on(self, Vector2(dice.randf() * w, dice.randf() * h * 0.75), r, Color(1, 0.95, 0.85, dice.randf_range(0.25, 0.8)))
	for part: Array in [[0.0, Pen.OUTLINE], [0.007, rim], [0.019, rock.lerp(rim, 0.22)]]:
		var edge := PackedVector2Array([Vector2(w, h), Vector2(0, h)])
		for n in 121:
			var x := n / 120.0
			var a := x * 9.0 + _i * 1.7
			edge.append(Vector2(x * w, h * (0.60 + part[0] + 0.34 * (x - 0.5) * (x - 0.5) + 0.006 * sin(a * 2.1) + 0.004 * sin(a * 5.3))))
		draw_colored_polygon(edge, part[1])


func _box(rect: Rect2, r: float, color: Color) -> void:
	draw_colored_polygon(_outline(rect, r), color)


static func _outline(rect: Rect2, r: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var ends := [rect.end - Vector2(r, r), Vector2(rect.position.x + r, rect.end.y - r), rect.position + Vector2(r, r), Vector2(rect.end.x - r, rect.position.y + r)]
	for c in 4:
		for n in 25:
			out.append(ends[c] + Vector2.from_angle((c + n / 24.0) * PI / 2.0) * r)
	return out


func _picture(screen: Rect2, r: float) -> void:
	var points := _outline(screen, r)
	var uvs := PackedVector2Array()
	for p in points:
		uvs.append((p - screen.position) / screen.size)
	draw_colored_polygon(points, Color.WHITE, uvs, _shot)


func _draw_lens(screen: Rect2) -> void:
	var r := _size.x * (0.17 if _pad else 0.215)
	var c: Vector2 = screen.position + screen.size * Vector2(_lens.at)
	c = c.clamp(Vector2(r, r) * 1.08, _size - Vector2(r, r) * 1.08)
	var from: Vector2 = _lens.from
	var on := screen.position + from / _size * screen.size
	var small := r / float(_lens.zoom)
	# A pale beam from what it shows to the lens.
	var way := (c - on).normalized()
	var side := Vector2(-way.y, way.x)
	draw_colored_polygon(PackedVector2Array([on + side * small, c + side * r, c - side * r, on - side * small]), Color(1, 1, 1, 0.13))
	draw_arc(on, small, 0, TAU, 72, Color(1, 1, 1, 0.9), _size.x * 0.0035, true)
	Pen.disc_on(self, c, r * 1.06, Pen.OUTLINE)
	Pen.disc_on(self, c, r * 1.03, Color.WHITE)
	var points := PackedVector2Array()
	var uvs := PackedVector2Array()
	var reach := small * _size.x / screen.size.x
	for n in 96:
		var d := Vector2.from_angle(n / 96.0 * TAU)
		points.append(c + d * r)
		uvs.append((from + d * reach) / _size)
	draw_colored_polygon(points, Color.WHITE, uvs, _shot)


# ------------------------------------------------------- along the top edge

func _cast(frame: Rect2) -> void:
	var unit := _size.x * (0.031 if _pad else 0.05)
	_pen.font = FONT
	_pen.begin(self, Vector2(frame.position.x, frame.position.y), unit)
	var wide := frame.size.x / unit
	match _i:
		0:
			_rig(wide - 2.6, "prospector", {"gun_flash": 1.0, "look": Vector2(-1, 0.2)})
			_walker("crawler", 3.2, 1.7)
			_walker("shellback", 6.4, 1.6)
		1:
			_pen.push()
			_pen.move(3.2, -0.86)
			_pen.zoom(1.9)
			S.drill_bot(_pen, 0, 0, 1.0, 0.0, true, 0.4)
			_pen.pop()
		2:
			_pen.push()
			_pen.move(wide - 3.4, -1.25)
			_pen.zoom(0.95)
			S.nest_pod(_pen, 0, 0, 0.6, true, true)
			_pen.pop()
		3:
			_walker("bore_worm", 7.0, 1.0)
		4:
			_walker("cinder_mother", 4.4, 1.0)
		5:
			_hauler(3.4, [2, 3, 1, 2])
		6:
			_gems(wide - 3.2)
		7:
			_rig(wide - 2.6, "prospector", {"thrust": 1.0, "lift": 0.35})
		8:
			for n in 3:
				_rig(wide * (0.2 + n * 0.3), "prospector", {"paint": ["moo", "hot_rod", "bubblegum"][n]})
		9:
			_rig(3.4, "mole", {"caw": 0.9, "squint": 0.4})


func _rig(x: float, kind: String, more: Dictionary) -> void:
	var pose := {"t": 0.4, "hull_frac": 1.0, "gun_flash": 0.0, "gun_angle": PI, "thrust": 0.0, "lift": 0.0, "alarm": false, "kind": kind, "gun": false, "paint": ""}
	pose.merge(more, true)
	_pen.push()
	_pen.move(x, 0)
	_pen.zoom(0.8)
	S.rig(_pen, 0, 0, pose)
	_pen.pop()


func _walker(id: String, x: float, big: float) -> void:
	var def := Content.enemy(id)
	_pen.push()
	_pen.move(x, -def.size * 0.52 * big)
	_pen.zoom(big)
	var pts := PackedVector2Array()
	for n in maxi(1, def.segments):
		pts.append(Vector2(-n * def.size * 0.42, 0))
	S.enemy(_pen, def, pts, Vector2(1, 0), 0.35, 0.0, false, false)
	_pen.pop()


func _hauler(x: float, cargo: Array[int]) -> void:
	_pen.push()
	_pen.move(x, -0.86)
	_pen.zoom(1.9)
	S.hauler(_pen, 0, 0, 1.0, cargo, 0.4)
	_pen.pop()


func _gems(x: float) -> void:
	S.amber_gem(_pen, x - 1.7, -0.75, 0.75)
	S.amber_gem(_pen, x + 1.6, -0.65, 0.65)
	S.amber_gem(_pen, x, -1.05, 1.05)
