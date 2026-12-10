class_name CoinCounter
extends HBoxContainer
## A coin balance: the pixel coin (ShopArt) and the amount, counting up or
## down to a new value with a little pop. Used by the Hangar sidebar, the
## Shop, and the match-over screens. Text uses the menus' display font, so
## the look's palette pass treats it like every other label.

var value := 0
var _shown := 0.0
var _icon: TextureRect
var _label: Label
var _tw: Tween


## `px`: coin size in pixels (whole multiples of 16 stay crisp).
func _init(start: int = 0, px: float = 32.0, font_size: int = 22, color: Color = Color("ffff55")) -> void:
	add_theme_constant_override("separation", 6)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_icon = TextureRect.new()
	_icon.texture = ShopArt.coin_texture()
	_icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_icon.custom_minimum_size = Vector2(px, px)
	_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_icon)
	_label = UiTheme.display_label("", font_size, color)
	_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_label)
	set_value(start, false)


## Shows `v`; with `animate` the number rolls to it and the coin pops.
func set_value(v: int, animate := true) -> void:
	value = v
	if _tw != null and _tw.is_valid():
		_tw.kill()
	if not animate or not is_inside_tree():
		_shown = v
		_label.text = _fmt(v)
		return
	_tw = create_tween()
	_tw.tween_method(func(x: float) -> void:
		_shown = x
		_label.text = _fmt(roundi(x)), _shown, float(v), clampf(absf(v - _shown) / 120.0, 0.25, 0.9)) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_icon.pivot_offset = _icon.size * 0.5
	var pop := create_tween()
	pop.tween_property(_icon, "scale", Vector2(1.3, 1.3), 0.08)
	pop.tween_property(_icon, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func label() -> Label:
	return _label


## 1234 -> "1,234".
static func _fmt(v: int) -> String:
	var s := str(absi(v))
	var out := ""
	while s.length() > 3:
		out = "," + s.right(3) + out
		s = s.left(s.length() - 3)
	return ("-" if v < 0 else "") + s + out
