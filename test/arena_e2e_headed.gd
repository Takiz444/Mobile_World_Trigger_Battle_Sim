extends Node
## HEADED end-to-end check of the portrait arena turn loop, driven through real
## viewport pointer events (press / motion / release at on-screen positions):
##   1. turn starts with agent 1 planned (larger, ringed)
##   2. drag from agent 1 draws its path (hand floats while drawing)
##   3. a card dragged onto the map; more cards tapped until the 5 s lane is
##      full and the next agent comes up on its own
##   4. same for agents 2 and 3, then the turn plays (hit-stop / shake / pop-ups)
##   5. back to planning for turn 2
## Saves screenshots and a receipt (receipt.json) to OUT_DIR, or to the
## directory given as `out=<dir>` (regression runs that must not overwrite the
## committed evidence). Refuses --headless.
##
##   godot --path . res://test/arena_e2e_headed.tscn [-- out=/abs/dir/]

const OUT_DIR := "res://docs/tutorial/2026-11-30-portrait-arena/"

var _out_dir := OUT_DIR
var _arena: Node
var _ctl: ArenaController
var _hud: ArenaHUD
var _fail := 0
var _receipt := {}
var _shots: Array = []


func _ready() -> void:
	Wallet.persist = false   # never touch the player's coins
	WalletClient.offline = true   # and never claim coins from a real server
	HangarUI.offline = true
	if DisplayServer.get_name() == "headless":
		push_error("arena_e2e_headed must run headed")
		get_tree().quit(2)
		return
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			_out_dir = a.trim_prefix("out=").trim_suffix("/") + "/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out_dir))
	_arena = load("res://levels/arena/arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(_arena)
	await get_tree().create_timer(2.5).timeout
	_ctl = _arena.get_node("ArenaController")
	_hud = _arena.get_node("UILayer/ArenaHUD")
	await _run()
	_receipt["failures"] = _fail
	_receipt["shots"] = _shots
	_receipt["window"] = [DisplayServer.window_get_size().x, DisplayServer.window_get_size().y]
	_receipt["logical"] = [_hud.size.x, _hud.size.y]
	var f := FileAccess.open(_out_dir + "receipt.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(_receipt, "  "))
	f.close()
	print("receipt: ", ProjectSettings.globalize_path(_out_dir + "receipt.json"))
	print("ARENA E2E %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	get_tree().quit(0 if _fail == 0 else 1)


func _run() -> void:
	_check(_ctl._phase == ArenaController.Phase.PLAN, "turn 1 starts in planning")
	_check(_ctl._active == 0, "agent 1 is planned first")
	_receipt["section"] = TokyoMap.section_to_json(_ctl._ms.section)
	_receipt["open_share"] = snappedf(TokyoMap.open_share(_ctl._ms.section), 0.01)
	await _snap("01_turn_start")
	for agent in 3:
		if _ctl._phase != ArenaController.Phase.PLAN:
			break
		var i := _ctl._active
		_check(i == agent, "agent %d is up (got %d)" % [agent + 1, i + 1])
		await _draw_path(agent == 0)
		var used := _ctl._plan.move_used(_ctl._ms, _ctl._player_states[i], i)
		_check(used > 0.5, "agent %d path takes %.1f s" % [i + 1, used])
		_receipt["agent%d_path_s" % (i + 1)] = snappedf(used, 0.01)
		if agent == 0:
			await _drag_card_to_map()
			await _snap("03_card_dragged")
		var taps := 0
		while _ctl._phase == ArenaController.Phase.PLAN and _ctl._active == i and taps < 10:
			await _tap_card(taps % 4)
			taps += 1
			await get_tree().create_timer(0.15).timeout
		await get_tree().create_timer(ArenaController.ADVANCE_DELAY + 0.4).timeout
		_receipt["agent%d_act_s" % (i + 1)] = snappedf(_ctl._plan.act_used(i), 0.01)
		_check(_ctl._done[i], "agent %d locked after its lane filled (act %.1f s)" % [i + 1, _ctl._plan.act_used(i)])
		if agent == 0:
			await _snap("04_auto_next")
	# The turn plays.
	var t0 := Time.get_ticks_msec()
	await get_tree().create_timer(1.6).timeout
	_check(_ctl._phase == ArenaController.Phase.RESOLVE, "turn resolves after the last agent locks")
	await _snap("05_resolving")
	await get_tree().create_timer(1.2).timeout
	await _snap("06_resolving_late")
	while _ctl._phase == ArenaController.Phase.RESOLVE and Time.get_ticks_msec() - t0 < 20000:
		await get_tree().process_frame
	_receipt["resolve_ms"] = Time.get_ticks_msec() - t0
	_receipt["time_scale_after_resolve"] = Engine.time_scale
	_check(_ctl._phase != ArenaController.Phase.RESOLVE, "replay finished")
	_check(_ctl._turn == 2 or _ctl._phase == ArenaController.Phase.OVER, "turn 2 began (or match over)")
	var hp: Array = []
	for u in _ctl._truth.all_units():
		hp.append([u.display_name(), u.trion_hp, u.is_bailed])
	_receipt["hp_after_turn1"] = hp
	await _snap("07_turn2")


func _draw_path(snap_mid: bool) -> void:
	var cam := get_viewport().get_camera_3d()
	var u := _ctl._player_states[_ctl._active]
	await get_tree().create_timer(0.6).timeout   # camera glide
	var from := cam.unproject_position(_ctl._board.world_at(u.pos) + Vector3(0, 1.2, 0))
	# The finger follows a walkable street route toward the rival side (the
	# far end of the arena), like a player tracing the road.
	var geo := _ctl._ms.geometry()
	var b := _ctl._ms.bounds()
	var home := Vector2(sin(_ctl._camera.yaw), cos(_ctl._camera.yaw))
	var goal := EnemyAI.ground_near(geo, b.get_center() - home * b.size.x * 0.3)
	var route := geo.nav_path(u.pos, goal)
	var pts: Array[Vector2] = []
	var walked := 0.0
	for k in range(1, route.size()):
		var seg := route[k - 1].distance_to(route[k])
		var steps := maxi(1, int(seg / 0.4))
		for s in steps:
			walked += seg / steps
			if walked > 9.0:
				break
			pts.append(cam.unproject_position(_ctl._board.world_at(route[k - 1].lerp(route[k], float(s + 1) / steps))))
	_receipt["drag_route_points_%d" % _ctl._active] = pts.size()
	_press(from)
	await get_tree().process_frame
	for k in pts.size():
		_motion(pts[k])
		await get_tree().process_frame
		if snap_mid and k == pts.size() * 2 / 3:
			await _snap("02_drawing_path")
	_release(pts.back() if not pts.is_empty() else from)
	await get_tree().create_timer(0.3).timeout


func _drag_card_to_map() -> void:
	var c: Control = _hud._cards[0]
	var at := c.get_global_rect().get_center()
	var enemy := _ctl._nearest_known(_ctl._player_states[_ctl._active].pos)
	var cam := get_viewport().get_camera_3d()
	var drop := Vector2(195, 200)
	if enemy != -1:
		drop = cam.unproject_position(_ctl._board.world_at(_ctl._known_pos(_ctl._enemy_states[enemy])) + Vector3(0, 1.0, 0))
	_press(at)
	await get_tree().process_frame
	for k in 14:
		_motion(at.lerp(drop, float(k + 1) / 14.0))
		await get_tree().process_frame
	await get_tree().create_timer(0.1).timeout
	_release(drop)
	await get_tree().create_timer(0.35).timeout


func _tap_card(slot: int) -> void:
	var c: Control = _hud._cards[slot]
	var at := c.get_global_rect().get_center()
	_press(at)
	await get_tree().process_frame
	_release(at)
	await get_tree().process_frame


func _press(p: Vector2) -> void:
	_motion(p)
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = true
	e.position = p
	e.global_position = p
	e.button_mask = MOUSE_BUTTON_MASK_LEFT
	get_viewport().push_input(e, true)


func _release(p: Vector2) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = false
	e.position = p
	e.global_position = p
	get_viewport().push_input(e, true)


var _last := Vector2.ZERO


func _motion(p: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.position = p
	e.global_position = p
	e.relative = p - _last
	e.button_mask = MOUSE_BUTTON_MASK_LEFT
	_last = p
	get_viewport().push_input(e, true)


func _snap(name: String) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	var img := get_viewport().get_texture().get_image()
	var path := _out_dir + name + ".png"
	img.save_png(path)
	_shots.append(name + ".png")
	print("  snap: ", ProjectSettings.globalize_path(path))


func _check(ok: bool, what: String) -> void:
	print("  %s: %s" % ["ok" if ok else "FAIL", what])
	if not ok:
		_fail += 1
