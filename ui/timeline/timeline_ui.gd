class_name TimelineUI
extends Control
## The planning HUD.
##
## Bottom panel, left to right: a squad column (one row per character: name,
## Trion and a bar; tap one, or the character on the board, to command it),
## then what to do next, the character's turn as two time lanes on the turn
## ruler, and the action hand:
##   Movement   Move / Jump / Wait blocks
##   Actions    attacks, Shield, Look, Bagworm, Spider, Wait blocks
## Each block is as wide as the time the action takes (Stamina makes blocks
## shorter). Tap a card to add it to the end of its lane, tap the board to
## aim it, drag a block along its lane to slide it in time (a gap before it,
## the rest following), tap a block to select it, right-click / double-tap to
## remove it.
## Everything above the panel (TOP_BAR_HEIGHT of it) passes input
## through to the 3D board.
##
## The look comes from GameStyle: in the pixel look the hand is PixelCards
## (sway, shine, hover lift, fly into the lane when played) and the panels,
## ruler, lanes and blocks are drawn in the DosStyle palette and pixel font.

signal unit_selected(unit_index: int)
signal plan_submitted
## The selected block, or the plan, changed (the board refreshes previews).
signal selection_changed

## HUD footprint, shared with the combat log and camera framing (panel_height()).
const TOP_BAR_HEIGHT := 52.0
const PANEL_HEIGHT_CLASSIC := 252.0
const PANEL_HEIGHT_PIXEL := 284.0
## Lane width in pixels for the whole turn.
const LANE_WIDTH := 720.0
## Width of the squad column beside the lanes.
const UNIT_COLUMN_W := 176.0
const LANE_HEIGHT := 40.0
const HOLD_STEP := 0.25
## Blocks snap to this grid (seconds) when dragged along a lane.
const SNAP_SECONDS := 0.05
## A pixel card in the landscape hand (2x art).
const PIXEL_CARD_SIZE := Vector2(68, 88)

var _units: Array[UnitData] = []
var _plan: TurnPlan
var _current_unit := 0
var _sel_lane := -1
var _sel_index := -1
var _locked := false
var _status: Array = []   # per unit {hp, max_hp, bailed}
var _ms: MatchState
var _states: Array = []   # own UnitStates (start of turn)

var _unit_tabs: VBoxContainer
var _guide: Label
var _hold_box: HBoxContainer
var _hold_label: Label
var _submit_button: Button
var _tracks: Array = []        # [Control] per lane
var _left_labels: Array = []   # [Label] per lane
var _hand_row: HBoxContainer
var _flash_until := 0
## Submit pressed with an unfinished plan: a second press before this time
## submits without the unfinished parts.
var _submit_armed_until := 0
const SUBMIT_CONFIRM_MS := 4000


## Height of the bottom planning panel in the current look.
static func panel_height() -> float:
	return PANEL_HEIGHT_PIXEL if GameStyle.pixel() else PANEL_HEIGHT_CLASSIC


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fit_viewport()
	get_viewport().size_changed.connect(_fit_viewport)
	_build_layout()


func _fit_viewport() -> void:
	position = Vector2.ZERO
	size = get_viewport().get_visible_rect().size


func setup(units: Array[UnitData]) -> void:
	_units = units.duplicate()
	_plan = TurnPlan.new(_units)
	_current_unit = 0
	_clear_selection()
	_status.clear()
	for u in _units:
		_status.append({ "hp": u.base_trion_hp, "max_hp": u.base_trion_hp, "bailed": false })
	_refresh_all()


## The match the plan is timed against and the squad's characters in it
## (route lengths depend on the map and where each character stands).
func bind(ms: MatchState, states: Array) -> void:
	_ms = ms
	_states = states
	_refresh_all()


# --- Layout -----------------------------------------------------------------

func _build_layout() -> void:
	# No top bar any more: the squad list (who you command, and their Trion)
	# sits to the left of the timeline, so the board gets the top strip back.
	var bottom := PanelContainer.new()
	bottom.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.offset_top = -panel_height()
	bottom.add_theme_stylebox_override("panel", GameStyle.panel_box(Color(0.06, 0.08, 0.12, 0.94), Vector4i(0, 3, 0, 0)))
	add_child(bottom)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	bottom.add_child(vbox)

	# Head row: what to do next, hold-time stepper, Submit.
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	vbox.add_child(head)
	_guide = Label.new()
	_guide.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_guide.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_guide.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_guide.add_theme_font_size_override("font_size", 16)
	head.add_child(_guide)
	_hold_box = HBoxContainer.new()
	_hold_box.add_theme_constant_override("separation", 4)
	head.add_child(_hold_box)
	var minus := _small_button("−", "Shorter (%.2f s)" % HOLD_STEP)
	minus.pressed.connect(_change_hold.bind(-HOLD_STEP))
	_hold_box.add_child(minus)
	_hold_label = Label.new()
	_hold_label.custom_minimum_size = Vector2(64, 0)
	_hold_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hold_box.add_child(_hold_label)
	var plus := _small_button("+", "Longer (%.2f s)" % HOLD_STEP)
	plus.pressed.connect(_change_hold.bind(HOLD_STEP))
	_hold_box.add_child(plus)
	_submit_button = Button.new()
	_submit_button.text = "Submit Turn"
	_submit_button.custom_minimum_size = Vector2(170, 44)
	_submit_button.tooltip_text = "Lock in every character's plan"
	_submit_button.pressed.connect(_on_submit_pressed)
	UiTheme.add_press_feedback(_submit_button)
	head.add_child(_submit_button)

	# Squad column on the left, then the timeline (ruler + two lanes + hand),
	# centred as one group.
	var mid := HBoxContainer.new()
	mid.alignment = BoxContainer.ALIGNMENT_CENTER
	mid.add_theme_constant_override("separation", 12)
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_child(mid)
	_unit_tabs = VBoxContainer.new()
	_unit_tabs.add_theme_constant_override("separation", 4)
	_unit_tabs.custom_minimum_size = Vector2(UNIT_COLUMN_W, 0)
	_unit_tabs.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	mid.add_child(_unit_tabs)
	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", 4)
	mid.add_child(right)

	# Time ruler + two lanes.
	var lanes := VBoxContainer.new()
	lanes.add_theme_constant_override("separation", 3)
	right.add_child(lanes)
	var ruler_row := HBoxContainer.new()
	ruler_row.add_theme_constant_override("separation", 8)
	lanes.add_child(ruler_row)
	var pad := Control.new()
	pad.custom_minimum_size = Vector2(92, 0)
	ruler_row.add_child(pad)
	var ruler := Ruler.new()
	ruler.custom_minimum_size = Vector2(LANE_WIDTH, 16)
	ruler_row.add_child(ruler)
	for lane_id in [TurnPlan.MOVE_LANE, TurnPlan.ACT_LANE]:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		lanes.add_child(row)
		var caption := Label.new()
		caption.text = "Movement" if lane_id == TurnPlan.MOVE_LANE else "Actions"
		caption.custom_minimum_size = Vector2(92, LANE_HEIGHT)
		caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		caption.add_theme_color_override("font_color", GameStyle.dim_color())
		caption.tooltip_text = "Where the character goes: Move, Jump, Wait" if lane_id == TurnPlan.MOVE_LANE \
			else "What it does meanwhile: attacks, Shield, Look, Bagworm, Spider, Wait"
		caption.mouse_filter = Control.MOUSE_FILTER_PASS
		row.add_child(caption)
		var track := Track.new()
		track.custom_minimum_size = Vector2(LANE_WIDTH, LANE_HEIGHT)
		row.add_child(track)
		_tracks.append(track)
		var wait := _small_button("+ Wait", "Add a pause to this lane")
		wait.custom_minimum_size = Vector2(76, LANE_HEIGHT)
		wait.pressed.connect(_add_wait.bind(lane_id))
		row.add_child(wait)
		var left := Label.new()
		left.custom_minimum_size = Vector2(70, 0)
		left.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		left.tooltip_text = "Time left in this lane"
		row.add_child(left)
		_left_labels.append(left)

	if GameStyle.pixel():
		# Room for the cards' corner chips and hover lift under the lanes.
		var gap := Control.new()
		gap.custom_minimum_size = Vector2(0, 6)
		gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		right.add_child(gap)
	_hand_row = HBoxContainer.new()
	_hand_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_hand_row.add_theme_constant_override("separation", 10 if GameStyle.pixel() else 6)
	right.add_child(_hand_row)


func _small_button(text: String, tip: String) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.custom_minimum_size = Vector2(44, 40)
	b.focus_mode = Control.FOCUS_NONE
	return b


# --- Refresh ----------------------------------------------------------------

func _refresh_all() -> void:
	if _plan == null:
		return
	_refresh_unit_tabs()
	_refresh_lanes()
	_refresh_hand()


## The squad column beside the timeline: one row per character (name and
## Trion, a bar under it; tap to command that one).
func _refresh_unit_tabs() -> void:
	for c in _unit_tabs.get_children():
		c.queue_free()
	for i in _units.size():
		var st: Dictionary = _status[i] if i < _status.size() else {}
		var bailed := bool(st.get("bailed", false))
		var hp := int(st.get("hp", _units[i].base_trion_hp))
		var max_hp := maxi(1, int(st.get("max_hp", _units[i].base_trion_hp)))
		var hp_text := "OUT" if bailed else "%d HP" % hp
		var warn := not bailed and not _problem_of(i).is_empty()
		var row := VBoxContainer.new()
		row.add_theme_constant_override("separation", 2)
		var b := Button.new()
		b.text = "%s%s   %s" % ["! " if warn else "", _units[i].unit_name, hp_text]
		if warn:
			b.add_theme_color_override("font_color", GameStyle.warn_color())
		b.custom_minimum_size = Vector2(UNIT_COLUMN_W, 36)
		b.toggle_mode = true
		b.button_pressed = (i == _current_unit)
		b.disabled = bailed
		if bailed:
			b.tooltip_text = "Bailed out"
		elif warn:
			b.tooltip_text = "%s: %s" % [_units[i].unit_name, _problem_of(i)["text"]]
		else:
			b.tooltip_text = "Command %s (or tap them on the board)" % _units[i].unit_name
		b.pressed.connect(select_unit.bind(i))
		row.add_child(b)
		var bar := ProgressBar.new()
		bar.max_value = 1.0
		bar.value = 0.0 if bailed else clampf(float(hp) / float(max_hp), 0.0, 1.0)
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(UNIT_COLUMN_W, 6)
		bar.tooltip_text = "Trion %d / %d" % [hp, max_hp]
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.add_theme_stylebox_override("background", _bar_box(Color(0.1, 0.13, 0.2), Color(0.2, 0.26, 0.36)))
		var fill_color := GameStyle.ready_color() if not bailed else GameStyle.dim_color()
		bar.add_theme_stylebox_override("fill", _bar_box(fill_color, fill_color))
		row.add_child(bar)
		_unit_tabs.add_child(row)


## A thin bar box for the squad column (square in the pixel look).
static func _bar_box(fill: Color, edge: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.border_color = edge
	sb.set_border_width_all(1 if GameStyle.pixel() else 0)
	sb.set_corner_radius_all(UiTheme.corner(3))
	if GameStyle.pixel():
		sb.anti_aliasing = false
	return sb


## Rebuilds both lanes' blocks from the plan's timing.
func _refresh_lanes() -> void:
	if _plan == null or _tracks.is_empty():
		return
	var u := _current_unit
	var schedules := [_move_schedule(), _plan.act_schedule(u)]
	var error := _unit_error()
	for lane_id in 2:
		var track: Control = _tracks[lane_id]
		for c in track.get_children():
			c.queue_free()
		var sched: Array = schedules[lane_id]
		for i in sched.size():
			var e: Dictionary = sched[i]
			var a: PlanAction = e["action"]
			var start := float(e["start"])
			var end := float(e["end"])
			var bad := (lane_id == TurnPlan.MOVE_LANE and not bool(e.get("ok", true)) and not a.needs_target()) \
				or end > TurnPlan.TURN_SECONDS + TurnPlan.TIME_EPSILON
			var block := Block.new(a, end - start, lane_id == _sel_lane and i == _sel_index, a.needs_target(), bad)
			var x0 := clampf(start / TurnPlan.TURN_SECONDS, 0.0, 1.0) * LANE_WIDTH
			var w := maxf(34.0, clampf(end / TurnPlan.TURN_SECONDS, 0.0, 1.0) * LANE_WIDTH - x0)
			if x0 + w > LANE_WIDTH:
				x0 = maxf(0.0, LANE_WIDTH - w)
			block.position = Vector2(x0, 2)
			block.size = Vector2(w - 2, LANE_HEIGHT - 4)
			# Dragging slides the block later (a gap before it) until the lane
			# is full; the actions after it follow.
			var max_gap := maxf(0.0, TurnPlan.TURN_SECONDS - (start - a.delay) - (end - start))
			block.setup_drag(lane_id, i, a.delay, max_gap, LANE_WIDTH, not _locked)
			block.selected.connect(_on_block_selected.bind(lane_id, i))
			block.remove_requested.connect(_on_block_remove.bind(lane_id, i))
			block.dragged.connect(_on_block_dragged)
			track.add_child(block)
		var used := 0.0 if sched.is_empty() else float(sched.back()["end"])
		var left: Label = _left_labels[lane_id]
		# Short: the pixel font is wide and the squad column takes room.
		left.text = "%.1f s" % maxf(0.0, TurnPlan.TURN_SECONDS - used)
		left.add_theme_color_override("font_color", GameStyle.error_color() if used > TurnPlan.TURN_SECONDS + TurnPlan.TIME_EPSILON else GameStyle.dim_color())
	var sel := get_selected_action()
	_hold_box.visible = sel != null and sel.uses_hold() and not _locked
	if sel != null and sel.uses_hold():
		_hold_label.text = "%.2f s" % sel.hold
	# Submit always answers: if a plan is unfinished it says which and where.
	var problem := squad_problem()
	_submit_button.disabled = _locked or _ms == null
	_submit_button.modulate = Color(1.0, 0.85, 0.55) if not problem.is_empty() and not _locked else Color.WHITE
	if problem.is_empty():
		_submit_button.tooltip_text = "Lock in every character's plan"
	else:
		_submit_button.tooltip_text = "%s: %s" % [_units[int(problem["unit"])].unit_name, problem["text"]]
	_refresh_unit_tabs()
	_refresh_guide(error)
	_refresh_hand_state()


func _refresh_hand() -> void:
	for c in _hand_row.get_children():
		c.queue_free()
	if _plan == null:
		return
	var k := 0
	for card in _plan.get_available_actions(_current_unit):
		if card.card_name == "Wait":
			continue   # each lane has its own + Wait button
		if GameStyle.pixel():
			_hand_row.add_child(_pixel_card(card, k))
		else:
			var ac := ActionCard.new(card, _units[_current_unit])
			ac.tapped.connect(_on_card_tapped)
			_hand_row.add_child(ac)
		k += 1
	_refresh_hand_state()


## A hand card in the pixel look: tap plays it, and it flies into its lane.
func _pixel_card(card: TriggerCard, k: int) -> PixelCard:
	var data := _units[_current_unit]
	var pc := PixelCard.new()
	pc.card = card
	pc.slot = k
	pc.tempo = data.tempo
	pc.tap_enabled = true
	pc.custom_minimum_size = PIXEL_CARD_SIZE
	pc.tooltip_text = card.describe()
	pc.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if TurnPlan.is_move_card(card) and not card.is_leap():
		pc.chip_text = "%.1fM/S" % (TurnPlan.speed(data) * (CityGeometry.DASH_BOOST if card.dash else 1.0))
	pc.tapped.connect(func(c: TriggerCard) -> void: _on_pixel_card_tapped(pc, c))
	return pc


## Greys out cards the character can't pay for and dims the hand when locked.
func _refresh_hand_state() -> void:
	if _hand_row == null or _plan == null:
		return
	var us: UnitState = _states[_current_unit] if _current_unit < _states.size() else null
	for c in _hand_row.get_children():
		if c is PixelCard:
			var pc := c as PixelCard
			pc.affordable = us == null or _plan.can_afford(us, _current_unit, pc.card)
			pc.tap_enabled = not _locked
		(c as Control).modulate.a = 0.45 if _locked else 1.0


func _on_pixel_card_tapped(pc: PixelCard, card: TriggerCard) -> void:
	var lane_id := TurnPlan.lane_for(card)
	var before := _plan.lane(_current_unit, lane_id).size()
	_on_card_tapped(card)
	if _plan.lane(_current_unit, lane_id).size() <= before:
		return
	var sched: Array = _move_schedule() if lane_id == TurnPlan.MOVE_LANE else _plan.act_schedule(_current_unit)
	var start := float(sched.back()["start"]) if not sched.is_empty() else 0.0
	var track: Control = _tracks[lane_id]
	var r := track.get_global_rect()
	var to := Vector2(r.position.x + r.size.x * clampf(start / TurnPlan.TURN_SECONDS, 0.0, 1.0) + 17.0, r.get_center().y)
	PixelCard.fly(pc, self, to)
	var tw := track.create_tween()
	track.modulate = Color(1.6, 1.6, 1.0)
	tw.tween_interval(0.18)
	tw.tween_property(track, "modulate", Color.WHITE, 0.3)


func _move_schedule() -> Array:
	if _ms == null or _current_unit >= _states.size():
		return []
	return _plan.move_schedule(_ms, _states[_current_unit], _current_unit)


func _unit_error() -> String:
	if _ms == null or _current_unit >= _states.size():
		return ""
	return _plan.unit_error(_ms, _states[_current_unit], _current_unit)


## One short instruction for what to do next.
func _refresh_guide(error: String = "") -> void:
	if _guide == null or _units.is_empty() or Time.get_ticks_msec() < _flash_until:
		return
	var who := _units[_current_unit].unit_name
	var text := ""
	var color := DosStyle.TEXT if GameStyle.pixel() else Color(0.85, 0.9, 1.0)
	var sel := get_selected_action()
	if _locked:
		text = "Plan locked in. Watch the turn play out."
	elif sel == null:
		text = "%s: tap an action below. It goes on the end of its lane; you have %.0f seconds." % [who, TurnPlan.TURN_SECONDS]
	elif sel.needs_target():
		color = GameStyle.warn_color()
		match sel.card.card_name:
			"Move":
				text = "Tap the street or a roof to send %s there (tap a building again for lower floors)." % who
			"Grasshopper":
				text = "Tap the street or a roof within %.1f m to jump there." % CityGeometry.JUMP_RANGE
			"Look":
				text = "Tap the spot %s should keep watching." % who
			"Spider":
				text = "Tap a street spot within %.0f m to string the wire." % TurnEngine.SPIDER_RANGE
			_:
				text = "Tap an enemy to target with %s." % sel.card.card_name
	elif sel.is_attack():
		color = GameStyle.ready_color()
		if sel.card.demolish and sel.has_point and sel.target_unit < 0:
			text = "%s aimed at a building: it comes down. Tap it again for auto, or tap an enemy." % sel.card.card_name
		elif sel.target_unit >= 0:
			text = "%s locked on. Tap that enemy again for auto." % sel.card.card_name
		else:
			text = "%s on auto: hits the nearest enemy in reach. Tap an enemy to lock on%s." % [sel.card.card_name,
				", or a building to bring it down" if sel.card.demolish else ""]
	else:
		color = GameStyle.ready_color()
		text = "%s set. Add more, pick another character, or Submit Turn." % sel.card.card_name
	if error != "" and not _locked and (sel == null or not sel.needs_target()):
		text = "%s: %s" % [who, error]
		color = GameStyle.error_color()
	elif not _locked and (sel == null or not sel.needs_target()):
		# Another character's plan is what holds up Submit: say so.
		var problem := squad_problem()
		if not problem.is_empty() and int(problem["unit"]) != _current_unit:
			text = "%s needs attention: %s (tap the tab marked !)." % [_units[int(problem["unit"])].unit_name, problem["text"]]
			color = GameStyle.warn_color()
	_guide.text = text
	_guide.add_theme_color_override("font_color", color)


# --- Public API ---------------------------------------------------------------

func select_unit(i: int) -> void:
	if i < 0 or i >= _units.size():
		return
	if i < _status.size() and bool(_status[i].get("bailed", false)):
		_refresh_unit_tabs()
		return
	if i != _current_unit:
		_current_unit = i
		_clear_selection()
		_refresh_all()
	else:
		_refresh_unit_tabs()
	unit_selected.emit(i)
	selection_changed.emit()


func set_unit_status(i: int, hp: int, max_hp: int, bailed: bool) -> void:
	while _status.size() <= i:
		_status.append({})
	_status[i] = { "hp": hp, "max_hp": max_hp, "bailed": bailed }
	if bailed and i == _current_unit:
		for j in _units.size():
			if j < _status.size() and not bool(_status[j].get("bailed", false)):
				_current_unit = j
				_clear_selection()
				_refresh_all()
				return
	_refresh_unit_tabs()


## The selected block's action, or null.
func get_selected_action() -> PlanAction:
	if _plan == null or _sel_lane < 0:
		return null
	var l := _plan.lane(_current_unit, _sel_lane)
	return l[_sel_index] if _sel_index >= 0 and _sel_index < l.size() else null


## {unit, lane, index, action} for the selected block, or {}.
func get_selection() -> Dictionary:
	var a := get_selected_action()
	if a == null:
		return {}
	return { "unit": _current_unit, "lane": _sel_lane, "index": _sel_index, "action": a }


func has_selection() -> bool:
	return get_selected_action() != null


## Call after changing the selected action's target from the board.
func plan_edited() -> void:
	_refresh_lanes()
	selection_changed.emit()


## A short message in the guide line (e.g. why a tap was refused).
func flash(text: String) -> void:
	_guide.text = text
	_guide.add_theme_color_override("font_color", GameStyle.error_color())
	_flash_until = Time.get_ticks_msec() + 2500


func get_plan() -> TurnPlan:
	return _plan


func get_units() -> Array[UnitData]:
	return _units


func get_current_unit() -> int:
	return _current_unit


func set_guide_visible(show_guide: bool) -> void:
	if _guide != null:
		# Keep _guide in layout so Submit Turn stays anchored on the right.
		_guide.modulate.a = 1.0 if show_guide else 0.0


## Global rect of a hand ActionCard by card name (used by TutorialDirector).
func get_hand_card_rect(card_name: String) -> Rect2:
	if _hand_row == null:
		return Rect2()
	for c in _hand_row.get_children():
		var hc: TriggerCard = c.get("card")
		if hc != null and hc.card_name == card_name and not (c as Node).is_queued_for_deletion():
			return (c as Control).get_global_rect()
	return Rect2()


## Global rect of the Submit Turn button (used by TutorialDirector).
func get_submit_button_rect() -> Rect2:
	return _submit_button.get_global_rect() if _submit_button != null else Rect2()


## Global rect of a timeline lane track (TurnPlan.MOVE_LANE or TurnPlan.ACT_LANE).
func get_lane_rect(lane_id: int) -> Rect2:
	if lane_id < 0 or lane_id >= _tracks.size():
		return Rect2()
	var t: Control = _tracks[lane_id]
	return t.get_global_rect() if t != null else Rect2()


func set_locked(locked: bool) -> void:
	_locked = locked
	_refresh_lanes()


## A fresh plan for the next turn (nothing carries over).
func begin_new_turn() -> void:
	_plan = TurnPlan.new(_units)
	_locked = false
	_clear_selection()
	_refresh_all()
	selection_changed.emit()


# --- Interaction ------------------------------------------------------------

func _clear_selection() -> void:
	_sel_lane = -1
	_sel_index = -1


func _on_block_selected(lane_id: int, index: int) -> void:
	if _locked:
		return
	_sel_lane = lane_id
	_sel_index = index
	_refresh_lanes()
	selection_changed.emit()


## A block was dragged to a new spot: it starts `delay` seconds after the
## action in front of it (which pushes the rest of the lane later too).
func _on_block_dragged(lane_id: int, index: int, delay: float) -> void:
	if _locked:
		return
	var l := _plan.lane(_current_unit, lane_id)
	if index < 0 or index >= l.size():
		return
	var a: PlanAction = l[index]
	if is_equal_approx(a.delay, delay):
		return
	a.delay = clampf(delay, 0.0, TurnPlan.TURN_SECONDS)
	_sel_lane = lane_id
	_sel_index = index
	_refresh_lanes()
	selection_changed.emit()


func _on_block_remove(lane_id: int, index: int) -> void:
	if _locked:
		return
	_plan.remove(_current_unit, lane_id, index)
	if _sel_lane == lane_id:
		if _sel_index == index:
			_clear_selection()
		elif _sel_index > index:
			_sel_index -= 1
	_refresh_lanes()
	selection_changed.emit()


func _on_card_tapped(card: TriggerCard) -> void:
	_append(PlanAction.new(card), TurnPlan.lane_for(card))


func _add_wait(lane_id: int) -> void:
	_append(PlanAction.new(TriggerLibrary.get_wait_card()), lane_id)


func _append(a: PlanAction, lane_id: int) -> void:
	if _locked or _plan == null:
		return
	var used := 0.0
	if lane_id == TurnPlan.MOVE_LANE:
		var sched := _move_schedule()
		used = 0.0 if sched.is_empty() else float(sched.back()["end"])
	else:
		used = _plan.act_used(_current_unit)
	if used >= TurnPlan.TURN_SECONDS - 0.05:
		flash("No time left in the %s lane. Remove or shorten something first." % ("Movement" if lane_id == TurnPlan.MOVE_LANE else "Actions"))
		return
	if a.uses_hold():
		a.hold = clampf(snappedf(minf(a.hold, TurnPlan.TURN_SECONDS - used), HOLD_STEP), TurnPlan.MIN_HOLD, TurnPlan.TURN_SECONDS)
	if not _plan.add(_current_unit, a, lane_id):
		flash("That lane is full.")
		return
	_sel_lane = lane_id
	_sel_index = _plan.lane(_current_unit, lane_id).size() - 1
	_refresh_lanes()
	selection_changed.emit()


func _change_hold(delta: float) -> void:
	var a := get_selected_action()
	if a == null or not a.uses_hold() or _locked:
		return
	a.hold = clampf(a.hold + delta, TurnPlan.MIN_HOLD, TurnPlan.TURN_SECONDS)
	_refresh_lanes()
	selection_changed.emit()


## Submit. With every plan complete it locks in. Otherwise the first press
## jumps to the first unfinished block and explains it; a second press within
## SUBMIT_CONFIRM_MS submits without the unfinished parts.
func _on_submit_pressed() -> void:
	if _locked or _ms == null:
		return
	var problem := squad_problem()
	if not problem.is_empty():
		var now := Time.get_ticks_msec()
		if now > _submit_armed_until:
			_submit_armed_until = now + SUBMIT_CONFIRM_MS
			var u := int(problem["unit"])
			if u != _current_unit:
				_current_unit = u
				_refresh_all()
				unit_selected.emit(u)
			_sel_lane = int(problem["lane"])
			_sel_index = int(problem["index"])
			_refresh_lanes()
			selection_changed.emit()
			flash("%s: %s. Fix it, or press Submit again to go without it." % [_units[u].unit_name, problem["text"]])
			return
		_plan.sanitize(_ms, _states)
		_clear_selection()
	_submit_armed_until = 0
	if not _plan.is_all_valid(_ms, _states):
		flash("This plan can't be submitted.")
		_refresh_lanes()
		return
	plan_submitted.emit()


## The first unfinished plan in the squad: {unit, lane, index, text}, or {}.
func squad_problem() -> Dictionary:
	if _plan == null or _ms == null:
		return {}
	for i in _units.size():
		var p := _problem_of(i)
		if not p.is_empty():
			p["unit"] = i
			return p
	return {}


func _problem_of(i: int) -> Dictionary:
	if _plan == null or _ms == null or i >= _states.size():
		return {}
	var us: UnitState = _states[i]
	if us.is_bailed or (i < _status.size() and bool(_status[i].get("bailed", false))):
		return {}
	return _plan.unit_problem(_ms, us, i)


## Planned actions across the squad that still need a target.
func _missing_targets() -> int:
	var n := 0
	for u in _units.size():
		if u < _status.size() and bool(_status[u].get("bailed", false)):
			continue
		for lane_id in [TurnPlan.MOVE_LANE, TurnPlan.ACT_LANE]:
			for a in _plan.lane(u, lane_id):
				if (a as PlanAction).needs_target():
					n += 1
	return n


# --- Pieces ---------------------------------------------------------------------

## Seconds ruler over the lanes.
class Ruler extends Control:
	func _draw() -> void:
		if GameStyle.pixel():
			for s in int(TurnPlan.TURN_SECONDS) + 1:
				var x := roundf(size.x * s / TurnPlan.TURN_SECONDS)
				draw_rect(Rect2(x - 1, size.y - 4, 2, 4), DosStyle.DIM)
				var label := "%dS" % s
				var w := DosStyle.text_width(label)
				DosStyle.draw_text(self, Vector2(clampf(x - w * 0.5, 0.0, size.x - w), size.y - 6), label, 1, DosStyle.DIM)
			return
		var font := get_theme_default_font()
		for s in int(TurnPlan.TURN_SECONDS) + 1:
			var x := size.x * s / TurnPlan.TURN_SECONDS
			draw_line(Vector2(x, size.y - 5), Vector2(x, size.y), Color(0.6, 0.66, 0.78, 0.8), 1.0)
			var label := "%ds" % s
			var w := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
			draw_string(font, Vector2(clampf(x - w * 0.5, 0.0, size.x - w), size.y - 6), label,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.6, 0.66, 0.78))


## A lane's background with second marks.
class Track extends Control:
	func _draw() -> void:
		if GameStyle.pixel():
			DosStyle.draw_box(self, Rect2(Vector2.ZERO, size), Color(DosStyle.INK, 0.55), Color(DosStyle.LINE, 0.5))
			for s in range(1, int(TurnPlan.TURN_SECONDS)):
				var x := roundf(size.x * s / TurnPlan.TURN_SECONDS)
				for y in range(4, int(size.y) - 4, 6):
					draw_rect(Rect2(x - 1, y, 2, 3), Color(DosStyle.c(DosStyle.DGRAY), 0.9))
			return
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.09, 0.12, 0.18, 0.95))
		for s in range(1, int(TurnPlan.TURN_SECONDS)):
			var x := size.x * s / TurnPlan.TURN_SECONDS
			draw_line(Vector2(x, 0), Vector2(x, size.y), Color(0.3, 0.38, 0.5, 0.35), 1.0)
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.3, 0.4, 0.55, 0.6), false, 1.0)


## One planned action on a lane. Tap it to select; drag it left/right to slide
## it in time (the actions after it follow, like a ripple edit); right-click or
## double-tap to remove it.
class Block extends Button:
	signal selected
	signal remove_requested
	## The block was dragged to a new gap before it: {lane, index, delay}.
	signal dragged(lane: int, index: int, delay: float)

	## Pointer travel (px) before a press becomes a drag instead of a tap.
	const DRAG_SLOP := 5.0

	var lane_id := -1
	var index := -1
	var gap := 0.0
	var max_gap := 0.0
	var per_second := 720.0 / TurnPlan.TURN_SECONDS
	var drag_enabled := true
	var _press := Vector2.INF
	var _press_gap := 0.0
	var _dragging := false
	var _base_x := 0.0

	func _init(a: PlanAction, seconds: float, is_selected: bool, needs_aim: bool, bad: bool) -> void:
		focus_mode = Control.FOCUS_NONE
		clip_text = true
		text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		var label := a.card.card_name
		if a.card.card_name == "Grasshopper":
			label = "Jump"
		text = "%s · aim" % label if needs_aim else "%s %.1fs" % [label, seconds]
		tooltip_text = a.card.describe() + "\nDrag to slide it in time. Right-click or double-tap to remove."
		var accent := GameStyle.card_color(a.card)
		var pixel := GameStyle.pixel()
		var sb := StyleBoxFlat.new()
		sb.bg_color = accent.darkened(0.35 if pixel else 0.55)
		sb.border_color = GameStyle.error_color() if bad else (GameStyle.warn_color() if needs_aim else (Color.WHITE if is_selected else accent))
		sb.set_border_width_all(3 if is_selected else 2)
		if pixel:
			sb.anti_aliasing = false
		else:
			sb.set_corner_radius_all(5)
		sb.content_margin_left = 6
		sb.content_margin_right = 6
		for state in ["normal", "hover", "pressed", "disabled"]:
			add_theme_stylebox_override(state, sb)
		add_theme_font_size_override("font_size", 13)
		add_theme_color_override("font_color", Color.WHITE)
		add_theme_color_override("font_hover_color", Color.WHITE)
		add_theme_color_override("font_pressed_color", Color.WHITE)

	## Tells the block where it sits so it can be dragged (call after positioning).
	func setup_drag(p_lane: int, p_index: int, p_gap: float, p_max_gap: float, lane_px: float,
			enabled: bool) -> void:
		lane_id = p_lane
		index = p_index
		gap = p_gap
		max_gap = maxf(0.0, p_max_gap)
		per_second = maxf(1.0, lane_px) / maxf(TurnPlan.TURN_SECONDS, 0.001)
		drag_enabled = enabled
		_base_x = position.x

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			if event.button_index == MOUSE_BUTTON_RIGHT or (event.pressed and event.button_index == MOUSE_BUTTON_LEFT and event.double_click):
				remove_requested.emit()
				accept_event()
				return
			if event.button_index != MOUSE_BUTTON_LEFT:
				return
			if event.pressed:
				# Viewport-space pointer (works for real input and for tests
				# that push synthetic events, and stays stable while the block
				# itself moves under the pointer).
				_press = event.global_position
				_press_gap = gap
				_dragging = false
				accept_event()
			elif _press != Vector2.INF:
				# Released: a drag commits the new gap, a tap selects the block.
				_press = Vector2.INF
				if _dragging:
					_dragging = false
					dragged.emit(lane_id, index, gap)
				else:
					selected.emit()
				accept_event()
		elif event is InputEventMouseMotion and _press != Vector2.INF and drag_enabled:
			var dx: float = (event as InputEventMouseMotion).global_position.x - _press.x
			if not _dragging and absf(dx) >= DRAG_SLOP:
				_dragging = true
			if _dragging:
				gap = clampf(snappedf(_press_gap + dx / per_second, SNAP_SECONDS), 0.0, max_gap)
				position.x = _base_x + (gap - _press_gap) * per_second
				accept_event()
