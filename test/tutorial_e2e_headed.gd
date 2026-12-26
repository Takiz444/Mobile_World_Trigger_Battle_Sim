extends Node
## HEADED, USER-REACHABLE End-to-End Tutorial v2 Test & Showcase Let's Play Recorder.
##
## Refuses to run under --headless. Starts at the real entry scene
## (res://ui/welcome/welcome.tscn -> Hangar -> Tutorial v2 -> Hangar) and drives
## EVERY step through real viewport pointer events (InputEventMouseMotion +
## InputEventMouseButton press/release) at real on-screen pixel coordinates.
##
## Usage (headed only — never pass --headless):
##   godot --path . res://test/tutorial_e2e_headed.tscn -- [screenshot_prefix]
##   godot --path . --write-movie /tmp/tutorial_v2_raw.avi --fixed-fps 30 res://test/tutorial_e2e_headed.tscn -- --showcase /tmp/tutorial_v2_snap

var _failures := 0
var _snap_prefix := ""
var _showcase := false
var _cursor_pos := Vector2(640.0, 360.0)
var _cursor_layer: CanvasLayer
var _cursor_draw: _ShowcaseCursor


class _ShowcaseCursor extends Control:
	var cursor_pos := Vector2(640.0, 360.0)
	var pressed := false
	var ripple_t := 1.0
	var ripple_pos := Vector2.ZERO

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_fit()
		get_viewport().size_changed.connect(_fit)

	func _fit() -> void:
		position = Vector2.ZERO
		size = get_viewport().get_visible_rect().size

	func trigger_ripple(pos: Vector2) -> void:
		ripple_pos = pos
		ripple_t = 0.0
		queue_redraw()

	func _process(delta: float) -> void:
		if ripple_t < 1.0:
			ripple_t = minf(1.0, ripple_t + delta * 3.2)
		queue_redraw()

	func _draw() -> void:
		if ripple_t < 1.0:
			var r := 8.0 + ripple_t * 28.0
			var a := (1.0 - ripple_t) * 0.85
			draw_arc(ripple_pos, r, 0.0, TAU, 32, Color(1.0, 0.88, 0.25, a), 3.0)
			draw_arc(ripple_pos, r * 0.55, 0.0, TAU, 24, Color(0.35, 0.92, 1.0, a * 0.7), 2.0)

		var s := 0.88 if pressed else 1.0
		var tip := cursor_pos
		var pts := PackedVector2Array([
			tip,
			tip + Vector2(0.0, 22.0) * s,
			tip + Vector2(5.5, 17.0) * s,
			tip + Vector2(9.5, 25.0) * s,
			tip + Vector2(12.5, 23.5) * s,
			tip + Vector2(8.5, 15.5) * s,
			tip + Vector2(15.5, 15.0) * s,
		])
		var shadow := PackedVector2Array()
		for p in pts:
			shadow.append(p + Vector2(1.5, 1.5))
		draw_colored_polygon(shadow, Color(0.02, 0.04, 0.08, 0.75))
		draw_colored_polygon(pts, Color(0.98, 0.99, 1.0, 0.98))
		var outline := pts.duplicate()
		outline.append(pts[0])
		draw_polyline(outline, Color(0.05, 0.08, 0.14, 0.95), 1.8, true)


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("FAIL: tutorial_e2e_headed.tscn must run HEADED (do not pass --headless)")
		print("TUTORIAL E2E HEADED FAIL (headless is forbidden)")
		get_tree().quit(2)
		return

	SquadStore.persist = false
	PracticeLevel.persist = false
	Wallet.persist = false   # nor the player's coins
	WalletClient.offline = true   # and never claim coins from a real server
	HangarUI.offline = true
	SquadStore.reset_tutorial_progress_for_test()
	# The first-launch intro covers the Welcome screen and eats clicks; this
	# test starts as a returning player.
	IntroOverlay.played = true

	var args := OS.get_cmdline_user_args()
	for a in args:
		if a == "--showcase":
			_showcase = true
		elif not a.begins_with("--") and _snap_prefix == "":
			_snap_prefix = a

	if _showcase:
		_cursor_layer = CanvasLayer.new()
		_cursor_layer.layer = 120
		_cursor_draw = _ShowcaseCursor.new()
		_cursor_layer.add_child(_cursor_draw)
		add_child(_cursor_layer)

	call_deferred("_detach_and_run")


func _detach_and_run() -> void:
	if get_tree().current_scene == self:
		get_tree().current_scene = null
	await _run()
	if _failures == 0:
		print("TUTORIAL E2E HEADED PASS")
		get_tree().quit(0)
	else:
		print("TUTORIAL E2E HEADED FAIL (%d failures)" % _failures)
		get_tree().quit(1)


func _check(cond: bool, msg: String) -> void:
	if cond:
		print("  ok: ", msg)
	else:
		_failures += 1
		push_error("FAIL: " + msg)
		print("  FAIL: ", msg)


func _wait_frames(n: int = 4) -> void:
	for _i in n:
		await get_tree().process_frame


func _pause(sec: float) -> void:
	if not _showcase or sec <= 0.0:
		return
	await get_tree().create_timer(sec).timeout


func _snap(suffix: String) -> void:
	if _snap_prefix == "":
		return
	await _wait_frames(4)
	var img := get_viewport().get_texture().get_image()
	var path := "%s_%s.png" % [_snap_prefix, suffix]
	img.save_png(path)
	print("  snap: ", path)


func _glide_to(target: Vector2, duration: float = 0.42) -> void:
	var vp := get_viewport()
	if not _showcase:
		_cursor_pos = target
		var move := InputEventMouseMotion.new()
		move.position = target
		move.global_position = target
		vp.push_input(move, true)
		await _wait_frames(2)
		return

	var start := _cursor_pos
	var dist := start.distance_to(target)
	var steps := clampi(int(round(maxf(0.18, minf(duration, dist / 650.0 + 0.16)) * 30.0)), 6, 20)
	var prev := start
	for i in range(1, steps + 1):
		var t := float(i) / float(steps)
		var eased := 3.0 * t * t - 2.0 * t * t * t
		var p := start.lerp(target, eased)
		_cursor_pos = p
		if _cursor_draw != null:
			_cursor_draw.cursor_pos = p
		var move := InputEventMouseMotion.new()
		move.position = p
		move.global_position = p
		move.relative = p - prev
		vp.push_input(move, true)
		prev = p
		await get_tree().process_frame


## Positions are viewport (canvas) coordinates, as Control rects and
## Camera3D.unproject_position give them, so events are pushed with
## in_local_coords = true; otherwise Godot reads them as window pixels and the
## click lands elsewhere whenever the window isn't exactly the base size
## (UX-316). Clicks also wait out UiTheme's SceneFade, which eats input.
func _click_screen(pos: Vector2, pre_hover_sec: float = 0.22, post_sec: float = 0.30) -> void:
	var waited := 0
	while get_tree().root.has_node("SceneFade") and waited < 120:
		await get_tree().process_frame
		waited += 1
	await _glide_to(pos)
	await _pause(pre_hover_sec)

	var vp := get_viewport()
	if _cursor_draw != null:
		_cursor_draw.pressed = true
		_cursor_draw.trigger_ripple(pos)

	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = pos
	down.global_position = pos
	down.button_mask = MOUSE_BUTTON_MASK_LEFT
	vp.push_input(down, true)
	await _wait_frames(3 if _showcase else 2)

	if _cursor_draw != null:
		_cursor_draw.pressed = false

	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	up.position = pos
	up.global_position = pos
	up.button_mask = 0
	vp.push_input(up, true)
	await _wait_frames(4 if _showcase else 3)
	await _pause(post_sec)


func _click_rect(rect: Rect2, label: String, pre_hover_sec: float = 0.22, post_sec: float = 0.30) -> void:
	_check(rect.size.x > 4.0 and rect.size.y > 4.0, "%s has non-zero screen rect (%s)" % [label, str(rect)])
	if rect.size.x <= 4.0 or rect.size.y <= 4.0:
		return
	await _click_screen(rect.get_center(), pre_hover_sec, post_sec)


func _click_control(ctrl: Control, label: String, pre_hover_sec: float = 0.22, post_sec: float = 0.30) -> void:
	_check(is_instance_valid(ctrl) and ctrl.is_visible_in_tree(), "%s is visible on screen" % label)
	if not is_instance_valid(ctrl) or not ctrl.is_visible_in_tree():
		return
	await _click_rect(ctrl.get_global_rect(), label, pre_hover_sec, post_sec)


func _click_world(cam: Camera3D, world_pos: Vector3, label: String, pre_hover_sec: float = 0.32, post_sec: float = 0.36) -> void:
	_check(cam != null and not cam.is_position_behind(world_pos), "%s is in front of 3D camera" % label)
	if cam == null:
		return
	var screen_pt := cam.unproject_position(world_pos)
	var vp_size := get_viewport().get_visible_rect().size
	_check(Rect2(Vector2.ZERO, vp_size).has_point(screen_pt), "%s projects inside viewport (%s)" % [label, str(screen_pt)])
	await _click_screen(screen_pt, pre_hover_sec, post_sec)


func _find_button_by_text(root: Node, prefix: String) -> Button:
	if root is Button and (root as Button).text.begins_with(prefix):
		return root as Button
	for child in root.get_children():
		var found := _find_button_by_text(child, prefix)
		if found != null:
			return found
	return null


func _wait_for_scene_file(expected_path: String, max_frames: int = 360) -> Node:
	var frames := 0
	while frames < max_frames:
		var cs := get_tree().current_scene
		if cs != null and cs.scene_file_path == expected_path:
			await _wait_frames(12)
			return cs
		await get_tree().process_frame
		frames += 1
	return null


func _wait_until_turn_resolved(controller: MatchController, max_frames: int = 1200) -> void:
	var frames := 0
	while controller._resolving and frames < max_frames:
		await get_tree().process_frame
		frames += 1
	await _wait_frames(12)


func _run() -> void:
	# 1. Start at Welcome screen -> Continue as Guest
	get_tree().change_scene_to_file("res://ui/welcome/welcome.tscn")
	var welcome := await _wait_for_scene_file("res://ui/welcome/welcome.tscn")
	_check(welcome != null, "Welcome scene loaded headed")
	if welcome == null:
		return
	await _pause(0.6)
	var guest_btn := _find_button_by_text(welcome, "Continue as guest")
	_check(guest_btn != null, "Continue as Guest button present")
	await _click_control(guest_btn, "Continue as Guest", 0.25, 0.35)

	# 2. Hangar -> click Play Tutorial
	var hangar := await _wait_for_scene_file("res://ui/hangar/hangar.tscn")
	_check(hangar != null, "Hangar scene loaded via real scene transition")
	if hangar == null:
		return
	await _pause(0.9)
	await _snap("01_hangar")
	# The Hangar's Home page: Practice tab, then Play Tutorial.
	await _click_control(_find_button_by_text(hangar, "Practice"), "Practice tab", 0.25, 0.45)
	var tut_btn := _find_button_by_text(hangar, "Play Tutorial")
	_check(tut_btn != null and tut_btn.text == "Play Tutorial", "Play Tutorial button present (incomplete state)")
	await _click_control(tut_btn, "Play Tutorial", 0.30, 0.35)

	# 3. Tutorial Board (WELCOME)
	var board_scene := await _wait_for_scene_file("res://levels/board/main.tscn")
	_check(board_scene != null, "Board scene loaded in Tutorial v2 mode")
	if board_scene == null:
		print("  current scene after the click: ", get_tree().current_scene.scene_file_path if get_tree().current_scene != null else "<none>")
		print("  under the pointer: ", get_viewport().gui_get_hovered_control(), "  root children: ", get_tree().root.get_children().map(func(n: Node) -> String: return n.name))
		await _snap("fail_after_tutorial_click")
		return
	var controller := board_scene.get_node("MatchController") as MatchController
	var timeline := board_scene.get_node("UILayer/TimelineUI") as TimelineUI
	var cam := board_scene.get_node("BoardCamera") as Camera3D
	var director := controller.get_node("TutorialDirector") as TutorialDirector
	_check(director != null and director.current_step == TutorialDirector.Step.WELCOME, "TutorialDirector starts on WELCOME")
	await _pause(1.4)
	await _snap("02_welcome")

	var start_btn := _find_button_by_text(board_scene, "Start Tutorial")
	await _click_control(start_btn, "Start Tutorial >", 0.28, 0.45)
	_check(director.current_step == TutorialDirector.Step.T1_TAP_MOVE, "WELCOME -> T1_TAP_MOVE")

	# 4. Turn 1: Move -> Street Spot -> Submit Turn
	await _pause(0.7)
	await _snap("03_t1_move")
	await _click_rect(timeline.get_hand_card_rect("Move"), "Move card (T1)", 0.25, 0.40)
	_check(director.current_step == TutorialDirector.Step.T1_PICK_STREET, "T1_TAP_MOVE -> T1_PICK_STREET")

	await _pause(0.6)
	var spot1 := director.get_recommended_spot()
	await _click_world(cam, Vector3(spot1.x, HexCoord.GROUND_Y, spot1.y), "Turn 1 street spot", 0.35, 0.45)
	_check(director.current_step == TutorialDirector.Step.T1_SUBMIT, "T1_PICK_STREET -> T1_SUBMIT")
	await _snap("04_t1_planned")

	await _click_rect(timeline.get_submit_button_rect(), "Submit Turn (T1)", 0.28, 0.20)
	await _wait_until_turn_resolved(controller)
	_check(director.current_step == TutorialDirector.Step.T2_TAP_SHIELD, "Turn 1 resolved -> T2_TAP_SHIELD")

	# 5. Turn 2: Shield (Full Guard) -> Asteroid -> Aim Training Bot -> Submit Turn
	await _pause(1.0)
	await _click_rect(timeline.get_hand_card_rect("Shield"), "Shield card (T2)", 0.25, 0.40)
	_check(director.current_step == TutorialDirector.Step.T2_TAP_ASTEROID, "T2_TAP_SHIELD -> T2_TAP_ASTEROID")

	await _pause(0.6)
	await _click_rect(timeline.get_hand_card_rect("Asteroid"), "Asteroid card (T2)", 0.25, 0.40)
	_check(director.current_step == TutorialDirector.Step.T2_AIM_BOT, "T2_TAP_ASTEROID -> T2_AIM_BOT")

	await _pause(0.6)
	var bot := controller.get_tutorial_enemy()
	await _click_world(cam, Vector3(bot.pos.x, HexCoord.GROUND_Y + 0.9, bot.pos.y), "Training Bot (T2 Asteroid)", 0.35, 0.45)
	_check(director.current_step == TutorialDirector.Step.T2_SUBMIT, "T2_AIM_BOT -> T2_SUBMIT")
	await _snap("05_t2_planned")

	await _click_rect(timeline.get_submit_button_rect(), "Submit Turn (T2)", 0.28, 0.20)
	await _wait_until_turn_resolved(controller)
	_check(director.current_step == TutorialDirector.Step.T3_TAP_MOVE, "Turn 2 resolved -> T3_TAP_MOVE")
	var bot_left: int = 60 - 30 - TriggerLibrary.USE_COST["Asteroid"]   # hit for 30 (x3), paid for its own shot
	_check(controller.get_tutorial_enemy().trion_hp == bot_left, "Training Bot HP dropped to %d after Turn 2" % bot_left)

	# 6. Turn 3: Parallel Move + Kogetsu -> Aim Training Bot -> Submit Turn -> Bail-Out!
	await _pause(1.0)
	await _click_rect(timeline.get_hand_card_rect("Move"), "Move card (T3)", 0.25, 0.40)
	_check(director.current_step == TutorialDirector.Step.T3_PICK_CLOSE, "T3_TAP_MOVE -> T3_PICK_CLOSE")

	await _pause(0.6)
	var spot3 := director.get_recommended_spot()
	await _click_world(cam, Vector3(spot3.x, HexCoord.GROUND_Y, spot3.y), "Turn 3 melee spot", 0.35, 0.45)
	_check(director.current_step == TutorialDirector.Step.T3_TAP_KOGETSU, "T3_PICK_CLOSE -> T3_TAP_KOGETSU")

	await _pause(0.6)
	await _click_rect(timeline.get_hand_card_rect("Kogetsu"), "Kogetsu card (T3)", 0.25, 0.40)
	_check(director.current_step == TutorialDirector.Step.T3_AIM_MELEE, "T3_TAP_KOGETSU -> T3_AIM_MELEE")

	await _pause(0.6)
	bot = controller.get_tutorial_enemy()
	await _click_world(cam, Vector3(bot.pos.x, HexCoord.GROUND_Y + 0.9, bot.pos.y), "Training Bot (T3 Kogetsu)", 0.35, 0.45)
	_check(director.current_step == TutorialDirector.Step.T3_SUBMIT, "T3_AIM_MELEE -> T3_SUBMIT")
	await _snap("06_t3_planned")

	await _click_rect(timeline.get_submit_button_rect(), "Submit Turn (T3)", 0.28, 0.20)
	await _wait_until_turn_resolved(controller)
	_check(director.current_step == TutorialDirector.Step.COMPLETED, "Turn 3 bail-out -> COMPLETED")
	_check(SquadStore.is_tutorial_completed(), "SquadStore tutorial completion flag is true")
	await _pause(1.8)
	await _snap("07_completed")

	# 7. Back to Hangar -> verify "Play Tutorial (Done)"
	var back_btn := _find_button_by_text(board_scene, "Back to Hangar")
	await _click_control(back_btn, "Back to Hangar", 0.30, 0.35)
	var hangar_done := await _wait_for_scene_file("res://ui/hangar/hangar.tscn")
	_check(hangar_done != null, "Returned to Hangar after tutorial completion")
	if hangar_done != null:
		await _pause(0.6)
		await _click_control(_find_button_by_text(hangar_done, "Practice"), "Practice tab (after tutorial)", 0.25, 0.45)
		var done_btn := _find_button_by_text(hangar_done, "Play Tutorial (Done)")
		_check(done_btn != null, "Hangar displays 'Play Tutorial (Done)'")
		await _pause(1.2)
		await _snap("08_hangar_done")
