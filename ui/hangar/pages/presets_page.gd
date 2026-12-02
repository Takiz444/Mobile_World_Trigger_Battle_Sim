class_name PresetsPage
extends BasePage
## Presets: whole squads saved for later (loadouts + talents). Apply one to
## swap your squad in a tap; save the current squad under a name.

var _count: Label
var _grid: GridContainer
var _name_input: LineEdit
var _status: Label
var _armed_delete := -1


func build() -> void:
	var col := UiKit.vbox(14)
	col.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(col)
	var head := UiKit.hbox(12)
	col.add_child(head)
	var titles := UiKit.vbox(-4)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(titles)
	titles.add_child(UiTheme.display_label("Squad presets", 40))
	_count = UiTheme.label("", 14, UiTheme.TEXT_DIM)
	titles.add_child(_count)
	_status = UiTheme.label("", 13, UiTheme.GOOD)
	_status.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_status)
	_name_input = LineEdit.new()
	_name_input.placeholder_text = "Preset name"
	_name_input.max_length = PresetStore.NAME_MAX
	_name_input.custom_minimum_size = Vector2(200, 0)
	_name_input.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_name_input.text_submitted.connect(func(_t: String) -> void: _save())
	head.add_child(_name_input)
	var save := Button.new()
	save.text = "  Save current squad"
	save.icon = UiTheme.hud_icon("plus")
	save.expand_icon = false
	save.add_theme_constant_override("icon_max_width", 18)
	save.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	UiTheme.style_primary(save)
	UiTheme.add_press_feedback(save)
	save.pressed.connect(_save)
	head.add_child(save)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	_grid = GridContainer.new()
	_grid.columns = 2
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 14)
	_grid.add_theme_constant_override("v_separation", 14)
	scroll.add_child(_grid)
	scroll.resized.connect(func() -> void:
		_grid.columns = 3 if scroll.size.x > 1180 else 2)


func refresh() -> void:
	_armed_delete = -1
	var all := PresetStore.list()
	_count.text = "Loadouts and talents for all three characters. %d / %d slots used." % [PresetStore.saved_count(), PresetStore.MAX_PRESETS]
	clear(_grid)
	for i in all.size():
		_grid.add_child(_preset_card(i, all[i]))
	if PresetStore.saved_count() < PresetStore.MAX_PRESETS:
		_grid.add_child(_add_card())


func stagger_nodes() -> Array:
	return _grid.get_children()


func _preset_card(index: int, p: Dictionary) -> Control:
	var units := PresetStore.units_of(p)
	var in_use := PresetStore.matches(p, hub.units)
	var card := UiKit.card(UiTheme.SURFACE, Color(UiTheme.GOOD, 0.7) if in_use else UiTheme.LINE, 16, 16)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var box := UiKit.vbox(10)
	card.add_child(box)
	var head := UiKit.hbox(10)
	box.add_child(head)
	var t := UiKit.vbox(-2)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	t.add_child(UiTheme.display_label(str(p["name"]), 24))
	var total := 0
	for u in units:
		total += u.get_total_trion_cost()
	t.add_child(UiTheme.label("%s  ·  %d T total" % ["Built in" if p.get("builtin", false) else "Saved", total], 12, UiTheme.TEXT_DIM))
	if in_use:
		head.add_child(UiKit.chip("In use", UiTheme.GOOD))
	for u in units:
		var col := UiTheme.unit_color(u)
		var row := UiKit.hbox(10)
		box.add_child(row)
		row.add_child(UiKit.unit_badge(u, 32, units.find(u)))
		var n := UiKit.vbox(-2)
		n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(n)
		n.add_child(UiKit.bold(u.unit_name, 14))
		n.add_child(UiTheme.label("%s · talents %d-%d-%d" % [UiTheme.unit_type_name(u),
			u.talent_stamina, u.talent_hp, u.talent_atk], 11, UiTheme.TEXT_FAINT))
		row.add_child(UiKit.trigger_strip(u, 24))
	var actions := UiKit.hbox(8)
	box.add_child(actions)
	var apply := Button.new()
	apply.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if in_use:
		apply.text = "Active"
		apply.disabled = true
	else:
		apply.text = "Apply"
		UiTheme.style_primary(apply)
		apply.pressed.connect(func() -> void:
			hub.replace_squad(PresetStore.units_of(p))
			_flash("\"%s\" applied to your squad." % p["name"]))
	UiTheme.add_press_feedback(apply)
	actions.add_child(apply)
	if not p.get("builtin", false):
		var del := UiKit.outline_button("Delete", UiTheme.DANGER)
		del.pressed.connect(func() -> void:
			if _armed_delete != index:
				_armed_delete = index
				del.text = "Tap again"
				return
			PresetStore.delete(index)
			_flash("Preset deleted.")
			refresh())
		actions.add_child(del)
	return card


## The dashed "save current squad" tile at the end of the grid.
func _add_card() -> Control:
	var c := _DashedCard.new()
	c.custom_minimum_size = Vector2(0, 200)
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.pressed.connect(_save)
	var b := UiKit.vbox(6)
	b.alignment = BoxContainer.ALIGNMENT_CENTER
	b.set_anchors_preset(Control.PRESET_FULL_RECT)
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.add_child(b)
	var plus := UiKit.hud_icon_rect("plus", 30, UiTheme.ACCENT)
	plus.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	b.add_child(plus)
	var l := UiKit.bold("Save current squad as preset", 15, UiTheme.TEXT_DIM)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.add_child(l)
	return c


func _save() -> void:
	var err := PresetStore.save_squad(_name_input.text, hub.units)
	if err != "":
		_flash(err, true)
		return
	_name_input.text = ""
	_flash("Squad saved.")
	refresh()
	var cards := _grid.get_children()
	if cards.size() >= 2:
		UiKit.pop(cards[cards.size() - 2] as Control, 1.04)


func _flash(text: String, is_error := false) -> void:
	_status.text = text
	_status.add_theme_color_override("font_color", UiTheme.DANGER if is_error else UiTheme.GOOD)
	_status.modulate.a = 1.0
	var tw := _status.create_tween()
	tw.tween_interval(2.4)
	tw.tween_property(_status, "modulate:a", 0.0, 0.5)


class _DashedCard extends Control:
	signal pressed
	var _hover := false

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		mouse_entered.connect(func() -> void:
			_hover = true
			queue_redraw())
		mouse_exited.connect(func() -> void:
			_hover = false
			queue_redraw())

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
			pressed.emit()

	func _draw() -> void:
		if _hover:
			draw_style_box(UiTheme.box(Color(UiTheme.ACCENT, 0.05), Color(0, 0, 0, 0), 16, 0), Rect2(Vector2.ZERO, size))
		UiKit.draw_dashed_rect(self, Rect2(Vector2.ZERO, size).grow(-1.0), Color(UiTheme.ACCENT, 0.6) if _hover else UiTheme.LINE, 16.0, 7.0)
