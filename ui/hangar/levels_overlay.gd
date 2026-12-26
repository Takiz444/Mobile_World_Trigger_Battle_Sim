class_name LevelsOverlay
extends Control
## What every Agent Level brings, as a list over the menu: the levels passed,
## the next one, and the rest. Tap anywhere outside or Close to leave.

var _list: VBoxContainer
var _scroll: ScrollContainer
var _bar: LevelBar


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(UiTheme.BG_DEEP, 0.8)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed:
			visible = false)
	add_child(dim)
	var card := UiKit.card(UiTheme.SURFACE, LevelBar.LEVEL_COLOR, 12, 14)
	card.set_anchors_preset(Control.PRESET_FULL_RECT)
	var side := 10.0 if UiKit.portrait else 400.0
	card.offset_left = side
	card.offset_right = -side
	card.offset_top = 60
	card.offset_bottom = -60
	add_child(card)
	var col := UiKit.vbox(10)
	card.add_child(col)
	col.add_child(UiTheme.display_label("Agent Level", 28))
	_bar = LevelBar.new(300)
	col.add_child(_bar)
	col.add_child(UiKit.wrap_label("Every match gives XP: more for a win and for bail-outs you force, less against bots, "
		+ "and +%d for the first win of the day. Levels bring looks and choice, never stronger characters." % Progression.XP_FIRST_WIN, 13))
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(_scroll)
	_list = UiKit.vbox(4)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_list)
	var close := UiKit.outline_button("Close", UiTheme.ACCENT)
	close.pressed.connect(func() -> void: visible = false)
	col.add_child(close)


func open(level: int) -> void:
	BasePage.clear(_list)
	_bar.show_at(Wallet.progress)
	var next: Control
	for l in range(2, Progression.MAX_LEVEL + 1):
		var special := Progression.PICKS.has(l) or Progression.TITLES.has(l)
		var row := UiKit.hbox(10)
		var color := UiTheme.TEXT_FAINT if l <= level else (LevelBar.LEVEL_COLOR if special else UiTheme.TEXT)
		var n := UiKit.bold("LV %d" % l, 14, color)
		n.custom_minimum_size = Vector2(62, 0)
		n.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		row.add_child(n)
		var what := UiKit.wrap_label("\n".join(Progression.rewards_of(l)), 14, color)
		what.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(what)
		if l <= level:
			row.add_child(UiTheme.label("GOT IT", 12, UiTheme.GOOD))
		elif l == level + 1:
			row.add_child(UiTheme.label("NEXT", 12, UiTheme.ACCENT))
			next = row
		_list.add_child(row)
	visible = true
	if next != null:
		await get_tree().process_frame
		await get_tree().process_frame
		if is_inside_tree():
			_scroll.scroll_vertical = maxi(0, int(next.position.y) - 60)
