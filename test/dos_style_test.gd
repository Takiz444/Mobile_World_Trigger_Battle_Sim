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
