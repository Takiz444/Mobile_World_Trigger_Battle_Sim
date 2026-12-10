class_name LoadoutPage
extends BasePage
## Loadout: the selected character's Trigger Holder. Pick a slot (left),
## browse triggers by category (middle; each card shows what it would do to
## the Trion budget), read the details, see the character holding it (a
## try-on, AgentView) and equip (right). Tap-first so it works the same with
## a finger and a mouse. Shop triggers not bought yet show their price and a
## lock; the detail column unlocks one in place (Wallet) or opens the Shop.

const FILTERS: Array[String] = ["all", "attacker", "shooter", "sniper", "utility"]

var _slot_is_sub := false
var _slot_index := 0
var _picked: TriggerCard
var _filter := 0

var _unit_tabs: UiKit.SegmentedTabs
var _type_box: HBoxContainer
var _trion_label: Label
var _trion_bar: UiKit.TrionBar
var _slot_list: VBoxContainer
var _slot_col: PanelContainer
var _hint: RichTextLabel
var _filter_tabs: UiKit.SegmentedTabs
var _grid: GridContainer
var _browse_col: PanelContainer
var _detail_col: PanelContainer
var _detail_art: PanelContainer
var _detail_icon: TextureRect
var _detail_cat: Label
var _detail_name: Label
var _detail_desc: Label
var _detail_tiles: GridContainer
var _equip: Button
var _remove: Button
var _reason: Label
var _try_cap: Label
var _agent: AgentView


func build() -> void:
	var row := UiKit.hbox(16)
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(row)

	# --- Slots ---------------------------------------------------------------
	_slot_col = UiKit.card(UiTheme.SURFACE, UiTheme.LINE, 16, 14)
	_slot_col.custom_minimum_size = Vector2(300, 0)
	row.add_child(_slot_col)
	var sc := UiKit.vbox(8)
	_slot_col.add_child(sc)
	var names: Array = []
	for u in hub.units:
		names.append(u.unit_name)
	_unit_tabs = UiKit.SegmentedTabs.new(names, UiTheme.ACCENT, 15)
	_unit_tabs.changed.connect(func(i: int) -> void:
		hub.select_unit(i)
		_picked = null
		refresh()
		UiKit.stagger_in(_slot_list.get_children(), 0.025))
	sc.add_child(_unit_tabs)
	_type_box = UiKit.hbox(8)
	sc.add_child(_type_box)
	var trow := UiKit.hbox(8)
	sc.add_child(trow)
	var tcap := UiTheme.caption("Trion")
	tcap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tcap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	trow.add_child(tcap)
	_trion_label = UiTheme.display_label("", 22)
	trow.add_child(_trion_label)
	_trion_bar = UiKit.TrionBar.new(10)
	sc.add_child(_trion_bar)
	_slot_list = UiKit.vbox(5)
	sc.add_child(_slot_list)

	# --- Browse ------------------------------------------------------------------
	_browse_col = UiKit.card(UiTheme.SURFACE, UiTheme.LINE, 16, 14)
	_browse_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_browse_col)
	var bc := UiKit.vbox(10)
	_browse_col.add_child(bc)
	_hint = RichTextLabel.new()
	_hint.bbcode_enabled = true
	_hint.fit_content = true
	_hint.scroll_active = false
	_hint.add_theme_font_size_override("normal_font_size", 15)
	_hint.add_theme_font_override("bold_font", UiTheme.bold_font())
	_hint.add_theme_font_size_override("bold_font_size", 15)
	bc.add_child(_hint)
	_filter_tabs = UiKit.SegmentedTabs.new(["All", "Attacker", "Shooter", "Sniper", "Utility"], UiTheme.ACCENT, 14)
	_filter_tabs.changed.connect(func(i: int) -> void:
		_filter = i
		_refresh_grid()
		UiKit.stagger_in(_grid.get_children(), 0.02))
	bc.add_child(_filter_tabs)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	bc.add_child(scroll)
	_grid = GridContainer.new()
	_grid.columns = 2
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 10)
	_grid.add_theme_constant_override("v_separation", 10)
	scroll.add_child(_grid)
	resized.connect(_fit_columns)

	# --- Detail ---------------------------------------------------------------------
	_detail_col = UiKit.card(UiTheme.SURFACE, UiTheme.LINE, 16, 16)
	_detail_col.custom_minimum_size = Vector2(286, 0)
	row.add_child(_detail_col)
	var dc := UiKit.vbox(10)
	_detail_col.add_child(dc)
	_detail_art = PanelContainer.new()
	_detail_art.custom_minimum_size = Vector2(0, 132)
	dc.add_child(_detail_art)
	_detail_icon = TextureRect.new()
	_detail_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_detail_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_detail_icon.custom_minimum_size = Vector2(96, 96)
	_detail_art.add_child(_detail_icon)
	var title := UiKit.vbox(-4)
	dc.add_child(title)
	_detail_cat = UiTheme.caption("", UiTheme.ACCENT)
	title.add_child(_detail_cat)
	_detail_name = UiTheme.display_label("", 32)
	title.add_child(_detail_name)
	_detail_desc = UiKit.wrap_label("", 13)
	dc.add_child(_detail_desc)
	_detail_tiles = GridContainer.new()
	_detail_tiles.columns = 2
	_detail_tiles.add_theme_constant_override("h_separation", 8)
	_detail_tiles.add_theme_constant_override("v_separation", 8)
	dc.add_child(_detail_tiles)
	_try_cap = UiTheme.caption("", UiTheme.TEXT_FAINT, 12)
	_try_cap.clip_text = true
	_try_cap.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	dc.add_child(_try_cap)
	_agent = AgentView.new()
	_agent.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_agent.tooltip_text = "The character with this trigger in the selected slot's hand"
	dc.add_child(_agent)
	_reason = UiKit.wrap_label("", 13, UiTheme.DANGER)
	_reason.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dc.add_child(_reason)
	_equip = Button.new()
	_equip.custom_minimum_size = Vector2(0, 50)
	UiTheme.style_primary(_equip)
	UiTheme.add_press_feedback(_equip)
	_equip.pressed.connect(_on_equip)
	dc.add_child(_equip)
	_remove = UiKit.outline_button("Remove", UiTheme.DANGER)
	_remove.pressed.connect(_on_remove)
	dc.add_child(_remove)


## Three columns of triggers when the browse area is wide enough. Measured
## from the page (the window sets its width), not from the browse column:
## that one widens with its own columns, so 3 columns could never drop back
## to 2 and the row would push the detail column off screen.
func _fit_columns() -> void:
	var browse := size.x - _slot_col.custom_minimum_size.x - _detail_col.custom_minimum_size.x - 32.0
	_grid.columns = 3 if browse > 560.0 else 2


func open(opts: Dictionary) -> void:
	if opts.has("pick"):
		# From the Shop: show that trigger, in a slot it fits.
		_picked = TriggerLibrary.get_card(str(opts["pick"]))
		if _picked != null and _slot_is_sub and not _picked.is_dual_slot_compatible:
			_slot_is_sub = false
		_filter = 0
	if opts.has("slot"):
		var s: Array = opts["slot"]
		_slot_is_sub = bool(s[0])
		_slot_index = int(s[1])
		_picked = null
	super.open(opts)


func refresh() -> void:
	var u := _unit()
	var names: Array = []
	for each in hub.units:
		names.append(each.unit_name)
	_unit_tabs.set_labels(names)
	_unit_tabs.select(hub.current_unit)
	var col := UiTheme.unit_color(u)
	clear(_type_box)
	_type_box.add_child(UiKit.chip(UiTheme.unit_type_name(u), col))
	var why := UiTheme.label("color = most-held trigger type", 12, UiTheme.TEXT_FAINT)
	why.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_type_box.add_child(why)
	_trion_label.text = "%d / %d" % [u.get_total_trion_cost(), u.max_trion_capacity]
	_trion_bar.set_unit(u, true)
	_refresh_slots(u)
	if _picked == null:
		_picked = u.get_slot(_slot_is_sub, _slot_index)
	_refresh_grid()
	_refresh_detail()


func stagger_nodes() -> Array:
	return [_slot_col, _browse_col, _detail_col]


func _unit() -> UnitData:
	return hub.units[hub.current_unit]


func _refresh_slots(u: UnitData) -> void:
	clear(_slot_list)
	for is_sub in [false, true]:
		var cap := UiTheme.caption("Sub · left hand" if is_sub else "Main · right hand", UiTheme.TEXT_FAINT, 12)
		_slot_list.add_child(cap)
		for i in (UnitData.MAX_SUB_SLOTS if is_sub else UnitData.MAX_MAIN_SLOTS):
			_slot_list.add_child(_slot_row(u, is_sub, i))


func _slot_row(u: UnitData, is_sub: bool, i: int) -> Control:
	var card := u.get_slot(is_sub, i)
	var on := is_sub == _slot_is_sub and i == _slot_index
	var c := UiKit.HoverCard.new(UiTheme.ACCENT, Color(0.05, 0.075, 0.13, 0.95), 10, 6)
	c.selected = on
	c.custom_minimum_size = Vector2(0, 42)
	c.pressed.connect(func() -> void:
		_slot_is_sub = is_sub
		_slot_index = i
		_picked = _unit().get_slot(is_sub, i)
		refresh())
	var row := UiKit.hbox(10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.add_child(row)
	var tag := UiTheme.display_label("%s%d" % ["S" if is_sub else "M", i + 1], 14, UiTheme.ACCENT if on else UiTheme.TEXT_FAINT)
	tag.custom_minimum_size = Vector2(24, 0)
	tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(tag)
	if card == null:
		var e := UiTheme.label("Empty slot", 14, UiTheme.TEXT_FAINT)
		e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		e.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(e)
		return c
	row.add_child(UiKit.trigger_icon_rect(card, 26))
	var n := UiKit.bold(card.card_name, 15)
	n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	n.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(n)
	var cost := UiTheme.display_label("%d T" % card.trion_equip_cost, 16, UiTheme.category_color(UiTheme.category_of(card)))
	cost.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(cost)
	var x := Button.new()
	x.icon = UiTheme.hud_icon("close")
	x.expand_icon = true
	x.flat = true
	x.custom_minimum_size = Vector2(30, 30)
	x.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	x.focus_mode = Control.FOCUS_NONE
	x.tooltip_text = "Remove %s" % card.card_name
	x.add_theme_color_override("icon_normal_color", UiTheme.TEXT_FAINT)
	x.add_theme_color_override("icon_hover_color", UiTheme.DANGER)
	x.pressed.connect(func() -> void:
		_unit().clear_slot(is_sub, i)
		if _slot_is_sub == is_sub and _slot_index == i:
			_picked = null
		hub.squad_changed())
	row.add_child(x)
	return c


func _refresh_grid() -> void:
	var u := _unit()
	var slot_card := u.get_slot(_slot_is_sub, _slot_index)
	_hint.text = "%s [b]%s%d[/b]. Pick a trigger, then equip it." % [
		"Replacing" if slot_card != null else "Filling", "S" if _slot_is_sub else "M", _slot_index + 1]
	clear(_grid)
	var want := FILTERS[_filter]
	for card in TriggerLibrary.all_cards():
		var cat := UiTheme.category_of(card)
		if want != "all" and cat != want:
			continue
		_grid.add_child(_trigger_card(u, card, cat))


func _trigger_card(u: UnitData, card: TriggerCard, cat: String) -> Control:
	var col := UiTheme.category_color(cat)
	var c := UiKit.HoverCard.new(col, Color(0.06, 0.085, 0.15, 0.96), 12, 10)
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.selected = card == _picked
	c.tooltip_text = card.describe()
	c.pressed.connect(func() -> void:
		_picked = card
		for other in _grid.get_children():
			(other as UiKit.HoverCard).selected = other == c
		_refresh_detail())
	var row := UiKit.hbox(10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.add_child(row)
	row.add_child(UiKit.TriggerTile.new(card, 44))
	var b := UiKit.vbox(0)
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(b)
	b.add_child(UiKit.bold(card.card_name, 15))
	var line := UiKit.hbox(6)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(line)
	line.add_child(UiTheme.label("%d T" % card.trion_equip_cost, 13, UiTheme.TEXT_DIM))
	line.add_child(UiKit.spacer())
	var state := _fit(u, card)
	var tag: Label
	if state == "locked":
		var price := CoinCounter.new(int(ShopCatalog.TRIGGERS[card.card_name]["price"]), 16, 14,
			ShopArt.rarity_color(ShopCatalog.Rarity.LEGENDARY))
		price.tooltip_text = "Unlock in the Shop"
		tag = null
		line.add_child(UiKit.hud_icon_rect("lock", 14, UiTheme.TEXT_FAINT))
		line.add_child(price)
	elif state == "main_only":
		tag = UiTheme.label("Main only", 12, UiTheme.TEXT_FAINT)
	elif state == "over":
		tag = UiTheme.label("Over budget", 12, UiTheme.DANGER)
	elif state == "equipped":
		tag = UiTheme.label("Equipped", 12, UiTheme.GOOD)
	else:
		var delta := _delta(u, card)
		tag = UiTheme.display_label(("+%d T" % delta) if delta >= 0 else ("%d T" % delta), 14, UiTheme.TEXT)
	if tag != null:
		line.add_child(tag)
	if state == "main_only" or state == "over":
		c.modulate = Color(1, 1, 1, 0.55)
	elif state == "locked":
		c.modulate = Color(1, 1, 1, 0.8)
	return c


## Whether `card` fits the selected slot: "ok", "equipped", "locked" (not
## bought yet), "main_only", "over".
func _fit(u: UnitData, card: TriggerCard) -> String:
	if u.get_slot(_slot_is_sub, _slot_index) == card:
		return "equipped"
	if not Wallet.owns_trigger(card.card_name):
		return "locked"
	if _slot_is_sub and not card.is_dual_slot_compatible:
		return "main_only"
	if not u.can_assign_slot(card, _slot_is_sub, _slot_index):
		return "over"
	return "ok"


## Trion change if `card` went into the selected slot.
func _delta(u: UnitData, card: TriggerCard) -> int:
	var existing := u.get_slot(_slot_is_sub, _slot_index)
	return card.trion_equip_cost - (existing.trion_equip_cost if existing != null else 0)


func _refresh_detail() -> void:
	var u := _unit()
	var slot_name := "%s%d" % ["S" if _slot_is_sub else "M", _slot_index + 1]
	var slot_card := u.get_slot(_slot_is_sub, _slot_index)
	_remove.visible = slot_card != null
	_remove.text = "Remove %s from %s" % [slot_card.card_name, slot_name] if slot_card != null else ""
	_refresh_try_on(u, slot_card)
	clear(_detail_tiles)
	if _picked == null:
		_detail_art.add_theme_stylebox_override("panel", UiTheme.box(Color(0.05, 0.075, 0.13), UiTheme.LINE, 14, 12))
		_detail_icon.texture = UiTheme.hud_icon("loadout")
		_detail_icon.self_modulate = UiTheme.TEXT_FAINT
		_detail_cat.text = "SLOT %s" % slot_name
		_detail_cat.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
		_detail_name.text = "Empty"
		_detail_desc.text = "Pick a trigger from the list to see what it does and equip it here. %s" % (
			"Sub slots (left hand) only take triggers marked for the off hand." if _slot_is_sub else "Main slots (right hand) take any trigger.")
		_equip.visible = false
		_reason.text = ""
		return
	var cat := UiTheme.category_of(_picked)
	var col := UiTheme.category_color(cat)
	var art := UiTheme.box(Color(col.r * 0.18 + 0.03, col.g * 0.18 + 0.05, col.b * 0.18 + 0.09), Color(col, 0.65), 14, 12)
	art.shadow_color = Color(col, 0.18)
	art.shadow_size = 16
	_detail_art.add_theme_stylebox_override("panel", art)
	_detail_icon.texture = UiTheme.trigger_icon(_picked)
	_detail_icon.self_modulate = Color.WHITE
	UiKit.pop(_detail_icon, 1.08)
	_detail_cat.text = UiTheme.CATEGORY_NAMES[cat].to_upper() + ("  ·  MAIN OR SUB" if _picked.is_dual_slot_compatible else "  ·  MAIN ONLY")
	_detail_cat.add_theme_color_override("font_color", col)
	_detail_name.text = _picked.card_name
	var traits := _picked.trait_text()
	_detail_desc.text = (traits.left(1).to_upper() + traits.substr(1) + ".") if traits != "" else _plain_role(_picked)
	var after := u.get_total_trion_cost() + _delta(u, _picked)
	_detail_tiles.add_child(UiKit.stat_tile("Trion cost", "%d T" % _picked.trion_equip_cost, col))
	_detail_tiles.add_child(UiKit.stat_tile("After equip", "%d T" % after, UiTheme.DANGER if after > u.max_trion_capacity else UiTheme.TEXT))
	_detail_tiles.add_child(UiKit.stat_tile("Action time", "%.1f s" % _picked.action_time if _picked.action_time > 0.0 else "Hold"))
	if _picked.card_type == TriggerCard.CardType.RANGED:
		_detail_tiles.add_child(UiKit.stat_tile("Range", "%.0f m" % _picked.attack_range))
	elif _picked.power > 0:
		_detail_tiles.add_child(UiKit.stat_tile("Power", str(_picked.power)))
	else:
		_detail_tiles.add_child(UiKit.stat_tile("Type", TriggerCard._type_name(_picked.card_type)))
	var fit := _fit(u, _picked)
	_equip.visible = true
	_equip.disabled = fit != "ok"
	_equip.text = ("Equip to %s" % slot_name) if slot_card == null else ("Swap into %s" % slot_name)
	_reason.add_theme_color_override("font_color", UiTheme.DANGER)
	match fit:
		"equipped":
			_equip.text = "Equipped in %s" % slot_name
			_reason.text = ""
		"main_only":
			_reason.text = "%s can't go in a sub slot: pick M1-M4." % _picked.card_name
		"over":
			_reason.text = "Over budget: %d / %d Trion. Free up %d T first." % [after, u.max_trion_capacity, after - u.max_trion_capacity]
		"locked":
			var price := int(ShopCatalog.TRIGGERS[_picked.card_name]["price"])
			_equip.disabled = false
			_equip.text = "Unlock for %d coins" % price
			_reason.text = "" if Wallet.balance() >= price else \
				"You have %d coins: win battles to earn %d more." % [Wallet.balance(), price - Wallet.balance()]
			_reason.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
			if Wallet.balance() < price:
				_equip.text = "Open the Shop"
		_:
			_reason.text = ""


## The character holding the selected slot's hand: with the picked trigger
## in that slot when it isn't equipped yet (and could go there).
func _refresh_try_on(u: UnitData, slot_card: TriggerCard) -> void:
	var hand := "left hand" if _slot_is_sub else "right hand"
	var shown := u
	var trying := _picked != null and _picked != slot_card and _fit(u, _picked) != "main_only"
	if trying:
		shown = PixelAgent.with_slot(u, _slot_is_sub, _slot_index, _picked)
	_agent.set_unit(shown, hub.current_unit, Vector2i(1 if _slot_is_sub else 0, _slot_index))
	_try_cap.text = ("Trying on · %s · %s" if trying else "%s · %s") % [u.unit_name, hand]
	_try_cap.add_theme_color_override("font_color", UiTheme.ACCENT if trying else UiTheme.TEXT_FAINT)


static func _plain_role(card: TriggerCard) -> String:
	match card.card_type:
		TriggerCard.CardType.MELEE:
			return "A close-range blade."
		TriggerCard.CardType.RANGED:
			return "A ranged trigger."
	return "A support trigger."


func _on_equip() -> void:
	var u := _unit()
	if _picked != null and not Wallet.owns_trigger(_picked.card_name):
		var id := ShopCatalog.trigger_id(_picked.card_name)
		if Wallet.cant_buy(id) != "":
			hub.go("shop", { "item": id })
			return
		_equip.disabled = true
		var err := await hub.buy_item(id)
		_equip.disabled = false
		if not is_inside_tree():
			return
		if err != "":
			UiKit.shake(_equip)
			hub.go("shop", { "item": id })
			return
		refresh()
		UiKit.pop(_equip, 1.06)
		return
	if _picked == null or not u.can_assign_slot(_picked, _slot_is_sub, _slot_index):
		UiKit.shake(_equip)
		return
	u.set_slot(_picked, _slot_is_sub, _slot_index)
	hub.squad_changed()
	_advance_to_next_empty()


## After equipping, move to the next empty slot of the same hand (fast fill).
func _advance_to_next_empty() -> void:
	var u := _unit()
	var limit := UnitData.MAX_SUB_SLOTS if _slot_is_sub else UnitData.MAX_MAIN_SLOTS
	for i in limit:
		if u.get_slot(_slot_is_sub, i) == null:
			_slot_index = i
			_picked = null
			refresh()
			return


func _on_remove() -> void:
	_unit().clear_slot(_slot_is_sub, _slot_index)
	_picked = null
	hub.squad_changed()
