class_name QueueOverlay
extends Control
## Ranked search, full screen: a slowly orbiting 3D preview of a Tokyo battle
## zone (MapPreview: one possible battlefield per search, then the real one
## once a match is found), the radar with the search clock,
## who else is searching, your squad, the opponent's character types once
## found, rotating tips while you wait, and Cancel. When an opponent is found
## the radar flashes green.

signal cancel_pressed

const TIPS := [
	["Plan", "Every character gets 5 seconds: fill a Movement lane and an Actions lane."],
	["Fog of war", "You only see enemies inside your squad's vision. Bagworm hides you from radar."],
	["Stamina", "Stamina makes every action faster, so more fits into one 5-second turn."],
	["Shields", "Standing still with Shield up is a Full Guard all round."],
	["Rooftops", "Grasshopper jumps onto roofs: snipers love the high ground."],
	["Bots", "When nobody is searching, a bot plays. It sees only what its squad sees, like you."],
	["Lead Bullet", "A Lead Bullet hit weighs the target down so it can't move for a while."],
]
const TIP_SEC := 5.0

var hub: HangarUI
var _radar: BaseFx.Radar
var _clock: Label
var _usual: Label
var _title: Label
var _sub: Label
var _mode_cap: Label
var _squad_box: VBoxContainer
var _tip_title: Label
var _tip_text: Label
var _tip_dots: HBoxContainer
var _tip_i := 0
var _tip_t := 0.0
var _elapsed := 0.0
var _cancel: Button
var _panel: Control
var _found := false
var _preview: MapPreview
var _preview_cap: Label
var _preview_place: Label
var _battlefield_known := false
var _enemy_card: Control
var _enemy_cap: Label
## When a bot steps in ("bot in 0:09"), and that it did.
var _bot_note: Label
var _bot_at := -1.0
var _squad_card: Control
var _enemy_box: VBoxContainer


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var bg := BaseFx.backdrop()
	add_child(bg)
	var scrim := ColorRect.new()
	scrim.color = Color(UiTheme.BG_DEEP, 0.55)
	scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(scrim)

	var upright := UiKit.portrait
	_panel = UiKit.flow_box(12 if upright else 40)
	_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_panel.offset_left = 14 if upright else 48
	_panel.offset_right = -14 if upright else -48
	_panel.offset_top = 14 if upright else 36
	_panel.offset_bottom = -14 if upright else -36
	add_child(_panel)

	# Left: the 3D battlefield preview, then the radar with the clock beside
	# the headline.
	var left := UiKit.vbox(12)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_panel.add_child(left)
	_mode_cap = UiTheme.caption("", UiTheme.TEXT_DIM, 14)
	_mode_cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left.add_child(_mode_cap)
	left.add_child(_build_preview())

	var status_row := UiKit.hbox(18)
	status_row.alignment = BoxContainer.ALIGNMENT_CENTER
	left.add_child(status_row)
	var stack := Control.new()
	stack.custom_minimum_size = Vector2(110, 110) if upright else Vector2(150, 150)
	status_row.add_child(stack)
	_radar = BaseFx.Radar.new()
	_radar.custom_minimum_size = stack.custom_minimum_size
	_radar.set_anchors_preset(Control.PRESET_FULL_RECT)
	stack.add_child(_radar)
	var center := UiKit.vbox(-4)
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.alignment = BoxContainer.ALIGNMENT_CENTER
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(center)
	_clock = UiTheme.display_label("0:00", 28 if upright else 40)
	_clock.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center.add_child(_clock)
	var words := UiKit.vbox(4)
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	status_row.add_child(words)
	_title = UiTheme.display_label("Searching for opponent", 22 if upright else 34)
	words.add_child(_title)
	_usual = UiTheme.label("", 14, UiTheme.TEXT_DIM)
	words.add_child(_usual)
	_sub = UiTheme.label("", 15, UiTheme.TEXT_DIM)
	words.add_child(_sub)
	_bot_note = UiTheme.label("", 14, UiTheme.CAT_SHOOTER)
	words.add_child(_bot_note)
	for l in [_title, _usual, _sub, _bot_note]:
		(l as Label).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	# Right: squad, tips, cancel.
	var right := UiKit.vbox(14)
	right.custom_minimum_size = Vector2(0 if upright else 390, 0)
	right.alignment = BoxContainer.ALIGNMENT_CENTER
	_panel.add_child(right)
	var squad := UiKit.card()
	_squad_card = squad
	right.add_child(squad)
	var sq := UiKit.vbox(8)
	squad.add_child(sq)
	sq.add_child(UiTheme.caption("Your squad"))
	_squad_box = UiKit.vbox(8)
	sq.add_child(_squad_box)

	# The opponent's characters by type (colors only), once found.
	_enemy_card = UiKit.card(UiTheme.SURFACE, Color(UiTheme.DANGER, 0.5))
	_enemy_card.visible = false
	right.add_child(_enemy_card)
	var eq := UiKit.vbox(8)
	_enemy_card.add_child(eq)
	_enemy_cap = UiTheme.caption("Opponent", UiTheme.DANGER)
	eq.add_child(_enemy_cap)
	_enemy_box = UiKit.vbox(8)
	eq.add_child(_enemy_box)

	var tips := UiKit.card()
	tips.custom_minimum_size = Vector2(0, 150)
	right.add_child(tips)
	var tb := UiKit.vbox(6)
	tips.add_child(tb)
	var th := UiKit.hbox(8)
	tb.add_child(th)
	var wc := UiTheme.caption("While you wait")
	wc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	th.add_child(wc)
	_tip_dots = UiKit.hbox(5)
	_tip_dots.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	th.add_child(_tip_dots)
	for i in TIPS.size():
		var d := Panel.new()
		d.custom_minimum_size = Vector2(6, 6)
		_tip_dots.add_child(d)
	_tip_title = UiTheme.display_label("", 22, UiTheme.ACCENT)
	tb.add_child(_tip_title)
	_tip_text = UiKit.wrap_label("", 14, UiTheme.TEXT)
	tb.add_child(_tip_text)

	_cancel = UiKit.outline_button("Cancel search", UiTheme.DANGER)
	_cancel.custom_minimum_size = Vector2(0, 54)
	_cancel.pressed.connect(func() -> void:
		set_status("Cancelling…")
		_cancel.disabled = true
		cancel_pressed.emit())
	right.add_child(_cancel)


## The battlefield preview: a framed MapPreview with a caption and the
## zone's name over its bottom edge.
func _build_preview() -> Control:
	var frame := UiKit.card(UiTheme.BG_DEEP, Color(UiTheme.ACCENT, 0.45), 12, 0)
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	frame.custom_minimum_size = Vector2(0, 150 if UiKit.portrait else 260)
	frame.clip_contents = true
	var stack := Control.new()
	stack.clip_contents = true
	frame.add_child(stack)
	_preview = MapPreview.new()
	_preview.set_anchors_preset(Control.PRESET_FULL_RECT)
	stack.add_child(_preview)
	var shade := ColorRect.new()
	shade.color = Color(UiTheme.BG_DEEP, 0.7)
	shade.anchor_left = 0.0
	shade.anchor_right = 1.0
	shade.anchor_top = 1.0
	shade.anchor_bottom = 1.0
	shade.offset_top = -54
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(shade)
	var words := UiKit.vbox(0)
	words.set_anchors_preset(Control.PRESET_FULL_RECT)
	words.offset_left = 14
	words.offset_bottom = -6
	words.alignment = BoxContainer.ALIGNMENT_END
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(words)
	_preview_cap = UiTheme.caption("Possible battlefield", UiTheme.ACCENT, 12)
	words.add_child(_preview_cap)
	_preview_place = UiTheme.display_label("Tokyo", 22)
	words.add_child(_preview_place)
	_preview.place_changed.connect(func(place: String) -> void: _preview_place.text = place)
	_preview.loading.connect(func(place: String) -> void: _preview_place.text = "Scanning %s…" % place.get_slice(" — ", 0))
	return frame


## Once matched: the real battlefield in the preview, and the opponent's
## characters as type colors (`enemy`: their UnitData; loadouts stay hidden).
## `bot`: they are played by a bot.
func show_battlefield(section: Dictionary, enemy: Array, bot := false) -> void:
	_enemy_cap.text = "BOT OPPONENT" if bot else "OPPONENT"
	_squad_card.visible = not UiKit.portrait   # one squad card fits upright
	if not section.is_empty() and not TokyoMap.is_sheet(section):
		_battlefield_known = true
		_preview_cap.text = "YOUR BATTLEFIELD"
		_preview_cap.add_theme_color_override("font_color", UiTheme.GOOD)
		_preview.show_section(section)
	BasePage.clear(_enemy_box)
	_enemy_card.visible = not enemy.is_empty()
	for i in enemy.size():
		var e := enemy[i] as UnitData
		if e == null:
			continue
		var row := UiKit.hbox(10)
		_enemy_box.add_child(row)
		var badge := UiKit.UnitBadge.new("?", UiTheme.DANGER, 34, true)
		badge.set_colors(UiTheme.unit_colors(e))
		row.add_child(badge)
		var t := UiKit.vbox(-2)
		t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(t)
		t.add_child(UiKit.bold("Enemy %d" % (i + 1), 15))
		t.add_child(UiTheme.label("%s type" % UiTheme.unit_type_name(e), 12, UiTheme.unit_color(e)))
	if _enemy_card.visible:
		UiKit.stagger_in(_enemy_box.get_children())


func open(mode: String, units: Array[UnitData]) -> void:
	_found = false
	_bot_at = -1.0
	_bot_note.text = ""
	_squad_card.visible = true
	_battlefield_known = false
	_preview_cap.text = "POSSIBLE BATTLEFIELD"
	_preview_cap.add_theme_color_override("font_color", UiTheme.ACCENT)
	_preview.show_random(randi())
	BasePage.clear(_enemy_box)
	_enemy_card.visible = false
	_elapsed = 0.0
	_tip_i = randi() % TIPS.size()
	_tip_t = 0.0
	_show_tip(false)
	_cancel.disabled = false
	_radar.found = false
	_radar.accent = UiTheme.ACCENT
	_title.text = "Searching for opponent"
	_title.add_theme_color_override("font_color", UiTheme.TEXT)
	_clock.add_theme_color_override("font_color", UiTheme.TEXT)
	var acc := hub.account()
	_mode_cap.text = "RANKED  ·  %s  ·  3 V 3%s" % ["LIVE" if mode == "live" else "SLOW MATCH",
		("  ·  " + str(acc.get("arena", "")).to_upper()) if str(acc.get("arena", "")) != "" else ""]
	_usual.text = "Finding a fair match"
	_sub.text = "Matching players near your skill."
	_radar.blip_colors.clear()
	BasePage.clear(_squad_box)
	for u in units:
		var col := UiTheme.unit_color(u)
		_radar.blip_colors.append(col)
		var row := UiKit.hbox(10)
		_squad_box.add_child(row)
		row.add_child(UiKit.unit_badge(u, 34, units.find(u)))
		var n := UiKit.bold(u.unit_name, 15)
		n.custom_minimum_size = Vector2(76, 0)
		n.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(n)
		row.add_child(UiKit.trigger_strip(u, 22))
	visible = true
	modulate.a = 0.0
	var tw := create_tween().set_parallel(true)
	tw.tween_property(self, "modulate:a", 1.0, 0.25)
	_panel.scale = Vector2(0.97, 0.97)
	_panel.pivot_offset = size * 0.5
	tw.tween_property(_panel, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func close() -> void:
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 0.0, 0.2)
	tw.tween_callback(func() -> void: visible = false)


func set_status(text: String) -> void:
	_sub.text = text


## A matchmaking ticket view from the server (GameConnection.find_match).
func update_ticket(t: Dictionary) -> void:
	_elapsed = float(t.get("wait_sec", _elapsed))
	var usual := float(t.get("estimated_wait", -1.0))
	_usual.text = "" if _found else ("Usual wait %s" % HangarUI.clock(usual) if usual >= 0.0 else "Finding a fair match")
	_sub.text = HangarUI.search_status_text(t)
	_bot_at = _elapsed + float(t["bot_in"]) if t.has("bot_in") else -1.0
	if str(t.get("status", "")) in ["found", "matched"]:
		if not _found:
			_on_found(t["bot"] if t.get("bot") is Dictionary else {})


## Plays the "found" flash; awaitable.
func show_found() -> void:
	if not _found:
		_on_found()
	_cancel.disabled = true
	await get_tree().create_timer(0.7).timeout


func _on_found(bot: Dictionary = {}) -> void:
	_found = true
	_radar.found = true
	_usual.text = ""
	if not bot.is_empty():
		_mode_cap.text = _mode_cap.text.replace("RANKED", "BOT MATCH")
	_title.text = "Opponent found!" if bot.is_empty() else str(bot.get("name", "Bot"))
	_bot_note.text = "" if bot.is_empty() else "BOT · %s" % BotLevels.name_of(str(bot.get("level", ""))).to_upper()
	_title.add_theme_color_override("font_color", UiTheme.GOOD)
	_clock.add_theme_color_override("font_color", UiTheme.GOOD)
	UiKit.pop(_title, 1.08)


func _process(delta: float) -> void:
	if not visible:
		return
	if not _found:
		_elapsed += delta
		_bot_note.text = "A bot steps in: %s" % HangarUI.clock(ceilf(maxf(0.0, _bot_at - _elapsed))) if _bot_at >= 0.0 else ""
	_clock.text = HangarUI.clock(_elapsed)
	_tip_t += delta
	if _tip_t >= TIP_SEC:
		_tip_t = 0.0
		_tip_i = (_tip_i + 1) % TIPS.size()
		_show_tip(true)


func _show_tip(animate: bool) -> void:
	var dots := _tip_dots.get_children()
	for i in dots.size():
		(dots[i] as Panel).add_theme_stylebox_override("panel",
			UiTheme.box(UiTheme.ACCENT if i == _tip_i else UiTheme.LINE, Color(0, 0, 0, 0), 3, 0))
	if not animate:
		_tip_title.text = TIPS[_tip_i][0]
		_tip_text.text = TIPS[_tip_i][1]
		return
	var tw := create_tween()
	tw.tween_property(_tip_title.get_parent(), "modulate:a", 0.0, 0.18)
	tw.tween_callback(func() -> void:
		_tip_title.text = TIPS[_tip_i][0]
		_tip_text.text = TIPS[_tip_i][1])
	tw.tween_property(_tip_title.get_parent(), "modulate:a", 1.0, 0.25)
