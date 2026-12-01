class_name TutorialOverlay
extends Control
## Full-viewport non-blocking overlay that draws unmistakable pulsing highlights,
## bouncing pointer badges, drag-and-drop guide arrows, and 3D-projected target
## reticles for the step-by-step tutorial. Pure 2D Control drawing (WebGL 2 safe).

enum Side { AUTO, TOP, BOTTOM, LEFT, RIGHT }

var primary_rect: Rect2 = Rect2()
var primary_label: String = ""
var primary_side: int = Side.AUTO
var primary_clearance: float = 10.0

var secondary_rect: Rect2 = Rect2()
var secondary_label: String = ""
var secondary_side: int = Side.TOP
var secondary_clearance: float = 26.0

var has_world_point: bool = false
var world_point: Vector2 = Vector2.ZERO
var world_label: String = ""
var world_side: int = Side.RIGHT

var _t: float = 0.0


func _ready() -> void:
	name = "TutorialOverlay"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fit_viewport()
	if not get_viewport().size_changed.is_connected(_fit_viewport):
		get_viewport().size_changed.connect(_fit_viewport)


func _fit_viewport() -> void:
	position = Vector2.ZERO
	size = get_viewport().get_visible_rect().size


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func clear_targets() -> void:
	primary_rect = Rect2()
	primary_label = ""
	primary_side = Side.AUTO
	primary_clearance = 10.0
	secondary_rect = Rect2()
	secondary_label = ""
	secondary_side = Side.TOP
	secondary_clearance = 26.0
	has_world_point = false
	world_label = ""
	world_side = Side.RIGHT


func _draw() -> void:
	var pulse := 0.5 + 0.5 * sin(_t * 5.0)
	var bounce := sin(_t * 6.0) * 4.5
	var font: Font = DosStyle.font() if GameStyle.pixel() else ThemeDB.fallback_font

	# Secondary target (e.g. drop destination slot)
	if secondary_rect.size.x > 1.0 and secondary_rect.size.y > 1.0:
		var cyan := Color(0.25, 0.9, 1.0, 0.75 + 0.25 * pulse)
		var cyan_glow := Color(0.2, 0.85, 1.0, 0.14 + 0.10 * pulse)
		var expanded := secondary_rect.grow(3.0)
		draw_rect(expanded, cyan_glow, true)
		draw_rect(expanded, cyan, false, 3.0)
		if secondary_label != "":
			_draw_side_callout(
				font, secondary_rect, secondary_label, secondary_side,
				0.0, secondary_clearance, false,
				Color(1.0, 0.83, 0.14, 0.98), Color(0.08, 0.06, 0.02), cyan
			)

	# Primary UI target highlight (pulsing golden glow + thick frame + callout)
	if primary_rect.size.x > 1.0 and primary_rect.size.y > 1.0:
		var gold := Color(1.0, 0.84, 0.15, 0.80 + 0.20 * pulse)
		var outer_glow := Color(1.0, 0.78, 0.1, 0.22 + 0.14 * pulse)
		var pad := 3.0 + pulse * 3.0
		draw_rect(primary_rect.grow(pad + 4.0), outer_glow, false, 5.0)
		draw_rect(primary_rect.grow(2.0), Color(1.0, 0.85, 0.2, 0.10 + 0.08 * pulse), true)
		draw_rect(primary_rect.grow(pad), gold, false, 3.5)

		# Animated connector arrow when both primary (card) and secondary (slot) exist
		if secondary_rect.size.x > 1.0 and secondary_rect.size.y > 1.0:
			var from_pt := Vector2(primary_rect.get_center().x, primary_rect.position.y - 4.0)
			var to_pt := Vector2(secondary_rect.get_center().x, secondary_rect.position.y + secondary_rect.size.y + 4.0)
			_draw_guide_arrow(from_pt, to_pt, gold)

		if primary_label != "":
			var side := primary_side
			if side == Side.AUTO:
				if secondary_rect.size.x > 1.0 and secondary_rect.position.y < primary_rect.position.y:
					side = Side.BOTTOM
				else:
					side = Side.TOP
			_draw_side_callout(
				font, primary_rect, primary_label, side,
				bounce, primary_clearance, true,
				Color(1.0, 0.83, 0.14, 0.98), Color(0.08, 0.06, 0.02), gold
			)

	# 3D-projected board hex / unit target reticle
	if has_world_point:
		var gold := Color(1.0, 0.85, 0.15, 0.88 + 0.12 * pulse)
		var ring_r := 24.0 + pulse * 7.0
		draw_arc(world_point, ring_r + 5.0, 0.0, TAU, 36, Color(1.0, 0.78, 0.1, 0.28), 5.0)
		draw_arc(world_point, ring_r, 0.0, TAU, 36, gold, 3.5)
		draw_arc(world_point, 11.0, 0.0, TAU, 24, Color(1.0, 0.96, 0.65, 0.9), 2.0)

		if world_label != "":
			var reticle_rect := Rect2(world_point - Vector2(ring_r, ring_r), Vector2(ring_r * 2.0, ring_r * 2.0))
			_draw_side_callout(
				font, reticle_rect, world_label, world_side,
				bounce, 8.0, true,
				Color(1.0, 0.83, 0.14, 0.98), Color(0.08, 0.06, 0.02), gold
			)


func _draw_side_callout(
	font: Font,
	rect: Rect2,
	text: String,
	side: int,
	bounce: float,
	clearance: float,
	with_pointer: bool,
	bg: Color,
	fg: Color,
	pointer_color: Color
) -> void:
	var font_size := GameStyle.font_size(13) if GameStyle.pixel() else 13
	var badge_size := _measure_badge(font, text, font_size)
	var center := Vector2.ZERO
	match side:
		Side.BOTTOM:
			var tip := Vector2(rect.get_center().x, rect.position.y + rect.size.y + 8.0 + bounce)
			if with_pointer:
				_draw_pointer_up(tip, pointer_color)
			center = Vector2(tip.x, tip.y + (11.0 if with_pointer else 2.0) + badge_size.y * 0.5)
		Side.LEFT:
			var tip := Vector2(rect.position.x - clearance - bounce, rect.get_center().y)
			if with_pointer:
				_draw_pointer_right(tip, pointer_color)
			center = Vector2(tip.x - (11.0 if with_pointer else 4.0) - badge_size.x * 0.5, tip.y)
		Side.RIGHT:
			var tip := Vector2(rect.position.x + rect.size.x + clearance + bounce, rect.get_center().y)
			if with_pointer:
				_draw_pointer_left(tip, pointer_color)
			center = Vector2(tip.x + (11.0 if with_pointer else 4.0) + badge_size.x * 0.5, tip.y)
		_:
			# TOP
			var tip := Vector2(rect.get_center().x, rect.position.y - clearance - bounce)
			if with_pointer:
				_draw_pointer_down(tip, pointer_color)
			center = Vector2(tip.x, tip.y - (11.0 if with_pointer else 2.0) - badge_size.y * 0.5)
	_draw_badge(font, center, text, bg, fg, font_size)


func _draw_pointer_down(tip: Vector2, color: Color) -> void:
	var pts := PackedVector2Array([
		tip,
		tip + Vector2(-8.0, -10.0),
		tip + Vector2(8.0, -10.0),
	])
	draw_colored_polygon(pts, color)


func _draw_pointer_up(tip: Vector2, color: Color) -> void:
	var pts := PackedVector2Array([
		tip,
		tip + Vector2(-8.0, 10.0),
		tip + Vector2(8.0, 10.0),
	])
	draw_colored_polygon(pts, color)


func _draw_pointer_right(tip: Vector2, color: Color) -> void:
	var pts := PackedVector2Array([
		tip,
		tip + Vector2(-10.0, -8.0),
		tip + Vector2(-10.0, 8.0),
	])
	draw_colored_polygon(pts, color)


func _draw_pointer_left(tip: Vector2, color: Color) -> void:
	var pts := PackedVector2Array([
		tip,
		tip + Vector2(10.0, -8.0),
		tip + Vector2(10.0, 8.0),
	])
	draw_colored_polygon(pts, color)


func _draw_guide_arrow(from_pt: Vector2, to_pt: Vector2, color: Color) -> void:
	var dir := (to_pt - from_pt)
	var dist := dir.length()
	if dist < 12.0:
		return
	var u := dir / dist
	var perp := Vector2(-u.y, u.x)
	var dash_len := 10.0
	var gap_len := 8.0
	var step := dash_len + gap_len
	var offset := fmod(_t * 48.0, step)
	var d := offset
	while d < dist - 14.0:
		var a := from_pt + u * d
		var b := from_pt + u * minf(d + dash_len, dist - 14.0)
		draw_line(a, b, color, 3.0, not GameStyle.pixel())
		d += step
	var head := PackedVector2Array([
		to_pt,
		to_pt - u * 13.0 + perp * 7.5,
		to_pt - u * 13.0 - perp * 7.5,
	])
	draw_colored_polygon(head, color)


func _measure_badge(font: Font, text: String, font_size: int) -> Vector2:
	var text_size := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	return text_size + Vector2(20.0, 10.0)


func _draw_badge(font: Font, center: Vector2, text: String, bg: Color, fg: Color, font_size: int = 13) -> void:
	var pad := Vector2(10.0, 5.0)
	var rect_size := _measure_badge(font, text, font_size)
	var pos := center - rect_size * 0.5
	pos.x = clampf(pos.x, 8.0, maxf(8.0, size.x - rect_size.x - 8.0))
	pos.y = clampf(pos.y, 8.0, maxf(8.0, size.y - rect_size.y - 8.0))
	var rect := Rect2(pos, rect_size)

	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = Color(0.04, 0.06, 0.1, 0.90)
	sb.set_border_width_all(2)
	if GameStyle.pixel():
		sb.anti_aliasing = false
		rect = Rect2(rect.position.round(), rect.size.round())
	else:
		sb.set_corner_radius_all(5)
	draw_style_box(sb, rect)

	var baseline := Vector2(pos.x + pad.x, pos.y + pad.y + font.get_ascent(font_size) - 1.0)
	draw_string(font, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, fg)
