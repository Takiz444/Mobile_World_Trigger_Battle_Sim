extends Node
## Headless test for the base (pre-battle) screens: switches every page and
## tab, spends talents, equips / refuses / removes triggers on the Loadout
## page, and saves, applies, and deletes squad presets. Never touches the
## player's saves (SquadStore / PresetStore persist = false).
##
## Run:
##   godot --headless --path . res://test/ui_test.tscn


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var root := get_tree().root
	var process_frame := get_tree().process_frame
	SquadStore.persist = false
	PresetStore.persist = false
	SquadStore.squad = []
	var h := (load("res://ui/hangar/hangar.tscn") as PackedScene).instantiate() as HangarUI
	root.add_child(h)
	await process_frame
	await process_frame
	var ok := true
	# Home tabs.
	var home: HomePage = h._pages["home"]
	for i in [1, 2, 0]:
		home._tabs.select(i, true)
		await process_frame
	home._pick_ranked(false)
	home._pick_ranked(true)
	# Squad: talents.
	h.go("squad", {"unit": 1})
	await process_frame
	var sq: SquadPage = h._pages["squad"]
	var u: UnitData = h.units[1]
	var before := Talents.get_points(u, "atk")
	sq._on_talent("atk", -1)
	if Talents.get_points(u, "atk") != before - 1:
		ok = false
		print("talent minus failed")
	sq._on_talent("hp", 1)
	sq._save_preset()
	# Loadout: pick slot S3 of unit 0, equip Spider, then remove.
	h.go("loadout", {"unit": 0, "slot": [true, 2]})
	await process_frame
	var lo: LoadoutPage = h._pages["loadout"]
	lo._picked = TriggerLibrary.get_card("Spider")
	lo._refresh_detail()
	lo._on_equip()
	if h.units[0].get_slot(true, 2) != TriggerLibrary.get_card("Spider"):
		ok = false
		print("equip failed")
	# Kogetsu in a sub slot must be refused.
	lo._slot_is_sub = true
	lo._slot_index = 3
	lo._picked = TriggerLibrary.get_card("Kogetsu")
	lo._refresh_detail()
	if not lo._equip.disabled:
		ok = false
		print("main-only not refused")
	lo._on_equip()
	if h.units[0].get_slot(true, 3) != null:
		ok = false
		print("kogetsu went into sub")
	lo._slot_index = 2
	lo._on_remove()
	for f in range(5):
		lo._filter_tabs.select(f, true)
	lo._unit_tabs.select(2, true)
	await process_frame
	# Presets: save, apply standard, delete.
	h.go("presets")
	await process_frame
	var pr: PresetsPage = h._pages["presets"]
	pr._name_input.text = "Test squad"
	pr._save()
	var n := PresetStore.saved_count()
	h.replace_squad(PresetStore.units_of(PresetStore.list()[0]))
	if h.active_preset_name() != "Standard":
		ok = false
		print("standard not detected: ", h.active_preset_name())
	PresetStore.delete(n)
	pr.refresh()
	# Character colors: most-held category wins, ties mix, utility alone is blue.
	var c := TriggerLibrary.sample_cards()
	var t := UnitData.new()
	t.main_trigger_slots = [c["Asteroid"], c["Hound"], c["Kogetsu"], c["Egret"]] as Array[TriggerCard]
	t.sub_trigger_slots = [c["Shield"]] as Array[TriggerCard]
	if UiTheme.unit_categories(t) != ["shooter"] or UiTheme.unit_color(t) != UiTheme.CAT_SHOOTER:
		ok = false
		print("2 shooter + 1 attacker + 1 sniper should be shooter: ", UiTheme.unit_categories(t))
	t.main_trigger_slots = [c["Kogetsu"], c["Scorpion"], c["Egret"], c["Ibis"]] as Array[TriggerCard]
	if UiTheme.unit_categories(t) != ["attacker", "sniper"] 			or not UiTheme.unit_color(t).is_equal_approx(UiTheme.CAT_ATTACKER.lerp(UiTheme.CAT_SNIPER, 0.5)):
		ok = false
		print("a 2-2 tie should mix attacker and sniper: ", UiTheme.unit_categories(t))
	t.main_trigger_slots = [c["Shield"], c["Bagworm"]] as Array[TriggerCard]
	if UiTheme.unit_categories(t) != ["utility"]:
		ok = false
		print("utility only should be utility")
	# Names: defaults, rename rules, legacy roster names migrate.
	if h.units[0].unit_name != "Unit 1":
		ok = false
		print("default name should be Unit 1, got ", h.units[0].unit_name)
	if SquadStore.check_unit_name(h.units, 0, "Unit 2") == "":
		ok = false
		print("duplicate names must be refused")
	if SquadStore.check_unit_name(h.units, 0, "[b]x[/b]") == "":
		ok = false
		print("markup names must be refused")
	if SquadStore.check_unit_name(h.units, 0, "Kage") != "":
		ok = false
		print("a plain new name should be fine")
	var legacy := TriggerLibrary.sample_units()
	legacy[1].unit_name = "Sniper"
	legacy[2].unit_name = "Mira"
	SquadStore.migrate_names(legacy)
	if legacy[1].unit_name != "Unit 2" or legacy[2].unit_name != "Mira":
		ok = false
		print("legacy roster names should migrate, custom names stay")
	h.go("squad", {"unit": 0})
	await process_frame
	sq._banner_name.text = "Kage"
	sq._commit_name()
	if h.units[0].unit_name != "Kage":
		ok = false
		print("rename did not apply")
	sq._banner_name.text = "Unit 2"
	sq._commit_name()
	if h.units[0].unit_name != "Kage":
		ok = false
		print("duplicate rename should be reverted")
	# The character on the Squad page wears the loadout; hovering a slot
	# switches that hand to it.
	h.replace_squad(TriggerLibrary.sample_units())
	h.go("squad", {"unit": 0})
	await process_frame
	var held: Array = sq._agent.held()
	if (held[0] as TriggerCard).card_name != "Kogetsu" or (held[1] as TriggerCard).card_name != "Shield":
		ok = false
		print("unit 1 should hold Kogetsu (right) and Shield (left)")
	sq._set_focus(Vector2i(0, 1))
	if (sq._agent.held()[0] as TriggerCard).card_name != "Scorpion" or sq._hand_names[0].text != "Scorpion":
		ok = false
		print("hovering M2 should put Scorpion in the right hand")
	sq._set_focus(Vector2i(-1, -1))
	h.units[0].set_slot(TriggerLibrary.get_card("Egret"), false, 0)
	h.squad_changed()
	if (sq._agent.held()[0] as TriggerCard).card_name != "Egret":
		ok = false
		print("equipping Egret should change the right hand")
	# Loadout try-on: the picked trigger shows in the slot's hand, the squad
	# does not change, and a main-only trigger is not tried in a sub slot.
	h.go("loadout", {"unit": 1, "slot": [true, 2]})
	await process_frame
	lo._picked = TriggerLibrary.get_card("Viper")
	lo._refresh_detail()
	if lo._agent.held()[1] != TriggerLibrary.get_card("Viper") or h.units[1].get_slot(true, 2) != null:
		ok = false
		print("try-on should show Viper in the left hand without equipping it")
	lo._picked = TriggerLibrary.get_card("Kogetsu")
	lo._refresh_detail()
	if lo._agent.held()[1] == TriggerLibrary.get_card("Kogetsu"):
		ok = false
		print("a main-only trigger must not be tried on in a sub slot")
	# Headshots: every badge of a character shows its face, the same face on
	# every screen (cached by look), and it changes with the loadout.
	var face := PixelAgent.headshot(h.units[0], 0)
	if face == null or face.get_width() != PixelAgent.HEADSHOT or PixelAgent.headshot(h.units[0], 0) != face:
		ok = false
		print("headshot should be a cached %d px texture" % PixelAgent.HEADSHOT)
	var badge := UiKit.unit_badge(h.units[0], 44, 0)
	if badge.face != face:
		ok = false
		print("a unit badge should show the character's headshot")
	badge.free()
	# Queue: the battlefield preview and the opponent's types (colors only).
	h._queue.open("live", h.units)
	await process_frame
	var enemy: Array = []
	for i in 3:
		var e := UnitData.new()
		e.ensure_slot_arrays()
		e.set_slot(TriggerLibrary.get_card("Kogetsu"), false, 0)
		enemy.append(e)
	h._queue.show_battlefield(TokyoMap.random_section(3), enemy)
	await process_frame
	if not h._queue._battlefield_known or h._queue._enemy_box.get_child_count() != 3:
		ok = false
		print("matched queue should show the battlefield and three enemy types")
	else:
		var b := (h._queue._enemy_box.get_child(0) as Node).get_child(0) as UiKit.UnitBadge
		if not b.color.is_equal_approx(UiTheme.CAT_ATTACKER) or b.face != null:
			ok = false
			print("an Attacker enemy should show an Attacker-colored ring and no face")
	h._queue.close()
	h.go("home")
	await process_frame
	h.status("hello", false)
	for _i in 10:
		await process_frame
	h.queue_free()
	await process_frame
	ok = await _timeline_checks() and ok
	print("UI TEST ", "PASS" if ok else "FAIL")
	get_tree().quit(0 if ok else 1)


## The battle HUD's squad strip: arrows / Q-E / swipes cycle characters,
## skipping bailed ones; the strip sits along the bottom edge.
func _timeline_checks() -> bool:
	var ok := true
	var tl := TimelineUI.new()
	get_tree().root.add_child(tl)
	await get_tree().process_frame
	tl.setup(TriggerLibrary.sample_units())
	await get_tree().process_frame
	await get_tree().process_frame
	tl.cycle_unit(1)
	if tl.get_current_unit() != 1:
		ok = false
		print("cycle_unit(1) should select the next character")
	tl.set_unit_status(2, 0, 135, true)
	tl.cycle_unit(1)
	if tl.get_current_unit() != 0:
		ok = false
		print("cycling should skip a bailed character and wrap (got %d)" % tl.get_current_unit())
	var strip := tl.get_unit_strip_rect()
	var vs := tl.get_viewport().get_visible_rect().size
	if strip.size.y <= 0.0 or strip.end.y < vs.y - TimelineUI.UNIT_STRIP_HEIGHT:
		ok = false
		print("the squad strip should run along the bottom edge (%s in %s)" % [strip, vs])
	# A swipe left along the strip: the next character.
	var y := strip.get_center().y
	for e in [_press(Vector2(strip.get_center().x + 60.0, y), true), _press(Vector2(strip.get_center().x - 40.0, y), false)]:
		tl._input(e)
	if tl.get_current_unit() != 1:
		ok = false
		print("a left swipe on the strip should select the next character (got %d)" % tl.get_current_unit())
	# A swipe that starts above the strip is not a character switch.
	for e in [_press(Vector2(strip.get_center().x + 60.0, strip.position.y - 120.0), true),
			_press(Vector2(strip.get_center().x - 40.0, strip.position.y - 120.0), false)]:
		tl._input(e)
	if tl.get_current_unit() != 1:
		ok = false
		print("a drag off the strip must not switch characters")
	tl.queue_free()
	await get_tree().process_frame
	return ok


func _press(at: Vector2, down: bool) -> InputEventMouseButton:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	e.position = at
	return e
