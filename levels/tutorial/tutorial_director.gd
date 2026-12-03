class_name TutorialDirector
extends Node
## Step-by-step interactive 3-turn onboarding for continuous-time Trion Tactics:
##   Turn 1 — Movement Lane & the 3s Timeline: tap Move, pick street spot, Submit Turn.
##   Turn 2 — Simultaneous Defense & Chaining: Shield (Full Guard while standing
##            still) absorbs Training Bot's Asteroid, then Asteroid fires back.
##   Turn 3 — Parallel Lanes & Melee Finish: Move in Movement lane + Kogetsu in
##            Actions lane at the same time — sprint in while the blade winds up!

signal tutorial_step_changed(step_index: int, title: String)
signal tutorial_completed

enum Step {
	WELCOME = 0,
	# Turn 1: Move & the 5-second ruler
	T1_TAP_MOVE = 1,
	T1_PICK_STREET = 2,
	T1_SUBMIT = 3,
	# Turn 2: Shield (Full Guard) + Asteroid counter-attack
	T2_TAP_SHIELD = 4,
	T2_TAP_ASTEROID = 5,
	T2_AIM_BOT = 6,
	T2_SUBMIT = 7,
	# Turn 3: Parallel Movement + Action lane melee finish
	T3_TAP_MOVE = 8,
	T3_PICK_CLOSE = 9,
	T3_TAP_KOGETSU = 10,
	T3_AIM_MELEE = 11,
	T3_SUBMIT = 12,
	COMPLETED = 13,
}

const TOTAL_STEPS := 13

var current_step: int = Step.WELCOME
var _controller: MatchController
var _timeline: TimelineUI
var _board: CityBoard
var _ui_layer: CanvasLayer

var _panel: PanelContainer
var _step_badge: Label
var _title_label: Label
var _body_label: Label
var _hint_label: Label
var _action_btn: Button
var _replay_btn: Button
var _skip_btn: Button
var _overlay: TutorialOverlay
var _target_spot: Vector2 = Vector2.ZERO
var _has_target_spot := false


func setup(controller: MatchController, timeline: TimelineUI, board: CityBoard, ui_layer: CanvasLayer) -> void:
	_controller = controller
	_timeline = timeline
	_board = board
	_ui_layer = ui_layer

	if not _timeline.selection_changed.is_connected(_on_plan_or_selection_changed):
		_timeline.selection_changed.connect(_on_plan_or_selection_changed)
	_timeline.set_guide_visible(false)
	_build_ui()
	_enter_step(Step.WELCOME)


func restart() -> void:
	_timeline.set_guide_visible(false)
	_enter_step(Step.WELCOME)


func _process(_delta: float) -> void:
	if _overlay == null:
		return
	_update_highlights()


func _build_ui() -> void:
	_panel = PanelContainer.new()
	_panel.name = "TutorialPromptPanel"
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.10, 0.18, 0.94)
	sb.border_color = Color(0.28, 0.78, 1.0, 0.95)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(10)
	_panel.add_theme_stylebox_override("panel", sb)

	var outer := HBoxContainer.new()
	outer.add_theme_constant_override("separation", 12)
	_panel.add_child(outer)

	var text_col := VBoxContainer.new()
	text_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_col.add_theme_constant_override("separation", 4)
	outer.add_child(text_col)

	var header_row := HBoxContainer.new()
	header_row.add_theme_constant_override("separation", 8)
	text_col.add_child(header_row)

	_step_badge = Label.new()
	_step_badge.add_theme_font_size_override("font_size", 12)
	_step_badge.add_theme_color_override("font_color", Color(1.0, 0.85, 0.2))
	header_row.add_child(_step_badge)

	_title_label = Label.new()
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_label.add_theme_font_size_override("font_size", 16)
	_title_label.add_theme_color_override("font_color", Color(0.35, 0.92, 1.0))
	header_row.add_child(_title_label)

	_skip_btn = Button.new()
	_skip_btn.text = "Exit Tutorial"
	_skip_btn.flat = true
	_skip_btn.focus_mode = Control.FOCUS_NONE
	_skip_btn.add_theme_font_size_override("font_size", 12)
	_skip_btn.modulate = Color(0.75, 0.82, 0.92)
	_skip_btn.pressed.connect(func() -> void:
		MatchSession.tutorial = false
		UiTheme.change_scene(get_tree(), "res://ui/hangar/hangar.tscn"))
	header_row.add_child(_skip_btn)

	_body_label = Label.new()
	_body_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body_label.add_theme_font_size_override("font_size", 13)
	_body_label.add_theme_color_override("font_color", Color(0.94, 0.96, 1.0))
	text_col.add_child(_body_label)

	_hint_label = Label.new()
	_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint_label.add_theme_font_size_override("font_size", 12)
	_hint_label.add_theme_color_override("font_color", Color(1.0, 0.78, 0.35))
	_hint_label.visible = false
	text_col.add_child(_hint_label)

	var action_col := HBoxContainer.new()
	action_col.alignment = BoxContainer.ALIGNMENT_END
	action_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	action_col.add_theme_constant_override("separation", 8)
	outer.add_child(action_col)

	_replay_btn = Button.new()
	_replay_btn.text = "Replay"
	_replay_btn.custom_minimum_size = Vector2(92, 36)
	_replay_btn.visible = false
	_replay_btn.pressed.connect(func() -> void:
		_controller.restart_tutorial())
	action_col.add_child(_replay_btn)

	_action_btn = Button.new()
	_action_btn.text = "Start Tutorial >"
	_action_btn.custom_minimum_size = Vector2(156, 36)
	UiTheme.style_primary(_action_btn)
	_action_btn.pressed.connect(_on_action_pressed)
	action_col.add_child(_action_btn)

	_ui_layer.add_child(_panel)
	_fit_panel()
	call_deferred("_fit_panel")
	get_viewport().size_changed.connect(_fit_panel)

	_overlay = TutorialOverlay.new()
	_ui_layer.add_child(_overlay)


func _fit_panel() -> void:
	if _panel == null:
		return
	var vs := get_viewport().get_visible_rect().size
	var compact := vs.x < EventLogUI.COMPACT_WIDTH or vs.x < vs.y
	var right_margin := 96.0 if compact else 404.0
	var width := maxf(260.0, vs.x - right_margin - 20.0)
	_panel.position = Vector2(16.0, TimelineUI.TOP_BAR_HEIGHT + 6.0)
	_panel.custom_minimum_size = Vector2(width, 0.0)
	var action_w := 0.0
	if is_instance_valid(_action_btn) and _action_btn.visible:
		action_w += _action_btn.custom_minimum_size.x + 16.0
	if is_instance_valid(_replay_btn) and _replay_btn.visible:
		action_w += _replay_btn.custom_minimum_size.x + 12.0
	var text_w := maxf(180.0, width - action_w - 28.0)
	if is_instance_valid(_body_label):
		_body_label.custom_minimum_size = Vector2(text_w, 0.0)
	if is_instance_valid(_hint_label):
		_hint_label.custom_minimum_size = Vector2(text_w, 0.0)
	_panel.size = Vector2(width, 0.0)
	_panel.reset_size()


func _enter_step(step: int) -> void:
	current_step = step
	_has_target_spot = false
	_hint_label.visible = false
	_hint_label.text = ""
	_action_btn.visible = false
	_replay_btn.visible = false
	_skip_btn.visible = (step != Step.COMPLETED)
	if _overlay != null:
		_overlay.clear_targets()

	match step:
		Step.WELCOME:
			_timeline.set_locked(true)
			_set_prompt(
				"BRIEFING",
				"Welcome to Trion Tactics!",
				"Both squads plan a 5-second turn at the same time using two parallel lanes: Movement (where you go) and Actions (what you do meanwhile). Complete 3 quick turns to master the flow."
			)
			_action_btn.text = "Start Tutorial >"
			_action_btn.visible = true

		Step.T1_TAP_MOVE:
			_timeline.set_locked(false)
			_set_prompt(
				"TURN 1 · STEP 1/%d" % TOTAL_STEPS,
				"Queue a Move",
				"Tap 'Move' in your action hand below. It adds a Move block to the Movement lane at the bottom."
			)

		Step.T1_PICK_STREET:
			_compute_turn1_move_spot()
			_set_prompt(
				"TURN 1 · STEP 2/%d" % TOTAL_STEPS,
				"Pick Your Destination",
				"Tap the glowing spot on the street ahead. Move duration equals distance divided by your walk speed on the 5-second ruler."
			)

		Step.T1_SUBMIT:
			_set_prompt(
				"TURN 1 · STEP 3/%d" % TOTAL_STEPS,
				"Run Turn 1",
				"Your Movement lane is set! Tap 'Submit Turn' on the right to lock in and watch both sides resolve simultaneously."
			)

		Step.T2_TAP_SHIELD:
			_timeline.set_locked(false)
			_set_prompt(
				"TURN 2 · STEP 4/%d" % TOTAL_STEPS,
				"Simultaneous Defense: Shield",
				"Training Bot is about to fire Asteroid! Tap 'Shield' below to put up a 1.5 s barrier in your Actions lane. Standing still makes Shield a Full Guard (1.5x block)."
			)

		Step.T2_TAP_ASTEROID:
			_set_prompt(
				"TURN 2 · STEP 5/%d" % TOTAL_STEPS,
				"Chain a Counter-Attack",
				"Actions in the same lane run back-to-back. Tap 'Asteroid' below to fire right after your Shield drops (1.5 s + 1.4 s fits this 5 s turn)."
			)

		Step.T2_AIM_BOT:
			_set_prompt(
				"TURN 2 · STEP 6/%d" % TOTAL_STEPS,
				"Aim at Training Bot",
				"Tap Training Bot (its figure or nameplate) on the battlefield to aim your Asteroid shot."
			)

		Step.T2_SUBMIT:
			_set_prompt(
				"TURN 2 · STEP 7/%d" % TOTAL_STEPS,
				"Block & Fire Back!",
				"Shield blocks first (0.0–1.5 s), then Asteroid counter-fires (1.5–2.9 s). Tap 'Submit Turn' to watch it play out!"
			)

		Step.T3_TAP_MOVE:
			_timeline.set_locked(false)
			_set_prompt(
				"TURN 3 · STEP 8/%d" % TOTAL_STEPS,
				"Parallel Lanes: Close the Gap",
				"Training Bot is badly hurt (firing costs Trion too)! Movement and Actions run AT THE SAME TIME. First tap 'Move' to close into melee range."
			)

		Step.T3_PICK_CLOSE:
			_compute_turn3_melee_spot()
			_set_prompt(
				"TURN 3 · STEP 9/%d" % TOTAL_STEPS,
				"Move Into Melee Reach",
				"Tap the highlighted street spot right next to Training Bot so you arrive within Kogetsu blade reach."
			)

		Step.T3_TAP_KOGETSU:
			_set_prompt(
				"TURN 3 · STEP 10/%d" % TOTAL_STEPS,
				"Wind Up Kogetsu While Moving!",
				"Now tap 'Kogetsu'. Because it sits in the Actions lane, your blade winds up WHILE you sprint in — striking the moment you arrive!"
			)

		Step.T3_AIM_MELEE:
			_set_prompt(
				"TURN 3 · STEP 11/%d" % TOTAL_STEPS,
				"Lock On With Kogetsu",
				"Tap Training Bot on the battlefield to aim your Kogetsu melee finisher."
			)

		Step.T3_SUBMIT:
			_set_prompt(
				"TURN 3 · STEP 12/%d" % TOTAL_STEPS,
				"Finish the Training Bot!",
				"Move and Kogetsu are running in parallel on your 5-second timeline. Tap 'Submit Turn' for the bail-out!"
			)

		Step.COMPLETED:
			_timeline.set_locked(true)
			SquadStore.mark_tutorial_completed()
			_set_prompt(
				"TUTORIAL COMPLETE",
				"Combat Readiness Confirmed!",
				"You've mastered 5-second timelines, Full Guard Shielding, action chaining, and parallel Move + Melee strikes. Replay anytime or head to the Hangar for real Tokyo battles!"
			)
			_replay_btn.visible = true
			_action_btn.text = "Back to Hangar"
			_action_btn.visible = true
			tutorial_completed.emit()

	_fit_panel()
	call_deferred("_fit_panel")
	tutorial_step_changed.emit(step, _title_label.text)


func _set_prompt(badge: String, title: String, body: String) -> void:
	_step_badge.text = badge
	_title_label.text = title
	_body_label.text = body


func _show_hint(text: String) -> void:
	_hint_label.text = text
	_hint_label.visible = text != ""
	_fit_panel()


func _on_action_pressed() -> void:
	if current_step == Step.WELCOME:
		_enter_step(Step.T1_TAP_MOVE)
	elif current_step == Step.COMPLETED:
		MatchSession.tutorial = false
		UiTheme.change_scene(get_tree(), "res://ui/hangar/hangar.tscn")


## Called by MatchController right before local turn resolution begins.
func on_turn_resolving(turn: int) -> void:
	if _overlay != null:
		_overlay.clear_targets()
	match turn:
		1:
			_set_prompt("TURN 1 · RESOLVING", "Advancing Down the Street…", "Watch your character follow the planned Movement lane route.")
		2:
			_set_prompt("TURN 2 · RESOLVING", "Shield Up, Counter-Fire!", "Full Guard absorbs Training Bot's Asteroid, then your Asteroid fires back!")
		_:
			_set_prompt("TURN 3 · RESOLVING", "Parallel Move + Kogetsu!", "Sprinting into melee reach while Kogetsu winds up for the bail-out!")
	_fit_panel()


## Called by MatchController right after replay finishes and next turn begins.
func on_turn_resolved(completed_turn: int, winner: int) -> void:
	if winner == 0:
		_enter_step(Step.COMPLETED)
		return
	match completed_turn:
		1:
			_enter_step(Step.T2_TAP_SHIELD)
		2:
			_enter_step(Step.T3_TAP_MOVE)
		_:
			# Fallback if bot somehow survived Turn 3: replay Turn 3 steps
			_enter_step(Step.T3_TAP_MOVE)
			_show_hint("Training Bot is still standing — close the gap and finish it with Kogetsu!")


## Validates whether the player may submit in the current tutorial step.
func can_submit_now() -> bool:
	return current_step in [Step.T1_SUBMIT, Step.T2_SUBMIT, Step.T3_SUBMIT]


func _on_plan_or_selection_changed() -> void:
	if _timeline == null or _timeline.get_plan() == null:
		return
	var plan := _timeline.get_plan()
	var moves := plan.lane(0, TurnPlan.MOVE_LANE)
	var acts := plan.lane(0, TurnPlan.ACT_LANE)

	match current_step:
		Step.T1_TAP_MOVE:
			if _find_card(moves, "Move") != null:
				_enter_step(Step.T1_PICK_STREET)
		Step.T1_PICK_STREET:
			var m := _find_card(moves, "Move")
			if m == null:
				_enter_step(Step.T1_TAP_MOVE)
			elif m.has_point:
				_enter_step(Step.T1_SUBMIT)
		Step.T1_SUBMIT:
			var m := _find_card(moves, "Move")
			if m == null or not m.has_point:
				_enter_step(Step.T1_TAP_MOVE if m == null else Step.T1_PICK_STREET)

		Step.T2_TAP_SHIELD:
			if _find_card(acts, "Shield") != null:
				_enter_step(Step.T2_TAP_ASTEROID)
		Step.T2_TAP_ASTEROID:
			if _find_card(acts, "Shield") == null:
				_enter_step(Step.T2_TAP_SHIELD)
			elif _find_card(acts, "Asteroid") != null:
				_enter_step(Step.T2_AIM_BOT)
		Step.T2_AIM_BOT:
			var ast := _find_card(acts, "Asteroid")
			if ast == null:
				_enter_step(Step.T2_TAP_ASTEROID)
			elif ast.target_unit == 0:
				_enter_step(Step.T2_SUBMIT)
		Step.T2_SUBMIT:
			var ast := _find_card(acts, "Asteroid")
			if _find_card(acts, "Shield") == null:
				_enter_step(Step.T2_TAP_SHIELD)
			elif ast == null or ast.target_unit != 0:
				_enter_step(Step.T2_TAP_ASTEROID if ast == null else Step.T2_AIM_BOT)

		Step.T3_TAP_MOVE:
			if _find_card(moves, "Move") != null:
				_enter_step(Step.T3_PICK_CLOSE)
		Step.T3_PICK_CLOSE:
			var m := _find_card(moves, "Move")
			if m == null:
				_enter_step(Step.T3_TAP_MOVE)
			elif m.has_point:
				var bot := _controller.get_tutorial_enemy()
				if bot != null and m.point.distance_to(bot.pos) <= TurnEngine.MELEE_RANGE:
					_enter_step(Step.T3_TAP_KOGETSU)
				else:
					_show_hint("Tap closer to Training Bot (inside the pulsing ring) so Kogetsu can reach!")
		Step.T3_TAP_KOGETSU:
			if _find_card(moves, "Move") == null:
				_enter_step(Step.T3_TAP_MOVE)
			elif _find_card(acts, "Kogetsu") != null:
				_enter_step(Step.T3_AIM_MELEE)
		Step.T3_AIM_MELEE:
			var kog := _find_card(acts, "Kogetsu")
			if kog == null:
				_enter_step(Step.T3_TAP_KOGETSU)
			elif kog.target_unit == 0:
				_enter_step(Step.T3_SUBMIT)
		Step.T3_SUBMIT:
			var kog := _find_card(acts, "Kogetsu")
			if _find_card(moves, "Move") == null:
				_enter_step(Step.T3_TAP_MOVE)
			elif kog == null or kog.target_unit != 0:
				_enter_step(Step.T3_TAP_KOGETSU if kog == null else Step.T3_AIM_MELEE)


static func _find_card(list: Array[PlanAction], card_name: String) -> PlanAction:
	for a in list:
		if a.card != null and a.card.card_name == card_name:
			return a
	return null


func _compute_turn1_move_spot() -> void:
	var p := _controller.get_tutorial_player()
	var b := _controller.get_tutorial_enemy()
	if p == null or b == null:
		return
	var dir := (b.pos - p.pos).normalized()
	_target_spot = p.pos + dir * 3.5
	_has_target_spot = true


func _compute_turn3_melee_spot() -> void:
	var p := _controller.get_tutorial_player()
	var b := _controller.get_tutorial_enemy()
	if p == null or b == null:
		return
	var dir := (p.pos - b.pos).normalized()
	_target_spot = b.pos + dir * 1.15
	_has_target_spot = true


func get_recommended_spot() -> Vector2:
	return _target_spot


func _update_highlights() -> void:
	_overlay.clear_targets()
	match current_step:
		Step.WELCOME, Step.COMPLETED:
			if is_instance_valid(_action_btn) and _action_btn.visible:
				_overlay.primary_rect = _action_btn.get_global_rect()
		Step.T1_TAP_MOVE, Step.T3_TAP_MOVE:
			_overlay.primary_rect = _timeline.get_hand_card_rect("Move")
			_overlay.primary_label = "TAP 'MOVE'"
			_overlay.primary_side = TutorialOverlay.Side.TOP
			_overlay.secondary_rect = _timeline.get_lane_rect(TurnPlan.MOVE_LANE)
		Step.T1_PICK_STREET:
			_set_world_reticle(_target_spot, "TAP THIS SPOT")
		Step.T3_PICK_CLOSE:
			_set_world_reticle(_target_spot, "TAP NEXT TO BOT")
		Step.T2_TAP_SHIELD:
			_overlay.primary_rect = _timeline.get_hand_card_rect("Shield")
			_overlay.primary_label = "TAP 'SHIELD'"
			_overlay.primary_side = TutorialOverlay.Side.TOP
			_overlay.secondary_rect = _timeline.get_lane_rect(TurnPlan.ACT_LANE)
		Step.T2_TAP_ASTEROID:
			_overlay.primary_rect = _timeline.get_hand_card_rect("Asteroid")
			_overlay.primary_label = "TAP 'ASTEROID'"
			_overlay.primary_side = TutorialOverlay.Side.TOP
			_overlay.secondary_rect = _timeline.get_lane_rect(TurnPlan.ACT_LANE)
		Step.T3_TAP_KOGETSU:
			_overlay.primary_rect = _timeline.get_hand_card_rect("Kogetsu")
			_overlay.primary_label = "TAP 'KOGETSU'"
			_overlay.primary_side = TutorialOverlay.Side.TOP
			_overlay.secondary_rect = _timeline.get_lane_rect(TurnPlan.ACT_LANE)
		Step.T2_AIM_BOT, Step.T3_AIM_MELEE:
			var bot := _controller.get_tutorial_enemy()
			if bot != null:
				_set_world_reticle(bot.pos, "TAP TRAINING BOT", 0.9)
		Step.T1_SUBMIT:
			_overlay.primary_rect = _timeline.get_submit_button_rect()
			_overlay.primary_label = "TAP TO RUN TURN"
			_overlay.primary_side = TutorialOverlay.Side.LEFT
		Step.T2_SUBMIT:
			_overlay.primary_rect = _timeline.get_submit_button_rect()
			_overlay.primary_label = "BLOCK & FIRE!"
			_overlay.primary_side = TutorialOverlay.Side.LEFT
		Step.T3_SUBMIT:
			_overlay.primary_rect = _timeline.get_submit_button_rect()
			_overlay.primary_label = "MELEE FINISH!"
			_overlay.primary_side = TutorialOverlay.Side.LEFT


func _set_world_reticle(pos: Vector2, label: String, y_lift: float = 0.05) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var wp := Vector3(pos.x, HexCoord.GROUND_Y + y_lift, pos.y)
	if cam.is_position_behind(wp):
		return
	_overlay.has_world_point = true
	_overlay.world_point = cam.unproject_position(wp)
	_overlay.world_label = label
	_overlay.world_side = TutorialOverlay.Side.RIGHT
