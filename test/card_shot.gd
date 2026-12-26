extends Node
## Pictures of the triggers for visual QA (needs a window, so do NOT pass
## --headless; the window size is the picture size):
##   godot --path . --resolution 1280x1000 res://test/card_shot.tscn -- out=/dir [cards=A,B] [was=/dir/old.json] [name=sheet]
##   godot --path . --resolution 390x844 res://test/card_shot.tscn -- out=/dir mode=hand
##   godot --path . --resolution 1280x720 res://test/card_shot.tscn -- out=/dir mode=shop
##
## mode=sheet  each card with its numbers and rules text (`was`: {name: line}
##             of what its numbers used to be)
## mode=hand   the arena's planning view, one picture per four of the cards,
##             with a trap, a beacon and a wire on the street
## mode=shop   the Shop page, with each of the cards picked

const NEW := ["Gimlet", "Salamander", "Mantis", "Kogetsu Spear", "Raygust Throw", "Mole Claw", "Raygust Guard",
	"Radar Boost", "Dummy Beacon", "Switchbox: Blade", "Idaten"]

var _opt := { "out": "user://card_shot", "mode": "sheet", "cards": "", "was": "", "name": "sheet" }


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("card_shot must run headed")
		get_tree().quit(2)
		return
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		if kv.size() == 2:
			_opt[kv[0]] = kv[1]
	DirAccess.make_dir_recursive_absolute(_opt["out"])
	SquadStore.persist = false
	Wallet.persist = false
	WalletClient.offline = true
	SquadStore.reset_to_defaults()
	await get_tree().process_frame
	match str(_opt["mode"]):
		"hand":
			await _hand()
		"shop":
			await _shop()
		_:
			await _sheet()
	get_tree().quit()


func _names() -> Array:
	return NEW if str(_opt["cards"]) == "" else Array(str(_opt["cards"]).split(","))


func _save(nm: String, frames := 10) -> void:
	for i in frames:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(str(_opt["out"]).path_join(nm + ".png"))
	print("saved ", nm)


func _sheet() -> void:
	var was := {}
	if str(_opt["was"]) != "":
		was = JSON.parse_string(FileAccess.get_file_as_string(_opt["was"]))
	var sheet := Sheet.new()
	sheet.names = _names()
	sheet.was = was
	sheet.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(sheet)
	await _save(_opt["name"])


class Sheet extends Control:
	const COLS := 2
	const ROW := 158.0
	var names: Array = []
	var was := {}

	func _ready() -> void:
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		var w := size.x / COLS
		for k in names.size():
			var pc := PixelCard.new()
			pc.card = TriggerLibrary.get_card(names[k])
			pc.position = Vector2((k % COLS) * w + 18, (k / COLS) * ROW + 24)
			pc.size = Vector2(84, 112)
			add_child(pc)

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), DosStyle.PANEL)
		var w := size.x / COLS
		for k in names.size():
			var c := TriggerLibrary.get_card(names[k])
			var at := Vector2((k % COLS) * w + 122, (k / COLS) * ROW + 38)
			DosStyle.draw_text(self, at, c.card_name.to_upper(), 3, DosStyle.ACTIVE)
			var y := at.y + 18
			var facts := "%s  %s  EQUIP %d" % [c.role, "%.1f S" % c.action_time if c.action_time > 0.0 else "OWN TIME", c.trion_equip_cost]
			if c.power > 0:
				facts += "  HIT %d" % TurnEngine.hit_damage(TriggerLibrary.STANDARD_RATING + c.power, 0.0)
			if c.trion_use_cost > 0:
				facts += "  USES %d" % c.trion_use_cost
			if c.card_type == TriggerCard.CardType.RANGED:
				facts += "  %.0f M" % c.attack_range
			DosStyle.draw_text(self, Vector2(at.x, y), facts, 1, DosStyle.TEXT)
			y += 14
			if was.has(c.card_name):
				DosStyle.draw_text(self, Vector2(at.x, y), "WAS " + str(was[c.card_name]), 1, DosStyle.TRION)
				y += 14
			y += 8
			var per_line := int((w - 140) / DosStyle.ADVANCE / 2)
			for line in _wrap(c.trait_text().replace(" · ", ". "), per_line):
				DosStyle.draw_text(self, Vector2(at.x, y), line, 2, DosStyle.DIM)
				y += 19

	func _wrap(text: String, width: int) -> Array:
		var out: Array = []
		var line := ""
		for word in text.split(" "):
			if line.length() + word.length() + 1 > width:
				out.append(line)
				line = ""
			line += ("" if line == "" else " ") + word
		out.append(line)
		return out


func _hand() -> void:
	var names := _names()
	var arena: Node = load("res://levels/arena/arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 3:
		await get_tree().process_frame
	var ctl: ArenaController = arena.get_node("ArenaController")
	ctl._clock = 9999.0
	for page in ceili(names.size() / 4.0):
		var deck: Dictionary = ctl._decks[0]
		for k in 4:
			var i := page * 4 + k
			deck["hand"][k] = TriggerLibrary.get_card(names[i] if i < names.size() else "Shield")
		var me: UnitState = ctl._player_states[0]
		var geo := ctl._ms.geometry()
		var spots: Array[Vector2] = []
		for k in 24:
			var p := me.pos + Vector2.from_angle(TAU * k / 24.0) * 3.6
			if geo.ground_ok(p) and spots.all(func(q: Vector2) -> bool: return q.distance_to(p) > 3.2):
				spots.append(p)
		ctl._ms.traps = [{ "pos": spots[0], "team": 0, "unit": 0, "seen": true }]
		if spots.size() > 1:
			ctl._ms.beacons = [{ "pos": spots[1], "team": 0, "unit": 0 }]
		if spots.size() > 2:
			ctl._ms.wires = [{ "pos": spots[2], "team": 0 }]
		ctl._board.set_placed(ctl._ms)
		ctl._set_active(0, true)
		ctl._refresh()
		await _save("hand_%d" % page, 14)


func _shop() -> void:
	var hangar := load("res://ui/hangar/hangar.tscn").instantiate() as HangarUI
	get_tree().root.add_child.call_deferred(hangar)
	for i in 6:
		await get_tree().process_frame
	hangar.go("shop")
	for i in 20:
		await get_tree().process_frame
	var page: ShopPage = null
	for n in hangar.find_children("*", "Control", true, false):
		if n is ShopPage:
			page = n
	for n in _names():
		page._picked = ShopCatalog.items("trigger").filter(func(it: Dictionary) -> bool: return it["key"] == n)[0]
		page.refresh()
		await _save("shop_" + TriggerLibrary.get_card(n).id, 25)
