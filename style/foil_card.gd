class_name FoilCard
extends Control
## One trigger card held up to the light: the real PixelCard, drawn large and
## floating over its shadow, with holographic pixel foil (card_foil.gdshader).
## It turns under the finger or the mouse, springs back when let go and sways
## by itself while nobody touches it. A quick flick sideways asks for the
## next card (`flicked`).
##
## The card is drawn once at 1x into a small picture; the shader turns it,
## so its pixels stay square. Fills whatever size it is given with the
## largest whole-number scale that fits.

## A sideways flick: 1 = the next card, -1 = the one before.
signal flicked(direction: int)

## The shape a card's foil has most of, by the kind of card (`foil_of`).
enum Foil { STARS, DISCS, RINGS, SWIRLS }

## The size the card is drawn at (3x art), and room round it for its chips.
const CARD := Vector2(84, 112)
const MARGIN := Vector2(12, 12)
## Room it needs around it to turn, as a share of its size.
const ROOM := Vector2(1.12, 1.08)
## How far the finger can turn it (radians), and the idle sway.
const TURN := Vector2(0.5, 0.42)
const SWAY := Vector2(0.2, 0.13)
## The spring that pulls it to where it should face.
const STIFF := 130.0
const DAMP := 13.0
const FLICK_PX := 60.0
const FLICK_SEC := 0.35

var card: TriggerCard
## Where it faces: radians about the upright (x) and the level axis (y).
var tilt := Vector2.ZERO
## Holds it at one tilt (pictures); Vector2.INF: it moves by itself.
var pinned := Vector2.INF

var _spin := Vector2.ZERO
var _t := 0.0
var _touch := Vector2.INF      # where the finger or the mouse is (INF: nowhere)
var _down := Vector2.INF       # where the press began
var _down_at := 0.0
var _view: SubViewport
var _face: PixelCard
var _picture: ColorRect
var _mat: ShaderMaterial


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	_view = SubViewport.new()
	_view.size = Vector2i(CARD + MARGIN * 2.0)
	_view.transparent_bg = true
	_view.gui_disable_input = true
	_view.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	add_child(_view)
	_face = PixelCard.new()
	_face.position = MARGIN
	_face.size = CARD
	_view.add_child(_face)
	_mat = ShaderMaterial.new()
	_mat.shader = preload("res://style/card_foil.gdshader")
	_picture = ColorRect.new()
	_picture.material = _mat
	_picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_picture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_picture)
	var at := PixelCard.parts(CARD)
	for part in ["face", "window", "plate"]:
		var r: Rect2 = at[part]
		_mat.set_shader_parameter(part, Vector4(r.position.x, r.position.y, r.end.x, r.end.y))
	_mat.set_shader_parameter("card_size", CARD)
	_mat.set_shader_parameter("margin", MARGIN)
	_mat.set_shader_parameter("tex_size", Vector2(_view.size))
	var rainbow := PackedVector3Array()
	for i in [DosStyle.LRED, DosStyle.YELLOW, DosStyle.LGREEN, DosStyle.LCYAN, DosStyle.LBLUE, DosStyle.LMAGENTA]:
		var c := DosStyle.c(i)
		rainbow.append(Vector3(c.r, c.g, c.b))
	_mat.set_shader_parameter("rainbow", rainbow)
	_mat.set_shader_parameter("table", Vector3(DosStyle.PANEL.r, DosStyle.PANEL.g, DosStyle.PANEL.b))
	mouse_exited.connect(func() -> void:
		if _down == Vector2.INF:
			_touch = Vector2.INF)


func _ready() -> void:
	_mat.set_shader_parameter("card_tex", _view.get_texture())
	resized.connect(_fit)
	_fit()


## Shows `c`. `from`: it turns in from that side (1 right, -1 left, 0 none).
func show_card(c: TriggerCard, from := 0) -> void:
	card = c
	_face.card = c
	_mat.set_shader_parameter("pattern", foil_of(c))
	_mat.set_shader_parameter("seed", float(c.id.hash() % 97))
	if from != 0:
		tilt = Vector2(1.25 * from, 0.0)
		_spin = Vector2.ZERO
	_push()


## The foil a card is printed on: blades have the most stars, guns discs,
## shields rings, everything else swirls.
static func foil_of(c: TriggerCard) -> Foil:
	match c.card_type:
		TriggerCard.CardType.MELEE:
			return Foil.STARS
		TriggerCard.CardType.RANGED:
			return Foil.DISCS
		TriggerCard.CardType.SHIELD:
			return Foil.RINGS
	return Foil.SWIRLS


## Size of one art pixel on screen.
func pixel_size() -> float:
	return maxf(1.0, floorf(minf(size.x / (CARD.x * ROOM.x), size.y / (CARD.y * ROOM.y))))


func _fit() -> void:
	_mat.set_shader_parameter("area", size)
	_mat.set_shader_parameter("px", pixel_size())


# --- Motion ----------------------------------------------------------------------

func _process(delta: float) -> void:
	step(delta / maxf(Engine.time_scale, 0.001))


## One frame of `dt` seconds.
func step(dt: float) -> void:
	_t += dt
	if pinned != Vector2.INF:
		tilt = pinned
	else:
		var want := wanted()
		# In small steps: a long frame must not make the spring overshoot.
		var left := minf(dt, 0.1)
		while left > 0.0:
			var h := minf(left, 1.0 / 120.0)
			_spin += ((want - tilt) * STIFF - _spin * DAMP) * h
			tilt += _spin * h
			left -= h
	_push()


## Where it should face now: toward the finger, or its slow sway.
func wanted() -> Vector2:
	if _touch == Vector2.INF:
		return Vector2(sin(_t * 0.9) * SWAY.x, sin(_t * 0.63 + 1.0) * SWAY.y)
	var at := (_touch - size * 0.5) / (CARD * pixel_size() * 0.5)
	at = at.clamp(-Vector2.ONE, Vector2.ONE)
	return Vector2(at.x * TURN.x, at.y * TURN.y)


func _push() -> void:
	_mat.set_shader_parameter("tilt", tilt.clampf(-1.3, 1.3))
	_mat.set_shader_parameter("bob", 6.0 + roundf(sin(_t * 1.7) * 4.0))
	_mat.set_shader_parameter("time", _t)


# --- Input -----------------------------------------------------------------------

func _gui_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		if ev.pressed:
			_down = ev.position
			_down_at = _t
			_touch = ev.position
			return
		var moved: Vector2 = ev.position - _down if _down != Vector2.INF else Vector2.ZERO
		_down = Vector2.INF
		# A finger is gone when it lifts; a mouse still points at the card.
		_touch = Vector2.INF if ev.device == InputEvent.DEVICE_ID_EMULATION else ev.position
		if _t - _down_at < FLICK_SEC and absf(moved.x) > FLICK_PX and absf(moved.x) > absf(moved.y) * 1.5:
			_touch = Vector2.INF
			flicked.emit(-1 if moved.x > 0.0 else 1)
	elif ev is InputEventMouseMotion:
		if _down != Vector2.INF or ev.device != InputEvent.DEVICE_ID_EMULATION:
			_touch = ev.position
