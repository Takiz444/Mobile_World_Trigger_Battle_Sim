extends Node
## Renders the battle scene for a few frames and saves a PNG (visual QA).
## Needs a rendering window, so do NOT pass --headless.
##
## Run:
##   godot --path . res://test/screenshot.tscn -- <out.png> [ortho_size] [pitch_deg] [turns] [center|unit]
##   godot --path . res://test/screenshot.tscn -- <out.png> hangar|welcome|hangar:<page>|intro:<sec> [WxH]
##   godot --path . res://test/screenshot.tscn -- <out.png> fp|walk
## hangar:<page> also takes queue (searching, a possible battlefield),
## matched (the real battlefield and the opponent's types) and found (the
## splash, enemy types shown). fp: the first character tapped on the board,
## seen from its eyes; walk: mid-replay, overview zoomed on a walking figure.
## `turns` plays that many empty local turns first (the enemy AI advances).
## The last argument can also be `border`: a stretch of the zone border.

const FRAMES := 45


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var out := args[0] if args.size() > 0 else "user://screenshot.png"
	get_window().size = Vector2i(1280, 720)
	if args.size() > 2 and args[2].contains("x"):
		var wh: PackedStringArray = args[2].split("x")
		get_window().size = Vector2i(int(wh[0]), int(wh[1]))
	# intro:<seconds>: the opening animation at that moment.
	if args.size() > 1 and args[1].begins_with("intro"):
		var at := float(args[1].trim_prefix("intro:")) if args[1].contains(":") else 1.2
		var intro := IntroOverlay.new()
		get_tree().root.add_child.call_deferred(intro)
		await get_tree().process_frame
		await get_tree().process_frame
		intro._t = at - 0.05
		for _i in 3:
			await get_tree().process_frame
		var img := get_viewport().get_texture().get_image()
		img.save_png(out)
		print("saved ", out)
		get_tree().quit()
		return
	if args.size() > 1 and (args[1] == "hangar" or args[1] == "welcome"):
		WelcomeUI.skip_intro = true
		# Under the window itself, as in the real game (full-rect anchors).
		get_tree().root.add_child.call_deferred(load("res://ui/%s/%s.tscn" % [args[1], args[1]]).instantiate())
		await _save_after_frames(out)
		return
	# hangar:<page> (squad, loadout, presets) or hangar:queue / hangar:found.
	if args.size() > 1 and args[1].begins_with("hangar:"):
		SquadStore.persist = false
		PracticeLevel.persist = false
		Wallet.persist = false   # nor the player's coins
		WalletClient.offline = true   # and never claim coins from a real server
		HangarUI.offline = true
		PresetStore.persist = false
		var hangar := load("res://ui/hangar/hangar.tscn").instantiate() as HangarUI
		get_tree().root.add_child.call_deferred(hangar)
		await get_tree().process_frame
		await get_tree().process_frame
		var page := args[1].trim_prefix("hangar:")
		match page:
			"queue", "matched":
				hangar._queue.open("live", hangar.units)
				hangar._queue.update_ticket({ "status": "searching", "wait_sec": 24.0, "searching": 3, "estimated_wait": 41.0 })
				if page == "matched":
					for _i in 30:
						await get_tree().process_frame
					hangar._queue.show_battlefield(TokyoMap.random_section(7), _sample_enemy())
					hangar._queue.update_ticket({ "status": "matched", "wait_sec": 31.0, "searching": 2 })
					for _i in 30:
						await get_tree().process_frame
			"found":
				var splash := MatchFoundOverlay.new()
				hangar.add_child(splash)
				splash.play({ "mode": "RANKED · LIVE", "opponent": "Opponent", "note": "40 s turns · fog of war",
					"enemy": _sample_enemy(), "map": TokyoMap.random_section(11) }, hangar.units)
				for _i in 40:
					await get_tree().process_frame
			_:
				hangar.go(page)
		await _save_after_frames(out)
		return
	# TT_DISTRICT=ikebukuro picks the district of the local match;
	# TT_TEST_STAGE=1 plays the development test stage (the original sheet).
	TokyoMap.only_district = OS.get_environment("TT_DISTRICT")
	MatchSession.test_stage = OS.get_environment("TT_TEST_STAGE") == "1"
	var main: Node = load("res://levels/board/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	var turns := int(args[3]) if args.size() > 3 else 0
	var controller := main.get_node_or_null("MatchController") as MatchController
	for _t in turns:
		if controller == null or controller._overlay.visible:
			break
		controller._build_enemy_plan()
		await controller._on_plan_submitted()
	var cam := get_viewport().get_camera_3d() as BoardCamera
	if args.size() > 1 and args[1] in ["fp", "walk"]:
		await _first_person_or_walk(controller, cam, args[1], out)
		return
	# Let the controller's focus glide finish, or it overrides the zoom.
	for _i in 40:
		await get_tree().process_frame
	if cam != null and args.size() > 1:
		cam.size = float(args[1])
		if args.size() > 2:
			cam.pitch = deg_to_rad(float(args[2]))
		if args.size() > 4 and args[4] == "unit":
			var ctl := main.get_node("MatchController") as MatchController
			var u: UnitState = ctl._player_states[0]
			cam.screen_offset_px = Vector2.ZERO
			cam.recenter(Vector3(u.pos.x + 1.0, 0, u.pos.y - 0.5))
			(main.get_node("UILayer") as CanvasLayer).visible = false
		elif args.size() > 4 and args[4] == "border":
			# A stretch of the zone border (its first corner), HUD hidden.
			var ctl := main.get_node("MatchController") as MatchController
			var zone: PackedVector2Array = ctl._ms.layout.zone if ctl._ms.layout != null else PackedVector2Array()
			cam.screen_offset_px = Vector2.ZERO
			if zone.size() > 1:
				var at := zone[0].lerp(zone[1], 0.3)
				cam.recenter(Vector3(at.x, 0, at.y))
			(main.get_node("UILayer") as CanvasLayer).visible = false
		elif args.size() > 4 and args[4] == "center":
			var board := main.get_node("CityBoard") as CityBoard
			cam.screen_offset_px = Vector2.ZERO
			cam.recenter(board.get_bounds().get_center())
			(main.get_node("UILayer") as CanvasLayer).visible = false
		else:
			cam.recenter(Vector3(cam.target.x, 0.0, cam.target.z - 12.0))
	await _save_after_frames(out)


func _save_after_frames(out: String) -> void:
	for _i in FRAMES:
		await get_tree().process_frame
	var img := get_viewport().get_texture().get_image()
	img.save_png(out)
	print("saved ", out)
	get_tree().quit()


## An all-Attacker enemy squad (three Attacker-colored rings expected).
func _sample_enemy() -> Array:
	var out: Array = []
	for i in 3:
		var u := UnitData.new()
		u.unit_name = "Enemy %d" % (i + 1)
		u.ensure_slot_arrays()
		u.set_slot(TriggerLibrary.get_card("Kogetsu" if i != 1 else "Scorpion"), false, 0)
		u.set_slot(TriggerLibrary.get_card("Shield"), true, 0)
		out.append(u)
	return out


func _first_person_or_walk(controller: MatchController, cam: BoardCamera, mode: String, out: String) -> void:
	for _i in 40:
		await get_tree().process_frame
	if mode == "fp":
		controller._enter_first_person(0)
		for _i in 50:
			await get_tree().process_frame
		await _save_after_frames(out)
		return
	# walk: a Move for every character, then the replay; shoot mid-stride.
	var plan := controller._timeline.get_plan()
	for i in controller._player_states.size():
		var u: UnitState = controller._player_states[i]
		var a := PlanAction.new(TriggerLibrary.get_card("Move"))
		a.set_point(u.pos + Vector2.from_angle(u.facing) * 4.0, 0)
		plan.lane(i, TurnPlan.MOVE_LANE).append(a)
	var u0: UnitState = controller._player_states[0]
	var view := controller._units_view
	(controller._ui_layer as CanvasLayer).visible = false
	cam.screen_offset_px = Vector2.ZERO
	controller._build_enemy_plan()
	controller._on_plan_submitted()
	# Three frames a few steps apart (out_1.png ..), camera pinned on unit 1.
	for shot in 3:
		for _i in 9:
			var at: Dictionary = view.eye_of(u0)
			if not at.is_empty():
				cam.size = 4.0
				cam.target = Vector3((at["pos"] as Vector3).x, 0.0, (at["pos"] as Vector3).z)
				cam._update_transform()
			await get_tree().process_frame
		var img := get_viewport().get_texture().get_image()
		var path := out.get_basename() + "_%d.png" % (shot + 1)
		img.save_png(path)
		print("saved ", path)
	get_tree().quit()
