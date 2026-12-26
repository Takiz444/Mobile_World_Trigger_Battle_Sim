class_name CardDeck
extends Control
## The card collection: every trigger in the game as a real pixel card in a
## scrolling deck, by kind, marked when it is in the squad's loadout, owned or
## still in the Shop. Tapping one holds it up to the light (FoilCard) with its
## numbers and its rules in full.
##
## It opens over any screen (CardDeck.open) on a layer of its own, above the
## menus' palette pass so the foil keeps its colours, and never pauses or
## touches what is under it: in a match the turn clock runs on, and `status`
## keeps showing it.
##
##   Deck     tap / Enter: look at a card; arrows move; Esc or X closes
##   A card   turn it with the finger or the mouse; a flick, the arrows or the
##            arrow keys: next and previous; Back or Esc: the deck again

signal closed

## Above GameStyle.MENU_PALETTE_LAYER, under the scene fade.
const LAYER := 60
const KINDS: Array[String] = ["ALL", "BLADE", "GUN", "SHIELD", "SUPPORT"]
const CARD_SIZE := Vector2(84, 112)
const TILE := Vector2(92, 142)
const HEAD_H := 54.0
const TOUCH := 44.0

var cards: Array[TriggerCard] = []      # the whole deck, by kind
var shown: Array[TriggerCard] = []      # what the filter leaves
var filter := 0
## The card held up, as an index into `shown` (-1: the deck).
var index := -1
## The squad's loadout: card name -> how many carry it.
var carried := {}
## Text for the header while a match goes on (e.g. its clock), or not set.
var status: Callable

var _head: Control
var _title: Label
var _status: Label
var _filters: Array[Button] = []
var _filter_row: HBoxContainer
var _scroll: ScrollContainer
var _grid: GridContainer
var _tiles: Array[Tile] = []
var _cursor := -1                       # tile picked with the keyboard
var _inspect: Control
var _foil: FoilCard
var _prev: Button
var _next: Button
var _info: VBoxContainer
var _info_scroll: ScrollContainer
var _back: Button
var _name: Label
var _kind_line: Label
var _mark: Label
var _facts: GridContainer
var _rules: VBoxContainer


## Opens the deck over `host`'s screen for squad `units`.
static func open(host: Node, units: Array, match_status := Callable()) -> CardDeck:
	var layer := CanvasLayer.new()
	layer.name = "CardDeckLayer"
	layer.layer = LAYER
	var deck := CardDeck.new()
	deck.name = "CardDeck"
	deck.status = match_status
	deck.carried = count_carried(units)
	layer.add_child(deck)
	host.add_child(layer)
	return deck


## Takes the deck away again.
func close() -> void:
	closed.emit()
	(get_parent() if get_parent() is CanvasLayer else self).queue_free()


static func count_carried(units: Array) -> Dictionary:
	var out := {}
	for u: UnitData in units:
		for c: TriggerCard in u.main_trigger_slots + u.sub_trigger_slots:
			if c != null:
				out[c.card_name] = int(out.get(c.card_name, 0)) + 1
	return out


## Which of KINDS a card is (1..4), the same grouping as its foil.
static func kind_of(c: TriggerCard) -> int:
	return FoilCard.foil_of(c) + 1


# --- Build -------------------------------------------------------------------------

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = DosStyle.theme()
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	for kind in range(1, KINDS.size()):
		for c in TriggerLibrary.all_cards():
			if kind_of(c) == kind:
				cards.append(c)
	var back := ColorRect.new()
	back.color = DosStyle.c(DosStyle.BLACK)
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(back)
	_build_head()
	_build_deck()
	_build_inspect()
	show_kind(0)
	resized.connect(_layout)
	_layout()


func _build_head() -> void:
	_head = Panel.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = DosStyle.PANEL
	sb.border_color = DosStyle.LINE
	sb.border_width_bottom = 3
	_head.add_theme_stylebox_override("panel", sb)
	add_child(_head)
	_back = _button("◀ DECK")
	_back.pressed.connect(func() -> void: inspect(-1))
	_head.add_child(_back)
	_title = _label(2, DosStyle.TEXT)
	_head.add_child(_title)
	_status = _label(1, DosStyle.ACTIVE)
	_head.add_child(_status)
	var x := _button("✕")
	x.name = "Close"
	x.pressed.connect(close)
	_head.add_child(x)


func _build_deck() -> void:
	_filter_row = HBoxContainer.new()
	_filter_row.add_theme_constant_override("separation", 4)
	add_child(_filter_row)
	for k in KINDS.size():
		var b := _button(KINDS[k], 3)
		b.toggle_mode = true
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(show_kind.bind(k))
		_filter_row.add_child(b)
		_filters.append(b)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(_scroll)
	var pad := MarginContainer.new()
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pad.mouse_filter = Control.MOUSE_FILTER_PASS
	for m in ["margin_top", "margin_bottom"]:
		pad.add_theme_constant_override(m, 10)
	_scroll.add_child(pad)
	_grid = GridContainer.new()
	_grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_grid.mouse_filter = Control.MOUSE_FILTER_PASS
	_grid.add_theme_constant_override("h_separation", 2)
	_grid.add_theme_constant_override("v_separation", 8)
	pad.add_child(_grid)


func _build_inspect() -> void:
	_inspect = Control.new()
	_inspect.visible = false
	add_child(_inspect)
	_foil = FoilCard.new()
	_foil.flicked.connect(turn)
	_inspect.add_child(_foil)
	_prev = _button("◀")
	_prev.pressed.connect(turn.bind(-1))
	_inspect.add_child(_prev)
	_next = _button("▶")
	_next.pressed.connect(turn.bind(1))
	_inspect.add_child(_next)
	_info_scroll = ScrollContainer.new()
	_info_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_inspect.add_child(_info_scroll)
	_info = VBoxContainer.new()
	_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_info.mouse_filter = Control.MOUSE_FILTER_PASS
	_info.add_theme_constant_override("separation", 8)
	_info_scroll.add_child(_info)
	_name = _label(3, DosStyle.ACTIVE)
	_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info.add_child(_name)
	_kind_line = _label(1, DosStyle.LINE)
	_info.add_child(_kind_line)
	_mark = _label(1, DosStyle.GOOD)
	_info.add_child(_mark)
	_facts = GridContainer.new()
	_facts.columns = 3
	_facts.mouse_filter = Control.MOUSE_FILTER_PASS
	_facts.add_theme_constant_override("h_separation", 6)
	_facts.add_theme_constant_override("v_separation", 6)
	_info.add_child(_facts)
	_rules = VBoxContainer.new()
	_rules.mouse_filter = Control.MOUSE_FILTER_PASS
	_rules.add_theme_constant_override("separation", 10)
	_info.add_child(_rules)


func _button(text: String, side := 8) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(TOUCH, TOUCH)
	b.add_theme_font_size_override("font_size", DosStyle.px(2))
	for state in ["normal", "hover", "pressed", "hover_pressed"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = { "normal": DosStyle.PANEL, "hover": DosStyle.c(DosStyle.LBLUE), "pressed": DosStyle.ACTIVE, "hover_pressed": DosStyle.ACTIVE }[state]
		sb.border_color = DosStyle.LINE
		sb.set_border_width_all(2)
		sb.content_margin_left = side
		sb.content_margin_right = side
		b.add_theme_stylebox_override(state, sb)
	for state in ["font_pressed_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(state, DosStyle.INK)
	return b


func _label(scale_px: int, color: Color) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", DosStyle.px(scale_px))
	l.add_theme_color_override("font_color", color)
	l.add_theme_constant_override("shadow_offset_x", scale_px)
	l.add_theme_constant_override("shadow_offset_y", scale_px)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## Upright: the card over its text. Wide: side by side.
func _layout() -> void:
	var w := size.x
	var h := size.y
	_head.position = Vector2.ZERO
	_head.size = Vector2(w, HEAD_H)
	_back.position = Vector2(4, 4)
	(_head.get_node("Close") as Control).position = Vector2(w - TOUCH - 4, 4)
	_title.position = Vector2(0, 10 if status.is_valid() else 17)
	_title.size = Vector2(w, 18)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.position = Vector2(0, 33)
	_status.size = Vector2(w, 10)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var row_w := minf(w - 8.0, 560.0)
	_filter_row.position = Vector2((w - row_w) * 0.5, HEAD_H + 6)
	_filter_row.size = Vector2(row_w, TOUCH)
	var top := HEAD_H + TOUCH + 12
	_scroll.position = Vector2(0, top)
	_scroll.size = Vector2(w, h - top)
	_grid.columns = maxi(1, int((w - 10.0) / (TILE.x + 2.0)))
	_inspect.position = Vector2(0, HEAD_H)
	_inspect.size = Vector2(w, h - HEAD_H)
	var room := _inspect.size
	var stage := Rect2(Vector2.ZERO, room)
	var text := Rect2(Vector2.ZERO, room)
	if h > w:
		stage.size.y = clampf(room.y * 0.49, 150.0, 640.0)
		text = Rect2(12, stage.size.y + 4, w - 24, room.y - stage.size.y - 8)
	else:
		stage.size.x = room.x * 0.5
		var tw := minf(room.x * 0.5 - 40.0, 560.0)
		text = Rect2(stage.size.x + 10, 24, tw, room.y - 36)
	_foil.position = stage.position
	_foil.size = stage.size
	_prev.size = Vector2(TOUCH, 72)
	_next.size = _prev.size
	var card_w := FoilCard.CARD.x * _foil.pixel_size()
	var side := minf((stage.size.x - card_w) * 0.5 - TOUCH - 10.0, 60.0)
	side = maxf(4.0, (stage.size.x - card_w) * 0.5 - TOUCH - 10.0 - side)
	_prev.position = Vector2(side, stage.size.y * 0.5 - 36)
	_next.position = Vector2(stage.size.x - side - TOUCH, _prev.position.y)
	_info_scroll.position = text.position
	_info_scroll.size = text.size


# --- Deck --------------------------------------------------------------------------

## Leaves only the cards of kind `k` (an index into KINDS; 0 = all).
func show_kind(k: int) -> void:
	filter = clampi(k, 0, KINDS.size() - 1)
	shown = cards.filter(func(c: TriggerCard) -> bool: return filter == 0 or kind_of(c) == filter)
	for i in _filters.size():
		_filters[i].set_pressed_no_signal(i == filter)
	for t in _tiles:
		_grid.remove_child(t)
		t.queue_free()
	_tiles.clear()
	_cursor = -1
	for i in shown.size():
		var t := Tile.new(shown[i], i, mark_of(shown[i]))
		t.face.tapped.connect(func(_c: TriggerCard) -> void: inspect(i))
		_grid.add_child(t)
		_tiles.append(t)
	_scroll.scroll_vertical = 0
	index = -1
	_show_side()


## What is said under a card: { text, color }.
func mark_of(c: TriggerCard) -> Dictionary:
	var n := int(carried.get(c.card_name, 0))
	if n > 0:
		return { "text": "SQUAD" if n == 1 else "SQUAD x%d" % n, "color": DosStyle.ACTIVE }
	if Wallet.owns_trigger(c.card_name):
		return { "text": "OWNED", "color": DosStyle.GOOD }
	return { "text": "SHOP %d" % int(ShopCatalog.TRIGGERS[c.card_name]["price"]), "color": DosStyle.DIM }


func _process(_delta: float) -> void:
	if status.is_valid():
		_status.text = str(status.call()).to_upper()
	if _inspect.visible:
		return
	# Cards out of view hold still.
	var from := float(_scroll.scroll_vertical) - TILE.y
	var to := from + _scroll.size.y + TILE.y * 2.0
	for t in _tiles:
		t.face.set_process(t.position.y > from and t.position.y < to)


func _move_cursor(by: int) -> void:
	if _tiles.is_empty():
		return
	_cursor = 0 if _cursor < 0 else clampi(_cursor + by, 0, _tiles.size() - 1)
	for i in _tiles.size():
		_tiles[i].picked = i == _cursor
	_scroll.ensure_control_visible(_tiles[_cursor])


# --- One card ------------------------------------------------------------------------

## Holds up card `i` of the shown ones; -1 goes back to the deck. `from`: the
## side it turns in from.
func inspect(i: int, from := 0) -> void:
	index = i if i >= 0 and i < shown.size() else -1
	_show_side()
	if index < 0:
		return
	var c := shown[index]
	_foil.show_card(c, from)
	_name.text = c.card_name.to_upper()
	var sort := "%s · %s" % [KINDS[kind_of(c)], c.role.to_upper()]
	if ShopCatalog.is_shop_trigger(c.card_name):
		sort += " · %s" % str(ShopCatalog.RARITY_NAMES[int(ShopCatalog.TRIGGERS[c.card_name]["rarity"])]).to_upper()
	_kind_line.text = sort
	var mark := mark_of(c)
	_mark.text = "OWNED"
	if carried.has(c.card_name):
		_mark.text = "IN YOUR SQUAD'S LOADOUT"
	elif not Wallet.owns_trigger(c.card_name):
		_mark.text = "IN THE SHOP FOR %d COINS" % int(ShopCatalog.TRIGGERS[c.card_name]["price"])
	_mark.add_theme_color_override("font_color", mark["color"])
	BasePage.clear(_facts)
	for f in facts(c):
		_facts.add_child(_fact(f[0], f[1]))
	BasePage.clear(_rules)
	for line in rules(c):
		var l := _label(2, DosStyle.TEXT)
		l.text = line
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.add_theme_constant_override("line_spacing", 4)
		_rules.add_child(l)
	if ShopCatalog.is_shop_trigger(c.card_name):
		_rules.get_child(-1).add_theme_color_override("font_color", DosStyle.DIM)
	_info_scroll.scroll_vertical = 0


## The next (1) or previous (-1) card, round and round.
func turn(by: int) -> void:
	if index >= 0 and not shown.is_empty():
		inspect(posmod(index + by, shown.size()), by)


func _show_side() -> void:
	var one := index >= 0
	_inspect.visible = one
	_scroll.visible = not one
	_filter_row.visible = not one
	_back.visible = one
	_title.text = "%d / %d" % [index + 1, shown.size()] if one else "CARDS · %d" % shown.size()


## The numbers of a card, as read from it: [[name, value], ...].
static func facts(c: TriggerCard) -> Array:
	var out: Array = [["EQUIP", "%d TRION" % c.trion_equip_cost]]
	out.append(["EACH USE", "%d TRION" % c.trion_use_cost if c.trion_use_cost > 0 else "FREE"])
	var time := "%.1f S" % c.action_time
	if c.action_time <= 0.0:
		time = "AS HELD" if c.card_type == TriggerCard.CardType.SHIELD else "BY ROUTE"
	out.append(["TIME", time])
	if c.power > 0:
		out.append(["HIT", str(TurnEngine.hit_damage(TriggerLibrary.STANDARD_RATING + c.power, 0.0))])
	if c.card_type == TriggerCard.CardType.RANGED:
		out.append(["RANGE", "%.0f M" % c.attack_range])
	elif c.card_type == TriggerCard.CardType.MELEE:
		out.append(["REACH", "%.1f M" % c.melee_reach()])
	out.append(["SLOT", "MAIN/SUB" if c.is_dual_slot_compatible else "MAIN"])
	return out


## The rules in full, one each, and the Shop's line about it last.
static func rules(c: TriggerCard) -> Array[String]:
	var lines: Array[String] = []
	for part in c.trait_text().split(" · ", false):
		lines.append("%s%s." % [part.left(1).to_upper(), part.substr(1)])
	if lines.is_empty():
		lines.append("No special rule: it does what its numbers say.")
	if ShopCatalog.is_shop_trigger(c.card_name):
		lines.append(str(ShopCatalog.TRIGGERS[c.card_name]["pitch"]))
	return lines


func _fact(what: String, value: String) -> Control:
	var box := PanelContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.mouse_filter = Control.MOUSE_FILTER_PASS
	var sb := StyleBoxFlat.new()
	sb.bg_color = DosStyle.PANEL
	sb.border_color = DosStyle.c(DosStyle.LBLUE)
	sb.set_border_width_all(2)
	sb.set_content_margin_all(7)
	box.add_theme_stylebox_override("panel", sb)
	var col := VBoxContainer.new()
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override("separation", 5)
	box.add_child(col)
	for l in [[what, 1, DosStyle.DIM], [value, 1 if value.length() > 8 else 2, DosStyle.TEXT]]:
		var label := _label(l[1], l[2])
		label.text = l[0]
		label.custom_minimum_size.y = 16.0 if l[0] == value else 0.0
		col.add_child(label)
	return box


# --- Keys --------------------------------------------------------------------------

func _input(ev: InputEvent) -> void:
	if not (ev is InputEventKey or ev is InputEventJoypadButton) or not ev.is_pressed():
		return
	if ev.is_action("ui_cancel"):
		if index >= 0:
			inspect(-1)
		else:
			close()
	elif index >= 0:
		if ev.is_action("ui_left"):
			turn(-1)
		elif ev.is_action("ui_right"):
			turn(1)
		elif ev.is_action("ui_up") or ev.is_action("ui_down"):
			_info_scroll.scroll_vertical += 40 if ev.is_action("ui_down") else -40
	elif ev.is_action("ui_left"):
		_move_cursor(-1)
	elif ev.is_action("ui_right"):
		_move_cursor(1)
	elif ev.is_action("ui_up"):
		_move_cursor(-_grid.columns)
	elif ev.is_action("ui_down"):
		_move_cursor(_grid.columns)
	elif ev.is_action("ui_accept") and _cursor >= 0:
		inspect(_cursor)
	# No key gets through to the screen underneath.
	if is_inside_tree():
		get_viewport().set_input_as_handled()


## One card of the deck with its mark under it.
class Tile extends Control:
	var face := PixelCard.new()
	var mark := {}
	var picked := false:
		set(v):
			picked = v
			queue_redraw()

	func _init(c: TriggerCard, i: int, m: Dictionary) -> void:
		mark = m
		custom_minimum_size = TILE
		mouse_filter = Control.MOUSE_FILTER_PASS
		face.card = c
		face.slot = i
		face.tap_enabled = true
		# Drags and the wheel go on to the scrolling deck.
		face.mouse_filter = Control.MOUSE_FILTER_PASS
		face.position = Vector2((TILE.x - CARD_SIZE.x) * 0.5, 8)
		face.size = CARD_SIZE
		add_child(face)

	func _draw() -> void:
		if picked:
			draw_rect(Rect2(Vector2.ZERO, TILE).grow(-1.0), DosStyle.ACTIVE, false, 2.0)
		DosStyle.draw_text(self, Vector2(0, TILE.y - 5), str(mark["text"]), 1, mark["color"], TILE.x, HORIZONTAL_ALIGNMENT_CENTER)
