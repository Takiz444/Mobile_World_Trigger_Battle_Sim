class_name PixelCard
extends Control
## One trigger card in the pixel look (GameStyle.PIXEL), at any size: frame
## in the card's DosStyle colour, a grey bevelled face, the 16x16 sprite at a
## whole-pixel scale picked from the card size, a name plate, a seconds chip
## and a Trion chip. Cards in a hand sway and bob on their own phase with a
## shine sweep (Balatro-style), lift on hover, and dither out when the
## character can't pay for them.
##
## Used by the portrait arena hand (ArenaHUD.CardView adds dragging) and the
## landscape timeline hand (TimelineUI, tap to play).

## Tapped (tap_enabled only): press and release without dragging.
signal tapped(card: TriggerCard)

## Seconds between the shine sweeps across a card's art.
const SHINE_EVERY := 3.2
## Hover lift in pixels (tap_enabled only).
const LIFT_PX := 6.0

var card: TriggerCard
## Position in the hand: its idle-sway phase. -1: no sway (drag / fly copies).
var slot := -1
var tempo := 1.0
## The small NEXT card (1x art, no chips).
var mini := false
## Drawn as a dashed outline (the card is being dragged elsewhere).
var placeholder := false
## False: the character can't pay this card's Trion (dithered, NO TRION).
var affordable := true
## Seconds chip text; empty: the card's action time at `tempo`.
var chip_text := ""
## Taps emit `tapped`, and the card lifts on hover.
var tap_enabled := false

## Seconds of unscaled frame time, so the idle sway ignores hit-stop and
## advances by frame (correct under --write-movie, unlike the wall clock).
var _t := 0.0
var _press := Vector2.INF
var _hover := false
var _lift := 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	mouse_entered.connect(func() -> void: _hover = true)
	mouse_exited.connect(func() -> void: _hover = false)


# --- Card text -------------------------------------------------------------------

## The seconds a card costs, as printed in its corner.
static func card_time(c: TriggerCard, card_tempo: float) -> String:
	if c == null:
		return ""
	if c.card_type == TriggerCard.CardType.SHIELD:
		return "%.1f" % TurnPlan.DEFAULT_SHIELD_HOLD
	if c.jump:
		return "%.1f" % (CityGeometry.JUMP_TIME / card_tempo)
	return "%.1f" % (c.action_time / maxf(card_tempo, 0.01))


static func label_of(c: TriggerCard) -> String:
	if c == null:
		return ""
	return "Jump" if c.jump else c.card_name


## Card frame colour (the style guide's per-card frame).
static func color_of(c: TriggerCard) -> Color:
	return DosStyle.DIM if c == null else DosStyle.frame_color(c)


## Art pixels per sprite pixel that fit this card size (1x for mini cards).
static func art_scale(card_size: Vector2, is_mini: bool = false) -> int:
	if is_mini:
		return 1
	return clampi(mini(floori((card_size.x - 22.0) / 16.0), floori((card_size.y - 48.0) / 16.0)), 1, 3)


## Where a card of `card_size` draws its parts, from its top left corner:
## { face (inside the frame), window (round the art), art, plate (the name) }.
static func parts(card_size: Vector2, is_mini := false) -> Dictionary:
	var s := 1.0 if is_mini else 2.0
	var face := Rect2(Vector2.ZERO, card_size).grow(-s * 3.0)
	var art_size := Vector2(16, 16) * art_scale(card_size, is_mini)
	var win := Rect2(Vector2((card_size.x - art_size.x) * 0.5 - s * 2.0, face.position.y + s * 2.0 + (0.0 if is_mini else 8.0)), art_size + Vector2(s * 4.0, s * 4.0))
	return { "face": face, "window": win, "art": Rect2(win.position + Vector2(s * 2.0, s * 2.0), art_size),
		"plate": Rect2(face.position.x + s, face.end.y - (12.0 if is_mini else 16.0), face.size.x - s * 2.0, 12.0 if is_mini else 14.0) }


# --- Input -----------------------------------------------------------------------

func _gui_input(ev: InputEvent) -> void:
	if not tap_enabled or card == null:
		return
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		if ev.pressed:
			_press = ev.position
		elif _press != Vector2.INF and ev.position.distance_to(_press) < 12.0 \
				and not get_viewport().gui_is_dragging():
			_press = Vector2.INF
			accept_event()
			tapped.emit(card)
		else:
			_press = Vector2.INF


func _process(delta: float) -> void:
	var dt := delta / maxf(Engine.time_scale, 0.001)
	_t += dt
	var want := 1.0 if (_hover and tap_enabled and affordable) else 0.0
	_lift = move_toward(_lift, want, dt * 8.0)
	if card != null and not placeholder:
		queue_redraw()   # idle sway, shine and hover lift


# --- Drawing ---------------------------------------------------------------------

func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	if placeholder:
		_dashed(r, Color(DosStyle.TEXT, 0.5))
		return
	if card == null:
		draw_rect(r, Color(DosStyle.INK, 0.25))
		return
	var t := _t
	var phase := float(slot) * 1.37 + (0.6 if mini else 0.0)
	var sway := sin(t * 1.5 + phase) * 0.03 if slot >= 0 else 0.0
	var bob := roundf(sin(t * 2.1 + phase) * 1.5) if slot >= 0 else 0.0
	var lift := -roundf(LIFT_PX * _lift)
	draw_set_transform(size * 0.5 + Vector2(0, bob + lift), sway, Vector2.ONE)
	var o := -size * 0.5
	var frame := color_of(card)
	if _lift > 0.0:
		frame = frame.lerp(DosStyle.ACTIVE, 0.5 * _lift)
	var s := 1.0 if mini else 2.0
	# Hard drop shadow, ink border, frame band, gray face with a white bevel.
	draw_rect(Rect2(o + Vector2(3, 4 - lift), size), Color(DosStyle.INK, 0.6))
	DosStyle.draw_box(self, Rect2(o, size), frame, DosStyle.INK, Color(0, 0, 0, 0), s)
	var at := parts(size, mini)
	var face := Rect2(o + at["face"].position, at["face"].size)
	DosStyle.draw_box(self, face, DosStyle.CARD_FACE, DosStyle.CARD_SHADE, DosStyle.CARD_LIGHT, s)
	# Art window: the card's 16x16 sprite at a whole-pixel scale.
	var win := Rect2(o + at["window"].position, at["window"].size)
	DosStyle.draw_box(self, win, DosStyle.INK if not mini else DosStyle.PANEL, DosStyle.INK, Color(0, 0, 0, 0), s)
	var art_rect := Rect2(o + at["art"].position, at["art"].size)
	draw_texture_rect(DosStyle.sprite(card.card_name), art_rect, false)
	if not mini:
		_shine(art_rect, t + phase)
	# Name plate (a long name drops to its short one, or its first word).
	var plate := Rect2(o + at["plate"].position, at["plate"].size)
	draw_rect(Rect2(plate.position.round(), plate.size.round()), DosStyle.INK)
	var name_text := label_of(card).to_upper()
	if DosStyle.text_width(name_text) > plate.size.x:
		name_text = card.short_name.to_upper() if card.short_name != "" else name_text.get_slice(" ", 0)
	DosStyle.draw_text(self, Vector2(plate.position.x, plate.end.y - (3.0 if mini else 4.0)).round(), name_text, 1,
		DosStyle.TEXT, plate.size.x, HORIZONTAL_ALIGNMENT_CENTER)
	if mini:
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		DosStyle.draw_text(self, Vector2(0, -4), "NEXT", 1, DosStyle.DIM, size.x, HORIZONTAL_ALIGNMENT_CENTER)
		return
	# Seconds of the 5 s lane (yellow chip; a dash takes as long as its route,
	# so it shows its reach) and Trion per use (magenta chip).
	var time := "%.0fM" % card.dash_range() if card.dash else card_time(card, tempo)
	_chip(o + Vector2(-4, -5), chip_text if chip_text != "" else time, DosStyle.ACTIVE)
	if card.trion_use_cost > 0:
		var cost := str(card.trion_use_cost)
		_chip(o + Vector2(size.x - maxf(22.0, DosStyle.text_width(cost) + 8.0) + 4.0, -5), cost, DosStyle.TRION)
	if not affordable:
		_dither(Rect2(o, size))
		DosStyle.draw_text(self, Vector2(o.x, o.y + size.y * 0.5 + 4), "NO TRION", 1, DosStyle.TRION, size.x, HORIZONTAL_ALIGNMENT_CENTER)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _chip(at: Vector2, label: String, fill: Color) -> void:
	var w := maxf(22.0, DosStyle.text_width(label, 1) + 8.0)
	var r := Rect2(at, Vector2(w, 16))
	draw_rect(Rect2(r.position + Vector2(2, 2), r.size), Color(DosStyle.INK, 0.6))
	DosStyle.draw_box(self, r, fill, DosStyle.INK, DosStyle.CARD_LIGHT, 2.0)
	DosStyle.draw_text(self, Vector2(r.position.x, r.end.y - 4), label, 1, DosStyle.INK, r.size.x, HORIZONTAL_ALIGNMENT_CENTER, Color(0, 0, 0, 0))


## A diagonal white glint crossing the art every SHINE_EVERY seconds.
func _shine(r: Rect2, t: float) -> void:
	var k := fmod(t, SHINE_EVERY) / 0.35
	if k > 1.0:
		return
	var x := r.position.x - r.size.y + (r.size.x + r.size.y) * k
	for y in range(0, int(r.size.y), 3):
		var px := x + y
		if px >= r.position.x and px + 6.0 <= r.end.x:
			draw_rect(Rect2(px, r.end.y - y - 3, 6, 3), Color(DosStyle.CARD_LIGHT, 0.7))


## Checkerboard dither over the card (the DOS way to grey something out).
func _dither(r: Rect2) -> void:
	for y in range(0, int(r.size.y), 2):
		for x in range((y / 2) % 2 * 2, int(r.size.x), 4):
			draw_rect(Rect2(r.position + Vector2(x, y), Vector2(2, 2)), Color(DosStyle.INK, 0.85))


func _dashed(r: Rect2, c: Color) -> void:
	for x in range(0, int(r.size.x), 8):
		draw_rect(Rect2(x, 0, 4, 2), c)
		draw_rect(Rect2(x, r.size.y - 2, 4, 2), c)
	for y in range(0, int(r.size.y), 8):
		draw_rect(Rect2(0, y, 2, 4), c)
		draw_rect(Rect2(r.size.x - 2, y, 2, 4), c)


# --- Motion ----------------------------------------------------------------------

## A copy of `src` flies from where it stands to `to_center` (global), shrinking
## and fading on the way: the "card goes into the lane" effect. `layer` is a
## full-screen Control to draw it on. `played`: the card to show, when `src`
## already holds the next one.
static func fly(src: PixelCard, layer: Control, to_center: Vector2, played: TriggerCard = null, seconds: float = 0.22) -> void:
	var shown := played if played != null else (src.card if src != null else null)
	if src == null or layer == null or shown == null:
		return
	var copy := PixelCard.new()
	copy.card = shown
	copy.tempo = src.tempo
	copy.chip_text = src.chip_text
	copy.size = src.size
	copy.pivot_offset = src.size * 0.5
	copy.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(copy)
	copy.global_position = src.global_position
	var to := to_center - src.size * 0.5
	var tw := copy.create_tween().set_parallel(true)
	tw.tween_property(copy, "global_position", to, seconds).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(copy, "scale", Vector2(0.3, 0.3), seconds).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(copy, "modulate:a", 0.2, seconds)
	tw.chain().tween_callback(copy.queue_free)
