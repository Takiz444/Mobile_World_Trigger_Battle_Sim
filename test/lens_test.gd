extends Node
## Headless checks for the see-through lenses in front of hidden fighters
## (LensCutouts): who gets one, when it opens and closes, and what it may cut.
##   godot --headless --path . res://test/lens_test.tscn
## How it looks: test/lens_shot.tscn (headed).

var _failures := 0


func _ready() -> void:
	_what_is_cut()
	_shader_agrees()
	_opens_and_closes()
	_at_most()
	await _on_the_board()
	print("LENS TEST %s (%d failures)" % ["PASS" if _failures == 0 else "FAIL", _failures])
	get_tree().quit(1 if _failures > 0 else 0)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures += 1
		printerr("  FAIL: ", what)


## The battle camera's axes: 45 degrees round, looking down from 35.
func _view() -> Basis:
	return Basis.from_euler(Vector3(deg_to_rad(-35.264), deg_to_rad(45.0), 0.0))


func _subject(key: Variant, feet := Vector3.ZERO, main := false) -> Dictionary:
	return { "unit": key, "feet": feet, "height": 2.0, "color": DosStyle.team(0), "main": main }


func _what_is_cut() -> void:
	var back := _view().z
	var level := Vector3(back.x, 0, back.z).normalized()
	var roof := Vector3(5, 3.0, 5)
	var cut := func(p: Vector3) -> bool: return LensCutouts.in_front(p, roof, back)
	_check(cut.call(roof + level * 1.0 + Vector3(0, 1, 0)), "a wall between the camera and the fighter is cut")
	_check(not cut.call(roof - level * 0.5 + Vector3(0, 4, 0)), "a wall behind it is not, however high")
	_check(not cut.call(roof + level * 2.0), "the roof it stands on is not cut, nor the edge in front")
	_check(not cut.call(roof + level * 2.0 - Vector3(0, 2, 0)), "nor the wall below its feet")
	_check(not cut.call(Vector3(5, 0, 5) + level * 3.0), "nor the street")


## The shader holds the same numbers, and every material that can hide a
## fighter has them; the ground has no lens.
func _shader_agrees() -> void:
	var inc := FileAccess.get_file_as_string("res://levels/board/lens_cutout.gdshaderinc")
	_check(inc.contains("const int LENS_MAX = %d;" % LensCutouts.MAX), "same number of lenses")
	_check(inc.contains("const float LENS_FRONT = %s;" % LensCutouts.FRONT), "same plane")
	_check(inc.contains("const float LENS_CLEAR = %s;" % LensCutouts.CLEAR), "same floor")
	for n in ["tokyo_building", "tokyo_vc", "tokyo_glow", "building", "building_trim"]:
		_check(FileAccess.get_file_as_string("res://levels/board/%s.gdshader" % n).contains("lens_cuts("), "%s is cut" % n)
	_check(FileAccess.get_file_as_string("res://style/sprites/sprite_occluder.gdshader").contains("lens_cuts("), "and so is the depth copy")


func _opens_and_closes() -> void:
	var l := LensCutouts.new()
	var wall := { "up": false }
	# A wall one metre in front of whoever stands anywhere.
	l.cover = func(p: Vector3, dir: Vector3) -> Vector3: return p + dir * 1.2 if wall["up"] else Vector3.INF
	var see := func(list: Array, seconds: float) -> void:
		var t := 0.0
		while t < seconds:
			l.step(list, _view(), 1.0 / 30.0)
			t += 1.0 / 30.0
	var count := func() -> int: return l.open_lenses(_view(), Vector3.ZERO, 0.1).size()
	see.call([_subject("a")], 1.0)
	_check(count.call() == 0, "in the clear, no lens")
	wall["up"] = true
	see.call([_subject("a")], 0.1)
	var opening: float = l._lenses["a"]["open"]
	see.call([_subject("a")], 0.5)
	_check(opening > 0.0 and opening < 1.0 and l._lenses["a"]["open"] == 1.0 and count.call() == 1, "hidden, it opens over a moment (%.2f)" % opening)
	var at: Dictionary = l.open_lenses(_view(), Vector3.ZERO, 0.1)[0]
	_check(is_equal_approx((at["at"] as Vector4).w, l.radius * LensCutouts.OTHERS) and at["floor"] == 0.0 and at["color"] == DosStyle.team(0), "its size, floor and colour")
	wall["up"] = false
	see.call([_subject("a")], 0.15)
	_check(l._lenses["a"]["open"] == 1.0, "a gap in the wall does not make it blink")
	see.call([_subject("a")], 1.0)
	_check(count.call() == 0, "in the clear for good, it closes")
	wall["up"] = true
	see.call([_subject("a"), _subject("b")], 0.5)
	see.call([_subject("a")], 0.01)
	_check(count.call() == 1 and not l._lenses.has("b"), "gone from sight, its lens is gone in the same frame")
	# Hidden by a third of its points or less: left alone.
	l.cover = func(p: Vector3, dir: Vector3) -> Vector3: return p + dir * 1.2 if p.y < 0.5 else Vector3.INF
	l.step([], _view(), 0.1)
	see.call([_subject("low")], 0.6)
	_check(l.hidden_share(Vector3.ZERO, 2.0, _view()) == 0.125 and count.call() == 0, "a low fence opens nothing")
	# What is in the way must be something a lens may cut.
	l.cover = func(p: Vector3, _dir: Vector3) -> Vector3: return p - _view().z
	_check(l.hidden_share(Vector3.ZERO, 2.0, _view()) == 0.0, "nothing behind it counts")
	l.free()


func _at_most() -> void:
	var l := LensCutouts.new()
	l.cover = func(p: Vector3, dir: Vector3) -> Vector3: return p + dir * 1.2
	var list: Array = []
	for i in 9:
		list.append(_subject(i, Vector3(i, 0, 0), i == 8))
	for i in 20:
		l.step(list, _view(), 0.05)
	_check(l.open_lenses(_view(), Vector3.ZERO, 0.1).size() == LensCutouts.MAX, "never more than the shader holds")
	_check(l._lenses[8]["open"] == 1.0, "the selected fighter always has one")
	l.free()


## A real battlefield: a fighter behind a building, one in the open, one on a
## roof, and rivals the fog hides.
func _on_the_board() -> void:
	var ms := MatchRunner.build_match(TriggerLibrary.sample_units(), TriggerLibrary.sample_units(), 7, { "district": "shibuya", "zone": 0 })
	var board := CityBoard.new()
	add_child(board)
	board.set_city(ms)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 24.0
	add_child(cam)
	cam.make_current()
	cam.global_basis = _view()
	var units := BoardUnits.new()
	board.add_child(units)
	units.setup(ms.all_units(), 1.0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var lenses := board._lenses
	var geo := ms.geometry()
	var mid := ms.bounds().get_center()
	var behind := Vector2.INF
	var clear := Vector2.INF
	for k in 1500:
		var p := mid + Vector2.from_angle(k * 2.4) * sqrt(float(k)) * 0.5
		if geo.ground_ok(p):
			var share := lenses.hidden_share(board.world_at(p), 2.0, _view())
			if share == 1.0 and behind == Vector2.INF:
				behind = p
			elif share == 0.0 and clear == Vector2.INF:
				clear = p
	_check(behind != Vector2.INF and clear != Vector2.INF, "there is a street behind a building and one in the open")
	var tall := {}
	for b in ms.layout.buildings:
		if tall.is_empty() or int(b["floors"]) > int(tall["floors"]):
			tall = b
	cam.global_position = board.world_at(mid) + _view().z * 60.0
	var all := ms.all_units()
	var spots: Array[Vector2] = [behind, clear, tall["c"], behind, behind, behind]
	for i in all.size():
		all[i].pos = spots[i]
		all[i].level = int(tall["floors"]) if i == 2 else 0
		all[i].fog = [Visibility.State.SIGHT, Visibility.State.SIGHT, Visibility.State.SIGHT, Visibility.State.SIGHT, Visibility.State.RADAR, Visibility.State.HIDDEN][i]
	units.refresh()
	for i in 20:
		lenses.step(units.lens_subjects(), _view(), 0.05)
	var open := func(u: UnitState) -> bool: return lenses._lenses.has(u) and lenses._lenses[u]["open"] > 0.0
	_check(open.call(all[0]), "behind a building: a lens")
	_check(not open.call(all[1]), "in the open: none")
	_check(not open.call(all[2]), "on the highest roof: none, its own building hides nothing")
	_check(open.call(all[3]), "a rival in sight behind a building: a lens")
	_check(units.lens_subject(all[4]).is_empty() and units.lens_subject(all[5]).is_empty() and lenses._lenses.size() == 4, "rivals on radar only or unseen are not even asked about")
	lenses._before_draw()
	_check(board._tokyo._mat.get_shader_parameter("lens_n") == 2 and board._tokyo._lit.get_shader_parameter("lens_n") == 2
		and board._tokyo._occluder.get_shader_parameter("lens_n") == 2, "the city and its depth copy hold the same two")
	_check(board._tokyo._mat.get_shader_parameter("lens_at") == board._tokyo._occluder.get_shader_parameter("lens_at"), "in the same places")
	_check(board._tokyo._ground.get_shader_parameter("lens_n") == null, "the ground holds none")
	for n in board._tokyo.find_children("*", "GeometryInstance3D", true, false):
		if n.is_in_group(SpriteStage.OCCLUDERS):
			_check(n.get_meta(SpriteStage.OCCLUDER_MATERIAL) == board._tokyo._occluder, "%s is cut in the sprites' picture too" % n.name)
	all[3].fog = Visibility.State.HIDDEN
	units.apply_fog()
	lenses._before_draw()
	_check(board._tokyo._mat.get_shader_parameter("lens_n") == 1, "lost from sight, its lens is gone from the very next frame")
	cam.projection = Camera3D.PROJECTION_PERSPECTIVE
	lenses._process(0.02)
	lenses._before_draw()
	_check(board._tokyo._mat.get_shader_parameter("lens_n") == 0, "none from a character's own eyes")
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	board.cutaway_radius = 0.0
	lenses._process(0.02)
	_check(lenses._lenses.is_empty(), "switched off")
	# The trees.
	var city := board._tokyo
	_check(not city._crowns.is_empty(), "trees are known")
	for cell in city._crowns:
		var c: Vector4 = city._crowns[cell][0]
		var mid_crown := Vector3(c.x, c.y, c.z)
		_check(city.crown_on(mid_crown - _view().z * 0.8, _view().z) != Vector3.INF, "a crown hides who stands behind it")
		break
	_check(city.crown_on(Vector3(mid.x, 40.0, mid.y), _view().z) == Vector3.INF, "nothing up in the sky does")
	board.free()
	cam.free()
