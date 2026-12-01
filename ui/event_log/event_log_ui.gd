class_name EventLogUI
extends PanelContainer
## On-screen combat log panel. Receives CombatEvents during replay and renders
## them color-coded by phase, auto-scrolling to the newest entry.

const MAX_ENTRIES := 80
## Below this viewport width (or in portrait), the combat log starts collapsed
## to a compact toggle pill so it does not cover the narrow battlefield.
const COMPACT_WIDTH := 840.0
const COLLAPSED_WIDTH := 76.0
const COLLAPSED_HEIGHT := 42.0

var _title: Label
var _toggle_btn: Button
var _log: RichTextLabel
var _entries: Array[String] = []
var _collapsed := false
var _user_toggled := false


func _ready() -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.06, 0.1, 0.88)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(10)
	sb.border_color = Color(0.3, 0.45, 0.65, 0.6)
	sb.set_border_width_all(1)
	add_theme_stylebox_override("panel", sb)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	add_child(vbox)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 6)
	vbox.add_child(header)

	_title = Label.new()
	_title.text = "Turn 1 — Combat Log"
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_font_size_override("font_size", 16)
	header.add_child(_title)

	_toggle_btn = Button.new()
	_toggle_btn.text = "Hide"
	_toggle_btn.tooltip_text = "Collapse or expand the combat log"
	_toggle_btn.focus_mode = Control.FOCUS_NONE
	_toggle_btn.custom_minimum_size = Vector2(54, 26)
	_toggle_btn.add_theme_font_size_override("font_size", 12)
	_toggle_btn.pressed.connect(_on_toggle_pressed)
	header.add_child(_toggle_btn)

	_log = RichTextLabel.new()
	_log.bbcode_enabled = true
	_log.scroll_active = true
	_log.scroll_following = true
	_log.selection_enabled = true
	_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_log.add_theme_font_size_override("normal_font_size", 13)
	vbox.add_child(_log)

	_fit_viewport()
	get_viewport().size_changed.connect(_fit_viewport)


func _on_toggle_pressed() -> void:
	_user_toggled = true
	_collapsed = not _collapsed
	_apply_collapsed_state()
	_fit_viewport()


func _apply_collapsed_state() -> void:
	if _log == null:
		return
	_log.visible = not _collapsed
	_title.visible = not _collapsed
	_toggle_btn.text = "Log" if _collapsed else "Hide"
	_toggle_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL if _collapsed else Control.SIZE_SHRINK_END


## Sizes the panel against the viewport (right edge, between top bar and the
## bottom timeline), since it lives directly under a CanvasLayer.
func _fit_viewport() -> void:
	var vs := get_viewport().get_visible_rect().size
	var compact := vs.x < COMPACT_WIDTH or vs.x < vs.y
	if not _user_toggled:
		_collapsed = compact
		_apply_collapsed_state()
	var top := TimelineUI.TOP_BAR_HEIGHT + 6.0
	if _collapsed:
		var w := COLLAPSED_WIDTH
		position = Vector2(vs.x - w - 12.0, top)
		size = Vector2(w, COLLAPSED_HEIGHT)
		return
	var panel_w := minf(368.0, maxf(240.0, vs.x * 0.44))
	position = Vector2(vs.x - panel_w - 12.0, top)
	size = Vector2(panel_w, maxf(0.0, vs.y - top - TimelineUI.panel_height() - 6.0))


func set_turn(n: int) -> void:
	_title.text = "Turn %d — Combat Log" % n


func clear() -> void:
	_entries.clear()
	_log.clear()


func add_event(ev: CombatEvent) -> void:
	add_message(ev.summary(), _phase_color(ev.phase))


## Server replay events arrive as encoded dictionaries (PlanCodec.encode_events).
func add_event_dict(d: Dictionary) -> void:
	add_message("[%.1fs] %s" % [float(d.get("time", 0.0)), str(d.get("message", ""))], _phase_color(int(d.get("phase", -1))))


func add_message(text: String, color: Color = Color(0.9, 0.92, 0.95)) -> void:
	# "[" starts a BBCode tag: escape it so text from the network (unit and
	# player names inside combat messages) can never inject markup.
	_entries.append("[color=#%s]%s[/color]" % [color.to_html(false), text.replace("[", "[lb]")])
	if _entries.size() > MAX_ENTRIES:
		_entries.pop_front()
	_render()


func _render() -> void:
	_log.clear()
	for line in _entries:
		_log.append_text(line + "\n")


func _phase_color(phase: int) -> Color:
	match phase:
		CombatEvent.Phase.STATE:
			return Color(0.45, 0.85, 1.0)
		CombatEvent.Phase.MOVEMENT:
			return Color(0.5, 0.95, 0.6)
		CombatEvent.Phase.DEFENSE:
			return Color(1.0, 0.85, 0.4)
		CombatEvent.Phase.ATTACK:
			return Color(1.0, 0.6, 0.35)
		CombatEvent.Phase.RESOLUTION:
			return Color(1.0, 0.45, 0.45)
		_:
			return Color(0.9, 0.92, 0.95)
