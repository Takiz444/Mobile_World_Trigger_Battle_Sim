class_name ArenaHUD
extends Control
## Portrait arena HUD (9:19.5, laid out at 390 x 844 logical pixels; extra
## height goes to the board). Top bar, then the board shows through, then the
## bottom panel: squad strip, the planned character's two 6-second lanes, a
## 4-card hand with the next card, and the Trion bar.
##
## Everything is drawn in code; ArenaController owns the rules and calls the
## set_* methods. Cards are tapped (quick play, auto-target) or dragged onto
## the board or the lanes (aimed play): card_tapped / card_dropped.

signal card_tapped(slot: int)
signal card_dropped(slot: int, screen_pos: Vector2)
signal card_dragging(slot: int, screen_pos: Vector2)
signal chip_tapped(index: int)
signal block_tapped(lane: int, index: int)
signal lock_pressed
signal exit_pressed
signal rematch_pressed

const DESIGN := Vector2(390, 844)
const TOP_H := 48.0
const STRIP_H := 56.0
const LANES_H := 104.0
const HAND_H := 136.0
const TRION_H := 36.0
const BOTTOM_H := STRIP_H + LANES_H + HAND_H + TRION_H
const CARD_SIZE := Vector2(74, 100)
const MINI_SIZE := Vector2(46, 62)

# Colors come from the style guide (DosStyle: 16-color DOS palette).
const PANEL := DosStyle.PANEL
const PANEL_LINE := DosStyle.LINE
const ACTIVE := DosStyle.ACTIVE
const TEXT := DosStyle.TEXT
const DIM := DosStyle.DIM
const BLUE := Color("#55ffff")    # own team (DosStyle.TEAM[0])
const RED := Color("#ff5555")     # rival (DosStyle.TEAM[1])
const TRION := DosStyle.TRION
const GOOD := DosStyle.GOOD
const INK := DosStyle.INK
## Seconds between the shine sweeps across a card's art (Balatro-style).
const SHINE_EVERY := 3.2

## True while the turn plays (or the match is over): cards and lanes ignore input.
var locked := false

var _top: TopView
var _bottom: Control
var _strip: StripView
var _lanes: LanesView
var _hand: Control
var _cards: Array[CardView] = []
var _next: CardView
var _trion: TrionView
var _lock_btn: Button
var _toast: PanelContainer
var _toast_title: Label
var _toast_sub: Label
var _toast_tween: Tween
var _hint: Label
var _feed: Label
var _drag_layer: Control
var _drag_proxy: CardView
var _result: Control
var _result_title: Label
var _result_sub: Label
var _floating := false
var _float_tween: Tween


static func font() -> Font:
	return DosStyle.font()


## Card frame color (the style guide's per-card frame).
static func card_color(card: TriggerCard) -> Color:
	if card == null:
		return DIM
	return DosStyle.frame_color(card)


## The seconds a card costs, as printed in its corner.
static func card_time(card: TriggerCard, tempo: float) -> String:
	if card == null:
		return ""
	if card.card_type == TriggerCard.CardType.SHIELD:
		return "%.1f" % TurnPlan.DEFAULT_SHIELD_HOLD
	if card.jump:
		return "%.1f" % (CityGeometry.JUMP_TIME / tempo)
	return "%.1f" % (card.action_time / maxf(tempo, 0.01))


static func label_of(card: TriggerCard) -> String:
	if card == null:
		return ""
	return "Jump" if card.jump else card.card_name


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = DosStyle.theme()
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_build()
	resized.connect(_layout)
	_layout()


# --- Build -------------------------------------------------------------------------

func _build() -> void:
	_top = TopView.new()
	_top.hud = self
	_top.anchor_right = 1.0
	_top.offset_bottom = TOP_H
	add_child(_top)
	var exit := _flat_button("✕", 15)
	exit.position = Vector2(6, 6)
	exit.size = Vector2(36, 36)
	exit.pressed.connect(func() -> void: exit_pressed.emit())
	_top.add_child(exit)

	_hint = _label("", 14, TEXT)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.anchor_right = 1.0
	_hint.offset_top = TOP_H + 10
	_hint.offset_bottom = TOP_H + 34
	_hint.add_theme_stylebox_override("normal", _pill(Color(INK, 0.8)))
	add_child(_hint)

	_feed = _label("", 12, TEXT)
	_feed.anchor_top = 1.0
	_feed.anchor_bottom = 1.0
	_feed.anchor_right = 1.0
	_feed.offset_left = 10
	_feed.offset_right = -10
	_feed.offset_top = -BOTTOM_H - 46
	_feed.offset_bottom = -BOTTOM_H - 6
	_feed.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	add_child(_feed)

	_bottom = Panel.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = PANEL
	sb.border_color = PANEL_LINE
	sb.border_width_top = 3
	_bottom.add_theme_stylebox_override("panel", sb)
	_bottom.anchor_top = 1.0
	_bottom.anchor_bottom = 1.0
	_bottom.anchor_right = 1.0
	_bottom.offset_top = -BOTTOM_H
	_bottom.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_bottom)

	_strip = StripView.new()
	_strip.hud = self
	_bottom.add_child(_strip)
	_lock_btn = _flat_button("LOCK ▶", 13)
	_lock_btn.pressed.connect(func() -> void:
		if not locked:
			lock_pressed.emit())
	_strip.add_child(_lock_btn)

	_lanes = LanesView.new()
	_lanes.hud = self
	_bottom.add_child(_lanes)

	_hand = Control.new()
	_hand.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bottom.add_child(_hand)
	_next = CardView.new()
	_next.hud = self
	_next.mini = true
	_hand.add_child(_next)
	for k in 4:
		var c := CardView.new()
		c.hud = self
		c.slot = k
		_hand.add_child(c)
		_cards.append(c)

	_trion = TrionView.new()
	_bottom.add_child(_trion)

	_toast = PanelContainer.new()
	_toast.add_theme_stylebox_override("panel", _pill(PANEL, ACTIVE))
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tv := VBoxContainer.new()
	tv.add_theme_constant_override("separation", 0)
	_toast_title = _label("", 18, ACTIVE)
	_toast_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_sub = _label("", 12, TEXT)
	_toast_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tv.add_child(_toast_title)
	tv.add_child(_toast_sub)
	_toast.add_child(tv)
	_toast.modulate.a = 0.0
	add_child(_toast)

	_drag_layer = Control.new()
	_drag_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_drag_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_drag_layer)

	_build_result()


func _build_result() -> void:
	_result = ColorRect.new()
	(_result as ColorRect).color = Color(0.0, 0.0, 0.0, 0.55)
	_result.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_result.mouse_filter = Control.MOUSE_FILTER_STOP
	_result.visible = false
	add_child(_result)
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.grow_vertical = Control.GROW_DIRECTION_BOTH
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 10)
	_result.add_child(box)
	_result_title = _label("", 40, ACTIVE)
	_result_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_sub = _label("", 14, TEXT)
	_result_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_result_title)
	box.add_child(_result_sub)
	var again := _flat_button("REMATCH", 18)
	again.custom_minimum_size = Vector2(200, 52)
	again.pressed.connect(func() -> void: rematch_pressed.emit())
	box.add_child(again)
	var leave := _flat_button("Exit", 14)
	leave.custom_minimum_size = Vector2(200, 40)
	leave.pressed.connect(func() -> void: exit_pressed.emit())
	box.add_child(leave)


func _layout() -> void:
	var w := size.x
	var x0 := maxf(0.0, (w - DESIGN.x) * 0.5)
	_strip.position = Vector2(0, 0)
	_strip.size = Vector2(w, STRIP_H)
	_lock_btn.size = Vector2(78, 36)
	_lock_btn.position = Vector2(w - x0 - 86, 10)
	_lanes.position = Vector2(x0, STRIP_H)
	_lanes.size = Vector2(minf(w, DESIGN.x), LANES_H)
	_hand.position = Vector2(x0, STRIP_H + LANES_H)
	_hand.size = Vector2(minf(w, DESIGN.x), HAND_H)
	_next.position = Vector2(8, 52)
	_next.size = MINI_SIZE
	_next.pivot_offset = MINI_SIZE * 0.5
	for k in 4:
		var c := _cards[k]
		c.size = CARD_SIZE
		c.pivot_offset = Vector2(CARD_SIZE.x * 0.5, CARD_SIZE.y)
		c.position = _slot_pos(k)
	_trion.position = Vector2(x0, STRIP_H + LANES_H + HAND_H)
	_trion.size = Vector2(minf(w, DESIGN.x), TRION_H)
	_toast.position = Vector2((w - 260) * 0.5, TOP_H + 64)
	_toast.size = Vector2(260, 0)
	_toast.pivot_offset = Vector2(130, 28)


func _slot_pos(k: int) -> Vector2:
	return Vector2(62 + k * 80, 20)


# --- API ---------------------------------------------------------------------------

func set_top(turn: int, clock_text: String, own_alive: Array, rival_alive: Array) -> void:
	_top.turn = turn
	_top.clock = clock_text
	_top.own = own_alive
	_top.rival = rival_alive
	_top.queue_redraw()


## chips: [{name, hp, max_hp, done, bailed}], active index.
func set_squad(chips: Array, active: int) -> void:
	_strip.chips = chips
	_strip.active = active
	_strip.queue_redraw()


## Planning lanes of the active character.
func set_lanes(title: String, move_blocks: Array, act_blocks: Array, move_used: float, act_used: float, preview: Dictionary = {}) -> void:
	_lanes.rows = []
	_lanes.title = title
	_lanes.move_blocks = move_blocks
	_lanes.act_blocks = act_blocks
	_lanes.move_used = move_used
	_lanes.act_used = act_used
	_lanes.preview = preview
	_lanes.playhead = -1.0
	_lanes.queue_redraw()


## Resolution view: one row per character [{name, color, move:[[s,e]], act:[{start,end,color}]}].
func set_resolve_rows(rows: Array) -> void:
	_lanes.rows = rows
	_lanes.playhead = 0.0
	_lanes.queue_redraw()


func set_playhead(t: float) -> void:
	_lanes.playhead = t
	_lanes.queue_redraw()


## `afford[k]` false greys card k out (not enough Trion for it).
func set_hand(cards: Array, next: TriggerCard, tempo: float, afford: Array = []) -> void:
	for k in 4:
		var c := _cards[k]
		c.card = cards[k] if k < cards.size() else null
		c.tempo = tempo
		c.placeholder = false
		c.affordable = bool(afford[k]) if k < afford.size() else true
		c.queue_redraw()
	_next.card = next
	_next.tempo = tempo
	_next.queue_redraw()


func set_trion(value: int, max_value: int, cost: int = 0) -> void:
	_trion.value = value
	_trion.max_value = max_value
	_trion.cost = cost
	_trion.queue_redraw()


func set_hint(text: String) -> void:
	_hint.text = "  %s  " % text if text != "" else ""
	_hint.visible = text != ""


func set_feed(lines: Array) -> void:
	_feed.text = "\n".join(lines)


func set_locked(value: bool) -> void:
	locked = value
	_lock_btn.disabled = value
	for c in _cards:
		c.modulate = Color(1, 1, 1, 0.45 if value else 1.0)
	_next.modulate = Color(1, 1, 1, 0.45 if value else 1.0)


## Lifts, fans and fades the hand while a path is being drawn on the board.
func set_hand_floating(on: bool) -> void:
	if on == _floating:
		return
	_floating = on
	if _float_tween != null and _float_tween.is_valid():
		_float_tween.kill()
	_float_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var tilt := [-5.0, -2.0, 2.0, 5.0]
	for k in 4:
		var c := _cards[k]
		var to := _slot_pos(k) + (Vector2(0, -22) if on else Vector2.ZERO)
		_float_tween.tween_property(c, "position", to, 0.22)
		_float_tween.tween_property(c, "rotation_degrees", tilt[k] if on else 0.0, 0.22)
	_float_tween.tween_property(_hand, "modulate:a", 0.6 if on else 1.0, 0.18)


func toast(title: String, sub: String = "", hold: float = 1.1) -> void:
	_toast_title.text = title
	_toast_sub.text = sub
	_toast_sub.visible = sub != ""
	if _toast_tween != null and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast.scale = Vector2(0.8, 0.8)
	_toast_tween = create_tween()
	_toast_tween.set_parallel(true)
	_toast_tween.tween_property(_toast, "modulate:a", 1.0, 0.12)
	_toast_tween.tween_property(_toast, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_toast_tween.chain().tween_interval(hold)
	_toast_tween.chain().tween_property(_toast, "modulate:a", 0.0, 0.25)


func show_result(title: String, sub: String, color: Color) -> void:
	_result_title.text = title
	_result_title.add_theme_color_override("font_color", color)
	_result_sub.text = sub
	_result.visible = true
	_result.modulate.a = 0.0
	_result_title.scale = Vector2(1.6, 1.6)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(_result, "modulate:a", 1.0, 0.25)
	tw.tween_property(_result_title, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func hide_result() -> void:
	_result.visible = false


## Whether a screen point is over the bottom panel or the top bar.
func covers(p: Vector2) -> bool:
	return p.y < TOP_H or p.y > size.y - BOTTOM_H


## Screen rect of a lane track (global), for drop tests.
func lane_rect(lane: int) -> Rect2:
	var r := _lanes.lane_rect(lane)
	return Rect2(_lanes.global_position + r.position, r.size)


## Whether `p` is over the hand (a drop there cancels the card).
func over_hand(p: Vector2) -> bool:
	return Rect2(_hand.global_position, _hand.size).has_point(p) or Rect2(_trion.global_position, _trion.size).has_point(p)


## A played card flies from its slot into the ACT/MOVE lane at time `t`,
## then the next card slides into the slot.
func play_card_fx(slot: int, lane: int, t: float) -> void:
	if slot < 0 or slot >= 4:
		return
	var src := _cards[slot]
	var fly := CardView.new()
	fly.hud = self
	fly.card = src.card if _drag_proxy == null else _drag_proxy.card
	fly.tempo = src.tempo
	fly.size = CARD_SIZE
	fly.pivot_offset = CARD_SIZE * 0.5
	fly.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_drag_layer.add_child(fly)
	fly.global_position = src.global_position
	var lr := lane_rect(lane)
	var to := Vector2(lr.position.x + lr.size.x * clampf(t / TurnPlan.TURN_SECONDS, 0.0, 1.0), lr.get_center().y) - CARD_SIZE * 0.5
	var tw := fly.create_tween().set_parallel(true)
	tw.tween_property(fly, "global_position", to, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(fly, "scale", Vector2(0.3, 0.3), 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(fly, "modulate:a", 0.2, 0.22)
	tw.chain().tween_callback(fly.queue_free)
	_lanes.flash = 1.0
	var ltw := _lanes.create_tween()
	ltw.tween_interval(0.2)
	ltw.tween_property(_lanes, "flash", 0.0, 0.3)
	# The next card deals in from the NEXT slot.
	src.position = _next.position + Vector2(-8, -18)
	src.scale = Vector2(0.62, 0.62)
	src.modulate.a = 0.0
	var dtw := src.create_tween().set_parallel(true)
	var home := _slot_pos(slot) + (Vector2(0, -22) if _floating else Vector2.ZERO)
	dtw.tween_property(src, "position", home, 0.26).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT).set_delay(0.08)
	dtw.tween_property(src, "scale", Vector2.ONE, 0.26).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT).set_delay(0.08)
	dtw.tween_property(src, "modulate:a", 0.45 if locked else 1.0, 0.16).set_delay(0.08)
	_next.scale = Vector2(0.7, 0.7)
	_next.create_tween().tween_property(_next, "scale", Vector2.ONE, 0.2).set_trans(Tween.TRANS_BACK).set_delay(0.2)


## A refused card shakes in place.
func reject_card(slot: int) -> void:
	if slot < 0 or slot >= 4:
		return
	var c := _cards[slot]
	var home := _slot_pos(slot) + (Vector2(0, -22) if _floating else Vector2.ZERO)
	var tw := c.create_tween()
	for k in 4:
		tw.tween_property(c, "position", home + Vector2(6 if k % 2 == 0 else -6, 0), 0.04)
	tw.tween_property(c, "position", home, 0.04)


func pulse_trion() -> void:
	_trion.scale = Vector2(1.0, 1.25)
	_trion.pivot_offset = _trion.size * 0.5
	_trion.create_tween().tween_property(_trion, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK)


# --- Card dragging -----------------------------------------------------------------

func _begin_drag(c: CardView) -> void:
	if _drag_proxy != null:
		_drag_proxy.queue_free()
	_drag_proxy = CardView.new()
	_drag_proxy.hud = self
	_drag_proxy.card = c.card
	_drag_proxy.tempo = c.tempo
	_drag_proxy.size = CARD_SIZE
	_drag_proxy.pivot_offset = CARD_SIZE * 0.5
	_drag_proxy.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_drag_proxy.rotation_degrees = -7.0
	_drag_proxy.scale = Vector2(1.15, 1.15)
	_drag_layer.add_child(_drag_proxy)
	c.placeholder = true
	c.queue_redraw()
	_lanes.drop_hint = true
	_lanes.queue_redraw()


func _move_drag(c: CardView, p: Vector2) -> void:
	if _drag_proxy == null:
		return
	var over_board := not covers(p)
	_drag_proxy.global_position = p - CARD_SIZE * 0.5 - Vector2(0, 46)
	var s := 0.7 if over_board else 1.15
	_drag_proxy.scale = _drag_proxy.scale.lerp(Vector2(s, s), 0.35)
	_drag_proxy.modulate.a = 0.85 if over_board else 1.0
	card_dragging.emit(c.slot, p)


func _end_drag(c: CardView, p: Vector2) -> void:
	if _drag_proxy != null:
		_drag_proxy.queue_free()
		_drag_proxy = null
	c.placeholder = false
	c.queue_redraw()
	_lanes.drop_hint = false
	_lanes.queue_redraw()
	card_dropped.emit(c.slot, p)


# --- Helpers -----------------------------------------------------------------------

## Pixel scale (1x, 2x ...) for a design font size.
static func scale_of(size_px: int) -> int:
	return clampi((size_px + 2) / 8, 1, 6)   # <=13: 1x, 14-21: 2x, 22-29: 3x ...


func _label(text: String, size_px: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	var s := scale_of(size_px)
	l.add_theme_font_size_override("font_size", DosStyle.px(s))
	l.add_theme_color_override("font_color", color)
	l.add_theme_constant_override("shadow_offset_x", s)
	l.add_theme_constant_override("shadow_offset_y", s)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _flat_button(text: String, size_px: int) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", DosStyle.px(scale_of(size_px)))
	return b


func _pill(bg: Color, edge: Color = Color(0, 0, 0, 0)) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	if edge.a > 0.0:
		sb.border_color = edge
		sb.set_border_width_all(2)
	return sb


## Pixel-font text with a hard ink outline; `size_px` maps to a whole pixel
## scale (scale_of), so glyph pixels stay square.
static func text(ci: CanvasItem, pos: Vector2, s: String, size_px: int, color: Color, width: float = -1.0, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	DosStyle.draw_text(ci, pos.round(), s, scale_of(size_px), color, width, align, Color(INK, color.a))


## A square-cornered box (radius is ignored: pixel art has no round corners).
static func box(ci: CanvasItem, r: Rect2, bg: Color, _radius: int = 0, edge: Color = Color(0, 0, 0, 0), edge_w: int = 0) -> void:
	r = Rect2(r.position.round(), r.size.round())
	if edge_w > 0 and edge.a > 0.0:
		ci.draw_rect(r, edge)
		ci.draw_rect(r.grow(-edge_w), bg)
	else:
		ci.draw_rect(r, bg)


# === Views =========================================================================

## One trigger card (or the small NEXT card).
class CardView extends Control:
	var hud: ArenaHUD
	var card: TriggerCard
	var slot := -1
	var tempo := 1.0
	var mini := false
	var placeholder := false
	## False: the planned character can't pay this card's Trion (greyed out).
	var affordable := true
	var _press := Vector2.INF
	var _dragging := false

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP

	func _gui_input(ev: InputEvent) -> void:
		if slot < 0 or card == null or hud == null or hud.locked:
			return
		if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
			accept_event()
			if ev.pressed:
				_press = ev.global_position
				_dragging = false
			elif _press != Vector2.INF:
				if _dragging:
					hud._end_drag(self, ev.global_position)
				else:
					hud.card_tapped.emit(slot)
				_press = Vector2.INF
				_dragging = false
		elif ev is InputEventMouseMotion and _press != Vector2.INF:
			accept_event()
			if not _dragging and ev.global_position.distance_to(_press) > 10.0:
				_dragging = true
				hud._begin_drag(self)
			if _dragging:
				hud._move_drag(self, ev.global_position)

	## Seconds of unscaled frame time, so the idle sway ignores hit-stop and
	## advances by frame (correct under --write-movie, unlike the wall clock).
	var _t := 0.0

	func _process(delta: float) -> void:
		_t += delta / maxf(Engine.time_scale, 0.001)
		if card != null and not placeholder:
			queue_redraw()   # idle sway and shine

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		if placeholder:
			_dashed(r, Color(ArenaHUD.TEXT, 0.5))
			return
		if card == null:
			ArenaHUD.box(self, r, Color(ArenaHUD.INK, 0.25))
			return
		# Balatro-style idle: each card sways and bobs on its own phase.
		var t := _t
		var phase := float(slot) * 1.37 + (0.6 if mini else 0.0)
		var sway := sin(t * 1.5 + phase) * 0.03 if slot >= 0 else 0.0
		var bob := roundf(sin(t * 2.1 + phase) * 1.5) if slot >= 0 else 0.0
		draw_set_transform(size * 0.5 + Vector2(0, bob), sway, Vector2.ONE)
		var o := -size * 0.5
		var frame := ArenaHUD.card_color(card)
		var s := 1.0 if mini else 2.0
		# Hard drop shadow, ink border, frame band, gray face with a white bevel.
		draw_rect(Rect2(o + Vector2(3, 4), size), Color(ArenaHUD.INK, 0.6))
		DosStyle.draw_box(self, Rect2(o, size), frame, ArenaHUD.INK, Color(0, 0, 0, 0), s)
		var face := Rect2(o, size).grow(-s * 3.0)
		DosStyle.draw_box(self, face, DosStyle.CARD_FACE, DosStyle.CARD_SHADE, DosStyle.CARD_LIGHT, s)
		# Art window: the card's 16x16 sprite at a whole-pixel scale.
		var px := 1 if mini else 3
		var art_size := Vector2(16, 16) * px
		var win := Rect2(Vector2(o.x + (size.x - art_size.x) * 0.5 - s * 2.0, face.position.y + s * 2.0 + (0.0 if mini else 8.0)), art_size + Vector2(s * 4.0, s * 4.0))
		DosStyle.draw_box(self, win, ArenaHUD.INK if not mini else DosStyle.PANEL, ArenaHUD.INK, Color(0, 0, 0, 0), s)
		var art_rect := Rect2(win.position + Vector2(s * 2.0, s * 2.0), art_size)
		draw_texture_rect(DosStyle.sprite(card.card_name), art_rect, false)
		if not mini:
			_shine(art_rect, t + phase)
		# Name plate.
		var plate := Rect2(face.position.x + s, face.end.y - (12.0 if mini else 16.0), face.size.x - s * 2.0, 12.0 if mini else 14.0)
		ArenaHUD.box(self, plate, ArenaHUD.INK)
		ArenaHUD.text(self, Vector2(plate.position.x, plate.end.y - (3.0 if mini else 4.0)), ArenaHUD.label_of(card).to_upper(), 8,
			ArenaHUD.TEXT, plate.size.x, HORIZONTAL_ALIGNMENT_CENTER)
		if mini:
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			ArenaHUD.text(self, Vector2(0, -4), "NEXT", 8, ArenaHUD.DIM, size.x, HORIZONTAL_ALIGNMENT_CENTER)
			return
		# Seconds of the 6 s lane (yellow chip) and Trion per use (magenta chip).
		_chip(o + Vector2(-4, -5), ArenaHUD.card_time(card, tempo), ArenaHUD.ACTIVE, ArenaHUD.INK)
		if card.trion_use_cost > 0:
			_chip(o + Vector2(size.x - 18, -5), str(card.trion_use_cost), ArenaHUD.TRION, ArenaHUD.INK)
		if not affordable:
			_dither(Rect2(o, size))
			ArenaHUD.text(self, Vector2(o.x, o.y + size.y * 0.5 + 4), "NO TRION", 8, ArenaHUD.TRION, size.x, HORIZONTAL_ALIGNMENT_CENTER)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	func _chip(at: Vector2, label: String, fill: Color, ink: Color) -> void:
		var w := maxf(22.0, DosStyle.text_width(label, 1) + 8.0)
		var r := Rect2(at, Vector2(w, 16))
		draw_rect(Rect2(r.position + Vector2(2, 2), r.size), Color(ArenaHUD.INK, 0.6))
		DosStyle.draw_box(self, r, fill, ArenaHUD.INK, DosStyle.CARD_LIGHT, 2.0)
		DosStyle.draw_text(self, Vector2(r.position.x, r.end.y - 4), label, 1, ink, r.size.x, HORIZONTAL_ALIGNMENT_CENTER, Color(0, 0, 0, 0))

	## A diagonal white glint crossing the art every SHINE_EVERY seconds.
	func _shine(r: Rect2, t: float) -> void:
		var k := fmod(t, ArenaHUD.SHINE_EVERY) / 0.35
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
				draw_rect(Rect2(r.position + Vector2(x, y), Vector2(2, 2)), Color(ArenaHUD.INK, 0.85))

	func _dashed(r: Rect2, c: Color) -> void:
		for x in range(0, int(r.size.x), 8):
			draw_rect(Rect2(x, 0, 4, 2), c)
			draw_rect(Rect2(x, r.size.y - 2, 4, 2), c)
		for y in range(0, int(r.size.y), 8):
			draw_rect(Rect2(0, y, 2, 4), c)
			draw_rect(Rect2(r.size.x - 2, y, 2, 4), c)


## Top bar: exit, both squads' standing characters, turn and plan clock.
class TopView extends Control:
	var hud: ArenaHUD
	var turn := 1
	var clock := ""
	var own: Array = []
	var rival: Array = []

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), ArenaHUD.INK)
		draw_rect(Rect2(0, size.y - 3, size.x, 3), ArenaHUD.PANEL_LINE)
		ArenaHUD.text(self, Vector2(50, 18), "YOU", 11, ArenaHUD.BLUE)
		_pips(Vector2(50, 26), own, ArenaHUD.BLUE)
		ArenaHUD.text(self, Vector2(size.x - 92, 18), "RIVAL", 11, ArenaHUD.RED, 84, HORIZONTAL_ALIGNMENT_RIGHT)
		_pips(Vector2(size.x - 8 - rival.size() * 16, 26), rival, ArenaHUD.RED)
		ArenaHUD.text(self, Vector2(0, 21), "TURN %d" % turn, 16, ArenaHUD.TEXT, size.x, HORIZONTAL_ALIGNMENT_CENTER)
		ArenaHUD.text(self, Vector2(0, 40), clock, 12, ArenaHUD.ACTIVE, size.x, HORIZONTAL_ALIGNMENT_CENTER)

	func _pips(at: Vector2, alive: Array, c: Color) -> void:
		for k in alive.size():
			var r := Rect2(at + Vector2(k * 16, 0), Vector2(12, 12))
			if bool(alive[k]):
				ArenaHUD.box(self, r, c, 3)
			else:
				ArenaHUD.box(self, r, Color(1, 1, 1, 0.08), 3, Color(c, 0.5), 1)


## Squad strip: the character being planned is a wide, highlighted chip.
class StripView extends Control:
	var hud: ArenaHUD
	var chips: Array = []
	var active := 0
	var _rects: Array[Rect2] = []

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP

	func _gui_input(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT and not hud.locked:
			for k in _rects.size():
				if _rects[k].has_point(ev.position):
					accept_event()
					hud.chip_tapped.emit(k)
					return

	func _draw() -> void:
		_rects.clear()
		var x0 := maxf(0.0, (size.x - ArenaHUD.DESIGN.x) * 0.5) + 10.0
		var x := x0
		for k in chips.size():
			var c: Dictionary = chips[k]
			var on := k == active and not hud.locked
			var w := 132.0 if on else 46.0
			var r := Rect2(x, 8, w, 40)
			_rects.append(r)
			var bailed := bool(c.get("bailed", false))
			var edge := ArenaHUD.ACTIVE if on else Color(ArenaHUD.BLUE, 0.6)
			ArenaHUD.box(self, r, ArenaHUD.INK if on else Color(ArenaHUD.INK, 0.5), 0, edge, 3 if on else 2)
			var cc := r.position + Vector2(20, 20)
			ArenaHUD.box(self, Rect2(cc - Vector2(13, 13), Vector2(26, 26)), DosStyle.TEAM_DARK[0] if not bailed else DosStyle.c(DosStyle.DGRAY), 0, ArenaHUD.INK, 2)
			ArenaHUD.text(self, cc + Vector2(-14, 7), str(c.get("tag", "?")), 16, ArenaHUD.TEXT, 28, HORIZONTAL_ALIGNMENT_CENTER)
			var frac := float(c.get("hp", 0)) / maxf(1.0, float(c.get("max_hp", 1)))
			if on:
				ArenaHUD.text(self, r.position + Vector2(40, 17), str(c.get("name", "")), 12, ArenaHUD.TEXT)
				draw_rect(Rect2(r.position + Vector2(40, 24), Vector2(80, 6)), Color(1, 1, 1, 0.12))
				draw_rect(Rect2(r.position + Vector2(40, 24), Vector2(80 * frac, 6)), ArenaHUD.GOOD.lerp(ArenaHUD.RED, 1.0 - frac))
				ArenaHUD.text(self, r.position + Vector2(40, 38), "%d Trion" % int(c.get("hp", 0)), 9, ArenaHUD.DIM)
			else:
				draw_rect(Rect2(r.position + Vector2(6, 34), Vector2(34 * frac, 3)), ArenaHUD.GOOD.lerp(ArenaHUD.RED, 1.0 - frac))
			if bool(c.get("done", false)) and not bailed:
				var tick := Rect2(r.position + Vector2(r.size.x - 14, -6), Vector2(18, 16))
				ArenaHUD.box(self, tick, ArenaHUD.GOOD, 0, ArenaHUD.INK, 2)
				DosStyle.draw_text(self, tick.position + Vector2(0, 12), "✓", 1, ArenaHUD.INK, tick.size.x, HORIZONTAL_ALIGNMENT_CENTER, Color(0, 0, 0, 0))
			if bailed:
				draw_line(r.position + Vector2(8, 8), r.end - Vector2(8, 8), ArenaHUD.RED, 3.0)
			x += w + 6.0
		var planned := 0
		for c in chips:
			if bool((c as Dictionary).get("done", false)):
				planned += 1
		if not hud.locked:
			ArenaHUD.text(self, Vector2(x + 4, 32), "Planning %d/%d" % [mini(planned + 1, chips.size()), chips.size()], 11, ArenaHUD.DIM)


## The two 6-second lanes of the character being planned, or (while the turn
## plays) every character's plan under one playhead.
class LanesView extends Control:
	var hud: ArenaHUD
	var title := ""
	var move_blocks: Array = []
	var act_blocks: Array = []
	var move_used := 0.0
	var act_used := 0.0
	var preview: Dictionary = {}
	var rows: Array = []
	var playhead := -1.0
	var drop_hint := false
	var flash := 0.0:
		set(v):
			flash = v
			queue_redraw()

	const LEFT := 50.0
	const RIGHT := 10.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP

	func lane_rect(lane: int) -> Rect2:
		var y := 34.0 if lane == TurnPlan.MOVE_LANE else 68.0
		return Rect2(LEFT, y, size.x - LEFT - RIGHT, 30)

	func _x(t: float) -> float:
		return LEFT + (size.x - LEFT - RIGHT) * clampf(t / TurnPlan.TURN_SECONDS, 0.0, 1.0)

	func _gui_input(ev: InputEvent) -> void:
		if not (ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT) or hud.locked or not rows.is_empty():
			return
		for lane in [TurnPlan.MOVE_LANE, TurnPlan.ACT_LANE]:
			if lane_rect(lane).has_point(ev.position):
				var t: float = (ev.position.x - LEFT) / (size.x - LEFT - RIGHT) * TurnPlan.TURN_SECONDS
				for b in (move_blocks if lane == TurnPlan.MOVE_LANE else act_blocks):
					if t >= float(b["start"]) and t <= float(b["end"]):
						accept_event()
						hud.block_tapped.emit(lane, int(b["index"]))
						return

	func _draw() -> void:
		if not rows.is_empty():
			_draw_rows()
			return
		ArenaHUD.text(self, Vector2(10, 16), title, 12, ArenaHUD.ACTIVE)
		var full := act_used >= TurnPlan.TURN_SECONDS - 0.29
		ArenaHUD.text(self, Vector2(0, 16), "%.1f / %.1f s" % [act_used, TurnPlan.TURN_SECONDS], 12, ArenaHUD.GOOD if full else ArenaHUD.TEXT, size.x - 10, HORIZONTAL_ALIGNMENT_RIGHT)
		for s in 7:
			var x := _x(float(s))
			ArenaHUD.text(self, Vector2(x - 10, 30), str(s), 9, ArenaHUD.DIM, 20, HORIZONTAL_ALIGNMENT_CENTER)
		for lane in [TurnPlan.MOVE_LANE, TurnPlan.ACT_LANE]:
			var r := lane_rect(lane)
			var edge := Color(ArenaHUD.ACTIVE, 0.4 + 0.6 * flash) if (drop_hint and lane == TurnPlan.ACT_LANE) or (flash > 0.0 and lane == TurnPlan.ACT_LANE) else Color(1, 1, 1, 0.12)
			ArenaHUD.box(self, r, Color(1, 1, 1, 0.05), 6, edge, 2 if edge.a > 0.3 else 1)
			for s in range(1, 6):
				draw_line(Vector2(_x(float(s)), r.position.y + 2), Vector2(_x(float(s)), r.end.y - 2), Color(1, 1, 1, 0.06), 1.0)
			ArenaHUD.text(self, Vector2(4, r.position.y + 19), "MOVE" if lane == TurnPlan.MOVE_LANE else "ACT", 10, ArenaHUD.DIM)
			var blocks: Array = move_blocks if lane == TurnPlan.MOVE_LANE else act_blocks
			for b in blocks:
				_block(r, b, false)
			if blocks.is_empty():
				var hint := "Drag from your agent on the map" if lane == TurnPlan.MOVE_LANE else "Tap or drag cards here"
				ArenaHUD.text(self, r.position + Vector2(0, 19), hint, 10, Color(1, 1, 1, 0.3), r.size.x, HORIZONTAL_ALIGNMENT_CENTER)
		if not preview.is_empty():
			_block(lane_rect(int(preview["lane"])), preview, true)

	func _block(r: Rect2, b: Dictionary, dashed: bool) -> void:
		var x0 := _x(float(b["start"]))
		var x1 := maxf(_x(float(b["end"])), x0 + 6.0)
		var br := Rect2(x0 + 1, r.position.y + 3, x1 - x0 - 2, r.size.y - 6)
		var c: Color = b.get("color", ArenaHUD.BLUE)
		if dashed:
			ArenaHUD.box(self, br, Color(c, 0.2), 5, Color(c, 0.9), 2)
		else:
			ArenaHUD.box(self, br, c.darkened(0.35), 5, c, 2)
		if br.size.x > 26:
			ArenaHUD.text(self, br.position + Vector2(0, 16), str(b.get("label", "")), 10, ArenaHUD.TEXT, br.size.x, HORIZONTAL_ALIGNMENT_CENTER)

	func _draw_rows() -> void:
		ArenaHUD.text(self, Vector2(10, 16), "ALL PLANS · PLAYING", 12, ArenaHUD.ACTIVE)
		ArenaHUD.text(self, Vector2(0, 16), "%.1f / %.1f s" % [maxf(playhead, 0.0), TurnPlan.TURN_SECONDS], 12, ArenaHUD.TEXT, size.x - 10, HORIZONTAL_ALIGNMENT_RIGHT)
		for k in rows.size():
			var row: Dictionary = rows[k]
			var y := 26.0 + k * 25.0
			var track := Rect2(LEFT, y, size.x - LEFT - RIGHT, 22)
			ArenaHUD.box(self, track, Color(1, 1, 1, 0.05), 5)
			ArenaHUD.text(self, Vector2(4, y + 15), str(row.get("name", "")), 10, row.get("color", ArenaHUD.TEXT))
			for m in row.get("move", []):
				draw_rect(Rect2(_x(float(m[0])), y + 3, _x(float(m[1])) - _x(float(m[0])), 5), Color(ArenaHUD.BLUE, 0.85))
			for a in row.get("act", []):
				var x0 := _x(float(a["start"]))
				var x1 := _x(float(a["end"]))
				ArenaHUD.box(self, Rect2(x0 + 1, y + 10, maxf(3.0, x1 - x0 - 2), 10), (a["color"] as Color).darkened(0.2), 3)
		if playhead >= 0.0:
			var x := _x(playhead)
			draw_line(Vector2(x, 22), Vector2(x, size.y - 4), ArenaHUD.ACTIVE, 3.0)
			draw_circle(Vector2(x, 22), 4.0, ArenaHUD.ACTIVE)


## The planned character's Trion (World Trigger: Trion is the body's life).
class TrionView extends Control:
	var value := 100
	var max_value := 100
	var cost := 0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP

	var _t := 0.0   # unscaled frame time (see CardView._t)

	func _process(delta: float) -> void:
		_t += delta / maxf(Engine.time_scale, 0.001)
		if cost > 0:
			queue_redraw()   # blink the Trion this plan will spend

	## One pixel cell per point of Trion; the cells this plan will spend
	## blink, so you see what is left before you lock in.
	func _draw() -> void:
		var cy := roundf(size.y * 0.5)
		# A pixel Trion droplet.
		var d := Vector2(14, cy - 8)
		for row in [[3, 1], [2, 3], [1, 5], [0, 7], [0, 7], [1, 5]]:
			draw_rect(Rect2(d.x + row[0] * 2, d.y, row[1] * 2, 2), ArenaHUD.TRION)
			d.y += 2
		ArenaHUD.text(self, Vector2(34, cy + 7), "%d" % value, 16, ArenaHUD.TEXT)
		if cost > 0:
			ArenaHUD.text(self, Vector2(34, cy + 17), "-%d" % cost, 8, ArenaHUD.TRION)
		var x0 := 74.0
		var w := size.x - x0 - 10.0
		var cells := maxi(1, max_value)
		var cell := floorf(w / cells)
		var blink := int(_t * 4.0) % 2 == 0
		ArenaHUD.box(self, Rect2(x0 - 2, cy - 9, cell * cells + 2, 18), ArenaHUD.INK)
		for k in cells:
			var r := Rect2(x0 + k * cell, cy - 7, cell - 1, 14)
			if k < value - cost:
				draw_rect(r, ArenaHUD.TRION)
			elif k < value:
				draw_rect(r, ArenaHUD.TRION if blink else DosStyle.TRION_DARK)
			else:
				draw_rect(r, DosStyle.c(DosStyle.DGRAY) if k % 5 == 4 else Color(DosStyle.c(DosStyle.DGRAY), 0.5))
