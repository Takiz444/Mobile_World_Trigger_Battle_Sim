extends Node
## Renders the battle scene for a few frames and saves a PNG (visual QA).
## Needs a rendering window, so do NOT pass --headless.
##
## Run:
##   godot --path . res://test/screenshot.tscn -- <out.png> [ortho_size] [pitch_deg] [turns] [center|unit]
##   godot --path . res://test/screenshot.tscn -- <out.png> hangar|welcome|hangar:<page>|intro:<sec> [WxH]
## `turns` plays that many empty local turns first (the enemy AI advances).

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
		PresetStore.persist = false
		var hangar := load("res://ui/hangar/hangar.tscn").instantiate() as HangarUI
		get_tree().root.add_child.call_deferred(hangar)
		await get_tree().process_frame
		await get_tree().process_frame
		var page := args[1].trim_prefix("hangar:")
		match page:
			"queue":
				hangar._queue.open("live", hangar.units)
				hangar._queue.update_ticket({ "status": "searching", "wait_sec": 24.0, "searching": 3, "estimated_wait": 41.0 })
			"found":
				var splash := MatchFoundOverlay.new()
				hangar.add_child(splash)
				splash.play({ "mode": "RANKED · LIVE", "opponent": "Opponent", "note": "40 s turns · fog of war" }, hangar.units)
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
