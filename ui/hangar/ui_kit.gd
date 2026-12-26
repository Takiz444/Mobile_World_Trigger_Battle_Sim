class_name UiKit
extends RefCounted
## Building blocks for the pre-battle screens (the base): unit badges,
## trigger tiles, the category-colored Trion bar, segmented tabs, hoverable
## cards, and the small entrance / feedback animations they share.
## Everything is drawn in code (no scenes), like the rest of the UI.


## The menus are laid out for a phone held upright (HangarUI decides).
static var portrait := false


# --- Cards and text ----------------------------------------------------------

## A surface panel; returns the PanelContainer (add one child to it).
static func card(fill: Color = UiTheme.SURFACE, edge: Color = UiTheme.LINE, radius: int = 16,
		margin: int = 18) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := UiTheme.box(fill, edge, radius, mini(margin, 10) if portrait else margin)
	sb.shadow_color = Color(0, 0, 0, 0.28)
	sb.shadow_size = 10
	sb.shadow_offset = Vector2(0, 4)
	p.add_theme_stylebox_override("panel", sb)
	return p


static func vbox(sep: int = 8) -> VBoxContainer:
	var b := VBoxContainer.new()
	b.add_theme_constant_override("separation", sep)
	return b


## Side by side on a wide screen, one under the other on an upright phone.
static func flow_box(sep: int) -> BoxContainer:
	var b := BoxContainer.new()
	b.vertical = portrait
	b.add_theme_constant_override("separation", sep)
	return b


static func hbox(sep: int = 8) -> HBoxContainer:
	var b := HBoxContainer.new()
	b.add_theme_constant_override("separation", sep)
	return b


static func spacer(horizontal := true) -> Control:
	var c := Control.new()
	if horizontal:
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	else:
		c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


static func wrap_label(text: String, size: int = 14, color: Color = UiTheme.TEXT_DIM) -> Label:
	var l := UiTheme.label(text, size, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = 40
	return l


static func bold(text: String, size: int = 16, color: Color = UiTheme.TEXT) -> Label:
	var l := UiTheme.label(text, size, color)
	l.add_theme_font_override("font", UiTheme.bold_font())
	return l


## A small tinted pill ("ATTACKER", "IN USE").
static func chip(text: String, color: Color, filled := false) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := UiTheme.box(Color(color.r, color.g, color.b, 0.95 if filled else 0.14),
		Color(color.r, color.g, color.b, 0.0 if filled else 0.45), 8, 0)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 1
	sb.content_margin_bottom = 1
	p.add_theme_stylebox_override("panel", sb)
	var l := UiTheme.display_label(text.to_upper(), 12, UiTheme.BG_DEEP if filled else color, 1)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	p.add_child(l)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


## "Format / 3 v 3" info tile.
static func stat_tile(caption_text: String, value: String, value_color: Color = UiTheme.TEXT) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UiTheme.box(UiTheme.SURFACE_HI, Color(0, 0, 0, 0), 10, 10))
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var b := vbox(0)
	p.add_child(b)
	b.add_child(UiTheme.label(caption_text, 12, UiTheme.TEXT_DIM))
	b.add_child(UiTheme.display_label(value, 20, value_color))
	return p


## A flat text button in the accent color ("Edit squad").
static func link_button(text: String, color: Color = UiTheme.ACCENT, size: int = 15) -> Button:
	var b := Button.new()
	b.text = text
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_override("font", UiTheme.bold_font())
	b.add_theme_font_size_override("font_size", size)
	for c in ["font_color", "font_focus_color"]:
		b.add_theme_color_override(c, color)
	b.add_theme_color_override("font_hover_color", color.lightened(0.25))
	b.add_theme_color_override("font_pressed_color", color.darkened(0.2))
	return b


## A secondary button outlined in `color` (Cancel search, Decline).
static func outline_button(text: String, color: Color) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var states := {
		"normal": Color(color.r, color.g, color.b, 0.04),
		"hover": Color(color.r, color.g, color.b, 0.14),
		"pressed": Color(color.r, color.g, color.b, 0.22),
		"disabled": Color(0, 0, 0, 0),
	}
	for s in states:
		var sb := UiTheme.box(states[s], Color(color.r, color.g, color.b, 0.3 if s == "disabled" else 0.85), 12, 12)
		sb.content_margin_left = 18
		sb.content_margin_right = 18
		b.add_theme_stylebox_override(s, sb)
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(c, color)
	b.add_theme_font_override("font", UiTheme.bold_font())
	b.add_theme_font_size_override("font_size", 16)
	return b


## A square button showing a HUD icon.
static func icon_button(icon_name: String, tip: String, size: float = 44.0) -> Button:
	var b := Button.new()
	b.icon = UiTheme.hud_icon(icon_name)
	b.expand_icon = true
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.tooltip_text = tip
	b.custom_minimum_size = Vector2(size, size)
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for s in ["normal", "hover", "pressed", "disabled"]:
		var sb := UiTheme.box(UiTheme.SURFACE_HI if s != "hover" else UiTheme.BUTTON_HOVER, UiTheme.LINE, 10, 10)
		b.add_theme_stylebox_override(s, sb)
	b.add_theme_color_override("icon_normal_color", UiTheme.TEXT_DIM)
	b.add_theme_color_override("icon_hover_color", Color.WHITE)
	b.add_theme_color_override("icon_pressed_color", UiTheme.ACCENT)
	return b


## A big primary call to action in the display face (BATTLE / ACCEPT).
## Returns the Button; `sub` is the small line under the title.
static func hero_button(title: String, sub: String, color: Color = UiTheme.ACCENT) -> HeroButton:
	return HeroButton.new(title, sub, color)


## A badge showing unit `u`: its character headshot (PixelAgent) in a ring of
## its color (split on a tie). `variant`: its squad position (hair), or -1 to
## look it up.
static func unit_badge(u: UnitData, px: float = 44.0, variant: int = -1) -> UnitBadge:
	var b := UnitBadge.new("", UiTheme.CAT_NONE, px)
	b.set_unit(u, variant)
	return b


## Gives a HoverCard unit `u`'s color edge (split on a tie).
static func set_unit_strip(card: HoverCard, u: UnitData) -> void:
	card.strip_colors = UiTheme.unit_colors(u)
	card.strip = UiTheme.unit_color(u)


static func trigger_icon_rect(card: TriggerCard, px: float) -> TextureRect:
	var r := TextureRect.new()
	r.texture = UiTheme.trigger_icon(card)
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.custom_minimum_size = Vector2(px, px)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


static func hud_icon_rect(icon_name: String, px: float, color: Color = UiTheme.TEXT_DIM) -> TextureRect:
	var r := TextureRect.new()
	r.texture = UiTheme.hud_icon(icon_name)
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.custom_minimum_size = Vector2(px, px)
	r.self_modulate = color
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return r


## The 8-slot strip (4 main | 4 sub) of a unit's triggers.
static func trigger_strip(u: UnitData, tile: float = 34.0) -> HBoxContainer:
	var row := hbox(3 if portrait else 5)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for i in UnitData.MAX_MAIN_SLOTS:
		row.add_child(TriggerTile.new(u.get_slot(false, i), tile))
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(8, 0)
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(gap)
	for i in UnitData.MAX_SUB_SLOTS:
		row.add_child(TriggerTile.new(u.get_slot(true, i), tile))
	return row


# --- Animation ----------------------------------------------------------------

## Fades and lifts `nodes` in one after another (a page or list appearing).
static func stagger_in(nodes: Array, step: float = 0.045, start: float = 0.0) -> void:
	var i := 0
	for n in nodes:
		var c := n as CanvasItem
		if c == null or not c.is_inside_tree():
			continue
		c.modulate.a = 0.0
		var tw := c.create_tween().set_parallel(true)
		tw.tween_property(c, "modulate:a", 1.0, 0.28).set_delay(start + step * i)
		if c is Control:
			var ctl := c as Control
			ctl.pivot_offset = Vector2(ctl.size.x * 0.5, ctl.size.y)
			ctl.scale = Vector2(0.97, 0.97)
			tw.tween_property(ctl, "scale", Vector2.ONE, 0.36).set_delay(start + step * i) \
				.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		i += 1


## A quick scale "pop" (a value changed, a pip filled).
static func pop(c: Control, amount: float = 1.12) -> void:
	if c == null or not c.is_inside_tree():
		return
	c.pivot_offset = c.size * 0.5
	var tw := c.create_tween()
	tw.tween_property(c, "scale", Vector2(amount, amount), 0.07)
	tw.tween_property(c, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## A short side-to-side shake (a refused action: over budget).
static func shake(c: Control) -> void:
	if c == null or not c.is_inside_tree():
		return
	var tw := c.create_tween()
	for dx in [7.0, -6.0, 4.0, -2.0, 0.0]:
		tw.tween_property(c, "position:x", c.position.x + dx, 0.04)


# --- Widgets ------------------------------------------------------------------

## A unit's round badge: the character's headshot (or initials / "?") in a
## ring of the unit's color. Dashed for an enemy whose loadout is hidden.
class UnitBadge extends Control:
	var color := UiTheme.CAT_NONE
	## Several colors on a category tie: the ring is split between them.
	var colors: Array[Color] = []
	var text := ""
	## The character's face (PixelAgent.headshot); drawn instead of `text`.
	var face: Texture2D
	var dashed := false
	var glow := 0.0:
		set(v):
			glow = v
			queue_redraw()

	func _init(t: String, c: Color, px: float = 44.0, is_dashed := false) -> void:
		text = t
		color = c
		dashed = is_dashed
		custom_minimum_size = Vector2(px, px)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_look(t: String, c: Color) -> void:
		text = t
		color = c
		colors = []
		face = null
		queue_redraw()

	## Shows unit `u`: its headshot in its color(s). `variant`: its squad
	## position (hair), or -1 to look it up.
	func set_unit(u: UnitData, variant: int = -1) -> void:
		text = UiTheme.initials(u.unit_name)
		colors = UiTheme.unit_colors(u)
		color = UiTheme.mix_colors(colors)
		face = PixelAgent.headshot(u, variant)
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		tooltip_text = "%s · %s" % [u.unit_name, UiTheme.unit_type_name(u)]
		queue_redraw()

	## A picture (a profile icon, ShopArt.icon_texture) in a ring of `c`;
	## null falls back to the text.
	func set_face(tex: Texture2D, c: Color) -> void:
		face = tex
		color = c
		colors = []
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		queue_redraw()

	## An enemy known only by its type: "?" in a dashed ring of its
	## category color(s) (split on a tie).
	func set_colors(cols: Array[Color], t: String = "?") -> void:
		text = t
		face = null
		colors = cols.duplicate()
		color = UiTheme.mix_colors(colors)
		queue_redraw()

	func _draw() -> void:
		var r := minf(size.x, size.y) * 0.5
		var c := size * 0.5
		if glow > 0.0:
			for i in 4:
				draw_circle(c, r + 2.0 + i * 3.0, Color(color.r, color.g, color.b, 0.07 * glow))
		draw_circle(c, r - 1.0, Color(color.r * 0.22, color.g * 0.22, color.b * 0.22 + 0.04, 1.0))
		if face != null:
			# Whole-pixel scale when big enough to matter (2x and up), else
			# fill the ring.
			var inner := (r - 2.5) * 2.0
			var k := floorf(inner / face.get_width())
			var side := k * face.get_width() if k >= 2.0 else inner
			draw_texture_rect(face, Rect2(c - Vector2(side, side) * 0.5, Vector2(side, side)), false)
		if dashed:
			var n := 16
			for i in n:
				var a0 := TAU * i / n
				var col := colors[i * colors.size() / n] if colors.size() > 1 else color
				draw_arc(c, r - 1.5, a0, a0 + TAU / n * 0.55, 6, col, 2.0, true)
		elif colors.size() > 1:
			# Split ring: each tied category gets an equal arc (top-left first).
			var seg := TAU / colors.size()
			for i in colors.size():
				var a0 := -PI * 0.75 + seg * i
				draw_arc(c, r - 1.5, a0, a0 + seg, 32, colors[i], 2.6, true)
		else:
			draw_arc(c, r - 1.5, 0.0, TAU, 48, color, 2.2, true)
		if face != null:
			return
		var f := UiTheme.display_font()
		var fs := int(r * 0.78)
		var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var asc := f.get_ascent(fs)
		var desc := f.get_descent(fs)
		draw_string(f, Vector2(c.x - w * 0.5, c.y + (asc - desc) * 0.5), text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, fs, color)


## One trigger slot: the trigger's icon on a tile tinted by its category,
## or a dashed outline when empty.
class TriggerTile extends Control:
	var card: TriggerCard
	var _tex: Texture2D

	func _init(c: TriggerCard, px: float = 34.0) -> void:
		card = c
		_tex = UiTheme.trigger_icon(c)
		custom_minimum_size = Vector2(px, px)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_PASS
		if c != null:
			tooltip_text = "%s · %d T" % [c.card_name, c.trion_equip_cost]

	func _draw() -> void:
		var rect := Rect2(Vector2.ZERO, size)
		var radius := int(size.x * 0.22)
		if card == null:
			UiKit.draw_dashed_rect(self, rect.grow(-1.0), Color(UiTheme.LINE, 0.9), radius)
			return
		var col := UiTheme.category_color(UiTheme.category_of(card))
		var sb := UiTheme.box(Color(col.r * 0.12 + 0.05, col.g * 0.12 + 0.07, col.b * 0.12 + 0.12), Color(col, 0.28), radius, 0)
		draw_style_box(sb, rect)
		if _tex != null:
			draw_texture_rect(_tex, rect.grow(-size.x * 0.17), false)


## Draws a dashed rounded-ish rectangle on `ci` (empty slots, "add" cards).
static func draw_dashed_rect(ci: CanvasItem, r: Rect2, col: Color, radius: float = 6.0, dash: float = 5.0) -> void:
	var rr := minf(radius, minf(r.size.x, r.size.y) * 0.5)
	var p := r.position
	var e := r.end
	ci.draw_dashed_line(Vector2(p.x + rr, p.y), Vector2(e.x - rr, p.y), col, 1.5, dash)
	ci.draw_dashed_line(Vector2(p.x + rr, e.y), Vector2(e.x - rr, e.y), col, 1.5, dash)
	ci.draw_dashed_line(Vector2(p.x, p.y + rr), Vector2(p.x, e.y - rr), col, 1.5, dash)
	ci.draw_dashed_line(Vector2(e.x, p.y + rr), Vector2(e.x, e.y - rr), col, 1.5, dash)
	if rr > 0.5:
		ci.draw_arc(Vector2(p.x + rr, p.y + rr), rr, PI, PI * 1.5, 6, col, 1.5, true)
		ci.draw_arc(Vector2(e.x - rr, p.y + rr), rr, PI * 1.5, TAU, 6, col, 1.5, true)
		ci.draw_arc(Vector2(e.x - rr, e.y - rr), rr, 0.0, PI * 0.5, 6, col, 1.5, true)
		ci.draw_arc(Vector2(p.x + rr, e.y - rr), rr, PI * 0.5, PI, 6, col, 1.5, true)


## The Trion bar, split into the categories the Trion is spent on (so the
## bar shows *what* the budget buys, not only how much). Animates changes.
class TrionBar extends Control:
	var capacity := 100.0
	var parts := {}        # category -> trion
	var _shown := {}       # category -> drawn trion (tweened)
	var over := false

	func _init(h: float = 10.0) -> void:
		custom_minimum_size = Vector2(60, h)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_unit(u: UnitData, animate := true) -> void:
		capacity = maxf(1.0, float(u.max_trion_capacity))
		parts = UiTheme.trion_by_category(u)
		over = u.get_total_trion_cost() > u.max_trion_capacity
		if not animate or _shown.is_empty() or not is_inside_tree():
			_shown = parts.duplicate()
			queue_redraw()
			return
		var tw := create_tween().set_parallel(true)
		for cat in parts:
			tw.tween_method(func(v: float) -> void:
				_shown[cat] = v
				queue_redraw(), float(_shown.get(cat, 0.0)), float(parts[cat]), 0.35) \
				.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

	func _draw() -> void:
		var h := size.y
		var radius := int(h * 0.5)
		draw_style_box(UiTheme.box(Color(0.1, 0.14, 0.23), Color(0, 0, 0, 0), radius, 0), Rect2(Vector2.ZERO, size))
		var x := 0.0
		for cat in UiTheme.CATEGORIES:
			var v := float(_shown.get(cat, 0.0))
			if v <= 0.01:
				continue
			var w := size.x * minf(1.0, v / capacity)
			w = minf(w, size.x - x)
			if w <= 0.5:
				break
			var col := UiTheme.DANGER if over else UiTheme.category_color(cat)
			draw_style_box(UiTheme.box(col, Color(0, 0, 0, 0), radius, 0), Rect2(x, 0, w, h))
			x += w
			if x < size.x - 1.0:
				draw_rect(Rect2(x - 1.0, 0, 2.0, h), UiTheme.BG_DEEP)


## Segmented tabs ("Ranked | Practice | Friend") with a sliding highlight.
class SegmentedTabs extends PanelContainer:
	signal changed(index: int)
	var buttons: Array[Button] = []
	var index := 0
	var _pill: Panel
	var _row: HBoxContainer
	var _accent := UiTheme.ACCENT
	var _tween: Tween

	func _init(labels: Array, accent: Color = UiTheme.ACCENT, font_size: int = 16) -> void:
		_accent = accent
		add_theme_stylebox_override("panel", UiTheme.box(Color(0.04, 0.06, 0.11, 0.9), UiTheme.LINE, 12, 4))
		var stack := Control.new()
		stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(stack)
		_pill = Panel.new()
		_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_pill.add_theme_stylebox_override("panel", UiTheme.box(Color(accent.r, accent.g, accent.b, 0.16),
			Color(accent.r, accent.g, accent.b, 0.55), 9, 0))
		stack.add_child(_pill)
		_row = HBoxContainer.new()
		_row.add_theme_constant_override("separation", 2)
		_row.set_anchors_preset(Control.PRESET_FULL_RECT)
		stack.add_child(_row)
		for i in labels.size():
			var b := Button.new()
			b.text = str(labels[i])
			b.flat = true
			b.focus_mode = Control.FOCUS_NONE
			b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.custom_minimum_size = Vector2(0, 40)
			b.add_theme_font_override("font", UiTheme.bold_font())
			b.add_theme_font_size_override("font_size", font_size)
			var pad := StyleBoxEmpty.new()
			pad.content_margin_left = 6
			pad.content_margin_right = 6
			for s in ["normal", "hover", "pressed", "focus", "disabled"]:
				b.add_theme_stylebox_override(s, pad)
			b.clip_text = true
			b.pressed.connect(select.bind(i, true))
			_row.add_child(b)
			buttons.append(b)
		stack.custom_minimum_size = Vector2(0, 40)
		_row.sort_children.connect(func() -> void: _place.call_deferred(false))
		_paint()

	## Renames the tabs in place (e.g. after a character is renamed).
	func set_labels(labels: Array) -> void:
		for i in mini(labels.size(), buttons.size()):
			buttons[i].text = str(labels[i])
			buttons[i].tooltip_text = str(labels[i])

	func select(i: int, emit := false) -> void:
		var changed_now := i != index
		index = clampi(i, 0, buttons.size() - 1)
		_paint()
		_place(changed_now and is_visible_in_tree())
		if emit and changed_now:
			changed.emit(index)

	func _paint() -> void:
		for i in buttons.size():
			var on := i == index
			var col := _accent if on else UiTheme.TEXT_DIM
			for c in ["font_color", "font_focus_color", "font_pressed_color"]:
				buttons[i].add_theme_color_override(c, col)
			buttons[i].add_theme_color_override("font_hover_color", _accent if on else UiTheme.TEXT)

	func _place(animate: bool) -> void:
		if buttons.is_empty():
			return
		var b := buttons[index]
		var target := Rect2(b.position, b.size)
		if target.size.x <= 0.0:
			return
		if _tween != null:
			_tween.kill()
			_tween = null
		if not animate or not is_inside_tree() or _pill.size.x <= 0.0:
			_pill.position = target.position
			_pill.size = target.size
			return
		_tween = _pill.create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_tween.tween_property(_pill, "position", target.position, 0.22)
		_tween.tween_property(_pill, "size", target.size, 0.22)


## A clickable card: lifts its border on hover, shows a selected state,
## and emits `pressed` on a click / tap (not when the press turns into a
## scroll drag).
class HoverCard extends PanelContainer:
	signal pressed
	var accent := UiTheme.ACCENT
	var selected := false:
		set(v):
			selected = v
			_restyle()
	var disabled := false:
		set(v):
			disabled = v
			modulate.a = 0.45 if v else 1.0
			mouse_default_cursor_shape = Control.CURSOR_ARROW if v else Control.CURSOR_POINTING_HAND
	var fill := UiTheme.SURFACE
	var radius := 14
	var margin := 14
	var strip := Color(0, 0, 0, 0):   # a colored left edge (unit color)
		set(v):
			strip = v
			_restyle()
	## Several colors on a category tie: the edge is split top to bottom.
	var strip_colors: Array[Color] = []
	var _hover := false
	var _down_at := Vector2.INF

	func _init(a: Color = UiTheme.ACCENT, f: Color = UiTheme.SURFACE, r: int = 14, m: int = 14) -> void:
		accent = a
		fill = f
		radius = r
		margin = m
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		mouse_entered.connect(func() -> void:
			_hover = true
			_restyle())
		mouse_exited.connect(func() -> void:
			_hover = false
			_restyle())
		_restyle()

	func _restyle() -> void:
		var edge := UiTheme.LINE
		var bg := fill
		if selected:
			edge = accent
			bg = Color(fill.r + accent.r * 0.06, fill.g + accent.g * 0.06, fill.b + accent.b * 0.06, fill.a)
		elif _hover and not disabled:
			edge = Color(accent.r, accent.g, accent.b, 0.55)
			bg = fill.lightened(0.04)
		var sb := UiTheme.box(bg, edge, radius, margin, 2 if selected else 1)
		if strip.a > 0.0:
			sb.content_margin_left = margin + 4   # room for the unit-color edge (_draw)
		if selected:
			sb.shadow_color = Color(accent.r, accent.g, accent.b, 0.18)
			sb.shadow_size = 12
		add_theme_stylebox_override("panel", sb)
		queue_redraw()

	func _draw() -> void:
		if strip.a > 0.0:
			var top := radius * 0.6
			var h := size.y - radius * 1.2
			var cols: Array[Color] = [strip]
			if strip_colors.size() > 1:
				cols = strip_colors
			var each := h / cols.size()
			for i in cols.size():
				var sb := UiTheme.box(cols[i], Color(0, 0, 0, 0), 2, 0)
				draw_style_box(sb, Rect2(1, top + each * i, 4, each - (2.0 if i < cols.size() - 1 else 0.0)))

	func _gui_input(event: InputEvent) -> void:
		if disabled:
			return
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_down_at = event.position
			elif _down_at != Vector2.INF:
				if event.position.distance_to(_down_at) < 12.0 and Rect2(Vector2.ZERO, size).has_point(event.position):
					UiKit.pop(self, 0.98)
					pressed.emit()
					accept_event()
				_down_at = Vector2.INF


## The big call to action: a filled button in the display face with a
## subtitle, a slow glow pulse, and a light sweep across it.
class HeroButton extends Button:
	var color := UiTheme.ACCENT
	var _title: Label
	var _sub: Label
	var _t := 0.0
	var pulse := true

	func _init(title: String, sub: String, c: Color) -> void:
		color = c
		focus_mode = Control.FOCUS_NONE
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		custom_minimum_size = Vector2(0, 76)
		clip_contents = true
		for s in ["normal", "hover", "pressed", "disabled", "focus"]:
			var bg := c
			match s:
				"hover":
					bg = c.lightened(0.1)
				"pressed":
					bg = c.darkened(0.12)
				"disabled":
					bg = Color(c.r, c.g, c.b, 0.25)
			var sb := UiTheme.box(bg, Color(0, 0, 0, 0), 16, 8)
			if s == "focus":
				sb.draw_center = false
			add_theme_stylebox_override(s, sb)
		var box := VBoxContainer.new()
		box.set_anchors_preset(Control.PRESET_FULL_RECT)
		box.alignment = BoxContainer.ALIGNMENT_CENTER
		box.add_theme_constant_override("separation", -4)
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(box)
		_title = UiTheme.display_label(title, 34, UiTheme.BG_DEEP, 6)
		_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(_title)
		_sub = UiTheme.label(sub, 14, Color(0.03, 0.08, 0.14, 0.85))
		_sub.add_theme_font_override("font", UiTheme.bold_font())
		_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(_sub)
		UiTheme.add_press_feedback(self)

	func set_text_lines(title: String, sub: String) -> void:
		_title.text = title
		_sub.text = sub
		_sub.visible = sub != ""

	func _process(delta: float) -> void:
		_t += delta
		queue_redraw()

	func _draw() -> void:
		if disabled:
			return
		# A light band sweeping across every few seconds.
		var period := 3.2
		var k := fmod(_t, period) / 1.1
		if k < 1.0:
			# Travels between the rounded corners and fades in and out, so it
			# never pokes past them (clip_contents only clips the rect).
			var x := lerpf(40.0, size.x - 100.0, k)
			var a := 0.17 * sin(PI * k)
			var pts := PackedVector2Array([Vector2(x + 20, 0), Vector2(x + 70, 0), Vector2(x + 40, size.y), Vector2(x - 10, size.y)])
			draw_colored_polygon(pts, Color(1, 1, 1, a))


## A glow behind a HeroButton (put it under the button in a stack).
class Glow extends Control:
	var color := UiTheme.ACCENT
	var _t := 0.0

	func _init(c: Color) -> void:
		color = c
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _process(delta: float) -> void:
		_t += delta
		queue_redraw()

	func _draw() -> void:
		var k := 0.5 + 0.5 * sin(_t * 2.2)
		for i in 6:
			var grow := 2.0 + i * 4.0 + k * 3.0
			var sb := UiTheme.box(Color(0, 0, 0, 0), Color(color.r, color.g, color.b, (0.10 - i * 0.015) * (0.6 + 0.4 * k)),
				int(16 + grow), 0, int(4))
			draw_style_box(sb, Rect2(Vector2.ZERO, size).grow(grow))
