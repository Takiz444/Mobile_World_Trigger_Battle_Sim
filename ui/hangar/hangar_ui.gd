class_name HangarUI
extends Control
## The base: everything before a battle, behind a sidebar.
##   Home     your active squad at a glance and how to play
##            (Ranked online / Practice vs AI / Play a friend) + BATTLE
##   Squad    per-character talents, Trion breakdown, and triggers
##   Loadout  fill the 8-slot Trigger Holder (4 Main + 4 Sub) slot by slot
##   Presets  save and apply whole squads
##   Cards    every trigger as a deck to look through (CardDeck, over the page)
##   Shop     spend battle coins on triggers, skins and profile icons
##   Profile  (its own scene) rank, history, account
## Ranked search runs in a full-screen radar overlay; any match start plays
## a short "match found" splash before the battle scene loads.
##
## This script owns the squad being edited and all the online actions; the
## pages (ui/hangar/pages/) draw it and call back in here.

const PAGES: Array[String] = ["home", "squad", "loadout", "presets", "shop"]
const NAV := [
	{ "id": "home", "label": "Home", "icon": "home" },
	{ "id": "squad", "label": "Squad", "icon": "squad" },
	{ "id": "loadout", "label": "Loadout", "icon": "loadout" },
	{ "id": "presets", "label": "Presets", "icon": "presets" },
	{ "id": "cards", "label": "Cards", "icon": "cards" },
	{ "id": "shop", "label": "Shop", "icon": "shop" },
	{ "id": "profile", "label": "Profile", "icon": "profile" },
]
const SIDEBAR_W := 212.0
## Layout sizes: the wide one, and the one for a phone held upright (Home,
## the search and the match-found splash are laid out for it; the other pages
## are shown at PAGE_SIZE.x wide, scaled down).
const WIDE := Vector2i(1280, 720)
const UPRIGHT := Vector2i(390, 844)
const PAGE_W := 1010.0
const NAV_H := 58.0
const DELETE_CONFIRM_MS := 4000

var units: Array[UnitData] = []
var current_unit := 0

var _conn: GameConnection
var _content: Control
var _pages := {}            # id -> page Control
var _page := ""
var _nav_buttons := {}      # id -> Button
var _nav_pill: Panel
var _player_badge: UiKit.UnitBadge
var _player_name: Label
var _player_rank: Label
var _level_bar: LevelBar
var _levels: LevelsOverlay
var _deck: CardDeck
var _coins: CoinCounter
var _sign_in_btn: Button
var _delete_btn: Button
var _delete_armed_at := -1
var _queue: QueueOverlay
var _searching := false
var _search_mode := ""
var _busy := false
## Tests and screenshots: open without talking to any server.
static var offline := false
## Matches still running on the server for this account (resume banner).
var resumable: Array = []


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	UiKit.portrait = _is_upright()
	if UiKit.portrait:
		get_tree().root.content_scale_size = UPRIGHT
	get_tree().root.size_changed.connect(_on_window_resized)
	UiTheme.install(get_tree())
	GameStyle.apply_menu(self)
	MatchSession.test_stage = false
	MatchSession.tutorial = false
	if MatchSession.server_url == ServerConfig.DEV_URL or not ServerConfig.allow_custom_server():
		MatchSession.server_url = ServerConfig.default_url()
	_conn = GameConnection.new()
	_conn.name = "GameConnection"
	add_child(_conn)
	units = SquadStore.get_squad()
	for u in units:
		u.ensure_slot_arrays()
	_build()
	go("home", {}, false)
	if offline:
		return
	await refresh_wallet()
	_check_resumable()


func _exit_tree() -> void:
	get_tree().root.size_changed.disconnect(_on_window_resized)   # the change below is not a turn of the phone
	if UiKit.portrait:
		UiKit.portrait = false
		get_tree().root.content_scale_size = WIDE   # what the other scenes are laid out for


# --- Layout -------------------------------------------------------------------

func _is_upright() -> bool:
	var s := get_window().size
	return s.y > s.x


## Turning the phone lays the menu out again (not while searching).
func _on_window_resized() -> void:
	if is_inside_tree() and _is_upright() != UiKit.portrait and not _searching and not _busy and get_tree().current_scene == self:
		UiTheme.change_scene(get_tree(), "res://ui/hangar/hangar.tscn")


func _build() -> void:
	add_child(BaseFx.backdrop())
	var row := UiKit.flow_box(0)
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(row)
	row.add_child(_build_top_bar() if UiKit.portrait else _build_sidebar())
	_content = Control.new()
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content.clip_contents = true
	row.add_child(_content)
	if UiKit.portrait:
		row.add_child(_build_bottom_nav())
		_content.resized.connect(_fit_pages)
	for id in PAGES:
		var page: BasePage
		match id:
			"home":
				page = HomePage.new()
			"squad":
				page = SquadPage.new()
			"loadout":
				page = LoadoutPage.new()
			"presets":
				page = PresetsPage.new()
			"shop":
				page = ShopPage.new()
		page.hub = self
		page.set_anchors_preset(Control.PRESET_FULL_RECT)
		page.offset_left = 26
		page.offset_right = -26
		page.offset_top = 22
		page.offset_bottom = -20
		if UiKit.portrait and id == "home":
			page.offset_left = 12
			page.offset_right = -12
			page.offset_top = 8
			page.offset_bottom = -4
		page.visible = false
		_content.add_child(page)
		page.build()
		_pages[id] = page
	_queue = QueueOverlay.new()
	_queue.hub = self
	_queue.visible = false
	add_child(_queue)
	_levels = LevelsOverlay.new()
	_levels.visible = false
	add_child(_levels)
	_queue.cancel_pressed.connect(func() -> void: _searching = false)
	_refresh_player_chip()
	Wallet.listen(_on_wallet)


## Upright: the wide pages keep their layout and are scaled to the screen.
func _fit_pages() -> void:
	for id in _pages:
		if id == "home":
			continue
		var page: Control = _pages[id]
		var k := (_content.size.x - 12.0) / PAGE_W
		page.set_anchors_preset(Control.PRESET_TOP_LEFT)
		page.position = Vector2(6, 6)
		page.scale = Vector2(k, k)
		page.size = Vector2(PAGE_W, (_content.size.y - 10.0) / k)


## Upright: who is playing, the level and the coins in one strip.
func _build_top_bar() -> Control:
	var bar := PanelContainer.new()
	var sb := UiTheme.box(Color(0.04, 0.055, 0.095, 0.95), Color(0, 0, 0, 0), 0, 8)
	sb.border_color = UiTheme.LINE
	sb.border_width_bottom = 2
	bar.add_theme_stylebox_override("panel", sb)
	var col := UiKit.vbox(6)
	bar.add_child(col)
	var row := UiKit.hbox(8)
	col.add_child(row)
	_player_badge = UiKit.UnitBadge.new("P1", UiTheme.ACCENT, 36)
	row.add_child(_player_badge)
	var who := UiKit.vbox(0)
	who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(who)
	_player_name = UiKit.bold("", 15)
	_player_rank = UiTheme.label("", 12, UiTheme.TEXT_DIM)
	for l in [_player_name, _player_rank]:
		(l as Label).text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		(l as Label).clip_text = true
		who.add_child(l)
	_coins = CoinCounter.new(Wallet.balance(), 16, 16)
	row.add_child(_coins)
	_level_bar = LevelBar.new(200)
	col.add_child(_tap_level(_level_bar))
	# Account links live on the wide sidebar; here Profile leads to them.
	_sign_in_btn = UiKit.link_button("Sign in", UiTheme.ACCENT, 13)
	_sign_in_btn.pressed.connect(func() -> void: UiTheme.change_scene(get_tree(), "res://ui/welcome/welcome.tscn"))
	_delete_btn = UiKit.link_button("Delete account", Color(UiTheme.DANGER, 0.8), 12)
	_delete_btn.pressed.connect(_on_delete_account_pressed)
	return bar


func _build_bottom_nav() -> Control:
	var bar := PanelContainer.new()
	var sb := UiTheme.box(Color(0.04, 0.055, 0.095, 0.95), Color(0, 0, 0, 0), 0, 2)
	sb.border_color = UiTheme.LINE
	sb.border_width_top = 2
	bar.add_theme_stylebox_override("panel", sb)
	bar.custom_minimum_size = Vector2(0, NAV_H)
	var row := UiKit.hbox(0)
	bar.add_child(row)
	for item in NAV:
		var b := Button.new()
		b.icon = UiTheme.hud_icon(str(item["icon"]))
		b.tooltip_text = str(item["label"])
		b.flat = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		b.text = str(item["label"])
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, NAV_H - 6)
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_override("font", UiTheme.bold_font())
		b.add_theme_font_size_override("font_size", 10)
		b.add_theme_constant_override("icon_max_width", 24)
		for s in ["normal", "hover", "pressed", "focus"]:
			b.add_theme_stylebox_override(s, StyleBoxEmpty.new())
		var id := str(item["id"])
		b.pressed.connect(_open_profile if id == "profile" else go.bind(id))
		row.add_child(b)
		_nav_buttons[id] = b
	return bar


## A level bar that opens the list of what every level brings.
func _tap_level(bar: LevelBar) -> Control:
	var hit := UiKit.HoverCard.new(LevelBar.LEVEL_COLOR, Color(0, 0, 0, 0), 4, 0)
	hit.tooltip_text = "Your Agent Level: see what every level brings"
	hit.pressed.connect(func() -> void: _levels.open(int(Wallet.progress["level"])))
	hit.add_child(bar)
	return hit


func _on_wallet() -> void:
	if is_inside_tree():
		_coins.set_value(Wallet.balance())
		_refresh_player_chip()


func _build_sidebar() -> Control:
	var side := PanelContainer.new()
	side.custom_minimum_size = Vector2(SIDEBAR_W, 0)
	var sb := UiTheme.box(Color(0.04, 0.055, 0.095, 0.92), Color(0, 0, 0, 0), 0, 0)
	sb.border_color = UiTheme.LINE
	sb.border_width_right = 1
	side.add_theme_stylebox_override("panel", sb)
	var col := UiKit.vbox(4)
	var margin := MarginContainer.new()
	for m in ["margin_left", "margin_right"]:
		margin.add_theme_constant_override(m, 16)
	margin.add_theme_constant_override("margin_top", 22)
	margin.add_theme_constant_override("margin_bottom", 16)
	side.add_child(margin)
	margin.add_child(col)

	var brand := UiKit.hbox(10)
	col.add_child(brand)
	var mark := TextureRect.new()
	mark.texture = load("res://ui/logo/logo_256.png")
	mark.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	mark.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	mark.custom_minimum_size = Vector2(52, 52)
	mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mark.material = DosStyle.logo_material(GameStyle.pixel())
	brand.add_child(mark)
	var logo := UiKit.vbox(-12)
	logo.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	brand.add_child(logo)
	logo.add_child(UiTheme.display_label("TRION", 26, UiTheme.ACCENT, 3))
	logo.add_child(UiTheme.display_label("TACTICS", 26, UiTheme.TEXT, 3))
	var tag := UiTheme.label("3v3 tactics · Tokyo", 12, UiTheme.TEXT_FAINT)
	col.add_child(tag)
	# Coins: tap to open the Shop.
	var purse := UiKit.HoverCard.new(ShopArt.rarity_color(ShopCatalog.Rarity.LEGENDARY), Color(0.05, 0.075, 0.13, 0.9), 10, 6)
	purse.tooltip_text = "Your coins: win battles to earn more, spend them in the Shop"
	purse.pressed.connect(func() -> void: go("shop"))
	col.add_child(purse)
	_coins = CoinCounter.new(Wallet.balance(), 32, 22)
	purse.add_child(_coins)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 8)
	col.add_child(gap)

	# Nav buttons over a highlight pill that slides to the open page.
	var nav_stack := Control.new()
	nav_stack.custom_minimum_size = Vector2(0, NAV.size() * 52)
	col.add_child(nav_stack)
	_nav_pill = Panel.new()
	_nav_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pill := UiTheme.box(Color(UiTheme.ACCENT, 0.12), Color(UiTheme.ACCENT, 0.35), 12, 0)
	_nav_pill.add_theme_stylebox_override("panel", pill)
	_nav_pill.size = Vector2(SIDEBAR_W - 32, 48)
	nav_stack.add_child(_nav_pill)
	var nav := UiKit.vbox(4)
	nav.set_anchors_preset(Control.PRESET_FULL_RECT)
	nav_stack.add_child(nav)
	for item in NAV:
		var b := Button.new()
		b.text = "  " + str(item["label"])
		b.icon = UiTheme.hud_icon(str(item["icon"]))
		b.expand_icon = false
		b.flat = true
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(0, 48)
		b.focus_mode = Control.FOCUS_NONE
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.add_theme_font_override("font", UiTheme.bold_font())
		b.add_theme_font_size_override("font_size", 17)
		b.add_theme_constant_override("icon_max_width", 24)
		var empty := StyleBoxEmpty.new()
		empty.content_margin_left = 14
		for s in ["normal", "hover", "pressed", "focus"]:
			b.add_theme_stylebox_override(s, empty)
		var id := str(item["id"])
		if id == "profile":
			b.pressed.connect(_open_profile)
		else:
			b.pressed.connect(func() -> void: go(id))
		nav.add_child(b)
		_nav_buttons[id] = b

	col.add_child(UiKit.spacer(false))

	_level_bar = LevelBar.new(SIDEBAR_W - 32.0)
	col.add_child(_tap_level(_level_bar))
	# Who is playing: badge, name, trophies / arena (opens Profile).
	var chip := UiKit.HoverCard.new(UiTheme.ACCENT, UiTheme.SURFACE, 12, 10)
	chip.tooltip_text = "Your rank, win rate, favorite move, and match history"
	chip.pressed.connect(_open_profile)
	col.add_child(chip)
	var chip_row := UiKit.hbox(10)
	chip_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.add_child(chip_row)
	_player_badge = UiKit.UnitBadge.new("P1", UiTheme.ACCENT, 38)
	chip_row.add_child(_player_badge)
	var who := UiKit.vbox(-2)
	who.mouse_filter = Control.MOUSE_FILTER_IGNORE
	who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chip_row.add_child(who)
	_player_name = UiKit.bold("", 15)
	_player_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_player_name.clip_text = true
	who.add_child(_player_name)
	_player_rank = UiTheme.label("", 12, UiTheme.TEXT_DIM)
	_player_rank.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_player_rank.clip_text = true
	who.add_child(_player_rank)
	for c in [_player_name, _player_rank]:
		(c as Label).mouse_filter = Control.MOUSE_FILTER_IGNORE

	var links := UiKit.hbox(0)
	col.add_child(links)
	_sign_in_btn = UiKit.link_button("Sign in", UiTheme.ACCENT, 13)
	_sign_in_btn.tooltip_text = "Sign in or create an account to keep your progress on every device"
	_sign_in_btn.pressed.connect(func() -> void: UiTheme.change_scene(get_tree(), "res://ui/welcome/welcome.tscn"))
	links.add_child(_sign_in_btn)
	links.add_child(UiKit.spacer())
	# Account deletion must be available in-app (App Store 5.1.1(v), Google
	# Play data-deletion policy). Two taps: the first only arms it.
	_delete_btn = UiKit.link_button("Delete account", Color(UiTheme.DANGER, 0.8), 12)
	_delete_btn.pressed.connect(_on_delete_account_pressed)
	links.add_child(_delete_btn)
	nav.sort_children.connect(func() -> void: _place_pill.call_deferred(false))
	return side


func _place_pill(animate: bool) -> void:
	var b: Button = _nav_buttons.get(_page)
	if b == null or _nav_pill == null:
		return
	var target := Vector2(0, b.position.y)
	_nav_pill.size = Vector2(b.size.x, 48)
	if not animate:
		_nav_pill.position = target
		return
	var tw := _nav_pill.create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(_nav_pill, "position", target, 0.25)


func _paint_nav() -> void:
	for id in _nav_buttons:
		var b: Button = _nav_buttons[id]
		var on: bool = id == _page
		var col := UiTheme.ACCENT if on else UiTheme.TEXT_DIM
		for c in ["font_color", "font_focus_color", "font_pressed_color"]:
			b.add_theme_color_override(c, col)
		b.add_theme_color_override("font_hover_color", UiTheme.ACCENT if on else UiTheme.TEXT)
		for c in ["icon_normal_color", "icon_focus_color", "icon_pressed_color"]:
			b.add_theme_color_override(c, col)
		b.add_theme_color_override("icon_hover_color", UiTheme.ACCENT if on else UiTheme.TEXT)


# --- Navigation ---------------------------------------------------------------

## Opens page `id`. `opts` is passed to the page (e.g. {"unit": 1, "slot": [true, 2]}).
func go(id: String, opts: Dictionary = {}, animate := true) -> void:
	if id == "cards":
		open_cards()
		return
	if not _pages.has(id) or _searching:
		return
	if opts.has("unit"):
		current_unit = clampi(int(opts["unit"]), 0, units.size() - 1)
	var old: Control = _pages.get(_page)
	var page: BasePage = _pages[id]
	var same := id == _page
	_page = id
	_paint_nav()
	_place_pill(animate)
	page.open(opts)
	if same:
		return
	if old != null:
		old.visible = false
	page.visible = true
	if animate:
		page.modulate.a = 0.0
		var x := page.position.x
		page.position.x = x + 28.0
		var tw := page.create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_property(page, "modulate:a", 1.0, 0.22)
		tw.tween_property(page, "position:x", x, 0.3)
		page.animate_in.call_deferred()


## The card collection, over whatever page is open.
func open_cards() -> void:
	if _searching or (_deck != null and is_instance_valid(_deck)):
		return
	_deck = CardDeck.open(self, units)


func current_page() -> String:
	return _page


func _open_profile() -> void:
	if not _searching:
		UiTheme.change_scene(get_tree(), "res://ui/profile/profile.tscn")


func select_unit(i: int) -> void:
	current_unit = clampi(i, 0, units.size() - 1)


## Call after any change to the squad: saves it and redraws the open page.
func squad_changed() -> void:
	SquadStore.squad = units
	SquadStore.save()
	for id in _pages:
		(_pages[id] as BasePage).dirty = true
	var page: BasePage = _pages.get(_page)
	if page != null:
		page.refresh()
		page.dirty = false


## Replaces the whole squad (a preset, or Reset).
func replace_squad(new_units: Array[UnitData]) -> void:
	if new_units.is_empty():
		return
	units = new_units
	for u in units:
		u.ensure_slot_arrays()
	current_unit = clampi(current_unit, 0, units.size() - 1)
	squad_changed()


func reset_squad() -> void:
	SquadStore.reset_to_defaults()
	replace_squad(SquadStore.get_squad())


## The preset the squad currently matches, or "".
func active_preset_name() -> String:
	for p in PresetStore.list():
		if PresetStore.matches(p, units):
			return str(p["name"])
	return ""


## The account saved here, with its ladder standing once the server told it.
func account() -> Dictionary:
	var acc := AccountStore.load_for(MatchSession.server_url)
	if not acc.is_empty():
		acc.merge(Wallet.rank)
	return acc


func is_signed_in() -> bool:
	return AccountStore.is_signed_in(account())


# --- Wallet (coins live on the server account: WalletClient) ---------------------

## Connects quietly and asks the server for the wallet. Without an account
## here yet, shows a new player's wallet (a first purchase or match makes
## the guest account).
func refresh_wallet() -> void:
	var url := ServerConfig.default_url() if not ServerConfig.allow_custom_server() else MatchSession.server_url
	if url == "" or AccountStore.load_for(url).is_empty():
		if not Wallet.synced:
			Wallet.reset()
		return
	if _conn.server_url != url or not _conn.is_online():
		await _conn.connect_to(url)
	if is_inside_tree() and _conn.is_online():
		await WalletClient.refresh(_conn.backend)


## Buys Shop item `id` on the server (`free`: with a pick from a level). "" on
## success, else why not.
func buy_item(id: String, free := false) -> String:
	if _busy:
		return "One moment…"
	_busy = true
	var why := ""
	if not await _connect_server():
		why = _conn.last_error if _conn.status == GameConnection.Status.OUTDATED \
			else "Can't reach the server: coins and Shop items live on your account."
	else:
		why = await WalletClient.buy(_conn.backend, id, "Player%04d" % (randi() % 10000), free)
		_refresh_player_chip()
	_busy = false
	return why


## Wears profile icon `key` ("" = initials). "" on success, else why not.
func wear_icon(key: String) -> String:
	if _busy:
		return "One moment…"
	_busy = true
	var why := ""
	if not await _connect_server():
		why = "Can't reach the server."
	else:
		why = await WalletClient.wear(_conn.backend, key)
	_busy = false
	return why


func _refresh_player_chip() -> void:
	var saved := account()
	var name_text := str(saved.get("name", ""))
	if name_text == "":
		name_text = "Guest"
	_player_name.text = name_text
	_player_badge.set_look(UiTheme.initials(name_text), UiTheme.ACCENT)
	if Wallet.icon != ShopCatalog.DEFAULT_ICON:
		_player_badge.set_face(ShopArt.icon_texture(Wallet.icon), ShopArt.rarity_color(int(ShopCatalog.icon(Wallet.icon).get("rarity", 0))))
	if saved.has("trophies"):
		var best := int(saved.get("best_trophies", saved["trophies"]))
		_player_rank.text = "%d trophies · %s" % [int(saved["trophies"]), str(saved.get("arena", Ladder.arena_name(best)))]
	elif is_signed_in():
		_player_rank.text = "Signed in"
	else:
		_player_rank.text = "Playing as a guest"
	_level_bar.show_at(Wallet.progress)
	_player_rank.tooltip_text = str(saved.get("email", ""))
	_sign_in_btn.visible = not is_signed_in()
	_delete_btn.visible = not saved.is_empty()
	var home: HomePage = _pages.get("home")
	if home != null:
		home.refresh_account()


# --- Status line ---------------------------------------------------------------

## A message for the player (errors, room codes); shown on the Home page.
func status(text: String, is_error := true) -> void:
	var home: HomePage = _pages.get("home")
	if home != null:
		home.show_status(text, is_error)


# --- Playing --------------------------------------------------------------------

func start_practice() -> void:
	if _searching or _busy:
		return
	MatchSession.ranked = false
	MatchSession.mode = MatchSession.Mode.LOCAL
	MatchSession.live = false
	# The battlefield is picked now so the splash can show it; the Training
	# AI fields the BotSquads pick for it (MatchController).
	MatchSession.local_seed = randi() & 0x7FFFFFFF
	var level := PracticeLevel.current()
	_launch({ "mode": "PRACTICE · VS BOT", "opponent": "Bot · %s" % BotLevels.name_of(level), "bot": level, "note": "Offline · no clock",
		"enemy": BotSquads.pick(MatchSession.local_seed, level), "map": ArenaPool.pick(MatchSession.local_seed) if UiKit.portrait else TokyoMap.random_section(MatchSession.local_seed) })


## The guided 3-turn tutorial match on the compact courtyard (no account).
func start_tutorial() -> void:
	if _searching or _busy:
		return
	MatchSession.ranked = false
	MatchSession.mode = MatchSession.Mode.LOCAL
	MatchSession.live = false
	MatchSession.tutorial = true
	_start_match_scene()


## The portrait Clash-style arena against a bot.
func start_arena() -> void:
	if _searching or _busy:
		return
	MatchSession.ranked = false
	MatchSession.mode = MatchSession.Mode.LOCAL
	MatchSession.live = false
	UiTheme.change_scene(get_tree(), "res://levels/arena/arena.tscn")


## Connects (or reconnects) the GameConnection to the server. Returns false
## and shows why when the server can't be used.
func _connect_server() -> bool:
	var home: HomePage = _pages.get("home")
	var typed := home.server_url() if home != null else ""
	var url := typed.strip_edges().rstrip("/") if ServerConfig.allow_custom_server() and typed != "" \
		else (MatchSession.server_url if ServerConfig.allow_custom_server() else ServerConfig.default_url())
	if url == "":
		status("Online play is not configured in this build.")
		return false
	MatchSession.server_url = url
	if _conn.server_url != url or not _conn.is_online():
		status("Connecting to %s…" % url, false)
		await _conn.connect_to(url)
	if not _conn.is_online():
		status(_conn.last_error if _conn.status == GameConnection.Status.OUTDATED \
			else "Server unavailable: %s" % _conn.last_error)
		return false
	status("", false)
	return true


func _prepare_online_squad() -> void:
	MatchSession.mode = MatchSession.Mode.ONLINE
	MatchSession.ranked = false
	MatchSession.squad = SquadStore.get_squad().duplicate()
	for u in MatchSession.squad:
		u.ensure_slot_arrays()


## Friendly battle: makes a room and goes in to wait for the friend.
func host_room(fast_turns: bool) -> void:
	if _searching or _busy:
		return
	_busy = true
	if not await _connect_server():
		_busy = false
		return
	_prepare_online_squad()
	var mode := "live" if fast_turns else "async"
	var res := await _conn.backend.create_match(PlanCodec.encode_squad(MatchSession.squad), mode, account())
	_busy = false
	if not res.get("success", false):
		status("Couldn't create a room: %s" % str(res.get("error", "?")))
		return
	MatchSession.live = mode == "live"
	MatchSession.live_url = _conn.live_url
	MatchSession.match_id = str(res["body"].get("match_id", ""))
	MatchSession.team = 0
	MatchSession.token = str(res["body"].get("token", ""))
	status("Room %s created: send this code to your friend." % MatchSession.match_id, false)
	_start_match_scene()


func join_room(code: String) -> void:
	var id := code.strip_edges()
	if id == "":
		status("Enter the room code your friend sent you.")
		return
	if _searching or _busy:
		return
	_busy = true
	if not await _connect_server():
		_busy = false
		return
	_prepare_online_squad()
	var res := await _conn.backend.join_match(id, PlanCodec.encode_squad(MatchSession.squad), account())
	_busy = false
	if not res.get("success", false):
		status("Couldn't join room %s: %s" % [id, str(res.get("error", "?"))])
		return
	MatchSession.match_id = id
	MatchSession.team = 1
	MatchSession.token = str(res["body"].get("token", ""))
	# The host decides whether a friendly battle runs on the live clock.
	MatchSession.live = str(res["body"].get("mode", "async")) == "live"
	MatchSession.live_url = _conn.live_url
	var scout := await _scout_match()
	_launch({ "mode": "FRIENDLY · ROOM %s" % id, "opponent": "Your friend",
		"note": "Live turns" if MatchSession.live else "Turns can wait", "enemy": scout.get("enemy", []),
		"map": scout.get("map", {}) })


## Ranked matchmaking in `mode` ("live" or "async"): connects, ensures an
## account, and waits for an opponent in the radar overlay (Cancel stops it).
func find_ranked(mode: String, guest_name: String) -> void:
	if _searching or _busy:
		return
	# No name yet: play as a guest name (it can be any name next time).
	if guest_name.strip_edges() == "" and account().is_empty():
		guest_name = "Player%04d" % (randi() % 10000)
	_search_mode = mode
	_searching = true
	_queue.open(mode, units)
	var ticket := await _search(mode, guest_name)
	_searching = false
	if not is_inside_tree():
		return
	_refresh_player_chip()
	if ticket.is_empty():
		_queue.close()
		if _conn.last_error != "Search cancelled.":
			status(_conn.last_error)
		return
	MatchSession.live = str(ticket.get("mode", mode)) == "live"
	var bot: Dictionary = ticket["bot"] if ticket.get("bot") is Dictionary else {}
	MatchSession.ranked = bot.is_empty()
	MatchSession.live_url = str(ticket.get("live_url", ""))
	MatchSession.match_id = str(ticket["match_id"])
	MatchSession.team = int(ticket["team"])
	MatchSession.token = str(ticket["token"])
	var scout := await _scout_match()
	if not is_inside_tree():
		return
	_queue.show_battlefield(scout.get("map", {}), scout.get("enemy", []), not bot.is_empty())
	await _queue.show_found()
	if not is_inside_tree():
		return
	var acc := account()
	_launch({ "mode": "%s · %s" % ["RANKED" if bot.is_empty() else "BOT MATCH", "LIVE" if MatchSession.live else "SLOW MATCH"],
		"opponent": str(scout.get("name", "Opponent")) if bot.is_empty() else str(bot["name"]), "bot": str(bot.get("level", "")), "note": "%s · fog of war" % ("%d s turns" % Ladder.LIVE_TURN_SEC if MatchSession.live else "Turns over hours"),
		"rank": str(acc.get("arena", "")), "enemy": scout.get("enemy", []), "map": scout.get("map", {}) })


## What a matched player may know before the battle: the battlefield and the
## opponent's characters (the match sends both squads to both players; the
## splash shows only their types as colors). {map, enemy: Array[UnitData]},
## or {} when the server can't be asked.
func _scout_match() -> Dictionary:
	var res := await _conn.backend.get_match(MatchSession.match_id, MatchSession.token)
	if not res.get("success", false) or not (res.get("body") is Dictionary):
		return {}
	var body: Dictionary = res["body"]
	var out := { "map": TokyoMap.section_from(body.get("map")) }
	var teams: Variant = body.get("teams")
	var other := 1 - MatchSession.team
	var names: Variant = body.get("players")
	if names is Array and (names as Array).size() > other and str(names[other]) != "":
		out["name"] = str(names[other])
	if teams is Array and (teams as Array).size() > other and teams[other] is Array:
		out["enemy"] = PlanCodec.decode_squad(teams[other])
	return out


func is_searching() -> bool:
	return _searching


## Connects, makes sure there's an account, and runs the search. The
## matched ticket, or {} (_conn.last_error says why).
func _search(mode: String, guest_name: String) -> Dictionary:
	_queue.set_status("Connecting…")
	if not await _connect_server():
		_conn.last_error = "Server unavailable: %s" % _conn.last_error if _conn.last_error != "" else "Server unavailable."
		return {}
	var acc := await _conn.ensure_account(guest_name.strip_edges())
	if acc.is_empty() or not _searching:
		if not _searching:
			_conn.last_error = "Search cancelled."
		return {}
	_prepare_online_squad()
	_refresh_player_chip()
	return await _conn.find_match(PlanCodec.encode_squad(MatchSession.squad), mode,
		func() -> bool: return _searching,
		func(t: Dictionary) -> void:
			if is_inside_tree() and _searching:
				_queue.update_ticket(t))


## The status line for a matchmaking ticket view (GameConnection.find_match).
static func search_status_text(t: Dictionary) -> String:
	match str(t.get("status", "")):
		"found":
			return "You play a bot this time." if _has_bot(t) else "Opponent found!  Getting ready…"
		"matched":
			return "You play a bot. Starting…" if _has_bot(t) else "Opponent found!  Starting the battle…"
		"expired":
			return "Reconnecting to the queue…"
	var others := int(t.get("searching", 1)) - 1
	if others > 0:
		return "%d other player%s searching" % [others, "" if others == 1 else "s"]
	if t.has("bot_in"):
		return "Nobody else is searching yet"
	return "Waiting for another player"


## Whether a ticket's opponent is a bot.
static func _has_bot(t: Dictionary) -> bool:
	return t.get("bot") is Dictionary and not (t["bot"] as Dictionary).is_empty()


static func clock(sec: float) -> String:
	var s := maxi(0, int(sec))
	return "%d:%02d" % [s / 60, s % 60]


## The "match found" splash, then the battle.
func _launch(info: Dictionary) -> void:
	_busy = true
	var splash := MatchFoundOverlay.new()
	add_child(splash)
	splash.play(info, units)
	await splash.finished
	_start_match_scene()


func _start_match_scene() -> void:
	for u in units:
		u.ensure_slot_arrays()
	# Upright, live matches and practice are played in the portrait arena; the
	# tutorial, the test stage and slow matches still need the wide board.
	var slow := MatchSession.mode == MatchSession.Mode.ONLINE and not MatchSession.live
	var arena := UiKit.portrait and not slow and not MatchSession.tutorial and not MatchSession.test_stage
	UiTheme.change_scene(get_tree(), "res://levels/arena/arena.tscn" if arena else "res://levels/board/main.tscn")


# --- Resume ----------------------------------------------------------------------

## Shows the "match in progress" banner when this account has one running
## (checked quietly in the background when the screen opens).
func _check_resumable() -> void:
	var url := ServerConfig.default_url() if not ServerConfig.allow_custom_server() else MatchSession.server_url
	if url == "" or AccountStore.load_for(url).is_empty():
		return
	if _conn.server_url != url or not _conn.is_online():
		await _conn.connect_to(url)
	if not is_inside_tree() or not _conn.is_online():
		return
	var matches := await _conn.resumable_matches()
	if not is_inside_tree() or matches.is_empty():
		return
	resumable = matches
	(_pages["home"] as HomePage).refresh_resume()


## Re-enters a ranked match that is still running on the server (the app was
## closed or crashed mid-match). Live matches first: their clock is running.
func resume_match() -> void:
	if _searching or _busy or not await _connect_server():
		return
	var matches := await _conn.resumable_matches()
	if matches.is_empty():
		status("No match in progress.")
		resumable = []
		(_pages["home"] as HomePage).refresh_resume()
		return
	var pick: Dictionary = matches[0]
	for m in matches:
		if str(m.get("mode", "")) == "live":
			pick = m
			break
	_prepare_online_squad()
	MatchSession.ranked = bool(pick.get("ranked", false))
	MatchSession.live = str(pick.get("mode", "async")) == "live"
	MatchSession.live_url = str(pick.get("live_url", _conn.live_url))
	MatchSession.match_id = str(pick.get("match_id", ""))
	MatchSession.team = int(pick.get("team", 0))
	MatchSession.token = str(pick.get("token", ""))
	status("Rejoining match %s" % MatchSession.match_id, false)
	_start_match_scene()


# --- Account ---------------------------------------------------------------------

func _on_delete_account_pressed() -> void:
	if _searching:
		return
	var now := Time.get_ticks_msec()
	if _delete_armed_at < 0 or now - _delete_armed_at > DELETE_CONFIRM_MS:
		_delete_armed_at = now
		_delete_btn.text = "Tap again to delete"
		status("This permanently deletes your account, trophies, and rating.")
		await get_tree().create_timer(DELETE_CONFIRM_MS / 1000.0).timeout
		if is_inside_tree() and _delete_armed_at == now:
			_delete_armed_at = -1
			_delete_btn.text = "Delete account"
		return
	_delete_armed_at = -1
	_delete_btn.text = "Delete account"
	if not await _connect_server():
		return
	_conn.account = AccountStore.load_for(_conn.server_url)
	if _conn.account.is_empty():
		status("No account on this server.")
		_refresh_player_chip()
		return
	if await _conn.delete_account():
		status("Account deleted.", false)
		resumable = []
		(_pages["home"] as HomePage).refresh_resume()
	else:
		status("Could not delete the account: %s" % _conn.last_error)
	_refresh_player_chip()
