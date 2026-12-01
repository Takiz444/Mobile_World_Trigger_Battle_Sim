class_name UiTheme
extends RefCounted
## The game's one UI theme, built in code (no imported assets) and installed
## on the root window so every screen shares it: dark glass panels, a cyan
## accent, rounded buttons with hover / pressed / focus / disabled states,
## and touch-sized controls (44 px minimum at the 1280x720 base).
##
## Also owns the fade used when switching screens.

const BG := Color(0.045, 0.06, 0.1)
const PANEL := Color(0.075, 0.1, 0.16, 0.94)
const PANEL_EDGE := Color(0.24, 0.36, 0.56, 0.75)
const BUTTON := Color(0.12, 0.17, 0.27)
const BUTTON_HOVER := Color(0.17, 0.25, 0.39)
const BUTTON_PRESSED := Color(0.09, 0.13, 0.21)
const ACCENT := Color(0.36, 0.78, 1.0)
const ACCENT_DIM := Color(0.24, 0.5, 0.72)
const TEXT := Color(0.9, 0.93, 0.97)
const TEXT_DIM := Color(0.6, 0.67, 0.77)
const DANGER := Color(1.0, 0.45, 0.4)
const GOOD := Color(0.45, 0.95, 0.6)

const TOUCH_MIN := 44.0
const FADE_SEC := 0.18

## Pre-battle screens (the base): deeper surfaces and hairlines.
const BG_DEEP := Color(0.027, 0.039, 0.07)
const SURFACE := Color(0.063, 0.09, 0.153, 0.96)
const SURFACE_HI := Color(0.09, 0.13, 0.22, 0.98)
const LINE := Color(0.165, 0.227, 0.36)
const TEXT_FAINT := Color(0.42, 0.48, 0.58)

## Trigger categories. A unit's color is its main category (unit_category),
## and these never change between screens so a squad always reads the same.
const CAT_ATTACKER := Color("ff8a65")
const CAT_SHOOTER := Color("ffc857")
const CAT_SNIPER := Color("b39dff")
const CAT_UTILITY := Color("5cc8ff")
const CAT_NONE := Color("8a96ab")
const CATEGORIES: Array[String] = ["attacker", "shooter", "sniper", "utility"]
const CATEGORY_NAMES := { "attacker": "Attacker", "shooter": "Shooter", "sniper": "Sniper",
	"utility": "Utility", "none": "Utility" }
## Ranged triggers that reach at least this far are sniper rifles.
const SNIPER_RANGE := 8.0 * 1.7320508075688772

static var _theme: Theme
static var _display_font: Font
static var _bold_font: Font
static var _icons := {}


static func get_theme() -> Theme:
	if _theme == null:
		_theme = _build()
		if GameStyle.pixel():
			_pixelize(_theme)
	return _theme


## The pixel look (GameStyle): DosStyle's pixel font and square, unsmoothed
## boxes; colours stay (the menu's DOS palette pass snaps them on screen).
static func _pixelize(t: Theme) -> void:
	t.default_font = DosStyle.font()
	for type in t.get_stylebox_type_list():
		for sb_name in t.get_stylebox_list(type):
			var sb := t.get_stylebox(sb_name, type)
			if sb is StyleBoxFlat:
				t.set_stylebox(sb_name, type, GameStyle.square_box(sb as StyleBoxFlat))


## Corner radius in the current look (pixel art has no round corners).
static func corner(r: int) -> int:
	return 0 if GameStyle.pixel() else r


## Installs the theme on the whole window (every Control inherits it).
static func install(tree: SceneTree) -> void:
	if tree != null:
		if tree.root.theme != get_theme():
			tree.root.theme = get_theme()
		tree.root.title = "Trion Tactics"
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_title("Trion Tactics")
	if OS.has_feature("web"):
		JavaScriptBridge.eval("setTimeout(function(){document.title='Trion Tactics';},0)", true)


## Fades to black, switches to `scene_path`, and fades back in.
static func change_scene(tree: SceneTree, scene_path: String) -> void:
	if tree == null:
		return
	var layer := CanvasLayer.new()
	layer.layer = 100
	layer.name = "SceneFade"
	var rect := ColorRect.new()
	rect.color = Color(BG.r, BG.g, BG.b, 0.0)
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_STOP   # no clicks mid-transition
	layer.add_child(rect)
	tree.root.add_child(layer)
	var tw := layer.create_tween()
	tw.tween_property(rect, "color:a", 1.0, FADE_SEC)
	tw.tween_callback(func() -> void: tree.change_scene_to_file(scene_path))
	tw.tween_interval(0.05)
	tw.tween_property(rect, "color:a", 0.0, FADE_SEC)
	tw.tween_callback(layer.queue_free)


## A quick scale pop when a button is pressed (call once per button).
static func add_press_feedback(button: BaseButton) -> void:
	button.button_down.connect(func() -> void:
		button.pivot_offset = button.size * 0.5
		var tw := button.create_tween()
		tw.tween_property(button, "scale", Vector2(0.96, 0.96), 0.05)
		tw.tween_property(button, "scale", Vector2.ONE, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT))


static func panel_style(fill: Color = PANEL, edge: Color = PANEL_EDGE, radius: int = 10) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.border_color = edge
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(corner(radius))
	sb.set_content_margin_all(10)
	sb.shadow_color = Color(0, 0, 0, 0.35)
	sb.shadow_size = 0 if GameStyle.pixel() else 6
	sb.anti_aliasing = not GameStyle.pixel()
	return sb


## The main call to action on a screen: a filled accent button.
static func style_primary(b: Button, color: Color = ACCENT) -> void:
	var dark := Color(0.03, 0.06, 0.1)
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		var sb := StyleBoxFlat.new()
		match state:
			"hover":
				sb.bg_color = color.lightened(0.12)
			"pressed":
				sb.bg_color = color.darkened(0.15)
			"disabled":
				sb.bg_color = Color(color.r, color.g, color.b, 0.22)
			_:
				sb.bg_color = color
		sb.set_corner_radius_all(corner(8))
		sb.anti_aliasing = not GameStyle.pixel()
		sb.content_margin_left = 16
		sb.content_margin_right = 16
		sb.content_margin_top = 10
		sb.content_margin_bottom = 10
		if state == "focus":
			sb.draw_center = false
			sb.border_color = Color.WHITE
			sb.set_border_width_all(2)
		b.add_theme_stylebox_override(state, sb)
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(c, dark)
	b.add_theme_color_override("font_disabled_color", TEXT_DIM)
	b.add_theme_font_size_override("font_size", 17)


## A label in one call (the screens build their UI in code).
static func label(text: String, size: int = 16, color: Color = TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


## The display face (Rajdhani Bold) for titles, numbers, and big buttons.
static func display_font() -> Font:
	if GameStyle.pixel():
		return DosStyle.font()
	if _display_font == null:
		_display_font = load("res://ui/fonts/Rajdhani-Bold.ttf") as Font
		if _display_font == null:
			_display_font = bold_font()
	return _display_font


## The body face, emboldened (the default font ships one weight).
static func bold_font() -> Font:
	if GameStyle.pixel():
		return DosStyle.font()
	if _bold_font == null:
		var v := FontVariation.new()
		v.base_font = ThemeDB.fallback_font
		v.variation_embolden = 0.55
		_bold_font = v
	return _bold_font


## A label in the display face, optionally letter-spaced (e.g. "BATTLE").
static func display_label(text: String, size: int, color: Color = TEXT, spacing: int = 0) -> Label:
	var l := label(text, size, color)
	var f: Font = display_font()
	if spacing != 0:
		var v := FontVariation.new()
		v.base_font = f
		v.spacing_glyph = spacing
		f = v
	l.add_theme_font_override("font", f)
	return l


## A small caps caption ("ACTIVE SQUAD").
static func caption(text: String, color: Color = TEXT_DIM, size: int = 13) -> Label:
	return display_label(text.to_upper(), size, color, 2)


## A trigger's category: "attacker", "shooter", "sniper", or "utility".
static func category_of(card: TriggerCard) -> String:
	if card == null:
		return "none"
	match card.card_type:
		TriggerCard.CardType.MELEE:
			return "attacker"
		TriggerCard.CardType.RANGED:
			return "sniper" if card.attack_range >= SNIPER_RANGE else "shooter"
	return "utility"


static func category_color(cat: String) -> Color:
	match cat:
		"attacker":
			return CAT_ATTACKER
		"shooter":
			return CAT_SHOOTER
		"sniper":
			return CAT_SNIPER
		"utility":
			return CAT_UTILITY
	return CAT_NONE


## A unit's categories: the one it holds the most triggers of (Utility not
## counted, since nearly everyone carries a Shield). Ties keep every tied
## category, and the unit's color is then a mixture of them. Only Utility
## triggers -> ["utility"]; nothing equipped -> [] (grey).
## e.g. 2 Shooter + 1 Attacker + 1 Sniper -> ["shooter"];
##      2 Attacker + 2 Sniper -> ["attacker", "sniper"].
static func unit_categories(u: UnitData) -> Array[String]:
	var count := {}
	var any_utility := false
	for card in u.main_trigger_slots + u.sub_trigger_slots:
		if card == null:
			continue
		var cat := category_of(card)
		if cat == "utility":
			any_utility = true
			continue
		count[cat] = int(count.get(cat, 0)) + 1
	var out: Array[String] = []
	var best := 0
	for cat in ["attacker", "shooter", "sniper"]:
		best = maxi(best, int(count.get(cat, 0)))
	if best == 0:
		if any_utility:
			out.append("utility")
		return out
	for cat in ["attacker", "shooter", "sniper"]:
		if int(count.get(cat, 0)) == best:
			out.append(cat)
	return out


## The unit's main category, or "mixed" on a tie, "none" when empty.
static func unit_category(u: UnitData) -> String:
	var cats := unit_categories(u)
	if cats.is_empty():
		return "none"
	return cats[0] if cats.size() == 1 else "mixed"


## The colors of unit_categories (one, or several on a tie).
static func unit_colors(u: UnitData) -> Array[Color]:
	var out: Array[Color] = []
	for cat in unit_categories(u):
		out.append(category_color(cat))
	if out.is_empty():
		out.append(CAT_NONE)
	return out


## One color for the unit: its category color, or an even mixture of the
## tied categories' colors.
static func unit_color(u: UnitData) -> Color:
	return mix_colors(unit_colors(u))


static func mix_colors(colors: Array[Color]) -> Color:
	if colors.is_empty():
		return CAT_NONE
	var r := 0.0
	var g := 0.0
	var b := 0.0
	for c in colors:
		r += c.r
		g += c.g
		b += c.b
	var n := float(colors.size())
	return Color(r / n, g / n, b / n)


## "Shooter", "Attacker / Sniper", or "Empty".
static func unit_type_name(u: UnitData) -> String:
	var names: Array[String] = []
	for cat in unit_categories(u):
		names.append(CATEGORY_NAMES[cat])
	return " / ".join(names) if not names.is_empty() else "Empty"


## Trion spent per category: {"attacker": 35, ...}.
static func trion_by_category(u: UnitData) -> Dictionary:
	var out := { "attacker": 0, "shooter": 0, "sniper": 0, "utility": 0 }
	for card in u.main_trigger_slots + u.sub_trigger_slots:
		if card != null:
			var cat := category_of(card)
			out[cat] = int(out[cat]) + card.trion_equip_cost
	return out


## Badge text for a unit: "Unit 2" -> "U2", "Kage Raider" -> "KR", "Mira" -> "MI".
static func initials(unit_name: String) -> String:
	var parts := unit_name.strip_edges().split(" ", false)
	if parts.size() >= 2:
		return (parts[0].left(1) + parts[1].left(1)).to_upper()
	return unit_name.strip_edges().left(2).to_upper()


## The trigger's icon (ui/icons/triggers/<name>.svg), or null.
static func trigger_icon(card: TriggerCard) -> Texture2D:
	if card == null:
		return null
	return icon("triggers/" + card.card_name.to_lower().replace(" ", "_"))


## A white-stroked HUD icon (tint it with modulate / self_modulate).
static func hud_icon(icon_name: String) -> Texture2D:
	return icon("hud/" + icon_name)


static func icon(path: String) -> Texture2D:
	if not _icons.has(path):
		var full := "res://ui/icons/%s.svg" % path
		_icons[path] = load(full) as Texture2D if ResourceLoader.exists(full) else null
	return _icons[path]


## A filled rounded box (cards, chips, tiles) in one call.
static func box(fill: Color, edge: Color = Color(0, 0, 0, 0), radius: int = 12, margin: int = 14,
		edge_width: int = 1) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.border_color = edge
	sb.set_border_width_all(edge_width if edge.a > 0.0 else 0)
	sb.set_corner_radius_all(corner(radius))
	sb.set_content_margin_all(margin)
	sb.anti_aliasing = not GameStyle.pixel()
	return sb


static func _button_style(fill: Color, edge: Color, edge_width: int = 1) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.border_color = edge
	sb.set_border_width_all(edge_width)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 16
	sb.content_margin_right = 16
	# 16 px text + margins = the 44 px touch minimum.
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	return sb


static func _build() -> Theme:
	var t := Theme.new()
	t.default_font_size = 16

	var normal := _button_style(BUTTON, PANEL_EDGE)
	var hover := _button_style(BUTTON_HOVER, ACCENT_DIM)
	var pressed := _button_style(BUTTON_PRESSED, ACCENT, 2)
	var disabled := _button_style(Color(0.09, 0.11, 0.16, 0.7), Color(0.2, 0.24, 0.32, 0.5))
	var focus := _button_style(Color(0, 0, 0, 0), ACCENT, 2)
	focus.draw_center = false
	for type in ["Button", "OptionButton", "MenuButton"]:
		t.set_stylebox("normal", type, normal)
		t.set_stylebox("hover", type, hover)
		t.set_stylebox("pressed", type, pressed)
		t.set_stylebox("disabled", type, disabled)
		t.set_stylebox("focus", type, focus)
		t.set_color("font_color", type, TEXT)
		t.set_color("font_hover_color", type, Color.WHITE)
		t.set_color("font_pressed_color", type, ACCENT)
		t.set_color("font_focus_color", type, Color.WHITE)
		t.set_color("font_disabled_color", type, Color(TEXT_DIM.r, TEXT_DIM.g, TEXT_DIM.b, 0.55))

	t.set_color("font_color", "Label", TEXT)
	t.set_color("font_color", "CheckBox", TEXT)
	t.set_color("font_hover_color", "CheckBox", Color.WHITE)
	t.set_color("font_pressed_color", "CheckBox", ACCENT)
	t.set_stylebox("focus", "CheckBox", focus)

	var field := _button_style(Color(0.05, 0.07, 0.11), PANEL_EDGE)
	var field_focus := _button_style(Color(0.05, 0.07, 0.11), ACCENT, 2)
	t.set_stylebox("normal", "LineEdit", field)
	t.set_stylebox("focus", "LineEdit", field_focus)
	t.set_stylebox("read_only", "LineEdit", disabled)
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_color("font_placeholder_color", "LineEdit", Color(TEXT_DIM.r, TEXT_DIM.g, TEXT_DIM.b, 0.7))
	t.set_color("caret_color", "LineEdit", ACCENT)
	t.set_color("selection_color", "LineEdit", Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.35))

	t.set_stylebox("panel", "PanelContainer", panel_style())
	t.set_stylebox("panel", "Panel", panel_style())
	var tip := panel_style(Color(0.04, 0.055, 0.09, 0.97), ACCENT_DIM, 6)
	t.set_stylebox("panel", "TooltipPanel", tip)
	t.set_color("font_color", "TooltipLabel", TEXT)

	var bar_bg := StyleBoxFlat.new()
	bar_bg.bg_color = Color(0.05, 0.07, 0.11)
	bar_bg.border_color = PANEL_EDGE
	bar_bg.set_border_width_all(1)
	bar_bg.set_corner_radius_all(6)
	var bar_fill := StyleBoxFlat.new()
	bar_fill.bg_color = ACCENT
	bar_fill.set_corner_radius_all(6)
	t.set_stylebox("background", "ProgressBar", bar_bg)
	t.set_stylebox("fill", "ProgressBar", bar_fill)

	t.set_color("default_color", "RichTextLabel", TEXT)
	t.set_constant("line_separation", "RichTextLabel", 3)
	var grabber := StyleBoxFlat.new()
	grabber.bg_color = Color(ACCENT_DIM.r, ACCENT_DIM.g, ACCENT_DIM.b, 0.6)
	grabber.set_corner_radius_all(4)
	grabber.content_margin_left = 3
	grabber.content_margin_right = 3
	t.set_stylebox("grabber", "VScrollBar", grabber)
	t.set_stylebox("grabber_highlight", "VScrollBar", grabber)
	t.set_stylebox("grabber_pressed", "VScrollBar", grabber)
	t.set_stylebox("grabber", "HScrollBar", grabber)
	t.set_stylebox("grabber_highlight", "HScrollBar", grabber)
	t.set_stylebox("grabber_pressed", "HScrollBar", grabber)
	return t
