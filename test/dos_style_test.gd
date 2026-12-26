extends Node
## Headless checks for the DosStyle style guide, plus a rendered style sheet
## (palette, every card sprite at 4x, the pixel font) for visual review:
##   godot --headless --path . res://test/dos_style_test.tscn
## Writes docs/tutorial/2026-11-30-pixel-style/style_sheet.png.

const OUT_DIR := "res://docs/tutorial/2026-11-30-pixel-style"

var _failures := 0


func _ready() -> void:
	_check(DosStyle.PALETTE.size() == 16, "palette has 16 colors")
	for card_name in DosStyle.ART:
		var a: Dictionary = DosStyle.ART[card_name]
		var rows: Array = a["sprite"]
		var ok := rows.size() == 16
		for r in rows:
			ok = ok and (r as String).length() == 16
		_check(ok, "%s sprite is 16x16" % card_name)
		for key in ["frame", "core", "edge", "fx", "word"]:
			_check(a.has(key), "%s has %s" % [card_name, key])
	for card in TriggerLibrary.all_cards():
		_check(DosStyle.ART.has(card.card_name), "every trigger has art: %s" % card.card_name)
	var f := DosStyle.font()
	_check(f != null and f.get_string_size("ABC", HORIZONTAL_ALIGNMENT_LEFT, -1, DosStyle.px(1)).x > 0.0, "pixel font measures text")
	_check(DosStyle.text_image("-12", DosStyle.DAMAGE).get_width() == 3 * DosStyle.ADVANCE + 1, "text image width")
	_game_style()
	_palette_pass()
	_tags()
	_agents()
	_sheet()
	print("DOS STYLE TEST %s (%d failures)" % ["PASS" if _failures == 0 else "FAIL", _failures])
	get_tree().quit(1 if _failures > 0 else 0)


## GameStyle: the look is one switch that any Control tree takes.
func _game_style() -> void:
	_check(GameStyle.pixel(), "pixel look is the default")
	_check(GameStyle.font_size(12) == 16 and GameStyle.font_size(22) == 24 and GameStyle.font_size(8, 1) == 8,
		"font sizes snap to whole pixel scales (min 2x unless asked)")
	var rounded := StyleBoxFlat.new()
	rounded.set_corner_radius_all(6)
	rounded.shadow_size = 4
	var sq := GameStyle.square_box(rounded)
	_check(sq.corner_radius_top_left == 0 and not sq.anti_aliasing and sq.shadow_size == 0 and rounded.corner_radius_top_left == 6,
		"square_box squares a copy, not the original")
	var root := Control.new()
	var label := Label.new()
	label.add_theme_font_size_override("font_size", 13)
	label.add_theme_stylebox_override("normal", rounded)
	root.add_child(label)
	var fine := Label.new()
	fine.add_theme_font_size_override("font_size", 11)
	fine.set_meta(&"pixel_min_scale", 1)
	root.add_child(fine)
	GameStyle.apply_ui(root)
	_check(root.theme != null and root.theme.default_font == DosStyle.font(), "apply_ui gives the top Control the pixel theme")
	_check(label.get_theme_font_size("font_size") == 16, "apply_ui snaps an override to 2x")
	_check(fine.get_theme_font_size("font_size") == 8, "pixel_min_scale 1 keeps fine print at 1x")
	_check((label.get_theme_stylebox("normal") as StyleBoxFlat).corner_radius_top_left == 0, "apply_ui squares stylebox overrides")
	root.free()
	_check(PixelCard.art_scale(Vector2(74, 100)) == 3 and PixelCard.art_scale(Vector2(68, 88)) == 2 \
		and PixelCard.art_scale(Vector2(46, 62), true) == 1, "card art scale fits the card size")
	_check(PixelCard.label_of(TriggerLibrary.get_card("Grasshopper")) == "Jump", "Grasshopper card reads Jump")
	for ch in ["—", "−", "&", "©"]:
		_check(DosStyle.GLYPHS.has(ch), "pixel font has %s" % ch)


## The battle's palette: the shader's table is DosStyle's, colour by colour.
func _palette_pass() -> void:
	var want := DosStyle.pass_palette(true)
	_check(want.size() == 32 and want.slice(0, 16) == DosStyle.PALETTE and DosStyle.pass_palette(false) == DosStyle.PALETTE,
		"16 DOS colours, then the world's 16")
	_check(DosStyle.WORLD_TONES.size() == DosStyle.World.size(), "every world tone has a name")
	var code := FileAccess.get_file_as_string("res://style/dos_palette.gdshader")
	var table := code.get_slice("vec3 PAL[", 1).get_slice(";", 0)
	var found: Array[Color] = []
	for m in RegEx.create_from_string("vec3\\(([\\d.]+), ([\\d.]+), ([\\d.]+)\\)").search_all(table):
		found.append(Color(float(m.get_string(1)), float(m.get_string(2)), float(m.get_string(3))))
	_check(found.size() == want.size(), "the shader's table has %d colours (%d)" % [want.size(), found.size()])
	for i in mini(found.size(), want.size()):
		_check(found[i].to_html(false) == want[i].to_html(false), "shader colour %d is %s (%s)" % [i, want[i].to_html(false), found[i].to_html(false)])
	var seen := {}
	for c in want:
		_check(not seen.has(c), "%s is there once" % c.to_html(false))
		seen[c] = true
	# Streets stay darker than both team colours, the rings and scarves on them.
	var dimmer := minf(DosStyle.team(0).get_luminance(), DosStyle.team(1).get_luminance())
	for tone in [DosStyle.World.ASPHALT_DARK, DosStyle.World.ASPHALT, DosStyle.World.ASPHALT_LIGHT, DosStyle.World.CONCRETE_DARK, DosStyle.World.GRASS]:
		_check(DosStyle.world(tone).get_luminance() < dimmer, "ground tone %d is dark (%.2f)" % [tone, DosStyle.world(tone).get_luminance()])


## Name tags on the board, and the labels of the timeline's blocks.
func _tags() -> void:
	var area := Rect2(2, 60, 386, 400)
	var size := Vector2(38, 23)
	var clear := func(tags: Array[Rect2]) -> bool:
		for i in tags.size():
			if not area.encloses(tags[i]):
				return false
			for j in i:
				if tags[i].intersects(tags[j]):
					return false
		return true
	var apart: Array[Rect2] = [Rect2(Vector2(50, 100), size), Rect2(Vector2(150, 100), size)]
	_check(BoardUnits.lay_out_tags(apart, area) == apart, "tags with room stay over their characters")
	var crowd: Array[Rect2] = []
	for i in 6:
		crowd.append(Rect2(Vector2(200 + i * 3, 200 + (i % 2) * 5), size))
	_check(clear.call(BoardUnits.lay_out_tags(crowd, area)), "six characters on one spot: no tag covers another")
	var edges: Array[Rect2] = [Rect2(Vector2(-20, 40), size), Rect2(Vector2(-15, 45), size), Rect2(Vector2(380, 450), size), Rect2(Vector2(370, 455), size)]
	_check(clear.call(BoardUnits.lay_out_tags(edges, area)), "tags stay whole at the screen's edges")
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for k in 200:
		var some: Array[Rect2] = []
		for i in 6:
			some.append(Rect2(Vector2(rng.randf_range(-40, 400), rng.randf_range(20, 480)).round() if i < 2 else some[0].position + Vector2(rng.randf_range(-50, 50), rng.randf_range(-30, 30)).round(), size))
		if not clear.call(BoardUnits.lay_out_tags(some, area)):
			_check(false, "random crowd %d is laid out clear: %s" % [k, some])
	for width in [8.0, 20.0, 30.0, 44.0, 60.0, 100.0, 200.0]:
		var label := ArenaHUD.fit("Path 1.2s", width, 10)
		_check(DosStyle.text_width(label, ArenaHUD.scale_of(10)) <= width and label in ["", "Path", "1.2s", "Path 1.2s"], "block of %d reads '%s'" % [width, label])


## PixelAgent: the squad character drawn in its loadout.
func _agents() -> void:
	for i in 16:
		_check(DosStyle.nearest(DosStyle.PALETTE[i]) == i, "palette colour %d snaps to itself" % i)
	_check(DosStyle.tones(DosStyle.RED) == Vector2i(DosStyle.LRED, DosStyle.RED)
		and DosStyle.tones(DosStyle.LRED) == Vector2i(DosStyle.LRED, DosStyle.RED), "tones pair light and dark")
	var K := PixelAgent.Kind
	var want := { "Kogetsu": K.BLADE, "Scorpion": K.BLADE_SHORT, "Raygust": K.BLADE_BROAD, "Asteroid": K.CUBE,
		"Viper": K.CUBE, "Hound": K.CUBE, "Lead Bullet": K.CUBE, "Egret": K.RIFLE, "Ibis": K.RIFLE_HEAVY,
		"Shield": K.SHIELD, "Bagworm": K.CLOAK, "Grasshopper": K.JUMP, "Spider": K.WIRE,
		"Senku": K.BLADE, "Lightning": K.RIFLE, "Meteora": K.CUBE, "Starmaker": K.CUBE, "Tomahawk": K.CUBE,
		"Thruster": K.JUMP, "Teleporter": K.JUMP, "Chameleon": K.CLOAK,
		"Gimlet": K.CUBE, "Salamander": K.CUBE, "Mantis": K.BLADE_SHORT, "Kogetsu Spear": K.BLADE,
		"Raygust Throw": K.BLADE_BROAD, "Mole Claw": K.BLADE, "Raygust Guard": K.SHIELD, "Radar Boost": K.WIRE,
		"Dummy Beacon": K.WIRE, "Switchbox: Blade": K.WIRE, "Idaten": K.BLADE }
	for card in TriggerLibrary.all_cards():
		_check(PixelAgent.kind_of(card) == int(want.get(card.card_name, -1)), "%s is drawn as its kind" % card.card_name)
	# A trigger the art has never seen is drawn from its rules.
	var odd := TriggerLibrary.make_card("Odd Blade", 1.0, 10, TriggerCard.CardType.MELEE, true, 3)
	_check(PixelAgent.kind_of(odd) == K.BLADE, "an unknown melee trigger is a blade")
	# Every trigger in either hand: right size, only palette colours, held
	# (or worn) as its kind says.
	var palette := {}
	for col in DosStyle.PALETTE:
		palette[col.to_html(false)] = true
	for card in TriggerLibrary.all_cards() + [odd]:
		for side in 2:
			var slots: Array = [card, null, null, null]
			var look := PixelAgent.compose(slots if side == 0 else [null, null, null, null],
				slots if side == 1 else [null, null, null, null], UiTheme.CAT_SNIPER, side)
			var img: Image = look["image"]
			var clean := img.get_width() == PixelAgent.W and img.get_height() == PixelAgent.H
			for y in img.get_height():
				for x in img.get_width():
					var p := img.get_pixel(x, y)
					if p.a > 0.0 and (p.a < 1.0 or not palette.has(p.to_html(false))):
						clean = false
			_check(clean, "%s (%s hand) uses only palette colours" % [card.card_name, "left" if side else "right"])
			var holds := PixelAgent.is_holdable(PixelAgent.kind_of(card))
			_check((look["held"][side] == card) == holds, "%s is %s" % [card.card_name, "held" if holds else "worn"])
	# Hands: focus picks a holdable slot; otherwise the first weapon, then Shield.
	var b := ["Shield", "Bagworm", "Kogetsu", null].map(func(n): return TriggerLibrary.get_card(n) if n != null else null)
	_check(PixelAgent.hand_index(b) == 2, "the first weapon is held over a Shield")
	_check(PixelAgent.hand_index(b, 0) == 0 and PixelAgent.hand_index(b, 1) == 2, "a focused slot is held only if it can be")
	_check(PixelAgent.hand_index([null, TriggerLibrary.get_card("Shield")]) == 1, "a Shield is held when there is no weapon")
	# The suit is the unit badge's colour as the palette pass shows it, and
	# the look changes exactly when the loadout does.
	var u := TriggerLibrary.sample_units()[0]
	var look := PixelAgent.for_unit(u, 0)
	var suit := (look["image"] as Image).get_pixel(20, 25)
	_check(suit == DosStyle.c(DosStyle.tones(DosStyle.nearest(UiTheme.unit_color(u))).x), "suit matches the unit colour")
	_check(PixelAgent.for_unit(u, 0)["key"] == look["key"], "the same loadout draws the same look")
	var tried := PixelAgent.with_slot(u, false, 0, TriggerLibrary.get_card("Egret"))
	_check(u.get_slot(false, 0).card_name == "Kogetsu", "with_slot leaves the unit alone")
	_check(PixelAgent.for_unit(tried, 0)["key"] != look["key"], "a new trigger changes the look")
	_check(PixelAgent.for_unit(u, 1)["key"] != look["key"], "each squad position has its own hair")
	# Shop skins: every one has a look, draws in palette colours only, and
	# changes the look; the shop's icons and triggers all have art.
	for item in ShopCatalog.items("skin"):
		var key: String = item["key"]
		_check(not ShopArt.skin_look(key).is_empty(), "skin %s has a look" % key)
		var dressed := PixelAgent.for_unit(PixelAgent.wearing(u, key), 0)
		var dimg: Image = dressed["image"]
		var only_palette := true
		for y in dimg.get_height():
			for x in dimg.get_width():
				var p := dimg.get_pixel(x, y)
				if p.a > 0.0 and (p.a < 1.0 or not palette.has(p.to_html(false))):
					only_palette = false
		_check(only_palette, "skin %s uses only palette colours" % key)
		_check(dressed["key"] != look["key"] and dimg.get_data() != (look["image"] as Image).get_data(),
			"skin %s changes the look" % key)
	_check(u.skin == "", "wearing leaves the unit alone")
	for item in ShopCatalog.items("icon"):
		var tex := ShopArt.icon_texture(item["key"])
		_check(tex != null and tex.get_width() == ShopArt.ICON_SIZE, "icon %s has a badge" % item["key"])
	for item in ShopCatalog.items("trigger"):
		var tname: String = item["key"]
		_check(TriggerLibrary.get_card(tname) != null and DosStyle.ART.has(tname)
			and ResourceLoader.exists("res://ui/icons/triggers/%s.svg" % TriggerLibrary.get_card(tname).id), "shop trigger %s has art" % tname)
	_check(AgentView.art_scale(Vector2(262, 290)) == 4 and AgentView.art_scale(Vector2(254, 190)) == 3
		and AgentView.art_scale(Vector2(10, 10)) == 1, "stage scale fits the space in whole pixels")


func _sheet() -> void:
	var names: Array = DosStyle.ART.keys()
	var cols := 6
	var cell := 80
	var rows := ceili(names.size() / float(cols))
	var img := Image.create(cols * cell, rows * cell + 120, false, Image.FORMAT_RGBA8)
	img.fill(DosStyle.PANEL)
	for k in names.size():
		var spr := DosStyle.sprite_image(names[k])
		spr.resize(64, 64, Image.INTERPOLATE_NEAREST)
		var at := Vector2i((k % cols) * cell + 8, (k / cols) * cell + 2)
		var frame := DosStyle.c(int(DosStyle.ART[names[k]]["frame"]))
		img.fill_rect(Rect2i(at - Vector2i(2, 0), Vector2i(68, 66)), frame)
		img.fill_rect(Rect2i(at, Vector2i(64, 64)), DosStyle.INK)
		img.blend_rect(spr, Rect2i(0, 0, 64, 64), at)
		var label := DosStyle.text_image((names[k] as String).left(10), DosStyle.TEXT)
		img.blend_rect(label, Rect2i(Vector2i.ZERO, label.get_size()), at + Vector2i(0, 66))
	var y := rows * cell + 8
	for i in 16:
		img.fill_rect(Rect2i(8 + i * 28, y, 26, 26), DosStyle.PALETTE[i])
	var sample := DosStyle.text_image("THE QUICK BROWN FOX 0123456789 -12 BLOCK!", DosStyle.ACTIVE)
	sample.resize(sample.get_width() * 2, sample.get_height() * 2, Image.INTERPOLATE_NEAREST)
	img.blend_rect(sample, Rect2i(Vector2i.ZERO, sample.get_size()), Vector2i(8, y + 40))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var path := ProjectSettings.globalize_path(OUT_DIR + "/style_sheet.png")
	_check(img.save_png(path) == OK, "style sheet saved")
	print("style sheet: ", path)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures += 1
		print("FAIL: ", what)
