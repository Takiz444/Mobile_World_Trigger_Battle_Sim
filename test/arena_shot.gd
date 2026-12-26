extends Node
## Portrait battle pictures for visual QA of the world colours and the
## fighters (needs a window, so do NOT pass --headless):
##   godot --path . res://test/arena_shot.tscn -- <out dir> [districts=all|shibuya,ueno] [size=780x1688] [skins] [poses]
##
## Per district: <id>.png, both squads staged around a crossing near the
## middle (the staging only moves the shown view, never the match), and
## <id>_plan.png, the planning view with a character selected.
##   skins  each character on our side wears a shop skin
##   poses  <id>_<clip>.png: the fighters running, slashing and hit

const SETTLE := 12

var _out := "user://"
var _want: PackedStringArray = []
var _skins := false
var _poses := false


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("arena_shot must run headed")
		get_tree().quit(2)
		return
	var size := Vector2i(780, 1688)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("districts="):
			_want = a.trim_prefix("districts=").split(",")
		elif a.begins_with("size="):
			var xy := a.trim_prefix("size=").split("x")
			size = Vector2i(int(xy[0]), int(xy[1]))
		elif a == "skins":
			_skins = true
		elif a == "poses":
			_poses = true
		elif not a.begins_with("--"):
			_out = a
	if _want.is_empty() or _want[0] == "all":
		_want = TokyoMap.district_ids()
	DirAccess.make_dir_recursive_absolute(_out)
	SquadStore.persist = false
	PracticeLevel.persist = false
	Wallet.persist = false
	WalletClient.offline = true
	SquadStore.reset_to_defaults()
	if _skins:
		var keys: Array = ShopCatalog.SKINS.keys()
		var squad := SquadStore.get_squad()
		for i in squad.size():
			squad[i].skin = str(keys[(i * 2 + 1) % keys.size()])
	var arena: Node = load("res://levels/arena/arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	await get_tree().process_frame
	await get_tree().process_frame
	get_window().size = size
	var ctl: ArenaController = arena.get_node("ArenaController")
	for id in _want:
		await _district(ctl, id)
	get_tree().quit()


func _district(ctl: ArenaController, id: String) -> void:
	TokyoMap.only_district = id
	seed(1)
	ctl._start_match()
	ctl._clock = 9999.0
	await get_tree().physics_frame   # the new city's solids
	await get_tree().physics_frame
	_stage(ctl)
	ctl._set_active(0, true)
	await _shoot(id + "_plan")
	ctl._units_view.set_focus_unit(null)
	ctl._units_view.set_selected(null)
	ctl._follow_action(0.0)
	await _shoot(id)
	if _poses:
		await _pose_shots(ctl, id)


func _shoot(nm: String, frames := SETTLE) -> void:
	for i in frames:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_out.path_join(nm + ".png"))
	print("saved ", nm)


## Both squads in sight around open ground near the middle of the map: the
## two first characters blade to blade, the others a few metres off.
func _stage(ctl: ArenaController) -> void:
	var geo := ctl._ms.geometry()
	var mid := ctl._ms.bounds().get_center()
	var spots := [Vector2(-0.8, 0.8), Vector2(-3.2, 0.5), Vector2(1.6, 4.0), Vector2(0.8, -0.8), Vector2(3.4, -1.0), Vector2(-1.2, -4.2)]
	var best := mid
	var best_ok := -1
	for k in 400:
		var c := mid + Vector2.from_angle(k * 2.4) * sqrt(float(k)) * 0.55
		var ok := 0
		for p in spots:
			if geo.ground_ok(c + p):
				ok += 1 if _hidden(ctl, c + p) else 3
		if ok > best_ok:
			best_ok = ok
			best = c
	var units := ctl._ms.all_units()
	for i in units.size():
		var u: UnitState = units[i]
		u.pos = best + spots[i]
		u.level = 0
		u.fog = Visibility.State.SIGHT
	for i in units.size():
		var other: UnitState = units[(i + 3) % 6]
		units[i].facing = (other.pos - units[i].pos).angle()
	ctl._units_view.refresh()


## Whether a building stands between the board camera and a character at `p`.
func _hidden(ctl: ArenaController, p: Vector2) -> bool:
	var back := ctl._camera.global_basis.z
	var chest := ctl._board.world_at(p) + Vector3(0, 1.0, 0)
	var q := PhysicsRayQueryParameters3D.create(chest, chest + back * 60.0, CityBuildings.COLLISION_LAYER)
	return not ctl._board.get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func _pose_shots(ctl: ArenaController, id: String) -> void:
	var v := ctl._units_view
	var a: UnitState = ctl._player_states[0]
	var b: UnitState = ctl._enemy_states[0]
	# Real frames are slow and uneven here: step the scene clock with them.
	v.play_windup(a, v.chest_pos(b), true, 0.2)
	await get_tree().create_timer(0.2).timeout
	v.play_attack(a, v.chest_pos(b), true)
	v.fx.slash_arc(v.chest_pos(b), v.chest_pos(b) - v.chest_pos(a), Color.WHITE, DosStyle.LINE, 0.95, -38.0)
	await get_tree().create_timer(0.09).timeout
	await _shoot(id + "_slash", 0)
	v.flash_hit(b, v.chest_pos(a) - v.chest_pos(b), true)
	await get_tree().create_timer(0.1).timeout
	await _shoot(id + "_hit", 0)
	await get_tree().create_timer(0.8).timeout
	for u in [a, b]:
		v.glide_to(u, ctl._board.world_at(u.pos + u.forward() * -2.4), u.facing + PI, 1.0)
	await get_tree().create_timer(0.5).timeout
	await _shoot(id + "_run", 0)
