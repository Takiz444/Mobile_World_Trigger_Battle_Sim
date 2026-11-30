class_name IntroOverlay
extends Control
## The opening animation (once per launch, ~2.6 s, tap to skip):
##   1. a Trion hexagon draws itself in the dark,
##   2. light blades fan out from its centre with a shockwave,
##   3. the logo tile lands with a light sweep down the blade,
##   4. TRION TACTICS types in letter by letter, then everything lifts away.
## Emits `finished` when done (or skipped).

signal finished

## Played already this launch (scene changes don't replay it).
static var played := false

const LOGO := "res://ui/logo/logo_512.png"
const TITLE := "TRION TACTICS"
const LOGO_PX := 220.0

var _t := 0.0
var _done := false
var _burst: _Burst
var _logo: TextureRect
var _logo_mat: ShaderMaterial
var _letters: Array[Label] = []
var _tagline: Label
var _skip_hint: Label


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP


func _ready() -> void:
	add_child(BaseFx.backdrop())
	_burst = _Burst.new()
	_burst.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_burst)

	_logo = TextureRect.new()
	_logo.texture = load(LOGO)
	_logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_logo.size = Vector2(LOGO_PX, LOGO_PX)
	_logo.pivot_offset = _logo.size * 0.5
	_logo.modulate.a = 0.0
	_logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;
uniform float sweep = -1.0;
void fragment() {
	float d = (UV.x + (1.0 - UV.y)) * 0.5;
	float band = smoothstep(0.09, 0.0, abs(d - sweep));
	COLOR.rgb += vec3(band * 0.6) * COLOR.a;
}
"""
	_logo_mat = ShaderMaterial.new()
	_logo_mat.shader = sh
	_logo.material = _logo_mat
	add_child(_logo)

	var title_row := HBoxContainer.new()
	title_row.alignment = BoxContainer.ALIGNMENT_CENTER
	title_row.add_theme_constant_override("separation", 0)
	title_row.set_anchors_preset(Control.PRESET_CENTER)
	title_row.name = "TitleRow"
	add_child(title_row)
	for ch in TITLE:
		var l := UiTheme.display_label(ch if ch != " " else "  ", 58, UiTheme.TEXT, 0)
		l.modulate.a = 0.0
		title_row.add_child(l)
		_letters.append(l)
	_tagline = UiTheme.label("3v3 simultaneous tactics in the streets of Tokyo", 16, UiTheme.TEXT_DIM)
	_tagline.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_tagline.modulate.a = 0.0
	add_child(_tagline)
	_skip_hint = UiTheme.label("Tap to skip", 12, UiTheme.TEXT_FAINT)
	_skip_hint.modulate.a = 0.0
	add_child(_skip_hint)
	resized.connect(_layout)
	_layout.call_deferred()


func _layout() -> void:
	var c := size * 0.5
	_logo.position = Vector2(c.x - LOGO_PX * 0.5, c.y - LOGO_PX * 0.5 - 60.0)
	_burst.center = Vector2(c.x, c.y - 60.0)
	var row := get_node("TitleRow") as HBoxContainer
	row.reset_size()
	row.position = Vector2(c.x - row.size.x * 0.5, c.y + LOGO_PX * 0.5 - 20.0)
	_tagline.reset_size()
	_tagline.position = Vector2(c.x - _tagline.size.x * 0.5, row.position.y + row.size.y)
	_skip_hint.reset_size()
	_skip_hint.position = Vector2(size.x - _skip_hint.size.x - 20.0, size.y - _skip_hint.size.y - 14.0)


func _gui_input(event: InputEvent) -> void:
	if (event is InputEventMouseButton and event.pressed) or (event is InputEventScreenTouch and event.pressed):
		_finish()


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_pressed():
		_finish()


func _process(delta: float) -> void:
	if _done:
		return
	_t += delta
	var t := _t
	# 1. Hexagon draws on (0.0-0.7).
	_burst.hex = _ease(clampf(t / 0.7, 0.0, 1.0))
	# 2. Blades fan out + shockwave (0.45-1.3).
	_burst.rays = _ease(clampf((t - 0.45) / 0.6, 0.0, 1.0))
	_burst.wave = clampf((t - 0.55) / 0.7, 0.0, 1.0)
	_burst.spin = t * 0.25
	# 3. Logo lands (0.6-1.1), light sweep (1.0-1.5).
	var k := clampf((t - 0.6) / 0.45, 0.0, 1.0)
	_logo.modulate.a = clampf(k * 2.0, 0.0, 1.0)
	var s := lerpf(0.55, 1.0, _back(k))
	_logo.scale = Vector2(s, s)
	_logo.rotation = lerpf(-0.25, 0.0, _ease(k))
	_logo_mat.set_shader_parameter("sweep", lerpf(-0.3, 1.3, clampf((t - 1.0) / 0.5, 0.0, 1.0)))
	_burst.hex_fade = 1.0 - clampf((t - 0.9) / 0.5, 0.0, 1.0) * 0.65
	# 4. Title letters (1.05-1.6), tagline (1.5-1.9).
	for i in _letters.size():
		var lk := clampf((t - 1.05 - i * 0.035) / 0.22, 0.0, 1.0)
		_letters[i].modulate.a = lk
		_letters[i].position.y = (1.0 - _ease(lk)) * 14.0
		# Each letter flashes in cyan and settles to white.
		var settle := clampf((t - 1.3 - i * 0.035) / 0.3, 0.0, 1.0)
		_letters[i].add_theme_color_override("font_color", UiTheme.ACCENT.lerp(UiTheme.TEXT, settle))
	_tagline.modulate.a = clampf((t - 1.5) / 0.4, 0.0, 1.0)
	_skip_hint.modulate.a = clampf((t - 0.3) / 0.4, 0.0, 0.8)
	if t >= 2.6:
		_finish()


func _finish() -> void:
	if _done:
		return
	_done = true
	played = true
	var tw := create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	pivot_offset = size * 0.5
	tw.tween_property(self, "modulate:a", 0.0, 0.35)
	tw.tween_property(self, "scale", Vector2(1.06, 1.06), 0.35)
	tw.chain().tween_callback(func() -> void:
		finished.emit()
		queue_free())


static func _ease(x: float) -> float:
	return 1.0 - pow(1.0 - x, 3.0)


static func _back(x: float) -> float:
	var c1 := 1.70158
	var c3 := c1 + 1.0
	return 1.0 + c3 * pow(x - 1.0, 3.0) + c1 * pow(x - 1.0, 2.0)


## The hexagon, light blades, shockwave and sparkles behind the logo.
class _Burst extends Control:
	var center := Vector2.ZERO
	var hex := 0.0        # 0..1 how much of the outline is drawn
	var hex_fade := 1.0
	var rays := 0.0       # 0..1 fan-out
	var wave := 0.0       # 0..1 shockwave
	var spin := 0.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _process(_d: float) -> void:
		queue_redraw()

	func _draw() -> void:
		var cyan := UiTheme.ACCENT
		# Light blades: long thin wedges from the centre.
		if rays > 0.0:
			for i in 12:
				var a := spin + TAU * i / 12.0 + (0.12 if i % 2 == 0 else -0.05)
				var len := (230.0 + 90.0 * float(i % 3)) * rays
				var w := 0.11 + 0.05 * float(i % 2)
				var p1 := center + Vector2.from_angle(a - w) * len
				var p2 := center + Vector2.from_angle(a + w) * len
				draw_colored_polygon(PackedVector2Array([center, p1, p2]), Color(0.35, 0.68, 0.95, 0.10 * rays))
				draw_line(center, p1, Color(cyan, 0.18 * rays), 1.0, true)
		# Hexagon outline drawn progressively (pointy-top, like the logo).
		if hex > 0.0:
			var r := 190.0
			var pts: Array[Vector2] = []
			for i in 7:
				pts.append(center + Vector2.from_angle(-PI / 2.0 + TAU * i / 6.0) * r)
			var total := 6.0 * hex
			for i in 6:
				var seg := clampf(total - i, 0.0, 1.0)
				if seg <= 0.0:
					break
				var a := pts[i]
				var b := a.lerp(pts[i + 1], seg)
				draw_line(a, b, Color(cyan, 0.85 * hex_fade), 5.0, true)
				draw_line(a, b, Color(cyan, 0.18 * hex_fade), 14.0, true)
		# Shockwave.
		if wave > 0.0 and wave < 1.0:
			draw_arc(center, 60.0 + 420.0 * wave, 0.0, TAU, 96, Color(cyan, 0.5 * (1.0 - wave)), 3.0 * (1.0 - wave) + 1.0, true)
		# Sparkles (four-point stars) that twinkle in after the blades.
		if rays > 0.3:
			var stars := [Vector2(-260, -130), Vector2(250, -170), Vector2(300, 120), Vector2(-220, 160)]
			for i in stars.size():
				var tw := 0.5 + 0.5 * sin(spin * 18.0 + i * 1.7)
				_star(center + stars[i], (6.0 + 3.0 * tw) * rays, Color(1, 1, 1, 0.75 * rays * tw))

	func _star(p: Vector2, r: float, col: Color) -> void:
		var pts := PackedVector2Array()
		for i in 8:
			var a := TAU * i / 8.0 - PI / 2.0
			pts.append(p + Vector2.from_angle(a) * (r if i % 2 == 0 else r * 0.28))
		draw_colored_polygon(pts, col)
