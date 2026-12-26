class_name HomePage
extends BasePage
## Home: the active squad at a glance (tap a unit to edit it), how a turn
## works, and the play panel: Ranked online / Practice vs AI / Play a friend
## with one big BATTLE button.

const MODES: Array[String] = ["ranked", "practice", "friend"]

var _mode := 0
var _ranked_live := true
var _subtitle: Label
var _resume_banner: PanelContainer
var _resume_label: Label
var _squad_card: PanelContainer
var _preset_chip_box: HBoxContainer
var _unit_rows: VBoxContainer
var _steps: BoxContainer
var _play_card: PanelContainer
var _tabs: UiKit.SegmentedTabs
var _mode_title: Label
var _mode_desc: Label
var _tiles: HBoxContainer
var _mode_body: VBoxContainer
var _status: Label
var _battle: UiKit.HeroButton
var _name_input: LineEdit
var _server_input: LineEdit
var _join_input: LineEdit
var _fast_turns: CheckBox
var _live_card: UiKit.HoverCard
var _slow_card: UiKit.HoverCard


func build() -> void:
	var row := UiKit.flow_box(12 if UiKit.portrait else 20)
	if UiKit.portrait:
		# Upright: one scrolling column, the play panel on top.
		var scroll := ScrollContainer.new()
		scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		add_child(scroll)
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scroll.add_child(row)
	else:
		row.set_anchors_preset(Control.PRESET_FULL_RECT)
		add_child(row)

	# --- Left: header, resume banner, squad, how a turn works -------------------
	var left := UiKit.vbox(14)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(left)
	var head := UiKit.vbox(-4)
	left.add_child(head)
	head.visible = not UiKit.portrait
	head.add_child(UiTheme.display_label("Ready for battle", 40))
	_subtitle = UiTheme.label("", 14, UiTheme.TEXT_DIM)
	head.add_child(_subtitle)

	_resume_banner = PanelContainer.new()
	_resume_banner.add_theme_stylebox_override("panel", UiTheme.box(Color(0.08, 0.2, 0.14, 0.95), Color(UiTheme.GOOD, 0.7), 12, 10))
	_resume_banner.visible = false
	(row if UiKit.portrait else left).add_child(_resume_banner)
	var rrow := UiKit.hbox(12)
	_resume_banner.add_child(rrow)
	rrow.add_child(_LiveDot.new(UiTheme.GOOD))
	_resume_label = UiKit.bold("", 15, UiTheme.TEXT)
	_resume_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_resume_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rrow.add_child(_resume_label)
	var rejoin := Button.new()
	rejoin.text = "Rejoin match"
	rejoin.tooltip_text = "Get back into your online match that is still running"
	UiTheme.style_primary(rejoin, UiTheme.GOOD)
	UiTheme.add_press_feedback(rejoin)
	rejoin.pressed.connect(func() -> void: hub.resume_match())
	rrow.add_child(rejoin)

	_squad_card = UiKit.card()
	left.add_child(_squad_card)
	var sq := UiKit.vbox(10)
	_squad_card.add_child(sq)
	var sq_head := UiKit.hbox(10)
	sq.add_child(sq_head)
	var cap := UiTheme.caption("Active squad")
	cap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sq_head.add_child(cap)
	_preset_chip_box = UiKit.hbox(0)
	sq_head.add_child(_preset_chip_box)
	sq_head.add_child(UiKit.spacer())
	var presets := UiKit.link_button("Presets")
	presets.pressed.connect(func() -> void: hub.go("presets"))
	sq_head.add_child(presets)
	var edit := UiKit.link_button("Edit squad  ›")
	edit.pressed.connect(func() -> void: hub.go("squad"))
	sq_head.add_child(edit)
	_unit_rows = UiKit.vbox(8)
	sq.add_child(_unit_rows)

	var how := UiKit.card(UiTheme.SURFACE, UiTheme.LINE, 16, 16)
	left.add_child(how)
	var how_box := UiKit.vbox(8)
	how.add_child(how_box)
	how_box.add_child(UiTheme.caption("How a turn works"))
	_steps = UiKit.flow_box(10)
	how_box.add_child(_steps)
	var steps := [
		["01", "Plan", "Every character gets 5 seconds: a Movement lane and an Actions lane."],
		["02", "Submit", "Both players lock in at once. Neither side sees the other plan."],
		["03", "Resolve", "Plans play out together. You only see enemies your squad can see."],
	]
	for s in steps:
		var st := PanelContainer.new()
		st.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		st.add_theme_stylebox_override("panel", UiTheme.box(Color(0.05, 0.075, 0.13, 0.9), Color(0, 0, 0, 0), 12, 12))
		_steps.add_child(st)
		var sb := UiKit.vbox(0)
		st.add_child(sb)
		var t := UiKit.hbox(8)
		sb.add_child(t)
		t.add_child(UiTheme.display_label(s[0], 26, UiTheme.ACCENT))
		var name_l := UiTheme.display_label(s[1], 22, UiTheme.TEXT)
		name_l.size_flags_vertical = Control.SIZE_SHRINK_END
		t.add_child(name_l)
		sb.add_child(UiKit.wrap_label(s[2], 13))

	# --- Right: the play panel ---------------------------------------------------
	_play_card = UiKit.card(UiTheme.SURFACE, UiTheme.LINE, 18, 18)
	_play_card.custom_minimum_size = Vector2(0 if UiKit.portrait else 372, 0)
	row.add_child(_play_card)
	if UiKit.portrait:
		# Over the squad: first a match to rejoin, then the play panel.
		row.move_child(_resume_banner, 0)
		row.move_child(_play_card, 1)
	var play := UiKit.vbox(12)
	_play_card.add_child(play)
	_tabs = UiKit.SegmentedTabs.new(["Ranked", "Practice", "Friend"])
	_tabs.changed.connect(_set_mode)
	play.add_child(_tabs)
	var title_box := UiKit.vbox(2)
	play.add_child(title_box)
	_mode_title = UiTheme.display_label("", 30)
	title_box.add_child(_mode_title)
	_mode_desc = UiKit.wrap_label("", 14)
	title_box.add_child(_mode_desc)
	_tiles = UiKit.hbox(8)
	play.add_child(_tiles)
	_mode_body = UiKit.vbox(8)
	play.add_child(_mode_body)
	play.add_child(UiKit.spacer(false))

	_server_input = LineEdit.new()
	_server_input.text = MatchSession.server_url
	_server_input.placeholder_text = "Server URL (dev)"
	_server_input.tooltip_text = "Development builds only: which server to play on"
	_server_input.add_theme_font_size_override("font_size", 13)
	# Store builds always talk to the production server (ServerConfig).
	_server_input.visible = ServerConfig.allow_custom_server()
	play.add_child(_server_input)

	_status = UiKit.wrap_label("", 13, Color(1.0, 0.75, 0.55))
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.visible = false
	play.add_child(_status)

	# The BATTLE button over a soft pulsing glow.
	var stack := Control.new()
	stack.custom_minimum_size = Vector2(0, 80)
	play.add_child(stack)
	var glow := UiKit.Glow.new(UiTheme.ACCENT)
	glow.set_anchors_preset(Control.PRESET_FULL_RECT)
	stack.add_child(glow)
	_battle = UiKit.hero_button("BATTLE", "")
	_battle.set_anchors_preset(Control.PRESET_FULL_RECT)
	_battle.pressed.connect(_on_battle)
	stack.add_child(_battle)

	# Persistent inputs (rebuilt bodies re-parent them).
	_name_input = LineEdit.new()
	_name_input.placeholder_text = "Your player name"
	_name_input.tooltip_text = "The name other players see"
	_name_input.max_length = NameRules.PLAYER_NAME_MAX
	_name_input.text = str(hub.account().get("name", ""))
	_join_input = LineEdit.new()
	_join_input.placeholder_text = "Room code"
	_join_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_join_input.text_submitted.connect(func(_t: String) -> void: hub.join_room(_join_input.text))
	_fast_turns = CheckBox.new()
	_fast_turns.text = "Fast turns (%d s, both online)" % Ladder.LIVE_TURN_SEC
	_fast_turns.tooltip_text = "Play on the live turn clock. Off: take your time, turns can wait for hours."
	_set_mode(0)


## The inputs moved between mode bodies aren't freed with the page when
## they're parked outside the tree.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for n in [_name_input, _join_input, _fast_turns]:
			if is_instance_valid(n) and (n as Node).get_parent() == null:
				(n as Node).free()


func refresh() -> void:
	var acc := hub.account()
	var arena := str(acc.get("arena", ""))
	_subtitle.text = "%s  ·  Season 1%s" % ["Signed in as %s" % acc.get("name", "") if hub.is_signed_in() \
		else ("Playing as %s" % acc.get("name", "") if str(acc.get("name", "")) != "" else "Playing as a guest"),
		"  ·  %s" % arena if arena != "" else ""]
	clear(_preset_chip_box)
	var preset := hub.active_preset_name()
	_preset_chip_box.add_child(UiKit.chip(preset if preset != "" else "Custom", UiTheme.GOOD if preset != "" else UiTheme.TEXT_DIM))
	clear(_unit_rows)
	for i in hub.units.size():
		_unit_rows.add_child(_unit_row(i))
	refresh_resume()
	if _mode == 0:
		_set_mode(0)


func stagger_nodes() -> Array:
	var out: Array = []
	out.append_array(_unit_rows.get_children())
	out.append_array(_steps.get_children())
	out.append(_play_card)
	return out


func refresh_account() -> void:
	if _name_input != null:
		var acc := hub.account()
		if str(acc.get("name", "")) != "":
			_name_input.text = str(acc["name"])
	refresh()


func refresh_resume() -> void:
	var matches: Array = hub.resumable
	_resume_banner.visible = not matches.is_empty()
	if matches.is_empty():
		return
	var live := matches.any(func(m: Dictionary) -> bool: return str(m.get("mode", "")) == "live")
	_resume_label.text = "Your live match is still running. Get back in before the clock runs out!" if live \
		else "You have %d ranked match%s in progress." % [matches.size(), "" if matches.size() == 1 else "es"]


func server_url() -> String:
	return _server_input.text if _server_input != null else ""


func show_status(text: String, is_error := true) -> void:
	_status.text = text
	_status.visible = text != ""
	_status.add_theme_color_override("font_color", Color(1.0, 0.72, 0.55) if is_error else UiTheme.GOOD)
	if text != "":
		UiKit.pop(_status, 1.04)


## One unit: color edge, badge, name + type, stats, Trion bar, 8 slots.
func _unit_row(i: int) -> Control:
	var u := hub.units[i]
	var col := UiTheme.unit_color(u)
	var card := UiKit.HoverCard.new(col, Color(0.055, 0.08, 0.14, 0.95), 14, 12)
	UiKit.set_unit_strip(card, u)
	card.tooltip_text = "Edit %s" % u.unit_name
	card.pressed.connect(func() -> void: hub.go("squad", { "unit": i }))
	var row := UiKit.hbox(14)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(row)
	row.add_child(UiKit.unit_badge(u, 48, i))
	var upright := UiKit.portrait
	var mid := UiKit.vbox(6)
	mid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(mid)
	var name_row := UiKit.hbox(8)
	name_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mid.add_child(name_row)
	name_row.add_child(UiTheme.display_label(u.unit_name, 22))
	name_row.add_child(UiKit.chip(UiTheme.unit_type_name(u), col))
	var stats := UiTheme.label("%d HP  ·  %d%% speed  ·  %d ATK" % [u.base_trion_hp, roundi(u.tempo * 100.0), u.attack_rating], 13, UiTheme.TEXT_DIM)
	stats.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if upright else HORIZONTAL_ALIGNMENT_RIGHT
	(mid if upright else name_row).add_child(stats)
	var bottom := UiKit.hbox(14)
	bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mid.add_child(bottom)
	bottom.add_child(UiKit.trigger_strip(u, 24 if upright else 30))
	if upright:
		return card
	var trion := UiKit.vbox(3)
	trion.mouse_filter = Control.MOUSE_FILTER_IGNORE
	trion.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(trion)
	var tl := UiTheme.label("Trion  %d / %d" % [u.get_total_trion_cost(), u.max_trion_capacity], 12, UiTheme.TEXT_DIM)
	tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	trion.add_child(tl)
	var bar := UiKit.TrionBar.new(8)
	trion.add_child(bar)
	bar.set_unit(u, false)
	return card


# --- Play panel -------------------------------------------------------------------

func _set_mode(i: int) -> void:
	_mode = i
	if _join_input.get_parent() != null:
		_join_input.get_parent().remove_child(_join_input)
	for c in _mode_body.get_children():
		_mode_body.remove_child(c)
		if c != _name_input and c != _fast_turns:
			c.queue_free()
	clear(_tiles)
	var acc := hub.account()
	match MODES[i]:
		"ranked":
			_mode_title.text = "Ranked online"
			_mode_desc.text = "Matched against a player of your skill. If nobody is searching, a bot plays (marked BOT)."
			_tiles.add_child(UiKit.stat_tile("Format", "3 v 3"))
			_tiles.add_child(UiKit.stat_tile("Turn", "%d s" % Ladder.LIVE_TURN_SEC if _ranked_live else "Async"))
			_tiles.add_child(UiKit.stat_tile("Trophies", str(int(acc.get("trophies", 0))) if acc.has("trophies") else "—", UiTheme.CAT_SHOOTER))
			if not hub.is_signed_in() and acc.is_empty():
				_mode_body.add_child(_name_input)
			_live_card = _option("Live match", "Both online · %d s planning · trophies" % Ladder.LIVE_TURN_SEC, _ranked_live)
			_live_card.pressed.connect(func() -> void: _pick_ranked(true))
			_mode_body.add_child(_live_card)
			_slow_card = _option("Slow match", "Submit a turn whenever you like, over hours", not _ranked_live)
			_slow_card.pressed.connect(func() -> void: _pick_ranked(false))
			_mode_body.add_child(_slow_card)
			_battle.set_text_lines("BATTLE", "Find a live ranked match" if _ranked_live else "Find a slow ranked match")
		"practice":
			_mode_title.text = "Practice vs bot"
			_mode_desc.text = "Try your squad against a bot. Offline, no account, no clock."
			_tiles.add_child(UiKit.stat_tile("Format", "3 v 3"))
			_tiles.add_child(UiKit.stat_tile("Turn", "Untimed"))
			_tiles.add_child(UiKit.stat_tile("Ranked", "No"))
			_mode_body.add_child(UiTheme.caption("Bot level"))
			var choices: Array[String] = [PracticeLevel.AUTO]
			choices.append_array(BotLevels.IDS)
			var picker := UiKit.SegmentedTabs.new(["Auto"] + BotLevels.IDS.map(BotLevels.name_of), UiTheme.CAT_SHOOTER, 14)
			picker.name = "BotLevelTabs"
			picker.select(choices.find(PracticeLevel.pick()))
			_mode_body.add_child(picker)
			var about := UiKit.wrap_label("", 13)
			about.custom_minimum_size.y = 52
			_mode_body.add_child(about)
			picker.changed.connect(func(k: int) -> void:
				PracticeLevel.choose(choices[k])
				about.text = _level_text())
			about.text = _level_text()
			# Other offline ways in: the guided tutorial and the portrait arena.
			var more := UiKit.hbox(8)
			_mode_body.add_child(more)
			var tutorial := Button.new()
			tutorial.name = "PlayTutorialButton"
			tutorial.text = "Play Tutorial (Done)" if SquadStore.is_tutorial_completed() else "Play Tutorial"
			tutorial.tooltip_text = "A guided 3-turn battle that teaches the basics (no account needed)"
			tutorial.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			UiTheme.add_press_feedback(tutorial)
			tutorial.pressed.connect(hub.start_tutorial)
			more.add_child(tutorial)
			var arena := Button.new()
			arena.name = "ArenaButton"
			arena.text = "Arena (portrait)"
			arena.tooltip_text = "Fast portrait battle vs a bot: draw paths, play cards, one agent at a time"
			arena.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			UiTheme.add_press_feedback(arena)
			arena.pressed.connect(hub.start_arena)
			arena.visible = not UiKit.portrait   # upright, BATTLE plays there anyway
			more.add_child(arena)
			_battle.set_text_lines("BATTLE", "Start a practice match")
		"friend":
			_mode_title.text = "Play a friend"
			_mode_desc.text = "Unranked. Create a room and send the code, or join your friend's."
			_tiles.add_child(UiKit.stat_tile("Format", "3 v 3"))
			_tiles.add_child(UiKit.stat_tile("Turn", "Your call"))
			_tiles.add_child(UiKit.stat_tile("Ranked", "No"))
			_mode_body.add_child(_fast_turns)
			var join := UiKit.hbox(8)
			_mode_body.add_child(join)
			join.add_child(_join_input)
			var jb := Button.new()
			jb.text = "Join"
			jb.custom_minimum_size = Vector2(84, 0)
			UiTheme.add_press_feedback(jb)
			jb.pressed.connect(func() -> void: hub.join_room(_join_input.text))
			join.add_child(jb)
			_battle.set_text_lines("CREATE ROOM", "Get a code to send your friend")
	if is_inside_tree():
		UiKit.stagger_in(_mode_body.get_children() + _tiles.get_children(), 0.035)


func _pick_ranked(live: bool) -> void:
	_ranked_live = live
	_live_card.selected = live
	_slow_card.selected = not live
	_battle.set_text_lines("BATTLE", "Find a live ranked match" if live else "Find a slow ranked match")
	var turn_tile := _tiles.get_child(1)
	_tiles.remove_child(turn_tile)
	turn_tile.queue_free()
	var t := UiKit.stat_tile("Turn", "%d s" % Ladder.LIVE_TURN_SEC if live else "Async")
	_tiles.add_child(t)
	_tiles.move_child(t, 1)


## What the picked bot level means.
static func _level_text() -> String:
	if PracticeLevel.pick() == PracticeLevel.AUTO:
		return "Now %s. Three wins in a row bring a stronger bot, two losses a weaker one." % BotLevels.name_of(PracticeLevel.auto_level())
	return str(BotLevels.LEVELS[PracticeLevel.pick()]["pitch"]) + " It sees only what its squad sees."


## A radio-style option card.
func _option(title: String, sub: String, on: bool) -> UiKit.HoverCard:
	var c := UiKit.HoverCard.new(UiTheme.ACCENT, Color(0.05, 0.075, 0.13, 0.95), 12, 12)
	c.selected = on
	var row := UiKit.hbox(12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.add_child(row)
	row.add_child(_Radio.new(c))
	var b := UiKit.vbox(0)
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(b)
	b.add_child(UiKit.bold(title, 16))
	var s := UiTheme.label(sub, 13, UiTheme.TEXT_DIM)
	s.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.add_child(s)
	return c


func _bullet(icon_name: String, text: String) -> Control:
	var row := UiKit.hbox(10)
	row.add_child(UiKit.hud_icon_rect(icon_name, 20, UiTheme.ACCENT))
	var l := UiKit.wrap_label(text, 14, UiTheme.TEXT)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(l)
	return row


func _on_battle() -> void:
	show_status("", false)
	match MODES[_mode]:
		"ranked":
			hub.find_ranked("live" if _ranked_live else "async", _name_input.text)
		"practice":
			hub.start_practice()
		"friend":
			hub.host_room(_fast_turns.button_pressed)


## The radio circle of an option card (filled when its card is selected).
class _Radio extends Control:
	var owner_card: UiKit.HoverCard

	func _init(c: UiKit.HoverCard) -> void:
		owner_card = c
		custom_minimum_size = Vector2(22, 22)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _process(_d: float) -> void:
		queue_redraw()

	func _draw() -> void:
		var c := size * 0.5
		var on := owner_card.selected
		draw_arc(c, 9.0, 0.0, TAU, 32, UiTheme.ACCENT if on else UiTheme.TEXT_FAINT, 2.0, true)
		if on:
			draw_circle(c, 5.0, UiTheme.ACCENT)


## A softly pulsing status dot ("live").
class _LiveDot extends Control:
	var color: Color
	var _t := 0.0

	func _init(c: Color) -> void:
		color = c
		custom_minimum_size = Vector2(16, 16)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _process(d: float) -> void:
		_t += d
		queue_redraw()

	func _draw() -> void:
		var k := fmod(_t, 1.4) / 1.4
		draw_circle(size * 0.5, 4.0 + 6.0 * k, Color(color, 0.4 * (1.0 - k)))
		draw_circle(size * 0.5, 4.5, color)
