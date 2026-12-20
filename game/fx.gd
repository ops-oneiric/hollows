extends RefCounted
## Short-lived visual effects. Drawing only: nothing here feeds back into the
## simulation, so it is free to use the engine's random numbers.

const Pen = preload("res://game/pen.gd")
const Widgets = preload("res://game/widgets.gd")

var particles: Array[Dictionary] = []
var tracers: Array[Dictionary] = []
var rings: Array[Dictionary] = []
var labels: Array[Dictionary] = []
var shake := 0.0


func burst(x: float, y: float, n: int, color: Color, speed: float = 2.5, r: float = 0.12, life: float = 0.5) -> void:
	if particles.size() > 400:
		return
	for i in n:
		var a := randf() * TAU
		var v := speed * (0.3 + randf() * 0.7)
		particles.append({
			"x": x, "y": y, "vx": cos(a) * v, "vy": sin(a) * v,
			"life": life, "max": life, "r": r * (0.6 + randf() * 0.8), "color": color,
		})


func tracer(x1: float, y1: float, x2: float, y2: float, color: Color, w: float = 0.1, life: float = 0.1) -> void:
	tracers.append({"x1": x1, "y1": y1, "x2": x2, "y2": y2, "life": life, "max": life, "color": color, "w": w})


## A jagged bolt, for the arc coil.
func bolt(x1: float, y1: float, x2: float, y2: float, color: Color) -> void:
	var px := x1
	var py := y1
	for i in range(1, 5):
		var f := i / 4.0
		var nx := lerpf(x1, x2, f) + ((randf() - 0.5) * 0.6 if i < 4 else 0.0)
		var ny := lerpf(y1, y2, f) + ((randf() - 0.5) * 0.6 if i < 4 else 0.0)
		tracer(px, py, nx, ny, color, 0.09, 0.14)
		px = nx
		py = ny


func ring(x: float, y: float, r0: float, r1: float, color: Color, life: float = 0.4, w: float = 0.12) -> void:
	rings.append({"x": x, "y": y, "r0": r0, "r1": r1, "life": life, "max": life, "color": color, "w": w})


## A floating label. With `icon` ("ore", "amber", ...) the picture goes
## before the number, as a quantity reads elsewhere in the game.
func label(x: float, y: float, text: String, color: Color, size: float = 0.9, life: float = 1.1, icon: String = "") -> void:
	labels.append({"x": x, "y": y, "text": text, "life": life, "max": life, "color": color, "size": size, "icon": icon})


func update(dt: float) -> void:
	for p in particles:
		p.life -= dt
		p.x += p.vx * dt
		p.y += p.vy * dt
		p.vx *= 0.9
		p.vy = p.vy * 0.9 + 3.0 * dt
	for t in tracers:
		t.life -= dt
	for r in rings:
		r.life -= dt
	for l in labels:
		l.life -= dt
		l.y -= dt * 1.2
	particles = particles.filter(_alive)
	tracers = tracers.filter(_alive)
	rings = rings.filter(_alive)
	labels = labels.filter(_alive)
	shake = maxf(0.0, shake - dt * 2.5)


func _alive(d: Dictionary) -> bool:
	return d.life > 0.0


func draw(p: Pen) -> void:
	for t in tracers:
		p.alpha = t.life / t.max
		p.line(t.x1, t.y1, t.x2, t.y2, t.color, t.w)
	for r in rings:
		var f: float = 1.0 - r.life / r.max
		p.alpha = 1.0 - f
		p.ring(r.x, r.y, lerpf(r.r0, r.r1, f), r.color, r.w)
	for d in particles:
		p.alpha = minf(1.0, d.life / d.max * 1.5)
		p.circle(d.x, d.y, d.r, d.color)
	p.alpha = 1.0


## Labels are sized in pixels so small text stays readable.
func draw_labels(p: Pen, min_px: float) -> void:
	for l in labels:
		var size := maxf(min_px, l.size * p.k * 1.15)
		p.alpha = minf(1.0, l.life / l.max * 2.0)
		if l.icon == "":
			p.text(l.x, l.y, l.text, size, l.color, size * 0.28)
			continue
		# The picture goes right before the number, as a currency sign: "+",
		# then the icon, then the amount.
		var text: String = l.text
		var sign := ""
		if text.begins_with("+") or text.begins_with("-"):
			sign = text.substr(0, 1)
			text = text.substr(1)
		var sign_w: float = p.font.get_string_size(sign, HORIZONTAL_ALIGNMENT_LEFT, -1, roundi(size)).x / p.k if sign != "" else 0.0
		var text_w: float = p.font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, roundi(size)).x / p.k
		# The picture has a clear margin of its own, so it sits a little into
		# the sign's space and takes less room than it is drawn.
		var icon_w := size * 0.9 / p.k
		var tuck := size * 0.12 / p.k if sign != "" else 0.0
		var left: float = l.x - (sign_w - tuck + icon_w + text_w) * 0.5
		if sign != "":
			p.text(left + sign_w * 0.5, l.y, sign, size, l.color, size * 0.28)
		left += sign_w - tuck
		p.image(left + icon_w * 0.5, l.y, Widgets.icon_texture(l.icon), size * 1.1)
		p.text(left + icon_w + text_w * 0.5, l.y, text, size, l.color, size * 0.28)
	p.alpha = 1.0
