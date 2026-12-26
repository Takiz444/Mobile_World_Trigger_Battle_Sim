class_name ProfileUI
extends Control
## The player's profile (POST /account/profile): rank and ladder position,
## win rate and streaks, and three columns:
##   BATTLE LOG          the last 10 matches (form strip + one row each: result,
##                       opponent, how it ended, the match's MVP, badges won)
##   FAVORITE CHARACTER  the most played squad member (badge, loadout, record),
##                       the next few characters, top moves, skill rating
##   BADGES              every Achievements badge, earned or with progress
## Signed-in players can sign out here; guests are offered an account (their
## progress moves to it). Colours come from UiTheme / GameStyle.

const HANGAR := "res://ui/hangar/hangar.tscn"
const WELCOME := "res://ui/welcome/welcome.tscn"
## Matches in the battle log's form strip (the server sends this many).
const LOG_SIZE := 10
## Characters listed under the favorite.
const OTHER_CHARACTERS := 3

## Visual QA (test/profile_shot): a profile body to show instead of loading
## one from the server.
static var preview: Dictionary = {}

var _conn: GameConnection
var _content: VBoxContainer
var _account_btn: Button
var _signed_in := false
## Shows the tapped badge's description (tooltips don't exist on touch).
var _badge_detail: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	UiTheme.install(get_tree())
	GameStyle.apply_menu(self)
	_conn = GameConnection.new()
	_conn.name = "GameConnection"
	add_child(_conn)
	_build_frame()
	if not preview.is_empty():
		_show_profile(preview)
		return
	_load()


func _build_frame() -> void:
	var bg := ColorRect.new()
	bg.color = UiTheme.BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	var root := VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 40
	root.offset_right = -40
	root.offset_top = 12
	root.offset_bottom = -12
	root.add_theme_constant_override("separation", 12)
	add_child(root)

	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 12)
	root.add_child(bar)
	var back := Button.new()
	back.text = "Back"
	back.tooltip_text = "Back to your squad"
	back.custom_minimum_size = Vector2(170, 0)
	back.pressed.connect(func() -> void: UiTheme.change_scene(get_tree(), HANGAR))
	bar.add_child(back)
	var title := UiTheme.label("PROFILE", 24)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(title)
	# Same width as Back, so the title stays centered when the button hides.
	var right_slot := HBoxContainer.new()
	right_slot.custom_minimum_size = Vector2(170, 0)
	right_slot.alignment = BoxContainer.ALIGNMENT_END
	bar.add_child(right_slot)
	_account_btn = Button.new()
	_account_btn.custom_minimum_size = Vector2(170, 0)
	_account_btn.visible = false
	_account_btn.pressed.connect(_on_account_pressed)
	right_slot.add_child(_account_btn)

	_content = VBoxContainer.new()
	_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content.add_theme_constant_override("separation", 12)
	root.add_child(_content)
	for b in find_children("*", "BaseButton", true, false):
		UiTheme.add_press_feedback(b)


func _load() -> void:
	_show_message("Loading your profile…")
	var url := MatchSession.server_url if ServerConfig.allow_custom_server() else ServerConfig.default_url()
	var saved := AccountStore.load_for(url)
	_signed_in = AccountStore.is_signed_in(saved)
	if saved.is_empty():
		_show_no_account()
		return
	await _conn.connect_to(url)
	if not is_inside_tree():
		return
	if not _conn.is_online():
		_show_message("Can't reach the server right now.", true)
		return
	var profile := await _conn.fetch_profile()
	if not is_inside_tree():
		return
	if profile.is_empty():
		_show_message(_conn.last_error, true)
		return
	_show_profile(profile)


# --- States ---------------------------------------------------------------------

func _clear() -> void:
	for c in _content.get_children():
		c.queue_free()


func _show_message(text: String, retry := false) -> void:
	_clear()
	var center := CenterContainer.new()
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content.add_child(center)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	center.add_child(box)
	var l := UiTheme.label(text, 18, UiTheme.TEXT_DIM)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(l)
	if retry:
		var b := Button.new()
		b.text = "Try Again"
		b.pressed.connect(_load)
		box.add_child(b)


## A guest who has never played online has no server account yet.
func _show_no_account() -> void:
	_clear()
	_account_btn.visible = false   # the call to action is in the middle
	var center := CenterContainer.new()
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content.add_child(center)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(460, 0)
	box.add_theme_constant_override("separation", 14)
	center.add_child(box)
	var head := UiTheme.label("No profile yet", 24)
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(head)
	var l := UiTheme.label("Your profile starts with your first online match. Create an account to keep "
		+ "your rank and match history on every device.", 16, UiTheme.TEXT_DIM)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(l)
	var create := Button.new()
	create.text = "Create Account"
	UiTheme.style_primary(create)
	create.pressed.connect(_open_welcome.bind(true))
	box.add_child(create)


func _show_profile(p: Dictionary) -> void:
	_clear()
	_signed_in = not bool(p.get("guest", true))
	_set_account_button()
	var rank: Dictionary = p.get("rank", {})
	var stats: Dictionary = p.get("stats", {})
	var badges: Array = p.get("badges", []) if p.get("badges") is Array else []

	_content.add_child(_header(p, badges))

	# Headline numbers.
	var tiles := HBoxContainer.new()
	tiles.add_theme_constant_override("separation", 10)
	_content.add_child(tiles)
	var played := int(stats.get("played", 0))
	tiles.add_child(_tile("RANK", "%d" % int(rank.get("trophies", 0)), "%s  ·  best %d" % [
		rank.get("arena", ""), int(rank.get("best_trophies", 0))]))
	tiles.add_child(_tile("LADDER", "#%d" % int(rank.get("position", 0)), "of %d players  ·  season %d" % [
		int(rank.get("players", 0)), int(p.get("season", 1))]))
	tiles.add_child(_tile("WIN RATE", "%d%%" % roundi(float(stats.get("win_rate", 0.0)) * 100.0) if played > 0 else "–",
		"%d W  ·  %d L  ·  %d D" % [int(stats.get("wins", 0)), int(stats.get("losses", 0)), int(stats.get("draws", 0))]))
	var vs_bots := int(stats.get("bot_played", 0))
	tiles.add_child(_tile("MATCHES", "%d" % played, "streak %d  ·  best %d%s" % [
		int(stats.get("streak", 0)), int(stats.get("best_streak", 0)),
		"  ·  vs bots %d W of %d" % [int(stats.get("bot_wins", 0)), vs_bots] if vs_bots > 0 else ""]))
	tiles.add_child(_tile("BAIL-OUTS", "%d" % int(stats.get("takedowns", 0)),
		"forced  ·  %d damage dealt" % int(stats.get("damage", 0))))
	var fav := str(stats.get("favorite_move", ""))
	var top_moves: Array = stats.get("top_moves", [])
	tiles.add_child(_tile("FAVORITE MOVE", fav if fav != "" else "–",
		"used %d times" % int(top_moves[0].get("count", 0)) if fav != "" and not top_moves.is_empty() else "play a match to find out"))

	# Battle log | favorite character, moves, rating | badges.
	var lower := HBoxContainer.new()
	lower.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lower.add_theme_constant_override("separation", 12)
	_content.add_child(lower)
	lower.add_child(_battle_log(p.get("history", []), p.get("recent", {})))
	lower.add_child(_character_column(rank, stats, top_moves))
	lower.add_child(_badge_panel(badges))


func _set_account_button() -> void:
	_account_btn.visible = true
	if _signed_in:
		_account_btn.text = "Sign Out"
		_account_btn.tooltip_text = "Sign out on this device"
	else:
		_account_btn.text = "Create Account"
		_account_btn.tooltip_text = "Keep your progress on every device"


func _on_account_pressed() -> void:
	if not _signed_in:
		_open_welcome(true)
		return
	_account_btn.disabled = true
	await _conn.sign_out()
	if is_inside_tree():
		UiTheme.change_scene(get_tree(), WELCOME)


func _open_welcome(create: bool) -> void:
	WelcomeUI.start_on_create = create
	UiTheme.change_scene(get_tree(), WELCOME)


# --- Header and tiles -------------------------------------------------------------

func _header(p: Dictionary, badges: Array) -> Control:
	var panel := PanelContainer.new()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	panel.add_child(row)
	var player_name := str(p.get("name", "Player"))
	# The avatar is the profile icon bought in the Shop; else the favorite
	# character's headshot once there is one; else the initial.
	var stats: Dictionary = p.get("stats", {}) if p.get("stats") is Dictionary else {}
	var fav: Variant = stats.get("favorite_character", {})
	if Wallet.icon != ShopCatalog.DEFAULT_ICON and ShopArt.icon_texture(Wallet.icon) != null:
		var col := ShopArt.rarity_color(int(ShopCatalog.icon(Wallet.icon).get("rarity", 0)))
		var badge := UiKit.UnitBadge.new("", col, 56)
		badge.set_face(ShopArt.icon_texture(Wallet.icon), col)
		badge.tooltip_text = "Profile icon: %s (change it in the Shop)" % str(ShopCatalog.icon(Wallet.icon).get("name", ""))
		badge.mouse_filter = Control.MOUSE_FILTER_PASS
		row.add_child(badge)
	elif fav is Dictionary and not (fav as Dictionary).is_empty():
		var face := UiKit.unit_badge(_unit_of(fav), 56)
		face.tooltip_text = "Your favorite character: %s" % face.tooltip_text
		row.add_child(face)
	else:
		row.add_child(_initial_avatar(player_name))
	var names := VBoxContainer.new()
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	names.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(names)
	_header_names(names, p, player_name)
	_header_medal(row, badges)
	return panel


## Round avatar with the name's first letter (no favorite character yet).
func _initial_avatar(player_name: String) -> Control:
	var avatar := PanelContainer.new()
	avatar.custom_minimum_size = Vector2(56, 56)
	var circle := StyleBoxFlat.new()
	circle.bg_color = UiTheme.ACCENT_DIM
	circle.set_corner_radius_all(28)
	circle.anti_aliasing = true
	avatar.add_theme_stylebox_override("panel", circle)
	var initial := UiTheme.label(player_name.left(1).to_upper(), 26, Color.WHITE)
	initial.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	initial.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	avatar.add_child(initial)
	return avatar


func _header_names(names: VBoxContainer, p: Dictionary, player_name: String) -> void:
	names.add_child(UiTheme.label(player_name, 24))
	if p.get("progress") is Dictionary:
		var level := UiKit.hbox(10)
		names.add_child(level)
		var bar := LevelBar.new(300)
		bar.show_at(p["progress"])
		level.add_child(bar)
		level.add_child(UiTheme.label(Progression.title(int(p["progress"].get("level", 1))), 16, LevelBar.LEVEL_COLOR))
	var sub := ""
	if bool(p.get("guest", true)):
		sub = "Guest account  ·  progress is saved on this device and network"
	else:
		sub = str(p.get("email", ""))
		if p.get("email_verified") is bool and not p["email_verified"]:
			sub += "  (not verified yet: check your inbox)"
	var since := float(p.get("created_at", 0.0))
	if since > 0.0:
		sub += "  ·  playing since %s" % _date(since)
	names.add_child(UiTheme.label(sub, 14, UiTheme.TEXT_DIM))


## Badge count and the best tier earned, on the right.
func _header_medal(row: HBoxContainer, badges: Array) -> void:
	var earned := 0
	var best_tier := ""
	for b in badges:
		if b is Dictionary and bool(b.get("earned", false)):
			earned += 1
			var tier := str(Achievements.get_def(str(b.get("id", ""))).get("tier", ""))
			if Achievements.TIERS.find(tier) > Achievements.TIERS.find(best_tier):
				best_tier = tier
	var medal := HBoxContainer.new()
	medal.add_theme_constant_override("separation", 10)
	row.add_child(medal)
	medal.add_child(UiKit.hud_icon_rect("rank", 34,
		GameStyle.badge_color(best_tier) if best_tier != "" else UiTheme.TEXT_FAINT))
	var count := VBoxContainer.new()
	count.alignment = BoxContainer.ALIGNMENT_CENTER
	count.add_theme_constant_override("separation", 0)
	medal.add_child(count)
	count.add_child(UiTheme.label("BADGES", 12, UiTheme.ACCENT))
	count.add_child(UiTheme.label("%d / %d" % [earned, badges.size()], 22))


func _tile(caption: String, value: String, detail: String) -> Control:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.custom_minimum_size = Vector2(0, 96)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	panel.add_child(box)
	box.add_child(UiTheme.label(caption, 12, UiTheme.ACCENT))
	var v := UiTheme.label(value, 26)
	v.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	v.clip_text = true
	box.add_child(v)
	var d := UiTheme.label(detail, 12, UiTheme.TEXT_DIM)
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(d)
	return panel


## A column panel: an expanding PanelContainer holding a VBox (returned
## through `out`) with an accent title and an optional right-hand note.
func _column(title: String, note: String, stretch: float) -> Array:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_stretch_ratio = stretch
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	box.add_child(head)
	head.add_child(UiTheme.label(title, 15, UiTheme.ACCENT))
	if note != "":
		var n := UiTheme.label(note, 13, UiTheme.TEXT_DIM)
		n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		n.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		n.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		head.add_child(n)
	return [panel, box]


func _scroll(child: Control) -> ScrollContainer:
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	child.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(child)
	return scroll


func _wrap(text: String, size: int, color: Color) -> Label:
	var l := UiTheme.label(text, size, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


# --- Battle log -----------------------------------------------------------------

func _battle_log(history: Array, recent: Dictionary) -> Control:
	var note := ""
	if not history.is_empty():
		note = "last %d  ·  %d W  %d L  %d D  ·  %d%%" % [history.size(), int(recent.get("wins", 0)),
			int(recent.get("losses", 0)), int(recent.get("draws", 0)),
			roundi(float(recent.get("win_rate", 0.0)) * 100.0)]
	var parts := _column("BATTLE LOG", note, 1.6)
	var box: VBoxContainer = parts[1]
	if history.is_empty():
		box.add_child(_wrap("No matches yet. Ranked matches, and friendly rooms you play while "
			+ "signed in, show up here.", 15, UiTheme.TEXT_DIM))
		return parts[0]
	box.add_child(_form_strip(history))
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 6)
	for e in history.slice(0, LOG_SIZE):
		if e is Dictionary:
			list.add_child(_history_row(e))
	box.add_child(_scroll(list))
	return parts[0]


## One square per recent match (newest on the left), coloured by result.
func _form_strip(history: Array) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	for i in LOG_SIZE:
		var cell := PanelContainer.new()
		cell.custom_minimum_size = Vector2(22, 22)
		var e: Variant = history[i] if i < history.size() else null
		if e is Dictionary:
			var result := str(e.get("result", "draw"))
			var color := GameStyle.result_color(result)
			cell.add_theme_stylebox_override("panel", UiTheme.box(color, Color(0, 0, 0, 0), 4, 0))
			var l := UiTheme.label(result.left(1).to_upper(), 12, UiTheme.BG)
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			cell.add_child(l)
			var opp := str(e.get("opponent", ""))
			cell.tooltip_text = "%s vs %s" % [result.capitalize(), opp if opp != "" else "a guest"]
		else:
			cell.add_theme_stylebox_override("panel", UiTheme.box(Color(0, 0, 0, 0), UiTheme.LINE, 4, 0))
		row.add_child(cell)
	var hint := UiTheme.label("newest first", 12, UiTheme.TEXT_FAINT)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(hint)
	return row


func _history_row(e: Dictionary) -> Control:
	var result := str(e.get("result", "draw"))
	var color := GameStyle.result_color(result)
	var row_panel := PanelContainer.new()
	var rs := UiTheme.panel_style(Color(0.06, 0.085, 0.13, 0.9), Color(color.r, color.g, color.b, 0.35), 8)
	rs.set_content_margin_all(8)
	rs.shadow_size = 0
	row_panel.add_theme_stylebox_override("panel", rs)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row_panel.add_child(row)

	var badge := PanelContainer.new()
	badge.custom_minimum_size = Vector2(64, 0)
	var bs := StyleBoxFlat.new()
	bs.bg_color = Color(color.r, color.g, color.b, 0.18)
	bs.set_corner_radius_all(6)
	bs.set_content_margin_all(6)
	badge.add_theme_stylebox_override("panel", bs)
	var bl := UiTheme.label(result.to_upper(), 15, color)
	bl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	badge.add_child(bl)
	row.add_child(badge)

	var mid := VBoxContainer.new()
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.add_theme_constant_override("separation", 0)
	row.add_child(mid)
	var opponent := str(e.get("opponent", ""))
	var bot := str(e.get("bot", ""))
	var head := UiTheme.label("vs %s   ·   %s" % ["%s%s" % ["BOT · " if bot != "" else "", opponent if opponent != "" else "a guest"],
		_mode_name(e) if bot == "" else "%s bot match" % BotLevels.name_of(bot)], 16)
	head.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	mid.add_child(head)
	var bits: Array[String] = [_reason_name(str(e.get("reason", "")), result)]
	var turns := int(e.get("turns", 0))
	if turns > 0:
		bits.append("%d turn%s" % [turns, "" if turns == 1 else "s"])
	var left: Variant = e.get("units_left")
	if left is Array and (left as Array).size() == 2:
		bits.append("%d v %d standing" % [int(left[0]), int(left[1])])
	mid.add_child(_wrap("  ·  ".join(bits), 13, UiTheme.TEXT_DIM))
	# Who carried it, and what with.
	var feats: Array[String] = []
	if str(e.get("mvp", "")) != "":
		feats.append("MVP %s" % e["mvp"])
	var takedowns := int(e.get("takedowns", 0))
	if takedowns > 0:
		feats.append("%d bail-out%s forced" % [takedowns, "" if takedowns == 1 else "s"])
	if str(e.get("top_move", "")) != "":
		feats.append("most used: %s" % e["top_move"])
	if not feats.is_empty():
		mid.add_child(_wrap("  ·  ".join(feats), 13, UiTheme.TEXT))
	var won: Variant = e.get("badges")
	if won is Array:
		for id in won:
			var def := Achievements.get_def(str(id))
			if not def.is_empty():
				mid.add_child(UiTheme.label("New badge: %s" % def["name"], 13, GameStyle.badge_color(str(def["tier"]))))

	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", 0)
	row.add_child(right)
	var change := int(e.get("trophy_change", 0))
	var change_text := ""
	if change != 0:
		change_text = "%+d trophies" % change
	elif bool(e.get("ranked", false)) and int(e.get("rating_change", 0)) != 0:
		change_text = "%+d rating" % int(e["rating_change"])
	var gained := change > 0 or (change == 0 and int(e.get("rating_change", 0)) > 0)
	var cl := UiTheme.label(change_text, 15, GameStyle.result_color("win" if gained else "loss"))
	cl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right.add_child(cl)
	var when := UiTheme.label(_ago(float(e.get("ended_at", 0.0))), 13, UiTheme.TEXT_DIM)
	when.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right.add_child(when)
	return row_panel


# --- Favorite character, moves, rating --------------------------------------------

func _character_column(rank: Dictionary, stats: Dictionary, top_moves: Array) -> Control:
	var parts := _column("FAVORITE CHARACTER", "", 1.15)
	var box: VBoxContainer = parts[1]
	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", 10)
	box.add_child(_scroll(inner))

	var fav: Variant = stats.get("favorite_character", {})
	if not (fav is Dictionary) or (fav as Dictionary).is_empty():
		inner.add_child(_wrap("Your most played character shows here after your first match.", 14, UiTheme.TEXT_DIM))
	else:
		_add_favorite(inner, fav)
		var others: Array = stats.get("characters", []) if stats.get("characters") is Array else []
		for c in others.slice(1, 1 + OTHER_CHARACTERS):
			if c is Dictionary:
				inner.add_child(_character_line(c))

	inner.add_child(_gap(4))
	inner.add_child(UiTheme.label("TOP MOVES", 15, UiTheme.ACCENT))
	if top_moves.is_empty():
		inner.add_child(_wrap("Your most used triggers and actions appear here.", 14, UiTheme.TEXT_DIM))
	else:
		var most := maxi(1, int(top_moves[0].get("count", 1)))
		for m in top_moves:
			var line := HBoxContainer.new()
			line.add_theme_constant_override("separation", 8)
			inner.add_child(line)
			var card := TriggerLibrary.get_card(str(m.get("card", "")))
			if card != null and UiTheme.trigger_icon(card) != null:
				line.add_child(UiKit.trigger_icon_rect(card, 18))
			var name_l := UiTheme.label(str(m.get("card", "")), 14)
			name_l.custom_minimum_size = Vector2(100, 0)
			line.add_child(name_l)
			var bar := ProgressBar.new()
			bar.show_percentage = false
			bar.max_value = most
			bar.value = int(m.get("count", 0))
			bar.custom_minimum_size = Vector2(0, 12)
			bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			line.add_child(bar)
			line.add_child(UiTheme.label("%d" % int(m.get("count", 0)), 14, UiTheme.TEXT_DIM))

	inner.add_child(_gap(4))
	inner.add_child(UiTheme.label("SKILL RATING", 15, UiTheme.ACCENT))
	inner.add_child(UiTheme.label("%d now  ·  %d peak" % [int(rank.get("rating", 0)), int(rank.get("best_rating", 0))], 16))
	var ranked: Dictionary = stats.get("ranked", {})
	inner.add_child(_wrap("Ranked record: %d W  ·  %d L  ·  %d D" % [
		int(ranked.get("wins", 0)), int(ranked.get("losses", 0)), int(ranked.get("draws", 0))], 14, UiTheme.TEXT_DIM))
	return parts[0]


## The favorite's card: badge and name, its record, its latest loadout.
func _add_favorite(box: VBoxContainer, c: Dictionary) -> void:
	var u := _unit_of(c)
	var played := int(c.get("played", 0))
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 12)
	box.add_child(top)
	top.add_child(UiKit.unit_badge(u, 52))
	var names := VBoxContainer.new()
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	names.alignment = BoxContainer.ALIGNMENT_CENTER
	names.add_theme_constant_override("separation", 0)
	top.add_child(names)
	var n := UiTheme.label(u.unit_name, 22)
	n.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	names.add_child(n)
	names.add_child(_wrap("%s  ·  %d match%s  ·  %d%% wins" % [UiTheme.unit_type_name(u), played,
		"" if played == 1 else "es", roundi(float(c.get("win_rate", 0.0)) * 100.0)], 13, UiTheme.TEXT_DIM))

	var nums := HBoxContainer.new()
	nums.add_theme_constant_override("separation", 6)
	box.add_child(nums)
	nums.add_child(_mini_stat("BAIL-OUTS", "%d" % int(c.get("takedowns", 0))))
	nums.add_child(_mini_stat("DAMAGE", "%d" % int(c.get("damage", 0))))
	nums.add_child(_mini_stat("MVP", "%d" % int(c.get("mvp", 0))))
	nums.add_child(_mini_stat("SURVIVED", "%d%%" % roundi(100.0 * int(c.get("survived", 0)) / maxi(1, played))))
	box.add_child(UiKit.trigger_strip(u, 24))


func _character_line(c: Dictionary) -> Control:
	var u := _unit_of(c)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 8)
	line.add_child(UiKit.unit_badge(u, 26))
	var n := UiTheme.label(u.unit_name, 14)
	n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	n.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	line.add_child(n)
	var played := int(c.get("played", 0))
	line.add_child(UiTheme.label("%d match%s  ·  %d bail-outs" % [played, "" if played == 1 else "es",
		int(c.get("takedowns", 0))], 12, UiTheme.TEXT_DIM))
	return line


func _mini_stat(caption: String, value: String) -> Control:
	var cell := PanelContainer.new()
	cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cell.add_theme_stylebox_override("panel", UiTheme.box(UiTheme.SURFACE_HI, UiTheme.LINE, 6, 6))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	cell.add_child(v)
	var cap := UiTheme.label(caption, 11, UiTheme.TEXT_DIM)
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cap.clip_text = true
	v.add_child(cap)
	var val := UiTheme.label(value, 18)
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	val.clip_text = true
	v.add_child(val)
	return cell


## The character's latest loadout as a UnitData (for its colour, type and
## trigger strip); just the name when the server sent none.
static func _unit_of(c: Dictionary) -> UnitData:
	var d: Variant = c.get("unit")
	var u := PlanCodec.decode_unit(d) if d is Dictionary and not (d as Dictionary).is_empty() else UnitData.new()
	u.unit_name = str(c.get("name", u.unit_name))
	u.ensure_slot_arrays()
	return u


func _gap(px: int) -> Control:
	var g := Control.new()
	g.custom_minimum_size = Vector2(0, px)
	return g


# --- Badges -------------------------------------------------------------------------

func _badge_panel(badges: Array) -> Control:
	var earned := 0
	for b in badges:
		if b is Dictionary and bool(b.get("earned", false)):
			earned += 1
	var parts := _column("BADGES", "%d of %d" % [earned, badges.size()], 1.0)
	var box: VBoxContainer = parts[1]
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	for b in badges:
		if not (b is Dictionary):
			continue
		var def := Achievements.get_def(str(b.get("id", "")))
		if not def.is_empty():
			grid.add_child(_badge_chip(def, b))
	box.add_child(_scroll(grid))
	_badge_detail = _wrap("Tap a badge to see how to earn it.", 13, UiTheme.TEXT_DIM)
	box.add_child(_badge_detail)
	return parts[0]


func _badge_chip(def: Dictionary, b: Dictionary) -> Control:
	var earned := bool(b.get("earned", false))
	var color := GameStyle.badge_color(str(def.get("tier", "")))
	var chip := PanelContainer.new()
	chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chip.custom_minimum_size = Vector2(0, 78)
	chip.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	chip.add_theme_stylebox_override("panel", UiTheme.box(
		GameStyle.badge_fill(str(def.get("tier", "")), UiTheme.SURFACE) if earned else UiTheme.SURFACE,
		color if earned else UiTheme.LINE, 8, 6, 2 if earned else 1))
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 2)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.add_child(v)
	var medal := UiKit.hud_icon_rect("rank", 22, color if earned else UiTheme.TEXT_FAINT)
	medal.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(medal)
	var n := _wrap(str(def["name"]), 12, UiTheme.TEXT if earned else UiTheme.TEXT_DIM)
	n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(n)
	var progress := int(b.get("progress", 0))
	var goal := maxi(1, int(b.get("goal", 1)))
	var sub := ""
	if earned:
		sub = _short_date(float(b.get("earned_at", 0.0)))
	elif def.has("stat") and goal > 1:
		sub = "%d / %d" % [progress, goal]
		var bar := ProgressBar.new()
		bar.show_percentage = false
		bar.max_value = goal
		bar.value = progress
		bar.custom_minimum_size = Vector2(0, 4)
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(bar)
	else:
		sub = "locked"
	var s := UiTheme.label(sub, 11, color if earned else UiTheme.TEXT_FAINT)
	s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(s)
	var detail := "%s  ·  %s" % [def["name"], def["desc"]]
	if earned and float(b.get("earned_at", 0.0)) > 0.0:
		detail += "  Earned %s." % _date(float(b["earned_at"]))
	chip.tooltip_text = detail
	chip.gui_input.connect(func(ev: InputEvent) -> void:
		if (ev is InputEventMouseButton and ev.pressed) or (ev is InputEventScreenTouch and ev.pressed):
			_badge_detail.text = detail
			_badge_detail.add_theme_color_override("font_color", color if earned else UiTheme.TEXT))
	return chip


# --- Formatting -----------------------------------------------------------------

static func _mode_name(e: Dictionary) -> String:
	var live := str(e.get("mode", "async")) == "live"
	if bool(e.get("ranked", false)):
		return "Live ranked" if live else "Slow ranked"
	return "Friendly (fast turns)" if live else "Friendly"


## How the match ended, from this player's side (`result`: win / loss / draw).
static func _reason_name(reason: String, result: String) -> String:
	match reason:
		"elimination":
			return "Elimination"
		"turn_cap":
			return "Decided on points" if result != "draw" else "Turn limit"
		"forfeit":
			return "Opponent surrendered" if result == "win" else "Surrendered"
		"afk":
			if result == "draw":
				return "Both players away"
			return "Opponent went away" if result == "win" else "Away too long"
	return reason.capitalize()


static func _ago(t: float) -> String:
	if t <= 0.0:
		return ""
	var s := int(Time.get_unix_time_from_system() - t)
	if s < 60:
		return "just now"
	if s < 3600:
		return "%d min ago" % (s / 60)
	if s < 86400:
		return "%d h ago" % (s / 3600)
	if s < 86400 * 30:
		return "%d d ago" % (s / 86400)
	return _date(t)


const MONTHS: Array[String] = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]


static func _date(t: float) -> String:
	var d := Time.get_date_dict_from_unix_time(int(t))
	return "%s %d, %d" % [MONTHS[int(d["month"]) - 1], int(d["day"]), int(d["year"])]


static func _short_date(t: float) -> String:
	if t <= 0.0:
		return "earned"
	var d := Time.get_date_dict_from_unix_time(int(t))
	return "%s %d" % [MONTHS[int(d["month"]) - 1], int(d["day"])]
