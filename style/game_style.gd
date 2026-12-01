class_name GameStyle
extends RefCounted
## The look the game draws in, as one switch any screen applies. The art
## lives in this folder (style/); screens and layouts never pick colours,
## fonts or shaders for themselves, they ask GameStyle.
##
##   PIXEL (default)  DosStyle's 16-colour DOS palette and 5x7 pixel font,
##                    the PixelToon world (low-res 3D, toon light, ink
##                    outlines, palette snap), pixel trigger cards that sway
##                    (PixelCard), square DOS panels.
##   CLASSIC          the original smooth UI and full-resolution world.
##
## Combat effects (style/fx/) are drawn in the DosStyle palette in both looks.
##
## Apply it:
##   GameStyle.apply_world(scene_root)  before the 3D world is built
##   GameStyle.apply_ui(canvas_layer)   pixelizes every Control under it,
##                                      now and as they are added
## Choose it: GameStyle.look, or the command line `-- --style=classic`.

enum Look { PIXEL, CLASSIC }

static var look := Look.PIXEL
static var _args_read := false
static var _theme: Theme


static func pixel() -> bool:
	_read_args()
	return look == Look.PIXEL


static func _read_args() -> void:
	if _args_read:
		return
	_args_read = true
	for a in OS.get_cmdline_user_args():
		if a == "--style=classic":
			look = Look.CLASSIC
		elif a == "--style=pixel":
			look = Look.PIXEL


# --- World ---------------------------------------------------------------------

## The world part of the look: adds a PixelToon under `root` (call before the
## 3D world is built, so every material that enters the tree gets toon light).
## Returns it, or null in the classic look.
static func apply_world(root: Node) -> PixelToon:
	if not pixel():
		return null
	var toon := PixelToon.new()
	toon.name = "PixelToon"
	root.add_child(toon)
	toon.add_palette()
	return toon


# --- UI ------------------------------------------------------------------------

const _FONT_SIZE_KEYS: Array[StringName] = [&"font_size", &"normal_font_size", &"bold_font_size",
	&"italics_font_size", &"bold_italics_font_size", &"mono_font_size"]
const _FONT_KEYS: Array[StringName] = [&"font", &"normal_font", &"bold_font", &"italics_font",
	&"bold_italics_font", &"mono_font"]
const _BOX_KEYS: Array[StringName] = [&"panel", &"normal", &"hover", &"pressed", &"disabled",
	&"focus", &"hover_pressed", &"background", &"fill", &"grabber_area", &"slider"]


## The UI part of the look for a whole screen: every Control under `root`
## (a CanvasLayer or a Control) gets the pixel font at whole-pixel sizes no
## smaller than `min_scale`x, square unsmoothed boxes and nearest filtering,
## including Controls added later. No-op in the classic look.
static func apply_ui(root: Node, min_scale: int = 2) -> void:
	if not pixel() or root == null:
		return
	for n in root.find_children("*", "Control", true, false):
		pixelize(n as Control, min_scale)
	if root is Control:
		pixelize(root as Control, min_scale)
	if not root.is_inside_tree():
		return
	var tree := root.get_tree()
	var watch := func(n: Node) -> void:
		if n is Control and root.is_ancestor_of(n):
			# Deferred: UI code often add_child()s first and sets overrides after.
			_pixelize_later.call_deferred(n, min_scale)
	tree.node_added.connect(watch)
	root.tree_exiting.connect(func() -> void:
		if tree.node_added.is_connected(watch):
			tree.node_added.disconnect(watch))


## Untyped: the node may be freed before the deferred call runs.
static func _pixelize_later(n, min_scale: int) -> void:
	if is_instance_valid(n) and n is Control:
		pixelize(n as Control, min_scale)


## One Control in the pixel look (idempotent).
static func pixelize(c: Control, min_scale: int = 2) -> void:
	if c.has_meta(&"pixel_style"):
		return
	c.set_meta(&"pixel_style", true)
	# A Control can ask for smaller text (fine print) with meta pixel_min_scale.
	min_scale = int(c.get_meta(&"pixel_min_scale", min_scale))
	c.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if not (c.get_parent() is Control):
		if _theme == null:
			_theme = DosStyle.theme()
		c.theme = _theme
	for key in _FONT_KEYS:
		if c.has_theme_font_override(key):
			c.add_theme_font_override(key, DosStyle.font())
	for key in _FONT_SIZE_KEYS:
		if c.has_theme_font_size_override(key):
			c.add_theme_font_size_override(key, font_size(c.get_theme_font_size(key), min_scale))
	if c is Label or c is Button:
		var s := font_scale(c.get_theme_font_size(&"font_size"), min_scale)
		c.add_theme_constant_override(&"shadow_offset_x", s)
		c.add_theme_constant_override(&"shadow_offset_y", s)
	for key in _BOX_KEYS:
		if c.has_theme_stylebox_override(key):
			var box := c.get_theme_stylebox(key)
			if box is StyleBoxFlat:
				c.add_theme_stylebox_override(key, square_box(box as StyleBoxFlat))


## Whole-pixel font size for a design size: 12 -> 16 (2x), 22 -> 24 (3x).
static func font_size(size_px: int, min_scale: int = 2) -> int:
	return DosStyle.px(font_scale(size_px, min_scale))


static func font_scale(size_px: int, min_scale: int = 2) -> int:
	return clampi(roundi(size_px / float(DosStyle.FONT_PX)), maxi(1, min_scale), 8)


## A StyleBoxFlat redrawn the DOS way: square corners, no smoothing, a hard
## offset shadow instead of a soft one.
static func square_box(src: StyleBoxFlat) -> StyleBoxFlat:
	var sb := src.duplicate() as StyleBoxFlat
	sb.set_corner_radius_all(0)
	sb.anti_aliasing = false
	if sb.shadow_size > 0:
		sb.shadow_size = 0
	return sb


## A HUD panel: DOS blue with a light cyan edge (pixel), or the given dark
## translucent colour with rounded corners (classic).
static func panel_box(classic_color: Color, edges := Vector4i(2, 2, 2, 2)) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.set_content_margin_all(8)
	if pixel():
		sb.bg_color = Color(DosStyle.PANEL, 0.94)
		sb.border_color = DosStyle.LINE
		sb.border_width_left = edges.x
		sb.border_width_top = edges.y
		sb.border_width_right = edges.z
		sb.border_width_bottom = edges.w
		sb.anti_aliasing = false
	else:
		sb.bg_color = classic_color
		sb.set_corner_radius_all(6)
	return sb


## Accent colour of a trigger / action card in the current look.
static func card_color(card: TriggerCard) -> Color:
	if pixel():
		return DosStyle.frame_color(card)
	return ActionCard.accent(card)


## Text colours for the planning HUD's ready / warning / error lines.
static func ready_color() -> Color:
	return DosStyle.GOOD if pixel() else Color(0.45, 0.95, 0.6)


static func warn_color() -> Color:
	return DosStyle.ACTIVE if pixel() else Color(1.0, 0.78, 0.35)


static func error_color() -> Color:
	return DosStyle.DAMAGE if pixel() else Color(1.0, 0.5, 0.45)


static func dim_color() -> Color:
	return DosStyle.DIM if pixel() else Color(0.7, 0.76, 0.86)
