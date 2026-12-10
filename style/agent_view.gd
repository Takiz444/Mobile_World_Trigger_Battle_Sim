class_name AgentView
extends Control
## A squad character standing on a Trion stage in the pixel look: the
## PixelAgent art at the largest whole-pixel scale that fits, in a holo beam
## over a floor grid, alive (blinks, Trion motes rise, held cubes bob,
## spare cubes orbit, a glint runs along blades and barrels, Grasshopper
## hops). Whenever the look changes (a trigger equipped, a hand switched) the
## new look is rebuilt bottom-up behind a Trion scan line ("Trigger on").
##
## Used by the Squad page (hover a slot: that hand switches to it) and the
## Loadout page (try a trigger on before equipping it).

## A look changed (after set_unit). `held`: [main card, sub card] or nulls.
signal look_changed(held: Array)

## Seconds the scan line takes to rebuild the character.
const REBUILD_SEC := 0.36
## Largest whole-pixel scale (bigger looks blocky next to the menus' text).
const MAX_SCALE := 6
## Art pixels of stage kept clear around the character (W x H canvas).
const MARGIN := Vector2i(4, 2)

var _look: Dictionary = {}
var _tex: ImageTexture
var _old_tex: ImageTexture
var _rebuild := 1.0         # 0..1 progress of the scan-line rebuild
## Seconds of frame time (advances by frame, like PixelCard's sway).
var _t := 0.0
var _frame := -1


func _init() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	mouse_filter = Control.MOUSE_FILTER_PASS
	clip_contents = true
	custom_minimum_size = Vector2(PixelAgent.W + MARGIN.x * 2, PixelAgent.H + MARGIN.y)
	visibility_changed.connect(func() -> void: set_process(is_visible_in_tree()))


## Shows unit `u` (`variant`: its squad position, for the hair) holding the
## `focus` slot (x: 0 main / 1 sub, y: slot) when it can be held.
func set_unit(u: UnitData, variant: int, focus := Vector2i(-1, -1)) -> void:
	if u == null:
		return
	show_look(PixelAgent.for_unit(u, variant, focus))


func show_look(look: Dictionary) -> void:
	if not _look.is_empty() and look.get("key") == _look.get("key"):
		return
	# The first look builds from nothing; later ones replace the old look.
	_old_tex = _tex
	_look = look
	_tex = ImageTexture.create_from_image(look["image"] as Image)
	_rebuild = 0.0
	queue_redraw()
	look_changed.emit(held())


## [main card, sub card] in the hands now (nulls for empty hands).
func held() -> Array:
	return _look.get("held", [null, null])


## Plays the "Trigger on" rebuild again (a tap on the character).
func replay() -> void:
	_old_tex = null
	_rebuild = 0.0
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		replay()


func _process(delta: float) -> void:
	_t += delta
	if _rebuild < 1.0:
		_rebuild = minf(1.0, _rebuild + delta / REBUILD_SEC)
		queue_redraw()
		return
	# Pixel animation: 12 frames a second is plenty and keeps redraws cheap.
	var f := int(_t * 12.0)
	if f != _frame:
		_frame = f
		queue_redraw()


# --- Layout ----------------------------------------------------------------------

## Whole-pixel scale for a stage of `stage` size (at least 1).
static func art_scale(stage: Vector2) -> int:
	var fit := minf(stage.x / (PixelAgent.W + MARGIN.x * 2), stage.y / (PixelAgent.H + MARGIN.y))
	return clampi(int(fit), 1, MAX_SCALE)


# --- Drawing ----------------------------------------------------------------------

var _s := 1
var _o := Vector2.ZERO     # screen position of art pixel (0, 0)
var _canvas := Vector2i.ZERO  # art pixel of the character canvas' top-left


func _draw() -> void:
	if _tex == null:
		return
	_s = art_scale(size)
	var cols := int(size.x / _s)
	var rows := int(size.y / _s)
	_o = ((size - Vector2(cols, rows) * _s) * 0.5).floor()
	_canvas = Vector2i((cols - PixelAgent.W) / 2, maxi(0, rows - PixelAgent.H - 3))
	var cx := _canvas.x + 23.5
	var floor_y := _canvas.y + PixelAgent.FEET_Y + 1
	var lift := _hop()

	_beam(cols, cx, floor_y)
	_floor(cols, rows, cx, floor_y)
	_pad(cx, floor_y, lift)
	_motes(cx, floor_y)
	_sparkles(cx, floor_y)
	_orbit_cubes(false, lift)
	_sprite(lift)
	_held_cubes(lift)
	_orbit_cubes(true, lift)
	_glint(lift)
	_blink(lift)
	_scan_line(lift)


## Art pixel rect -> screen.
func _r(x: float, y: float, w: float = 1.0, h: float = 1.0) -> Rect2:
	return Rect2(_o + Vector2(floorf(x), floorf(y)) * _s, Vector2(w, h) * _s)


## The holo beam behind the character: a DOS-blue column of light that
## widens a little toward the floor, its sides and top fading out in a
## checker dither (no translucency: the menus' palette pass keeps it exact),
## with dashed scan lines drifting down it.
func _beam(cols: int, cx: float, floor_y: int) -> void:
	var blue := DosStyle.c(DosStyle.BLUE)
	var scan := DosStyle.c(DosStyle.LBLUE)
	var aura := int(_look.get("aura", -1))
	if aura >= 0:
		# A skin's stage: its scan lines in the skin's colour.
		scan = DosStyle.c(DosStyle.tones(aura).x)
	var drift := int(_t * 5.0)
	const FADE := 2       # dithered columns each side, rows at the top
	for y in floor_y:
		var hw := 12.0 + floorf(3.0 * y / maxf(1.0, floor_y))
		var x0 := int(floorf(cx - hw))
		var x1 := int(ceilf(cx + hw))     # exclusive
		if y < FADE:
			for x in range(maxi(0, x0), mini(cols, x1)):
				if posmod(x + y, 2) == 0:
					draw_rect(_r(x, y), blue)
			continue
		draw_rect(_r(maxi(0, x0), y, mini(cols, x1) - maxi(0, x0), 1), blue)
		for k in FADE:
			for x in [x0 - 1 - k, x1 + k]:
				if x >= 0 and x < cols and posmod(x + y, 2 + k) == 0:
					draw_rect(_r(x, y), blue)
		if posmod(y - drift, 9) == 0:
			for x in range(x0 + 2, x1 - 2, 2):
				draw_rect(_r(x, y), scan)


## The floor: a perspective grid fading out from the stage.
func _floor(cols: int, rows: int, cx: float, floor_y: int) -> void:
	var grid := DosStyle.c(DosStyle.BLUE)
	var off := [0, 2, 5, 9, 14, 20]
	for d in off:
		var y: int = floor_y + int(d)
		if y >= rows:
			break
		draw_rect(_r(0, y, cols, 1), grid)
	var vp_y := floor_y - 24.0
	var bottom := float(rows)
	for k in range(-6, 7):
		var xb := cx + k * 11.0
		for y in range(floor_y, rows):
			var x := cx + (xb - cx) * (y - vp_y) / (bottom - vp_y)
			draw_rect(_r(x, y), grid)


## The Trion pad under the feet (a ring that pulses between two cyans) and
## the character's shadow, which shrinks while it hops.
func _pad(cx: float, floor_y: int, lift: int) -> void:
	var lit := sin(_t * 2.2) > -0.3
	_ellipse(cx, floor_y, 17.0, 4.0, DosStyle.c(DosStyle.BLUE), true)
	_ellipse(cx, floor_y, 17.0, 4.0, DosStyle.c(DosStyle.LCYAN if lit else DosStyle.CYAN), false)
	if bool(_look.get("jump", false)) and lift > 0:
		_ellipse(cx, floor_y, 12.0 + lift, 2.0 + floorf(lift * 0.3), DosStyle.c(DosStyle.LGREEN), false)
	_ellipse(cx, floor_y, maxf(4.0, 9.0 - lift), 1.0, DosStyle.INK, true)


## A pixel ellipse (outline or filled) centred between pixels on cx, on row
## cy, in art pixels. The outline joins each column to the next, so steep
## ends have no gaps.
func _ellipse(cx: float, cy: float, rx: float, ry: float, col: Color, filled: bool) -> void:
	var n := int(rx)
	var dys: Array[float] = []
	for xi in range(0, n + 1):
		var t := 1.0 - (xi * xi) / (rx * rx)
		dys.append(roundf(ry * sqrt(maxf(0.0, t))))
	for xi in range(0, n + 1):
		var dy := dys[xi]
		# Pixel columns mirrored about cx (cx sits between two columns).
		for x in [floorf(cx) + 1.0 + xi, floorf(cx) - xi]:
			if filled:
				draw_rect(_r(x, cy - dy, 1, dy * 2.0 + 1.0), col)
				continue
			var lo := dys[xi + 1] if xi < n else 0.0
			var run := maxf(1.0, dy - lo)
			draw_rect(_r(x, cy - dy, 1, run), col)
			draw_rect(_r(x, cy + dy - run + 1.0, 1, run), col)


## Trion motes rising in the beam (deterministic, not random). A skin's
## aura colours them; Sakura's petals drift down instead, swaying.
func _motes(cx: float, floor_y: int) -> void:
	var aura := int(_look.get("aura", -1))
	var tone := DosStyle.tones(aura) if aura >= 0 else Vector2i(DosStyle.LCYAN, DosStyle.CYAN)
	var petals := bool(_look.get("petals", false))
	for i in (16 if aura >= 0 else 12):
		var h1 := fposmod(sin(i * 12.9898) * 43758.5453, 1.0)
		var h2 := fposmod(sin(i * 78.233) * 12345.678, 1.0)
		var speed := 3.0 + h2 * 5.0
		var fall := fposmod(_t * speed + h1 * floor_y, float(floor_y))
		var y := fall if petals else floor_y - fall
		var x := cx - 16.0 + h1 * 32.0 + sin(_t * (2.1 if petals else 1.3) + i) * (2.5 if petals else 1.0)
		var col := DosStyle.c(tone.x if i % 3 == 0 else tone.y)
		draw_rect(_r(x, y), col)
		if petals and i % 2 == 0:
			draw_rect(_r(x + 1.0, y), col)   # a petal is two pixels wide


## Rarer skins: four-point stars twinkling around the character, each on
## its own beat (deterministic).
func _sparkles(cx: float, floor_y: int) -> void:
	if not bool(_look.get("sparkle", false)) or _rebuild < 1.0:
		return
	var aura := int(_look.get("aura", DosStyle.YELLOW))
	var spots := [Vector2(-19, 10), Vector2(17, 6), Vector2(-14, 30), Vector2(20, 26), Vector2(-21, 44), Vector2(15, 41)]
	for k in spots.size():
		var phase := fposmod(_t * 0.9 + k * 0.37, 1.0)
		if phase > 0.45:
			continue
		var p: Vector2 = Vector2(cx, _canvas.y) + spots[k]
		var big := phase > 0.12 and phase < 0.3
		var col := DosStyle.c(DosStyle.WHITE if big else aura)
		draw_rect(_r(p.x, p.y), col)
		if big:
			for o in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
				draw_rect(_r(p.x + o.x, p.y + o.y), DosStyle.c(aura))


## Grasshopper: a short hop every few seconds. Art pixels up.
func _hop() -> int:
	if not bool(_look.get("jump", false)) or _rebuild < 1.0:
		return 0
	var period := 4.5
	var t := fposmod(_t, period)
	if t > 0.5:
		return 0
	return int(roundf(sin(PI * t / 0.5) * 6.0))


func _sprite(lift: int) -> void:
	var at := Vector2(_canvas) - Vector2(0, lift)
	var size_px := Vector2(PixelAgent.W, PixelAgent.H)
	if _rebuild >= 1.0:
		draw_texture_rect(_tex, _r(at.x, at.y, size_px.x, size_px.y), false)
		return
	# Rebuild: new rows below the scan line, old ones (if any) above it.
	var line := _scan_row()
	if _old_tex != null and line > 0:
		draw_texture_rect_region(_old_tex, _r(at.x, at.y, size_px.x, line), Rect2(0, 0, size_px.x, line))
	if line < PixelAgent.H:
		draw_texture_rect_region(_tex, _r(at.x, at.y + line, size_px.x, PixelAgent.H - line),
			Rect2(0, line, size_px.x, PixelAgent.H - line))


## Canvas row of the rebuild scan line (eases up from the feet).
func _scan_row() -> int:
	var e := 1.0 - pow(1.0 - _rebuild, 2.0)
	return int(roundf((PixelAgent.FEET_Y + 1) * (1.0 - e)))


func _scan_line(lift: int) -> void:
	if _rebuild >= 1.0:
		return
	var y := _canvas.y - lift + _scan_row()
	var x0 := _canvas.x + 6
	draw_rect(_r(x0, y, PixelAgent.W - 12, 1), DosStyle.c(DosStyle.LCYAN))
	for k in 5:
		var x := x0 + fposmod(k * 9.7 + _rebuild * 40.0, PixelAgent.W - 12.0)
		draw_rect(_r(x, y - 1), DosStyle.c(DosStyle.WHITE))


## A small Trion cube with an ink edge: top half `core`, bottom `edge`.
func _cube(x: float, y: float, n: int, core: Color, edge: Color) -> void:
	draw_rect(_r(x - 1.0, y - 1.0, n + 2, n + 2), DosStyle.INK)
	draw_rect(_r(x, y, n, n), edge)
	draw_rect(_r(x, y, n, ceilf(n / 2.0)), core)
	draw_rect(_r(x, y), DosStyle.c(DosStyle.WHITE))


## Shooter triggers in hand: a cube floating over the palm, bobbing, with
## two splinters circling it (a Trion cube splits into bullets).
func _held_cubes(lift: int) -> void:
	for c in _look.get("cubes", []):
		if not bool(c["held"]):
			continue
		var at: Vector2 = c["at"]
		var phase := float(c["side"]) * 1.7
		var bob := roundf(sin(_t * 3.0 + phase))
		var x := _canvas.x + at.x - 2.0
		var y := _canvas.y + at.y - 2.0 + bob - lift
		_cube(x, y, 4, c["core"], c["edge"])
		for k in 2:
			var a := _t * 2.4 + phase + k * PI
			draw_rect(_r(x + 1.5 + cos(a) * 5.0, y + 1.5 + sin(a) * 2.0), c["core"])


## Spare shooter triggers: small cubes orbiting the head; the half of the
## orbit behind the head is drawn before the character.
func _orbit_cubes(front: bool, lift: int) -> void:
	for c in _look.get("cubes", []):
		if bool(c["held"]):
			continue
		var n := float(c["count"])
		var a := _t * 1.4 + float(c["index"]) * TAU / n
		if (sin(a) >= 0.0) != front:
			continue
		var at: Vector2 = c["at"]
		var x := _canvas.x + at.x + cos(a) * 16.0 - 1.0
		var y := _canvas.y + at.y + sin(a) * 3.0 - 1.0 - lift
		_cube(x, y, 3, c["core"], c["edge"])


## Every few seconds a glint runs along one blade or barrel.
func _glint(lift: int) -> void:
	var lines: Array = _look.get("glints", [])
	if lines.is_empty() or _rebuild < 1.0:
		return
	var every := 2.6
	var k := int(_t / every)
	var t := fposmod(_t, every) / 0.45
	if t >= 1.0:
		return
	var pts: PackedVector2Array = lines[k % lines.size()]
	if pts.is_empty():
		return
	var i := mini(pts.size() - 1, int(t * pts.size()))
	for j in [i, i - 1]:
		if j >= 0:
			var p := pts[j]
			draw_rect(_r(_canvas.x + p.x, _canvas.y + p.y - lift), DosStyle.c(DosStyle.WHITE if j == i else DosStyle.YELLOW))


## A blink every few seconds: the eyes shut to a line.
func _blink(lift: int) -> void:
	if _rebuild < 1.0 or fposmod(_t, 3.7) > 0.13 or bool(_look.get("visor", false)):
		return
	for e in PixelAgent.EYES:
		var x := _canvas.x + e.x
		var y := _canvas.y + e.y - lift
		draw_rect(_r(x, y, 2, 1), DosStyle.c(PixelAgent.SKIN))
		draw_rect(_r(x, y + 1, 2, 1), DosStyle.INK)
