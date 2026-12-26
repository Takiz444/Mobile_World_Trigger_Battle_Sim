class_name LevelBar
extends Control
## The Agent Level as a row: a level badge, the XP bar toward the next level
## and the numbers. play() fills the bar with a match's XP (a Progression
## summary), passing through every level reached. Pixel look: DosStyle.

signal level_reached(level: int)

const BADGE_W := 58.0
const FILL := Color("#55ffff")
const LEVEL_COLOR := Color("#ffff55")
const SECONDS := 0.9

var level := 1
var into := 0.0
var need := 100
var _flash := 0.0
var _show_numbers := true


func _init(min_width := 240.0, numbers := true) -> void:
	custom_minimum_size = Vector2(min_width, 28)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_show_numbers = numbers


## Shows a Progression.at() / view() at once.
func show_at(d: Dictionary) -> void:
	level = int(d.get("level", 1))
	into = float(d.get("into", 0))
	need = int(d.get("need", 0))
	tooltip_text = "Agent Level %d" % level
	queue_redraw()


## Fills from the summary's `from` to its `to`; awaitable.
func play(summary: Dictionary) -> void:
	var to: Dictionary = summary["to"]
	show_at(summary["from"])
	var steps := int(to["level"]) - level
	var each := SECONDS / float(steps + 1)
	while level < int(to["level"]) and is_inside_tree():
		await _fill(float(need), each)
		if not is_inside_tree():
			return
		show_at({ "level": level + 1, "into": 0, "need": Progression.need(level + 1) })
		_flash = 1.0
		create_tween().tween_method(func(v: float) -> void:
			_flash = v
			queue_redraw(), 1.0, 0.0, 0.5)
		level_reached.emit(level)
	await _fill(float(to["into"]), each)
	show_at(to)


func _fill(target: float, seconds: float) -> void:
	if not is_inside_tree():
		return
	var tw := create_tween()
	tw.tween_method(func(v: float) -> void:
		into = v
		queue_redraw(), into, target, seconds).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	await tw.finished


func _draw() -> void:
	var h := size.y
	var badge := Rect2(0, 0, BADGE_W, h)
	DosStyle.draw_box(self, badge, DosStyle.INK.lerp(LEVEL_COLOR, _flash * 0.6), LEVEL_COLOR)
	DosStyle.draw_text(self, Vector2(0, h * 0.5 + 6), "LV %d" % level, 2, LEVEL_COLOR, BADGE_W, HORIZONTAL_ALIGNMENT_CENTER)
	var bar := Rect2(BADGE_W + 4, 0, size.x - BADGE_W - 4, h)
	DosStyle.draw_box(self, bar, DosStyle.INK, DosStyle.LINE)
	var inner := bar.grow(-4)
	var k := clampf(into / float(need), 0.0, 1.0) if need > 0 else 1.0
	draw_rect(Rect2(inner.position, Vector2(roundf(inner.size.x * k), inner.size.y)), Color(FILL, 0.65).lerp(Color.WHITE, _flash))
	if _show_numbers:
		DosStyle.draw_text(self, Vector2(bar.position.x, h * 0.5 + 6), "%d/%d XP" % [roundi(into), need] if need > 0 else "TOP LEVEL", 2,
			DosStyle.TEXT, bar.size.x, HORIZONTAL_ALIGNMENT_CENTER)
