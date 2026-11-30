extends Node
## HEADED gallery of every card's combat animation in the real portrait arena:
## puts one of your agents and one rival a few metres apart on the street,
## feeds CombatPresenter the events each card produces (the same path a
## replay uses) and grabs three frames per card: wind-up, release, impact.
## Writes one strip per card and a contact sheet to OUT_DIR. Refuses
## --headless.
##
##   godot --path . res://test/fx_gallery_headed.tscn

const OUT_DIR := "res://docs/tutorial/2026-11-30-pixel-style/"
const ATTACKS := ["Kogetsu", "Scorpion", "Raygust", "Asteroid", "Viper", "Hound", "Lead Bullet", "Egret", "Ibis"]
const ACTIONS := ["Bagworm", "Spider", "Look"]
const FRAME := Vector2i(300, 300)   # window pixels cropped around the action

var _arena: Node
var _ctl: ArenaController
var _strips: Array[Image] = []
var _fail := 0


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("fx_gallery_headed must run headed")
		get_tree().quit(2)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	_arena = load("res://levels/arena/arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(_arena)
	await _wait(2.5)
	_ctl = _arena.get_node("ArenaController")
	_ctl._clock = 99999.0   # stay in planning; nothing resolves on its own
	var me: UnitState = _ctl._player_states[0]
	var rival: UnitState = _ctl._ms.teams[1][0]
	for card_name in ATTACKS + ACTIONS:
		await _play(card_name, me, rival)
	_sheet()
	print("FX GALLERY %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	get_tree().quit(0 if _fail == 0 else 1)


func _play(card_name: String, me: UnitState, rival: UnitState) -> void:
	var card := TriggerLibrary.get_card(card_name)
	var gap := 1.5
	if card.card_type == TriggerCard.CardType.RANGED:
		gap = 7.0 if card.attack_range > 12.0 else 4.5
	_place(me, rival, gap)
	var pres: CombatPresenter = _ctl._presenter
	var events: Array = []
	var impact := 0.36
	if ACTIONS.has(card_name):
		var msg: String = { "Bagworm": "%s activates Bagworm (stealth)", "Spider": "%s strings a Spider wire", "Look": "%s turns to keep watch" }[card_name] % me.display_name()
		events = [
			{ "phase": CombatEvent.Phase.STATE, "message": "%s spends 2 Trion on %s" % [me.display_name(), card_name], "actor": me, "target": me, "damage": 2 },
			{ "phase": CombatEvent.Phase.STATE, "message": msg, "actor": me, "target": null, "damage": 0 },
		]
		impact = 0.3
	else:
		var dmg := card.power + 5
		var fx := str(DosStyle.art(card)["fx"])
		events = [
			{ "phase": CombatEvent.Phase.STATE, "message": "%s spends %d Trion on %s" % [me.display_name(), card.trion_use_cost, card_name], "actor": me, "target": me, "damage": card.trion_use_cost },
			{ "phase": CombatEvent.Phase.ATTACK, "message": "%s hits %s with %s for %d (mitigated 0.0)" % [me.display_name(), rival.display_name(), card_name, dmg], "actor": me, "target": rival, "damage": dmg },
		]
		if card.effect == "weight":
			events[1]["message"] = "%s tags %s with Lead Bullet" % [me.display_name(), rival.display_name()]
			events.append({ "phase": CombatEvent.Phase.RESOLUTION, "message": "%s is weighed down" % rival.display_name(), "actor": rival, "target": rival, "damage": 0 })
		else:
			events.append({ "phase": CombatEvent.Phase.RESOLUTION, "message": "%s takes %d damage" % [rival.display_name(), dmg], "actor": rival, "target": rival, "damage": dmg })
		impact = { "cubes": 0.62, "cubes_curve": 0.7, "cubes_homing": 0.95, "cube_heavy": 0.85, "beam": 0.3, "beam_heavy": 0.3 }.get(fx, 0.34)
	pres.present(events)
	var frames: Array[Image] = []
	var marks := [0.1, 0.24 if not ACTIONS.has(card_name) else 0.16, impact]
	var t := 0.0
	for m in marks:
		await _wait(float(m) - t)
		t = float(m)
		frames.append(_grab(me, rival))
	_strips.append(_strip(card_name, frames))
	await _wait(0.9)
	Engine.time_scale = 1.0


## Puts `rival` `gap` metres from `me` on open street, both in plain sight,
## and points the camera between them.
func _place(me: UnitState, rival: UnitState, gap: float) -> void:
	var geo := _ctl._ms.geometry()
	var best := Vector2.INF
	for k in 16:
		var p := me.pos + Vector2.from_angle(TAU * k / 16.0) * gap
		if geo.ground_ok(p) and Visibility.has_los(_ctl._ms, me.pos, 0, p, 0):
			best = p
			break
	if best == Vector2.INF:
		_fail += 1
		print("FAIL: no open spot %.1f m from the agent" % gap)
		best = me.pos + Vector2(gap, 0)
	rival.pos = best
	rival.level = 0
	rival.fog = Visibility.State.SIGHT
	rival.is_bailed = false
	rival.trion_hp = rival.unit_data.base_trion_hp
	me.facing = (best - me.pos).angle()
	var uv: BoardUnits = _ctl._units_view
	uv.snap(rival)
	uv.snap(me)
	uv.apply_fog()
	var mid := (me.pos + best) * 0.5
	_ctl._camera.focus_on(_ctl._board.world_at(mid, 0), ArenaController.CAMERA_SIZE * 0.6, 0.0)


func _grab(me: UnitState, rival: UnitState) -> Image:
	var img := get_viewport().get_texture().get_image()
	img.convert(Image.FORMAT_RGBA8)
	var mid := (_ctl._board.world_at(me.pos, 0) + _ctl._board.world_at(rival.pos, 0)) * 0.5 + Vector3(0, 1.8, 0)
	var p := _ctl._camera.unproject_position(mid)
	var k := Vector2(img.get_size()) / get_viewport().get_visible_rect().size
	var c := Vector2i((p * k).round())
	var r := Rect2i(c - FRAME / 2, FRAME).intersection(Rect2i(Vector2i.ZERO, img.get_size()))
	var out := Image.create(FRAME.x, FRAME.y, false, Image.FORMAT_RGBA8)
	out.fill(DosStyle.INK)
	out.blit_rect(img.get_region(r) if r.size.x > 0 else img, Rect2i(Vector2i.ZERO, r.size), Vector2i.ZERO)
	return out


func _strip(card_name: String, frames: Array[Image]) -> Image:
	var label_h := 22
	var img := Image.create(FRAME.x * 3 + 8, FRAME.y + label_h, false, Image.FORMAT_RGBA8)
	img.fill(DosStyle.PANEL)
	for i in frames.size():
		img.blit_rect(frames[i], Rect2i(Vector2i.ZERO, FRAME), Vector2i(i * (FRAME.x + 4), label_h))
	var title := DosStyle.text_image("%s  WIND-UP / RELEASE / IMPACT" % card_name, DosStyle.ACTIVE)
	title.resize(title.get_width() * 2, title.get_height() * 2, Image.INTERPOLATE_NEAREST)
	img.blend_rect(title, Rect2i(Vector2i.ZERO, title.get_size()), Vector2i(4, 2))
	var path := ProjectSettings.globalize_path(OUT_DIR + "fx_%s.png" % card_name.to_lower().replace(" ", "_"))
	if img.save_png(path) != OK:
		_fail += 1
	print("strip: ", path)
	return img


func _sheet() -> void:
	if _strips.is_empty():
		return
	var w := _strips[0].get_width()
	var h := _strips[0].get_height()
	var sheet := Image.create(w, h * _strips.size(), false, Image.FORMAT_RGBA8)
	for i in _strips.size():
		sheet.blit_rect(_strips[i], Rect2i(Vector2i.ZERO, _strips[i].get_size()), Vector2i(0, i * h))
	var path := ProjectSettings.globalize_path(OUT_DIR + "fx_contact_sheet.png")
	if sheet.save_png(path) != OK:
		_fail += 1
	print("sheet: ", path)


func _wait(seconds: float) -> void:
	if seconds > 0.0:
		await get_tree().create_timer(seconds, true, false, true).timeout
