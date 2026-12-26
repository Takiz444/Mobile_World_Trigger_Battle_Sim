extends Node
## Pictures of the lens cutouts (LensCutouts) for visual QA (needs a window,
## so do NOT pass --headless):
##   godot --path . res://test/lens_shot.tscn -- <out dir> [board] [district=shibuya] [size=390x844] [--style=classic]
##
## A fighter of each side is put behind a building, one stands on a roof and
## one in the open; saves <name>_off.png (lenses off), _opening.png and _on.png.
##   board  the landscape board instead of the portrait arena

var _out := "user://"
var _nm := "arena"


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("lens_shot must run headed")
		get_tree().quit(2)
		return
	var size := Vector2i(390, 844)
	var district := "shibuya"
	var landscape := false
	for a in OS.get_cmdline_user_args():
		if a == "board":
			landscape = true
			size = Vector2i(1280, 720)
			_nm = "board"
		elif a.begins_with("district="):
			district = a.trim_prefix("district=")
		elif a.begins_with("size="):
			var xy := a.trim_prefix("size=").split("x")
			size = Vector2i(int(xy[0]), int(xy[1]))
		elif not a.begins_with("--"):
			_out = a
	_nm += "_%s_%s" % [district, "pixel" if GameStyle.pixel() else "classic"]
	DirAccess.make_dir_recursive_absolute(_out)
	SquadStore.persist = false
	PracticeLevel.persist = false
	Wallet.persist = false
	WalletClient.offline = true
	SquadStore.reset_to_defaults()
	TokyoMap.only_district = district
	MatchSession.local_seed = 5
	var scene: Node = load("res://levels/board/main.tscn" if landscape else "res://levels/arena/arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(scene)
	for i in 3:
		await get_tree().process_frame
	get_window().size = size
	for i in 40:
		await get_tree().process_frame
	var ctl: Node = scene.get_node("MatchController" if landscape else "ArenaController")
	if not landscape:
		ctl.set("_clock", 9999.0)
	var board: CityBoard = scene._board
	var cam: BoardCamera = scene._camera
	var view: BoardUnits = ctl.get("_units_view")
	var ms: MatchState = ctl.get("_ms")
	var units := ms.all_units()
	var geo := ms.geometry()
	var behind: Array[Vector2] = []
	var open: Array[Vector2] = []
	var mid := ms.bounds().get_center()
	for k in 900:
		var p := mid + Vector2.from_angle(k * 2.4) * sqrt(float(k)) * 0.4
		if not geo.ground_ok(p) or (behind + open).any(func(q: Vector2) -> bool: return q.distance_to(p) < 4.0):
			continue
		var share: float = board._lenses.hidden_share(board.world_at(p), 2.6, cam.global_basis)
		if share >= 0.8 and behind.size() < 3:
			behind.append(p)
		elif share == 0.0 and open.size() < 2:
			open.append(p)
	var roof := {}
	for b in ms.layout.buildings:
		var c: Vector2 = b["c"]
		if int(b["floors"]) in [1, 2, 3] and (b["h"] as Vector2).length() > 1.6 and (roof.is_empty() or c.distance_to(mid) < (roof["c"] as Vector2).distance_to(mid)):
			roof = b
	print("behind ", behind, " open ", open)
	var order := [0, 3, 1, 4, 2, 5]
	var spots: Array = behind + open
	for i in units.size():
		var u: UnitState = units[order[i]]
		u.fog = Visibility.State.SIGHT
		u.level = 0
		if i == 5 and not roof.is_empty():
			u.pos = roof["c"]
			u.level = int(roof["floors"])
		elif i < spots.size():
			u.pos = spots[i]
	view.refresh()
	view.set_selected(units[0])
	var r := board.cutaway_radius
	ctl.set_process(false)
	var at := Vector2.ZERO
	for p in behind:
		at += p / behind.size()
	cam.focus_on(board.world_at(at), 22.0 if landscape else 30.0, 0.0)
	board.cutaway_radius = 0.0
	await _shoot("off", 12)
	board.cutaway_radius = r
	Engine.time_scale = 1.0
	await _shoot("opening", 2)
	await _shoot("on", 40)
	print("lenses ", board._lenses._lenses.size(), " open ", board._lenses.open_lenses(cam.global_basis, cam.global_position, 0.1).size())
	get_tree().quit()


func _shoot(tag: String, frames: int) -> void:
	for i in frames:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_out.path_join("%s_%s.png" % [_nm, tag]))
	print("saved %s_%s" % [_nm, tag])
