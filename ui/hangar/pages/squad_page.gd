class_name SquadPage
extends BasePage
## Squad: pick a character on the left and see them below the list, dressed
## in their loadout (AgentView); on the right, its talents (from the squad's
## shared pool), where its Trion goes, and its 8 trigger slots (tap one to
## fill it on the Loadout page; hover one and that hand switches to it).

var _pool_chip_box: HBoxContainer
var _list: VBoxContainer
var _banner: PanelContainer
var _banner_badge: UiKit.UnitBadge
var _banner_name: LineEdit
var _banner_sub: Label
var _talent_left: Label
var _talent_rows := {}    # stat -> {minus, plus, pips, value}
var _talent_card: PanelContainer
var _trion_card: PanelContainer
var _trion_total: Label
var _trion_bar: UiKit.TrionBar
var _legend: GridContainer
var _trion_free: Label
var _slots_card: PanelContainer
var _slots_row: HBoxContainer
var _status: Label
var _stage_card: PanelContainer
var _agent: AgentView
var _hand_caps: Array[Label] = []
var _hand_names: Array[Label] = []
## The slot the pointer is over (x: 0 main / 1 sub, y: slot); x < 0: none.
var _hover_focus := Vector2i(-1, -1)


func build() -> void:
	var col := UiKit.vbox(14)
	col.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(col)

	var head := UiKit.hbox(12)
	col.add_child(head)
	head.add_child(UiTheme.display_label("Squad", 40))
	_pool_chip_box = UiKit.hbox(0)
	_pool_chip_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_pool_chip_box)
	head.add_child(UiKit.spacer())
	_status = UiTheme.label("", 13, UiTheme.GOOD)
	_status.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_status)
	var save := UiKit.link_button("Save as preset")
	save.pressed.connect(_save_preset)
	head.add_child(save)
	var reset := UiKit.outline_button("Reset squad", UiTheme.TEXT_DIM)
	reset.tooltip_text = "Put every character back to the default loadout and talents"
	reset.pressed.connect(func() -> void:
		hub.reset_squad()
		_flash("Squad reset to the defaults."))
	head.add_child(reset)

	var body := UiKit.hbox(18)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(body)

	var left := UiKit.vbox(10)
	left.custom_minimum_size = Vector2(290, 0)
	body.add_child(left)
	_list = UiKit.vbox(10)
	left.add_child(_list)
	_build_stage(left)
	var note := UiKit.wrap_label("Talent points are shared by the whole squad: a point spent on one character can't go to another.", 13, UiTheme.TEXT_FAINT)
	left.add_child(note)

	var right := UiKit.vbox(14)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(right)

	_banner = PanelContainer.new()
	right.add_child(_banner)
	var brow := UiKit.hbox(16)
	_banner.add_child(brow)
	_banner_badge = UiKit.UnitBadge.new("", UiTheme.CAT_NONE, 62)
	brow.add_child(_banner_badge)
	var bt := UiKit.vbox(-4)
	bt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bt.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	brow.add_child(bt)
	# The name is editable in place: tap it, type, Enter (or tap away).
	var name_row := UiKit.hbox(8)
	bt.add_child(name_row)
	_banner_name = LineEdit.new()
	_banner_name.max_length = NameRules.UNIT_NAME_MAX
	_banner_name.tooltip_text = "Tap to rename this character"
	_banner_name.expand_to_text_length = true
	_banner_name.custom_minimum_size = Vector2(80, 0)
	_banner_name.add_theme_font_override("font", UiTheme.display_font())
	_banner_name.add_theme_font_size_override("font_size", 34)
	_banner_name.add_theme_color_override("font_color", UiTheme.TEXT)
	var plain := StyleBoxEmpty.new()
	plain.content_margin_left = 0
	plain.content_margin_right = 6
	_banner_name.add_theme_stylebox_override("normal", plain)
	var editing := StyleBoxFlat.new()
	editing.bg_color = Color(0, 0, 0, 0.25)
	editing.border_color = UiTheme.ACCENT
	editing.border_width_bottom = 2
	editing.content_margin_left = 6
	editing.content_margin_right = 6
	_banner_name.add_theme_stylebox_override("focus", editing)
	_banner_name.text_submitted.connect(func(_t: String) -> void: _banner_name.release_focus())
	_banner_name.focus_exited.connect(_commit_name)
	name_row.add_child(_banner_name)
	var pencil := UiKit.icon_button("edit", "Rename", 32)
	pencil.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pencil.pressed.connect(func() -> void:
		_banner_name.grab_focus()
		_banner_name.select_all())
	name_row.add_child(pencil)
	_banner_sub = UiTheme.label("", 14, UiTheme.TEXT_DIM)
	_banner_sub.clip_text = true
	_banner_sub.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_banner_sub.custom_minimum_size.x = 80
	bt.add_child(_banner_sub)
	var outfit := UiKit.outline_button("Outfit", ShopArt.rarity_color(ShopCatalog.Rarity.EPIC))
	outfit.tooltip_text = "Change this character's skin in the Shop"
	outfit.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	outfit.pressed.connect(func() -> void: hub.go("shop", { "tab": "skin", "unit": hub.current_unit }))
	brow.add_child(outfit)
	var to_loadout := Button.new()
	to_loadout.text = "Edit loadout"
	to_loadout.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	UiTheme.style_primary(to_loadout)
	UiTheme.add_press_feedback(to_loadout)
	to_loadout.pressed.connect(func() -> void: hub.go("loadout"))
	brow.add_child(to_loadout)

	var mid := UiKit.hbox(14)
	right.add_child(mid)
	_talent_card = UiKit.card()
	_talent_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.add_child(_talent_card)
	_build_talents(_talent_card)
	_trion_card = UiKit.card()
	_trion_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.add_child(_trion_card)
	_build_trion(_trion_card)

	_slots_card = UiKit.card()
	right.add_child(_slots_card)
	var sbox := UiKit.vbox(10)
	_slots_card.add_child(sbox)
	var shead := UiKit.hbox(8)
	sbox.add_child(shead)
	shead.add_child(UiTheme.caption("Triggers"))
	var hint := UiTheme.label("Main = right hand, Sub = left hand. Tap a slot to change it.", 12, UiTheme.TEXT_FAINT)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	shead.add_child(hint)
	_slots_row = UiKit.hbox(8)
	sbox.add_child(_slots_row)


## The selected character on a Trion stage, with what each hand holds.
func _build_stage(parent: Control) -> void:
	_stage_card = UiKit.card()
	_stage_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(_stage_card)
	var box := UiKit.vbox(6)
	_stage_card.add_child(box)
	_agent = AgentView.new()
	_agent.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_agent.tooltip_text = "Main triggers go in the right hand, Sub triggers in the left. Hover a slot to switch hands."
	box.add_child(_agent)
	var hands := UiKit.hbox(8)
	box.add_child(hands)
	for side in 2:
		var col := UiKit.vbox(2)
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hands.add_child(col)
		var cap := UiTheme.caption("Sub · left hand" if side == 1 else "Main · right hand", UiTheme.TEXT_FAINT, 12)
		var n := UiKit.bold("", 14)
		n.clip_text = true
		n.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		if side == 1:
			cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			n.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		col.add_child(cap)
		col.add_child(n)
		_hand_caps.append(cap)
		_hand_names.append(n)


func _build_talents(card: PanelContainer) -> void:
	var box := UiKit.vbox(10)
	card.add_child(box)
	var head := UiKit.hbox(8)
	box.add_child(head)
	var cap := UiTheme.caption("Talents")
	cap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(cap)
	_talent_left = UiTheme.display_label("", 16, UiTheme.GOOD)
	_talent_left.tooltip_text = "Shared by the whole squad"
	_talent_left.mouse_filter = Control.MOUSE_FILTER_PASS
	head.add_child(_talent_left)
	for stat in Talents.STATS:
		var block := UiKit.vbox(4)
		block.tooltip_text = Talents.HINTS[stat]
		block.mouse_filter = Control.MOUSE_FILTER_PASS
		box.add_child(block)
		var top := UiKit.hbox(6)
		block.add_child(top)
		top.add_child(UiKit.bold(Talents.LABELS[stat], 15))
		var hint := UiTheme.label({ "stamina": "speed", "hp": "durability", "atk": "damage" }[stat], 12, UiTheme.TEXT_FAINT)
		hint.size_flags_vertical = Control.SIZE_SHRINK_END
		top.add_child(hint)
		top.add_child(UiKit.spacer())
		var value := UiTheme.display_label("", 18)
		top.add_child(value)
		var row := UiKit.hbox(8)
		block.add_child(row)
		var minus := _step_button("−", "Take a point back")
		minus.pressed.connect(_on_talent.bind(stat, -1))
		row.add_child(minus)
		var pips := UiKit.hbox(5)
		pips.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pips.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		for i in Talents.MAX_PER_STAT:
			var pip := Panel.new()
			pip.custom_minimum_size = Vector2(10, 12)
			pip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
			pips.add_child(pip)
		row.add_child(pips)
		var plus := _step_button("+", Talents.HINTS[stat])
		plus.pressed.connect(_on_talent.bind(stat, 1))
		row.add_child(plus)
		_talent_rows[stat] = { "minus": minus, "plus": plus, "pips": pips, "value": value }


func _step_button(text: String, tip: String) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.custom_minimum_size = Vector2(44, 40)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 20)
	UiTheme.add_press_feedback(b)
	return b


func _build_trion(card: PanelContainer) -> void:
	var box := UiKit.vbox(10)
	card.add_child(box)
	var head := UiKit.hbox(8)
	box.add_child(head)
	var cap := UiTheme.caption("Trion")
	cap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(cap)
	_trion_total = UiTheme.display_label("", 26)
	head.add_child(_trion_total)
	_trion_bar = UiKit.TrionBar.new(14)
	box.add_child(_trion_bar)
	_legend = GridContainer.new()
	_legend.columns = 2
	_legend.add_theme_constant_override("h_separation", 18)
	_legend.add_theme_constant_override("v_separation", 6)
	box.add_child(_legend)
	_trion_free = UiKit.wrap_label("", 13)
	box.add_child(_trion_free)


func open(opts: Dictionary) -> void:
	_hover_focus = Vector2i(-1, -1)
	super.open(opts)


func refresh() -> void:
	var units := hub.units
	var u := units[hub.current_unit]
	var col := UiTheme.unit_color(u)
	var left := Talents.remaining(units)
	clear(_pool_chip_box)
	_pool_chip_box.add_child(UiKit.chip("%d / %d talent points left" % [left, Talents.POINTS], UiTheme.GOOD if left > 0 else UiTheme.TEXT_DIM))

	clear(_list)
	for i in units.size():
		_list.add_child(_unit_card(i))

	var sb := UiTheme.box(Color(col.r * 0.16 + 0.03, col.g * 0.16 + 0.04, col.b * 0.16 + 0.07, 0.97), Color(col, 0.7), 16, 16)
	sb.shadow_color = Color(col, 0.12)
	sb.shadow_size = 14
	_banner.add_theme_stylebox_override("panel", sb)
	_banner_badge.set_unit(u, hub.current_unit)
	if not _banner_name.has_focus():
		_banner_name.text = u.unit_name
	_banner_name.placeholder_text = TriggerLibrary.default_unit_name(hub.current_unit)
	_banner_sub.text = "%s type · %d / %d Trion · %d HP · %d%% speed · %d ATK" % [
		UiTheme.unit_type_name(u), u.get_total_trion_cost(), u.max_trion_capacity,
		u.base_trion_hp, roundi(u.tempo * 100.0), u.attack_rating]
	_refresh_talents(u, col)
	_refresh_trion(u)
	_refresh_slots(u)
	_refresh_agent()


func stagger_nodes() -> Array:
	var out: Array = _list.get_children()
	out.append_array([_stage_card, _banner, _talent_card, _trion_card, _slots_card])
	return out


func _unit_card(i: int) -> Control:
	var u := hub.units[i]
	var col := UiTheme.unit_color(u)
	var card := UiKit.HoverCard.new(col, UiTheme.SURFACE, 14, 12)
	UiKit.set_unit_strip(card, u)
	card.selected = i == hub.current_unit
	card.pressed.connect(func() -> void:
		if i != hub.current_unit:
			hub.select_unit(i)
			_hover_focus = Vector2i(-1, -1)
			refresh())
	var row := UiKit.hbox(12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(row)
	row.add_child(UiKit.unit_badge(u, 44, i))
	var b := UiKit.vbox(3)
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(b)
	b.add_child(UiTheme.display_label(u.unit_name, 20))
	b.add_child(UiTheme.label("%d HP · %d%% · %d ATK" % [u.base_trion_hp, roundi(u.tempo * 100.0), u.attack_rating], 12, UiTheme.TEXT_DIM))
	var tr := UiKit.hbox(8)
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(tr)
	var bar := UiKit.TrionBar.new(6)
	tr.add_child(bar)
	bar.set_unit(u, false)
	tr.add_child(UiTheme.label("%d / %d T" % [u.get_total_trion_cost(), u.max_trion_capacity], 12, UiTheme.TEXT_DIM))
	return card


func _refresh_talents(u: UnitData, col: Color) -> void:
	var left := Talents.remaining(hub.units)
	_talent_left.text = "%d / %d left" % [left, Talents.POINTS]
	_talent_left.add_theme_color_override("font_color", UiTheme.GOOD if left > 0 else UiTheme.TEXT_DIM)
	for stat in Talents.STATS:
		var row: Dictionary = _talent_rows[stat]
		var pts := Talents.get_points(u, stat)
		var pips := (row["pips"] as HBoxContainer).get_children()
		for i in pips.size():
			var on := i < pts
			(pips[i] as Panel).add_theme_stylebox_override("panel",
				UiTheme.box(col if on else Color(0.12, 0.16, 0.26), Color(0, 0, 0, 0), 4, 0))
		(row["minus"] as Button).disabled = pts <= 0
		(row["plus"] as Button).disabled = not Talents.can_add(hub.units, u, stat)
		match stat:
			"stamina":
				(row["value"] as Label).text = "%d%% speed" % roundi(u.tempo * 100.0)
			"hp":
				(row["value"] as Label).text = "%d HP" % u.base_trion_hp
			"atk":
				(row["value"] as Label).text = "%d ATK" % u.attack_rating


func _refresh_trion(u: UnitData) -> void:
	var total := u.get_total_trion_cost()
	_trion_total.text = "%d / %d" % [total, u.max_trion_capacity]
	_trion_total.add_theme_color_override("font_color", UiTheme.DANGER if total > u.max_trion_capacity else UiTheme.TEXT)
	_trion_bar.set_unit(u, true)
	clear(_legend)
	var parts := UiTheme.trion_by_category(u)
	for cat in UiTheme.CATEGORIES:
		var row := UiKit.hbox(8)
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var dot := Panel.new()
		dot.custom_minimum_size = Vector2(10, 10)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		dot.add_theme_stylebox_override("panel", UiTheme.box(UiTheme.category_color(cat), Color(0, 0, 0, 0), 3, 0))
		row.add_child(dot)
		var n := UiTheme.label(UiTheme.CATEGORY_NAMES[cat], 14, UiTheme.TEXT_DIM)
		n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(n)
		row.add_child(UiKit.bold("%d T" % int(parts[cat]), 14, UiTheme.TEXT if int(parts[cat]) > 0 else UiTheme.TEXT_FAINT))
		_legend.add_child(row)
	var free := u.max_trion_capacity - total
	_trion_free.text = "%d T free. Every equipped trigger spends Trion from this character's capacity." % free if free >= 0 \
		else "%d T over capacity: remove a trigger." % -free


func _refresh_slots(u: UnitData) -> void:
	clear(_slots_row)
	for is_sub in [false, true]:
		if is_sub:
			var sep := VSeparator.new()
			sep.add_theme_constant_override("separation", 10)
			_slots_row.add_child(sep)
		for i in (UnitData.MAX_SUB_SLOTS if is_sub else UnitData.MAX_MAIN_SLOTS):
			_slots_row.add_child(_slot_tile(u, is_sub, i))


func _slot_tile(u: UnitData, is_sub: bool, i: int) -> Control:
	var card := u.get_slot(is_sub, i)
	var cat := UiTheme.category_of(card)
	var col := UiTheme.category_color(cat) if card != null else UiTheme.ACCENT
	var tile := UiKit.HoverCard.new(col, Color(0.05, 0.075, 0.13, 0.95), 12, 6)
	tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tile.custom_minimum_size = Vector2(62, 92)
	tile.tooltip_text = card.describe() if card != null else "Empty %s slot: tap to fill it" % ("sub" if is_sub else "main")
	tile.pressed.connect(func() -> void: hub.go("loadout", { "slot": [is_sub, i] }))
	var focus := Vector2i(1 if is_sub else 0, i)
	tile.mouse_entered.connect(func() -> void: _set_focus(focus))
	tile.mouse_exited.connect(func() -> void:
		if _hover_focus == focus:
			_set_focus(Vector2i(-1, -1)))
	var b := UiKit.vbox(2)
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.alignment = BoxContainer.ALIGNMENT_CENTER
	tile.add_child(b)
	var tag := UiTheme.display_label("%s%d" % ["S" if is_sub else "M", i + 1], 12, UiTheme.TEXT_FAINT)
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.add_child(tag)
	if card != null:
		var ic := UiKit.trigger_icon_rect(card, 34)
		ic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		b.add_child(ic)
		var n := UiTheme.label(card.card_name, 12, UiTheme.TEXT)
		n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		n.clip_text = true
		n.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		b.add_child(n)
		var c := UiTheme.label("%d T" % card.trion_equip_cost, 11, UiTheme.TEXT_DIM)
		c.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.add_child(c)
	else:
		var plus := UiKit.hud_icon_rect("plus", 22, UiTheme.TEXT_FAINT)
		plus.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		b.add_child(plus)
		var e := UiTheme.label("Empty", 12, UiTheme.TEXT_FAINT)
		e.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.add_child(e)
	return tile


## Shows the selected character, holding the hovered slot's trigger.
func _refresh_agent() -> void:
	var u := hub.units[hub.current_unit]
	_agent.set_unit(u, hub.current_unit, _hover_focus)
	var held := _agent.held()
	for side in 2:
		var card := held[side] as TriggerCard
		var name_label := _hand_names[side]
		name_label.text = card.card_name if card != null else "Empty hand"
		name_label.add_theme_color_override("font_color",
			UiTheme.category_color(UiTheme.category_of(card)) if card != null else UiTheme.TEXT_FAINT)
		_hand_caps[side].add_theme_color_override("font_color",
			UiTheme.ACCENT if _hover_focus.x == side else UiTheme.TEXT_FAINT)


func _set_focus(focus: Vector2i) -> void:
	if focus == _hover_focus:
		return
	_hover_focus = focus
	_refresh_agent()


func _on_talent(stat: String, delta: int) -> void:
	var u := hub.units[hub.current_unit]
	if delta > 0 and not Talents.can_add(hub.units, u, stat):
		return
	Talents.set_points(u, stat, Talents.get_points(u, stat) + delta)
	hub.squad_changed()
	var row: Dictionary = _talent_rows[stat]
	UiKit.pop(row["value"] as Control, 1.15)


## Applies the typed name (or explains why not and puts the old one back).
## An empty name goes back to the default ("Unit 2").
func _commit_name() -> void:
	var i := hub.current_unit
	var u := hub.units[i]
	var typed := NameRules.clean(_banner_name.text).strip_edges()
	if typed == "":
		typed = TriggerLibrary.default_unit_name(i)
	if typed == u.unit_name:
		_banner_name.text = u.unit_name
		return
	var err := SquadStore.check_unit_name(hub.units, i, typed)
	if err != "":
		_banner_name.text = u.unit_name
		_flash(err, true)
		UiKit.shake(_banner_name)
		return
	u.unit_name = typed
	hub.squad_changed()
	_flash("Renamed to %s." % typed)


func _save_preset() -> void:
	var err := PresetStore.save_squad("", hub.units)
	_flash(err if err != "" else "Saved as a preset.", err != "")
	hub.squad_changed()


func _flash(text: String, is_error := false) -> void:
	_status.text = text
	_status.add_theme_color_override("font_color", UiTheme.DANGER if is_error else UiTheme.GOOD)
	_status.modulate.a = 1.0
	var tw := _status.create_tween()
	tw.tween_interval(2.4)
	tw.tween_property(_status, "modulate:a", 0.0, 0.5)
