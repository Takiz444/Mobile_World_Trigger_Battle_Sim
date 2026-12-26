class_name ShopPage
extends BasePage
## Shop: spend the coins battles pay (ShopCatalog.reward) on new triggers,
## character skins and profile icons. Browse a tab (middle), read the item
## and preview it (right: the trigger's card art and numbers, your character
## wearing the skin on the Trion stage, the icon on your badge), then buy.
## Skins and icons are worn as soon as they're bought; a new trigger goes
## to the Loadout page.
##
## Layout and widgets follow the Loadout page (same cards, tabs and detail
## column), so the Shop reads as part of the base, not a store bolted on.

const KINDS: Array[String] = ["trigger", "skin", "icon"]

var _tab := 0
var _picked: Dictionary = {}

var _coins: CoinCounter
var _status: Label
var _tabs: UiKit.SegmentedTabs
var _grid: GridContainer
var _browse_col: PanelContainer
var _detail_col: PanelContainer
var _preview: PanelContainer
var _preview_slot: CenterContainer
var _rarity: Label
var _name: Label
var _pitch: Label
var _tiles: GridContainer
var _unit_tabs: UiKit.SegmentedTabs
var _agent: AgentView
var _reason: Label
var _buy: Button
var _use: Button


func build() -> void:
	var col := UiKit.vbox(14)
	col.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(col)

	var head := UiKit.hbox(14)
	col.add_child(head)
	var titles := UiKit.vbox(-4)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(titles)
	titles.add_child(UiTheme.display_label("Shop", 40))
	titles.add_child(UiTheme.label("Battles pay coins: win %d · draw %d · loss %d (+%d ranked; practice and friendly %d a day each)." % [
		ShopCatalog.REWARD_WIN, ShopCatalog.REWARD_DRAW, ShopCatalog.REWARD_LOSS, ShopCatalog.RANKED_BONUS,
		Wallet.PRACTICE_DAILY], 14, UiTheme.TEXT_DIM))
	_status = UiTheme.label("", 14, UiTheme.GOOD)
	_status.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_status)
	var purse := UiKit.card(Color(0.05, 0.075, 0.13, 0.96), Color(ShopArt.rarity_color(ShopCatalog.Rarity.LEGENDARY), 0.55), 12, 10)
	purse.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	purse.tooltip_text = "Your coins. Win battles to earn more."
	head.add_child(purse)
	_coins = CoinCounter.new(Wallet.balance(), 32, 28)
	purse.add_child(_coins)

	_tabs = UiKit.SegmentedTabs.new(["Triggers", "Skins", "Profile icons"], UiTheme.ACCENT, 15)
	_tabs.custom_minimum_size = Vector2(480, 0)
	_tabs.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_tabs.changed.connect(func(i: int) -> void:
		_tab = i
		_picked = {}
		refresh()
		UiKit.stagger_in(_grid.get_children(), 0.02))
	col.add_child(_tabs)

	var body := UiKit.hbox(16)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(body)
	_browse_col = UiKit.card(UiTheme.SURFACE, UiTheme.LINE, 16, 14)
	_browse_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(_browse_col)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_browse_col.add_child(scroll)
	_grid = GridContainer.new()
	_grid.columns = 2
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 10)
	_grid.add_theme_constant_override("v_separation", 10)
	scroll.add_child(_grid)
	resized.connect(_fit_columns)

	_detail_col = UiKit.card(UiTheme.SURFACE, UiTheme.LINE, 16, 16)
	_detail_col.custom_minimum_size = Vector2(320, 0)
	body.add_child(_detail_col)
	# Scrolls only on short screens, so the buttons are never cut off.
	var detail_scroll := ScrollContainer.new()
	detail_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_detail_col.add_child(detail_scroll)
	var dc := UiKit.vbox(8)
	dc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	detail_scroll.add_child(dc)
	_preview = PanelContainer.new()
	_preview.custom_minimum_size = Vector2(0, 116)
	dc.add_child(_preview)
	_preview_slot = CenterContainer.new()
	_preview.add_child(_preview_slot)
	_agent = AgentView.new()
	_agent.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_agent.custom_minimum_size = Vector2(0, 190)
	_agent.tooltip_text = "Your character wearing this skin"
	dc.add_child(_agent)
	var title := UiKit.vbox(-4)
	dc.add_child(title)
	_rarity = UiTheme.caption("", UiTheme.ACCENT)
	title.add_child(_rarity)
	_name = UiTheme.display_label("", 30)
	title.add_child(_name)
	_pitch = UiKit.wrap_label("", 13)
	dc.add_child(_pitch)
	_unit_tabs = UiKit.SegmentedTabs.new([], UiTheme.ACCENT, 14)
	_unit_tabs.changed.connect(func(i: int) -> void:
		hub.select_unit(i)
		_refresh_grid()
		_refresh_detail())
	dc.add_child(_unit_tabs)
	_tiles = GridContainer.new()
	_tiles.columns = 2
	_tiles.add_theme_constant_override("h_separation", 8)
	_tiles.add_theme_constant_override("v_separation", 8)
	dc.add_child(_tiles)
	var push := UiKit.spacer(false)
	dc.add_child(push)
	_reason = UiKit.wrap_label("", 13, UiTheme.DANGER)
	_reason.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dc.add_child(_reason)
	_buy = Button.new()
	_buy.custom_minimum_size = Vector2(0, 48)
	_buy.icon = ShopArt.coin_texture()
	_buy.expand_icon = false
	_buy.add_theme_constant_override("icon_max_width", 32)
	UiTheme.style_primary(_buy, ShopArt.rarity_color(ShopCatalog.Rarity.LEGENDARY))
	UiTheme.add_press_feedback(_buy)
	_buy.pressed.connect(_on_buy)
	dc.add_child(_buy)
	_use = UiKit.outline_button("", UiTheme.ACCENT)
	_use.custom_minimum_size = Vector2(0, 42)
	_use.pressed.connect(_on_use)
	dc.add_child(_use)
	Wallet.listen(_on_wallet)


func _on_wallet() -> void:
	if is_inside_tree():
		_coins.set_value(Wallet.balance())


func _fit_columns() -> void:
	var browse := size.x - _detail_col.custom_minimum_size.x - 16.0
	_grid.columns = 3 if browse > 700.0 else 2


## opts: {"tab": 0..2 or a kind name, "item": id, "unit": i (hub.go sets it)}.
func open(opts: Dictionary) -> void:
	if opts.has("tab"):
		var t: Variant = opts["tab"]
		_tab = KINDS.find(t) if t is String else clampi(int(t), 0, KINDS.size() - 1)
		_tab = maxi(0, _tab)
		_picked = {}
	if opts.has("item"):
		_picked = ShopCatalog.item(str(opts["item"]))
		if not _picked.is_empty():
			_tab = maxi(0, KINDS.find(str(_picked["kind"])))
	super.open(opts)


func refresh() -> void:
	_tabs.select(_tab)
	_coins.set_value(Wallet.balance(), false)
	var names: Array = []
	for u in hub.units:
		names.append(u.unit_name)
	_unit_tabs.set_labels(names)
	if _unit_tabs.buttons.size() != names.size():
		_rebuild_unit_tabs(names)
	_unit_tabs.select(hub.current_unit)
	if _picked.is_empty() or str(_picked["kind"]) != KINDS[_tab]:
		var all := ShopCatalog.items(KINDS[_tab])
		_picked = all[0] if not all.is_empty() else {}
	_refresh_grid()
	_refresh_detail()


func stagger_nodes() -> Array:
	return [_browse_col, _detail_col]


func _rebuild_unit_tabs(names: Array) -> void:
	var at := _unit_tabs.get_index()
	var parent := _unit_tabs.get_parent()
	_unit_tabs.queue_free()
	_unit_tabs = UiKit.SegmentedTabs.new(names, UiTheme.ACCENT, 14)
	_unit_tabs.changed.connect(func(i: int) -> void:
		hub.select_unit(i)
		_refresh_grid()
		_refresh_detail())
	parent.add_child(_unit_tabs)
	parent.move_child(_unit_tabs, at)


# --- Browse ----------------------------------------------------------------------

func _refresh_grid() -> void:
	clear(_grid)
	for it in ShopCatalog.items(KINDS[_tab]):
		_grid.add_child(_item_card(it))


func _item_card(it: Dictionary) -> Control:
	var rarity := int(it["rarity"])
	var col := ShopArt.rarity_color(rarity)
	var c := UiKit.HoverCard.new(col, Color(0.06, 0.085, 0.15, 0.96), 12, 10)
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.strip = col
	c.selected = not _picked.is_empty() and str(_picked["id"]) == str(it["id"])
	c.tooltip_text = ShopCatalog.pitch(it)
	c.pressed.connect(func() -> void:
		_picked = it
		for other in _grid.get_children():
			(other as UiKit.HoverCard).selected = other == c
		_refresh_detail())
	var row := UiKit.hbox(12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.add_child(row)
	row.add_child(_thumb(it, 56))
	var b := UiKit.vbox(0)
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(b)
	var n := UiKit.bold(str(it["name"]), 16)
	n.clip_text = true
	n.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	b.add_child(n)
	b.add_child(UiTheme.caption(ShopCatalog.RARITY_NAMES[rarity], col, 11))
	var line := UiKit.hbox(6)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(line)
	if Wallet.owns(str(it["id"])):
		line.add_child(UiTheme.display_label(_owned_word(it), 15, UiTheme.GOOD))
	else:
		var price := CoinCounter.new(int(it["price"]), 16, 16,
			ShopArt.rarity_color(ShopCatalog.Rarity.LEGENDARY) if Wallet.balance() >= int(it["price"]) else UiTheme.TEXT_FAINT)
		line.add_child(price)
	if rarity >= ShopCatalog.Rarity.EPIC:
		c.add_child(_Shimmer.new(col, rarity == ShopCatalog.Rarity.LEGENDARY))
	return c


## "Owned", or "Worn" for a skin / icon in use right now.
func _owned_word(it: Dictionary) -> String:
	match str(it["kind"]):
		"skin":
			if _unit().skin == str(it["key"]):
				return "Worn"
		"icon":
			if Wallet.icon == str(it["key"]):
				return "Worn"
	return "Owned"


## A small picture of an item: the trigger's pixel card art, the selected
## character's face in the skin, or the icon badge.
func _thumb(it: Dictionary, px: float) -> Control:
	match str(it["kind"]):
		"trigger":
			var card := TriggerLibrary.get_card(str(it["key"]))
			var tile := PanelContainer.new()
			var frame := DosStyle.frame_color(card)
			tile.add_theme_stylebox_override("panel", UiTheme.box(Color(0.03, 0.04, 0.08), frame, 8, 4, 2))
			tile.custom_minimum_size = Vector2(px, px)
			tile.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var art := TextureRect.new()
			art.texture = DosStyle.sprite(card.card_name)
			art.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			art.mouse_filter = Control.MOUSE_FILTER_IGNORE
			tile.add_child(art)
			return tile
		"skin":
			var b := UiKit.UnitBadge.new("", UiTheme.CAT_NONE, px)
			b.set_unit(_dressed(str(it["key"])), hub.current_unit)
			return b
		"icon":
			var b := UiKit.UnitBadge.new("", ShopArt.rarity_color(int(it["rarity"])), px)
			b.set_face(ShopArt.icon_texture(str(it["key"])), ShopArt.rarity_color(int(it["rarity"])))
			return b
	return Control.new()


func _unit() -> UnitData:
	return hub.units[hub.current_unit]


## A copy of the selected character wearing skin `key` (the preview).
func _dressed(key: String) -> UnitData:
	return PixelAgent.wearing(_unit(), key)


# --- Detail ----------------------------------------------------------------------

func _refresh_detail() -> void:
	clear(_preview_slot)
	clear(_tiles)
	_reason.text = ""
	if _picked.is_empty():
		return
	var it := _picked
	var kind := str(it["kind"])
	var rarity := int(it["rarity"])
	var col := ShopArt.rarity_color(rarity)
	var owned := Wallet.owns(str(it["id"]))
	_rarity.text = "%s  ·  %s" % [ShopCatalog.RARITY_NAMES[rarity].to_upper(), {"trigger": "TRIGGER", "skin": "SKIN", "icon": "PROFILE ICON"}[kind]]
	_rarity.add_theme_color_override("font_color", col)
	_name.text = str(it["name"])
	_pitch.text = ShopCatalog.pitch(it)
	_unit_tabs.visible = kind == "skin"
	_agent.visible = kind == "skin"
	_preview.visible = kind != "skin"
	var art := UiTheme.box(Color(col.r * 0.14 + 0.03, col.g * 0.14 + 0.05, col.b * 0.14 + 0.09), Color(col, 0.7), 14, 12, 2)
	art.shadow_color = Color(col, 0.22)
	art.shadow_size = 16
	_preview.add_theme_stylebox_override("panel", art)
	match kind:
		"trigger":
			_trigger_detail(TriggerLibrary.get_card(str(it["key"])))
		"skin":
			_agent.set_unit(_dressed(str(it["key"])), hub.current_unit)
		"icon":
			var big := UiKit.UnitBadge.new("", col, 112)
			big.set_face(ShopArt.icon_texture(str(it["key"])), col)
			_preview_slot.add_child(big)
			UiKit.pop(big, 1.06)
	# Buttons: buy when not owned; then the thing to do with it.
	_buy.visible = not owned
	if not owned and Wallet.can_pick(str(it["id"])):
		_buy.text = "  Take it free (level reward)"
		_buy.disabled = false
	elif not owned:
		var why := Wallet.cant_buy(str(it["id"]))
		_buy.text = "  Buy for %s" % CoinCounter._fmt(int(it["price"]))
		_buy.disabled = why != ""
		if why != "":
			_reason.text = "%s Win battles to earn coins." % why
			_reason.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
	_use.visible = true
	_use.disabled = false
	match kind:
		"trigger":
			_use.text = "Equip in Loadout" if owned else "Try it on in Loadout"
		"skin":
			var u := _unit()
			if not owned:
				_use.visible = false
			elif u.skin == str(it["key"]):
				_use.text = "Take off (standard suit)"
			else:
				_use.text = "Wear on %s" % u.unit_name
		"icon":
			if not owned:
				_use.visible = false
			elif Wallet.icon == str(it["key"]):
				_use.text = "Take off (show initials)"
			else:
				_use.text = "Wear as profile icon"


func _trigger_detail(card: TriggerCard) -> void:
	var frame := DosStyle.frame_color(card)
	var tile := PanelContainer.new()
	tile.add_theme_stylebox_override("panel", UiTheme.box(Color(0.02, 0.03, 0.06), frame, 10, 8, 2))
	tile.custom_minimum_size = Vector2(112, 112)
	var art := TextureRect.new()
	art.texture = DosStyle.sprite(card.card_name)
	art.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tile.add_child(art)
	_preview_slot.add_child(tile)
	UiKit.pop(tile, 1.06)
	var traits := card.trait_text()
	if traits != "":
		_pitch.text += "\n" + traits.left(1).to_upper() + traits.substr(1) + "."
	var cat := UiTheme.category_of(card)
	_tiles.add_child(UiKit.stat_tile("Type", UiTheme.CATEGORY_NAMES[cat] if UiTheme.CATEGORY_NAMES.has(cat) else "Utility",
		UiTheme.category_color(cat)))
	_tiles.add_child(UiKit.stat_tile("Trion cost", "%d T" % card.trion_equip_cost))
	_tiles.add_child(UiKit.stat_tile("Action time", "%.1f s" % card.action_time if card.action_time > 0.0 else "Route"))
	if card.card_type == TriggerCard.CardType.RANGED:
		_tiles.add_child(UiKit.stat_tile("Range", "%.0f m" % card.attack_range))
	elif card.card_type == TriggerCard.CardType.MELEE:
		_tiles.add_child(UiKit.stat_tile("Reach", "%.1f m" % card.melee_reach()))
	else:
		_tiles.add_child(UiKit.stat_tile("Slot", "Main or Sub" if card.is_dual_slot_compatible else "Main only"))
	if card.power > 0:
		_tiles.add_child(UiKit.stat_tile("Power", str(card.power)))
	if card.trion_use_cost > 0:
		_tiles.add_child(UiKit.stat_tile("Per use", "%d Trion" % card.trion_use_cost))


# --- Actions ---------------------------------------------------------------------

func _on_buy() -> void:
	if _picked.is_empty():
		return
	var it := _picked
	var free := Wallet.can_pick(str(it["id"]))
	var why := "" if free else Wallet.cant_buy(str(it["id"]))
	if why != "":
		UiKit.shake(_buy)
		_flash(why, true)
		return
	_buy.disabled = true
	_flash("Taking it…" if free else "Buying…")
	var err := await hub.buy_item(str(it["id"]), free)
	_buy.disabled = false
	if not is_inside_tree():
		return
	if err != "":
		UiKit.shake(_buy)
		_flash(err, true)
		refresh()
		return
	_coin_burst(_buy.get_global_rect().get_center())
	match str(it["kind"]):
		"skin":
			_wear_skin(str(it["key"]))
			_flash("%s unlocked and worn by %s!" % [it["name"], _unit().unit_name])
		"icon":
			await hub.wear_icon(str(it["key"]))
			_flash("%s unlocked: it's your profile icon now!" % it["name"])
		_:
			_flash("%s unlocked! Equip it on the Loadout page." % it["name"])
	refresh()
	UiKit.pop(_detail_col, 1.02)


func _on_use() -> void:
	if _picked.is_empty():
		return
	var it := _picked
	match str(it["kind"]):
		"trigger":
			hub.go("loadout", { "pick": str(it["key"]) })
		"skin":
			var key := str(it["key"])
			if _unit().skin == key:
				_wear_skin(ShopCatalog.DEFAULT_SKIN)
				_flash("%s is back in the standard suit." % _unit().unit_name)
			else:
				_wear_skin(key)
				_flash("%s now wears %s." % [_unit().unit_name, it["name"]])
			refresh()
		"icon":
			var key := str(it["key"])
			var err := await hub.wear_icon(ShopCatalog.DEFAULT_ICON if Wallet.icon == key else key)
			if not is_inside_tree():
				return
			_flash(err if err != "" else "Profile icon updated.", err != "")
			refresh()


func _wear_skin(key: String) -> void:
	if not Wallet.owns_skin(key):
		return
	_unit().skin = key
	hub.squad_changed()


func _flash(text: String, is_error := false) -> void:
	_status.text = text
	_status.add_theme_color_override("font_color", UiTheme.DANGER if is_error else UiTheme.GOOD)
	_status.modulate.a = 1.0
	var tw := _status.create_tween()
	tw.tween_interval(2.6)
	tw.tween_property(_status, "modulate:a", 0.0, 0.5)


## A handful of pixel coins spraying up from `at` (global) and falling away.
func _coin_burst(at: Vector2) -> void:
	for i in 10:
		var r := TextureRect.new()
		r.texture = ShopArt.coin_texture()
		r.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		r.size = Vector2(32, 32)
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		r.top_level = true
		add_child(r)
		r.global_position = at - r.size * 0.5
		var ang := -PI * 0.5 + (i - 4.5) * 0.22
		var peak := at + Vector2.from_angle(ang) * (90.0 + (i % 3) * 30.0)
		var tw := r.create_tween()
		tw.tween_property(r, "global_position", peak - r.size * 0.5, 0.28).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(r, "global_position", peak + Vector2(0, 70) - r.size * 0.5, 0.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.parallel().tween_property(r, "modulate:a", 0.0, 0.3)
		tw.tween_callback(r.queue_free)


## A light sweeping across an Epic / Legendary card now and then, with a
## few twinkles on Legendary ones.
class _Shimmer extends Control:
	var color: Color
	var stars := false
	var _t := 0.0

	func _init(c: Color, legendary: bool) -> void:
		color = c
		stars = legendary
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_t = randf() * 3.0

	func _process(delta: float) -> void:
		_t += delta
		queue_redraw()

	func _draw() -> void:
		var period := 3.4 if stars else 4.6
		var k := fmod(_t, period) / 0.9
		if k < 1.0:
			var x := lerpf(-40.0, size.x + 10.0, k)
			var pts := PackedVector2Array([Vector2(x + 14, 0), Vector2(x + 34, 0), Vector2(x + 20, size.y), Vector2(x, size.y)])
			draw_colored_polygon(pts, Color(color.r, color.g, color.b, 0.16 * sin(PI * k)))
		if stars:
			for i in 3:
				var ph := fmod(_t * 0.8 + i * 0.33, 1.0)
				if ph > 0.3:
					continue
				var p := Vector2(size.x * (0.55 + 0.15 * i), size.y * (0.2 + 0.28 * i))
				var s := 2.0 if ph < 0.15 else 1.0
				draw_rect(Rect2(p - Vector2(s, s * 3), Vector2(s * 2, s * 6)), color)
				draw_rect(Rect2(p - Vector2(s * 3, s), Vector2(s * 6, s * 2)), color)
