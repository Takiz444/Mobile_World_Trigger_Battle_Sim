class_name QueueOverlay
extends Control
## Ranked search, full screen: the radar with the search clock in the
## middle, who else is searching, your squad, rotating tips while you wait,
## and Cancel. When an opponent is found the radar flashes green.

signal cancel_pressed

const TIPS := [
	["Plan", "Every character gets 6 seconds: fill a Movement lane and an Actions lane."],
	["Fog of war", "You only see enemies inside your squad's vision. Bagworm hides you from radar."],
	["Stamina", "Stamina makes every action faster, so more fits into one 6-second turn."],
	["Shields", "Standing still with Shield up is a Full Guard all round."],
	["Rooftops", "Grasshopper jumps onto roofs: snipers love the high ground."],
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

	_panel = UiKit.hbox(40)
	_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_panel.offset_left = 48
	_panel.offset_right = -48
	_panel.offset_top = 36
	_panel.offset_bottom = -36
	add_child(_panel)

	# Left: the radar with the clock, then the headline.
	var left := UiKit.vbox(10)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.alignment = BoxContainer.ALIGNMENT_CENTER
	_panel.add_child(left)
	_mode_cap = UiTheme.caption("", UiTheme.TEXT_DIM, 14)
	_mode_cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left.add_child(_mode_cap)
	var radar_box := CenterContainer.new()
	left.add_child(radar_box)
	var stack := Control.new()
	stack.custom_minimum_size = Vector2(380, 380)
	radar_box.add_child(stack)
	_radar = BaseFx.Radar.new()
	_radar.set_anchors_preset(Control.PRESET_FULL_RECT)
	stack.add_child(_radar)
	var center := UiKit.vbox(-8)
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.alignment = BoxContainer.ALIGNMENT_CENTER
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(center)
	_clock = UiTheme.display_label("0:00", 76)
	_clock.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center.add_child(_clock)
	_usual = UiTheme.label("", 14, UiTheme.TEXT_DIM)
	_usual.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center.add_child(_usual)
	_title = UiTheme.display_label("Searching for opponent", 38)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left.add_child(_title)
	_sub = UiTheme.label("", 15, UiTheme.TEXT_DIM)
	_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left.add_child(_sub)

	# Right: squad, tips, cancel.
	var right := UiKit.vbox(14)
	right.custom_minimum_size = Vector2(390, 0)
	right.alignment = BoxContainer.ALIGNMENT_CENTER
	_panel.add_child(right)
	var squad := UiKit.card()
	right.add_child(squad)
	var sq := UiKit.vbox(8)
	squad.add_child(sq)
	sq.add_child(UiTheme.caption("Your squad"))
	_squad_box = UiKit.vbox(8)
	sq.add_child(_squad_box)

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


func open(mode: String, units: Array[UnitData]) -> void:
	_found = false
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
		row.add_child(UiKit.unit_badge(u, 34))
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
	_usual.text = "Usual wait %s" % HangarUI.clock(usual) if usual >= 0.0 else "Finding a fair match"
	_sub.text = HangarUI.search_status_text(t)
	if str(t.get("status", "")) in ["found", "matched"] and not _found:
		_on_found()


## Plays the "found" flash; awaitable.
func show_found() -> void:
	if not _found:
		_on_found()
	_cancel.disabled = true
	await get_tree().create_timer(0.7).timeout


func _on_found() -> void:
	_found = true
	_radar.found = true
	_title.text = "Opponent found!"
	_title.add_theme_color_override("font_color", UiTheme.GOOD)
	_clock.add_theme_color_override("font_color", UiTheme.GOOD)
	UiKit.pop(_title, 1.08)


func _process(delta: float) -> void:
	if not visible:
		return
	if not _found:
		_elapsed += delta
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
