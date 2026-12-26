class_name MatchFoundOverlay
extends Control
## The beat between the menu and the battle: "MATCH FOUND" slams in, your
## squad slides in from the left and the (hidden) enemy squad from the
## right around a VS, and a deploy bar fills. Emits `finished` (~1.9 s).
## Enemy loadouts stay hidden (that's what the fog of war is for), but each
## enemy's type shows as its color: three Attackers read as three
## Attacker-red rings.

signal finished

const HOLD_SEC := 1.35

var _bar_fill: Panel


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP


## `info`: {mode, opponent, note, rank?, enemy?: Array of UnitData (their
## types are shown, not their loadouts), bot?: the level when a bot plays
## them, map?: the battlefield (TokyoMap
## section; shown as an orbiting 3D preview)}.
func play(info: Dictionary, units: Array[UnitData]) -> void:
	add_child(BaseFx.backdrop())
	var flash := ColorRect.new()
	flash.color = Color(UiTheme.ACCENT, 0.0)
	flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(flash)

	var col := UiKit.vbox(18)
	col.set_anchors_preset(Control.PRESET_FULL_RECT)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	var upright := UiKit.portrait
	col.offset_left = 12 if upright else 60
	col.offset_right = -12 if upright else -60
	add_child(col)
	var cap := UiTheme.caption(str(info.get("mode", "")), UiTheme.TEXT_DIM, 16)
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(cap)
	var title := UiTheme.display_label("MATCH FOUND", 40 if upright else 78, UiTheme.ACCENT, 2 if upright else 8)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)

	var sides := UiKit.flow_box(8 if upright else 28)
	sides.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_child(sides)
	var mine := _side("YOU", units, false)
	sides.add_child(mine)
	var vs := UiTheme.display_label("VS", 34 if upright else 54, UiTheme.TEXT_DIM, 4)
	vs.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vs.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sides.add_child(vs)
	var enemy: Array = info.get("enemy", [])
	var bot := str(info.get("bot", ""))
	var theirs := _side(str(info.get("opponent", "Opponent")).to_upper(), units, true, enemy, bot)
	sides.add_child(theirs)

	# The battlefield, built before the choreography starts (a build stalls a
	# few hundred ms: better before the slam than in the middle of it).
	var map: Dictionary = info.get("map", {}) if info.get("map") is Dictionary else {}
	var where := ""
	if not map.is_empty() and not TokyoMap.is_sheet(map):
		var frame := UiKit.card(UiTheme.BG_DEEP, Color(UiTheme.ACCENT, 0.45), 12, 0)
		frame.custom_minimum_size = Vector2(364, 190) if upright else Vector2(600, 250)
		frame.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		frame.clip_contents = true
		col.add_child(frame)
		var preview := MapPreview.new()
		frame.add_child(preview)
		where = TokyoMap.place_name(map)
		modulate.a = 0.0
		await preview.show_section(map)
		if not is_inside_tree():
			return
	var note := UiTheme.label("%s  ·  Deploying to %s…" % [str(info.get("note", "")),
		where if where != "" else "Tokyo"], 15, UiTheme.TEXT_DIM)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(note)
	var bar_box := CenterContainer.new()
	col.add_child(bar_box)
	var bar := Panel.new()
	var bar_w := 340.0 if upright else 420.0
	bar.custom_minimum_size = Vector2(bar_w, 6)
	bar.add_theme_stylebox_override("panel", UiTheme.box(UiTheme.LINE, Color(0, 0, 0, 0), 3, 0))
	bar_box.add_child(bar)
	_bar_fill = Panel.new()
	_bar_fill.add_theme_stylebox_override("panel", UiTheme.box(UiTheme.ACCENT, Color(0, 0, 0, 0), 3, 0))
	_bar_fill.size = Vector2(0, 6)
	bar.add_child(_bar_fill)

	# Choreography (layout first, then animate from offsets).
	modulate.a = 0.0
	await get_tree().process_frame
	if not is_inside_tree():
		return
	title.pivot_offset = title.size * 0.5
	title.scale = Vector2(1.6, 1.6)
	title.modulate.a = 0.0
	vs.pivot_offset = vs.size * 0.5
	vs.scale = Vector2.ZERO
	var mx := mine.position.x
	var tx := theirs.position.x
	mine.position.x = mx - 140.0
	theirs.position.x = tx + 140.0
	mine.modulate.a = 0.0
	theirs.modulate.a = 0.0
	note.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 1.0, 0.15)
	tw.set_parallel(true)
	tw.tween_property(title, "scale", Vector2.ONE, 0.32).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(title, "modulate:a", 1.0, 0.18)
	tw.tween_property(flash, "color:a", 0.18, 0.08)
	tw.chain().tween_property(flash, "color:a", 0.0, 0.35)
	tw.tween_property(mine, "position:x", mx, 0.38).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(theirs, "position:x", tx, 0.38).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(mine, "modulate:a", 1.0, 0.3)
	tw.tween_property(theirs, "modulate:a", 1.0, 0.3)
	tw.chain().tween_property(vs, "scale", Vector2.ONE, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(note, "modulate:a", 1.0, 0.25)
	tw.tween_property(_bar_fill, "size:x", bar_w, HOLD_SEC).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await tw.finished
	finished.emit()


## One team card: three badges with names. Hidden enemies show "?" in dashed
## rings of their type's color (`enemy`, when known; red-grey otherwise).
## `bot`: a bot of this level plays them.
func _side(heading: String, units: Array[UnitData], hidden: bool, enemy: Array = [], bot := "") -> Control:
	var card := UiKit.card(UiTheme.SURFACE, Color(UiTheme.DANGER, 0.5) if hidden else Color(UiTheme.ACCENT, 0.5), 18, 18)
	card.custom_minimum_size = Vector2(300, 0)
	var b := UiKit.vbox(10)
	card.add_child(b)
	var head := UiKit.hbox(10)
	b.add_child(head)
	head.add_child(UiTheme.caption(heading, UiTheme.DANGER if hidden else UiTheme.ACCENT))
	if bot != "":
		head.add_child(UiKit.chip("Bot · %s" % BotLevels.name_of(bot), UiTheme.CAT_SHOOTER, true))
	if UiKit.portrait:
		b.add_child(_upright_row(units, hidden, enemy))
		return card
	var count := enemy.size() if hidden and not enemy.is_empty() else units.size()
	for i in count:
		var row := UiKit.hbox(12)
		b.add_child(row)
		if hidden:
			var badge := UiKit.UnitBadge.new("?", UiTheme.DANGER, 40, true)
			row.add_child(badge)
			var t := UiKit.vbox(-2)
			row.add_child(t)
			t.add_child(UiKit.bold("Enemy %d" % (i + 1), 16))
			var e := enemy[i] as UnitData if i < enemy.size() else null
			if e == null:
				t.add_child(UiTheme.label("Loadout hidden until spotted", 12, UiTheme.TEXT_FAINT))
				continue
			badge.set_colors(UiTheme.unit_colors(e))
			badge.tooltip_text = "%s type · loadout hidden until spotted" % UiTheme.unit_type_name(e)
			t.add_child(UiTheme.label("%s type · loadout hidden" % UiTheme.unit_type_name(e), 12, UiTheme.unit_color(e)))
		else:
			var u := units[i]
			var col := UiTheme.unit_color(u)
			row.add_child(UiKit.unit_badge(u, 40, i))
			var t := UiKit.vbox(-2)
			row.add_child(t)
			t.add_child(UiKit.bold(u.unit_name, 16))
			t.add_child(UiTheme.label("%s · %d HP" % [UiTheme.unit_type_name(u), u.base_trion_hp], 12, col))
	return card


## Upright: the three characters next to each other, badge over name over type.
func _upright_row(units: Array[UnitData], hidden: bool, enemy: Array) -> Control:
	var row := UiKit.hbox(6)
	var team: Array = enemy if hidden else Array(units)
	for i in maxi(team.size(), units.size() if hidden else 0):
		var u := team[i] as UnitData if i < team.size() else null
		var cell := UiKit.vbox(2)
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(cell)
		var badge: Control
		if hidden:
			var hidden_badge := UiKit.UnitBadge.new("?", UiTheme.DANGER, 40, true)
			if u != null:
				hidden_badge.set_colors(UiTheme.unit_colors(u))
			badge = hidden_badge
		else:
			badge = UiKit.unit_badge(u, 40, i)
		badge.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		cell.add_child(badge)
		for l in [UiKit.bold("Enemy %d" % (i + 1) if hidden else u.unit_name, 14),
				UiTheme.label(UiTheme.unit_type_name(u) if u != null else "Hidden", 12, UiTheme.unit_color(u) if u != null else UiTheme.TEXT_FAINT)]:
			(l as Label).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			cell.add_child(l)
	return row
