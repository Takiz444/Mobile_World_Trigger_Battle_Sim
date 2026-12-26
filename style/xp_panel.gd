class_name XpPanel
extends VBoxContainer
## The XP part of a result screen: what the match brought, line by line, the
## level bar filling, and a banner with the rewards for each level reached.
## Shared by the portrait arena and the landscape battle.

var _lines: Label
var _bar: LevelBar
var _up: Label
var _next: Label
var _width := 300.0


func _init(width := 300.0) -> void:
	_width = width
	alignment = BoxContainer.ALIGNMENT_CENTER
	add_theme_constant_override("separation", 6)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_lines = _text(DosStyle.TEXT)
	_bar = LevelBar.new(width)
	_bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	add_child(_bar)
	_up = _text(LevelBar.LEVEL_COLOR)
	_next = _text(DosStyle.DIM)
	visible = false


func _text(color: Color) -> Label:
	var l := Label.new()
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", DosStyle.px(2))
	l.add_theme_color_override("font_color", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = _width
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)
	return l


## Shows a match's summary (WalletClient.settle's `xp`); {} hides the panel.
func play(summary: Dictionary) -> void:
	visible = summary.get("from") is Dictionary and summary.get("to") is Dictionary
	if not visible:
		return
	var parts: Array[String] = []
	for l in summary.get("lines", []):
		parts.append("%s +%d" % [l[0], int(l[1])])
	_lines.text = str(summary.get("note", "")) if parts.is_empty() else "%s\n+%d XP" % ["\n".join(parts), int(summary["xp"])]
	_up.text = ""
	_up.visible = false
	_next.text = ""
	await _bar.play(summary)
	if not is_inside_tree():
		return
	var levels: Array = summary.get("levels", [])
	if not levels.is_empty():
		var got: Array[String] = ["LEVEL UP!"]
		for l in levels:
			got.append("Lv %d: %s" % [int(l), ", ".join(Progression.rewards_of(int(l)))])
		_up.text = "\n".join(got)
		_up.visible = true
		_up.modulate.a = 0.0
		create_tween().tween_property(_up, "modulate:a", 1.0, 0.25)
	else:
		_next.text = next_text(int(summary["to"]["level"]))
	_next.visible = _next.text != ""


## "Lv 4: +50 coins, Title: C-Rank Agent"
static func next_text(level: int) -> String:
	return "Lv %d: %s" % [level + 1, ", ".join(Progression.rewards_of(level + 1))] if level < Progression.MAX_LEVEL else ""


func hide_all() -> void:
	visible = false
