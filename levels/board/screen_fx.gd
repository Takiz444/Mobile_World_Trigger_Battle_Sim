class_name ScreenFx
extends Control
## The manga layer of combat: 2D effects drawn over the 3D board and under
## the HUD, in DosStyle's pixel font and palette. Purely cosmetic.
##
##   popup        pixel text pinned to a world point (damage, BLOCK, MISS)
##   word         a manga sound word ("ZAN!") in a jagged burst
##   impact_frame a two-frame flash with focus lines (heavy hits, bail-outs)
##   focus_lines  radial speed lines closing on a point (heavy wind-ups)
##   glint        a scope glint star (sniper wind-up)
##   icon         a card sprite popping above a character (Look, Bagworm)
##
## Runs on unscaled frame time, so effects keep moving through a hit-stop
## (Engine.time_scale dip) and advance by frame under --write-movie.

var camera: Camera3D

var _items: Array = []


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func popup(world: Vector3, text: String, color: Color, scale_px: int = 2, rise: float = 34.0, life: float = 0.9) -> void:
	_add({ "kind": "popup", "world": world, "text": text, "color": color, "scale": scale_px, "rise": rise,
		"life": life, "jitter": Vector2(randf_range(-10, 10), 0) })


func word(world: Vector3, text: String, color: Color, edge: Color = DosStyle.INK) -> void:
	if text == "":
		return
	_add({ "kind": "word", "world": world, "text": text, "color": color, "edge": edge, "life": 0.7,
		"tilt": randf_range(-0.22, 0.22), "jitter": Vector2(randf_range(-18, 18), randf_range(-30, -14)) })


func impact_frame(world: Vector3, color: Color = DosStyle.TEXT) -> void:
	_add({ "kind": "impact", "world": world, "color": color, "life": 0.16 })


func focus_lines(world: Vector3, color: Color = DosStyle.TEXT, life: float = 0.3) -> void:
	_add({ "kind": "lines", "world": world, "color": color, "life": life, "seed": randi() })


func glint(world: Vector3, color: Color = DosStyle.TEXT) -> void:
	_add({ "kind": "glint", "world": world, "color": color, "life": 0.28 })


func icon(world: Vector3, card_name: String, life: float = 0.8) -> void:
	_add({ "kind": "icon", "world": world, "tex": DosStyle.sprite(card_name), "life": life })


func _add(item: Dictionary) -> void:
	item["age"] = 0.0
	_items.append(item)
	queue_redraw()


func _process(delta: float) -> void:
	var dt := clampf(delta / maxf(Engine.time_scale, 0.001), 0.0, 0.1)
	if _items.is_empty():
		return
	for it in _items:
		it["age"] = float(it["age"]) + dt
	_items = _items.filter(func(it: Dictionary) -> bool: return float(it["age"]) < float(it["life"]))
	queue_redraw()


func _screen(world: Vector3) -> Vector2:
	if camera == null or not is_instance_valid(camera):
		return size * 0.5
	return camera.unproject_position(world)


func _draw() -> void:
	# Impact frames first: everything else stays readable on top of them.
	for it in _items:
		if it["kind"] == "impact":
			_draw_impact(it)
	for it in _items:
		match it["kind"]:
			"lines":
				_draw_lines(it)
			"glint":
				_draw_glint(it)
			"icon":
				_draw_icon(it)
	for it in _items:
		match it["kind"]:
			"word":
				_draw_word(it)
			"popup":
				_draw_popup(it)


func _draw_popup(it: Dictionary) -> void:
	var k := float(it["age"]) / float(it["life"])
	# Blink out over the last quarter, like an old arcade score.
	if k > 0.75 and int(float(it["age"]) * 30.0) % 2 == 0:
		return
	var s: int = int(it["scale"])
	# Pop: one frame a size up, then settle.
	var sc := s + 1 if float(it["age"]) < 0.06 else s
	var rise := float(it["rise"]) * (1.0 - pow(1.0 - minf(k * 1.6, 1.0), 3.0))
	var p := _screen(it["world"]) + (it["jitter"] as Vector2) - Vector2(0, rise)
	var text: String = it["text"]
	var w := DosStyle.text_width(text, sc)
	DosStyle.draw_text(self, (p + Vector2(-w * 0.5, 0)).round(), text, sc, it["color"])


func _draw_word(it: Dictionary) -> void:
	var age := float(it["age"])
	var k := age / float(it["life"])
	var text: String = it["text"]
	var sc := 3 if text.length() > 5 else 4
	var p := _screen(it["world"]) + (it["jitter"] as Vector2)
	var shake := Vector2(randf_range(-2, 2), randf_range(-2, 2)) if age < 0.15 else Vector2.ZERO
	var grow := 1.35 if age < 0.05 else 1.0
	var w := DosStyle.text_width(text, sc)
	var h := DosStyle.GLYPH_H * sc
	draw_set_transform(p + shake, float(it["tilt"]), Vector2(grow, grow))
	# Jagged burst behind the word (white with an ink edge).
	var rx := w * 0.5 + 16.0
	var ry := h * 0.5 + 14.0
	var pts := PackedVector2Array()
	var spikes := 14
	for i in spikes * 2:
		var a := TAU * i / (spikes * 2)
		var r := 1.0 if i % 2 == 0 else 0.72
		pts.append(Vector2(cos(a) * rx * r, sin(a) * ry * r).round())
	if k < 0.85:
		var outline := PackedVector2Array(pts)
		for i in outline.size():
			outline[i] = outline[i] * 1.12
		draw_colored_polygon(outline, it["edge"])
		draw_colored_polygon(pts, DosStyle.TEXT)
	DosStyle.draw_text(self, Vector2(-w * 0.5, h * 0.5).round(), text, sc, it["color"], -1.0, HORIZONTAL_ALIGNMENT_LEFT, DosStyle.INK)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_impact(it: Dictionary) -> void:
	var age := float(it["age"])
	var p := _screen(it["world"])
	var full := Rect2(Vector2.ZERO, size)
	# Frame 1: ink screen, white focus burst. Frame 2: white screen, ink burst.
	var first := age < 0.05
	var bg := DosStyle.INK if first else (it["color"] as Color)
	var fg := (it["color"] as Color) if first else DosStyle.INK
	var a := 0.55 if first else 0.4 * (1.0 - age / float(it["life"]))
	draw_rect(full, Color(bg, a))
	_burst_lines(p, fg, 28, 0.25, age)


func _draw_lines(it: Dictionary) -> void:
	var p := _screen(it["world"])
	var k := float(it["age"]) / float(it["life"])
	seed(int(it["seed"]) + int(float(it["age"]) * 20.0))
	_burst_lines(p, Color(it["color"], 0.85 * (1.0 - k)), 22, 0.45 - 0.2 * k, float(it["age"]))


## Manga focus lines: thin wedges from off-screen toward `p`, stopping short
## of it (a clear ring around the subject).
func _burst_lines(p: Vector2, color: Color, count: int, gap: float, age: float) -> void:
	var reach := size.length()
	var inner := minf(size.x, size.y) * gap
	for i in count:
		var a := TAU * i / count + sin(i * 12.9898 + floorf(age * 20.0)) * 0.08
		var d := Vector2.from_angle(a)
		var side := d.orthogonal() * (3.0 + float(i % 3) * 2.0)
		var start := p + d * (inner + float(i % 4) * 14.0)
		var end := p + d * reach
		draw_colored_polygon(PackedVector2Array([start, end + side, end - side]), color)


func _draw_glint(it: Dictionary) -> void:
	var k := float(it["age"]) / float(it["life"])
	var p := _screen(it["world"]).round()
	var r := roundf(4.0 + 14.0 * sin(k * PI))
	var c: Color = it["color"]
	# A 4-point pixel star: long cross plus a short diagonal cross.
	draw_rect(Rect2(p.x - r, p.y - 1, r * 2 + 1, 3), c)
	draw_rect(Rect2(p.x - 1, p.y - r, 3, r * 2 + 1), c)
	var d := roundf(r * 0.4)
	for i in range(-int(d), int(d) + 1, 2):
		draw_rect(Rect2(p.x + i - 1, p.y + i - 1, 3, 3), c)
		draw_rect(Rect2(p.x + i - 1, p.y - i - 1, 3, 3), c)
	draw_rect(Rect2(p.x - 3, p.y - 3, 7, 7), DosStyle.TEXT)


func _draw_icon(it: Dictionary) -> void:
	var age := float(it["age"])
	var k := age / float(it["life"])
	if k > 0.7 and int(age * 30.0) % 2 == 0:
		return
	var p := _screen(it["world"]) - Vector2(0, 30 + 14.0 * minf(k * 3.0, 1.0))
	var s := 3.0 if age < 0.06 else 2.0
	var tex: Texture2D = it["tex"]
	var r := Rect2((p - Vector2(8, 8) * s).round(), Vector2(16, 16) * s)
	draw_rect(r.grow(s), DosStyle.INK)
	draw_rect(r, DosStyle.PANEL)
	draw_texture_rect(tex, r, false)
