class_name WelcomeUI
extends Control
## The first screen: sign in with email, create an account, or continue as a
## guest. Signed-in players skip it (straight to the Hangar). Guests can still
## play everything: offline vs AI needs no account, and online play makes a
## guest account kept on this device and tied to its network. Creating an account while a
## guest account is saved here moves its trophies and history to the new one.
##
## On launch the opening animation (IntroOverlay) plays first, once.

const HANGAR := "res://ui/hangar/hangar.tscn"
const BATTLE := "res://levels/board/main.tscn"
## The server's minimum (PasswordHash.MIN_LENGTH), checked here first.
const PASSWORD_MIN_LENGTH := 8

## Opened from the Hangar / Profile ("Sign In", "Create Account"): which tab
## to show first. Reset after use.
static var start_on_create := false
## Screenshots / tests: skip the opening animation.
static var skip_intro := false

var _conn: GameConnection
var _create := false
var _busy := false
var _tabs: UiKit.SegmentedTabs
var _email: LineEdit
var _password: LineEdit
var _name_row: Control
var _name: LineEdit
var _submit: Button
var _guest_btn: Button
var _status: Label
var _hint: Label
var _server_input: LineEdit
var _forgot: Button
var _hero: Control
var _card: Control
var _logo: TextureRect
var _t := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	UiTheme.install(get_tree())
	GameStyle.apply_menu(self)
	if MatchSession.server_url == ServerConfig.DEV_URL or not ServerConfig.allow_custom_server():
		MatchSession.server_url = ServerConfig.default_url()
	var signed_in := AccountStore.is_signed_in(AccountStore.load_for(MatchSession.server_url)) and not start_on_create
	var intro: IntroOverlay = null
	if not IntroOverlay.played and not skip_intro:
		intro = IntroOverlay.new()
	# Already signed in on this device: nothing to ask (after the intro).
	if signed_in:
		if intro != null:
			add_child(BaseFx.backdrop())
			add_child(intro)
			await intro.finished
		_go_to_hangar.call_deferred()
		return
	_conn = GameConnection.new()
	_conn.name = "GameConnection"
	add_child(_conn)
	_build()
	_set_mode(start_on_create)
	start_on_create = false
	if intro != null:
		_hero.modulate.a = 0.0
		_card.modulate.a = 0.0
		add_child(intro)
		await intro.finished
	_animate_in()


func _process(delta: float) -> void:
	_t += delta
	if _logo != null:
		# The logo floats gently.
		_logo.position.y = sin(_t * 1.6) * 5.0


func _build() -> void:
	add_child(BaseFx.backdrop())

	var scroll := ScrollContainer.new()
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(center)
	var row := UiKit.hbox(64)
	center.add_child(row)

	# --- Left: the game ---------------------------------------------------------
	_hero = UiKit.vbox(6)
	_hero.custom_minimum_size = Vector2(440, 0)
	_hero.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_hero)
	var logo_box := Control.new()
	logo_box.custom_minimum_size = Vector2(150, 150)
	logo_box.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_hero.add_child(logo_box)
	var glow := _LogoGlow.new()
	glow.set_anchors_preset(Control.PRESET_FULL_RECT)
	logo_box.add_child(glow)
	_logo = TextureRect.new()
	_logo.texture = load("res://ui/logo/logo_256.png")
	_logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_logo.size = Vector2(150, 150)
	_logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_logo.material = DosStyle.logo_material(GameStyle.pixel())
	logo_box.add_child(_logo)
	_hero.add_child(_gap(8))
	var title := UiKit.vbox(-20)
	_hero.add_child(title)
	title.add_child(UiTheme.display_label("TRION", 64, UiTheme.ACCENT, 6))
	title.add_child(UiTheme.display_label("TACTICS", 64, UiTheme.TEXT, 6))
	_hero.add_child(UiTheme.label("3v3 simultaneous tactics in the streets of Tokyo", 16, UiTheme.TEXT_DIM))
	_hero.add_child(_gap(10))
	for f in [
		["squad", "Build three characters your way: name them, pick their triggers"],
		["timer", "Six-second turns, planned by both players at once"],
		["map_pin", "Fight through real Tokyo districts under fog of war"],
		["rank", "Climb the ranked ladder, or play friends and the AI"],
	]:
		var fr := UiKit.hbox(12)
		_hero.add_child(fr)
		fr.add_child(UiKit.hud_icon_rect(f[0], 22, UiTheme.ACCENT))
		var fl := UiTheme.label(f[1], 15, UiTheme.TEXT)
		fl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		fr.add_child(fl)

	# --- Right: the account card --------------------------------------------------
	_card = UiKit.vbox(12)
	_card.custom_minimum_size = Vector2(420, 0)
	_card.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_card)
	var card := UiKit.card(UiTheme.SURFACE, UiTheme.LINE, 18, 22)
	_card.add_child(card)
	var box := UiKit.vbox(10)
	card.add_child(box)
	_tabs = UiKit.SegmentedTabs.new(["Sign in", "Create account"])
	_tabs.changed.connect(func(i: int) -> void: _set_mode(i == 1))
	box.add_child(_tabs)

	_email = _field(box, "Email", "you@example.com")
	_email.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_EMAIL_ADDRESS
	_password = _field(box, "Password", "At least %d characters" % PASSWORD_MIN_LENGTH)
	_password.secret = true
	_password.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_PASSWORD
	_name = _field(box, "Player name", "The name other players see")
	_name.max_length = NameRules.PLAYER_NAME_MAX
	_name_row = _name.get_parent()

	_hint = UiKit.wrap_label("", 13, UiTheme.TEXT_DIM)
	box.add_child(_hint)

	_submit = Button.new()
	_submit.custom_minimum_size = Vector2(0, 50)
	UiTheme.style_primary(_submit)
	_submit.add_theme_font_override("font", UiTheme.bold_font())
	_submit.pressed.connect(_on_submit)
	box.add_child(_submit)

	# Servers using Auth0 email a reset link; others say they can't.
	_forgot = UiKit.link_button("Forgot password?", UiTheme.ACCENT, 14)
	_forgot.pressed.connect(_on_forgot)
	box.add_child(_forgot)

	_status = UiKit.wrap_label("", 14, UiTheme.DANGER)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.visible = false
	box.add_child(_status)

	for f in [_email, _password, _name]:
		(f as LineEdit).text_submitted.connect(func(_text: String) -> void: _on_submit())

	# --- or play as a guest ---------------------------------------------------------
	var divider := UiKit.hbox(12)
	_card.add_child(divider)
	divider.add_child(_rule())
	divider.add_child(UiTheme.label("or", 14, UiTheme.TEXT_DIM))
	divider.add_child(_rule())

	_guest_btn = UiKit.outline_button("Continue as guest", UiTheme.ACCENT)
	_guest_btn.custom_minimum_size = Vector2(0, 48)
	_guest_btn.tooltip_text = "Play without an account"
	_guest_btn.pressed.connect(_go_to_hangar)
	_card.add_child(_guest_btn)
	var guest_note := UiKit.wrap_label(
		"Guests can play offline and online. Online progress is kept on this device and network; create an account to keep it anywhere.", 13, UiTheme.TEXT_DIM)
	guest_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_card.add_child(guest_note)

	# Development builds: which server to sign in to.
	_server_input = LineEdit.new()
	_server_input.text = MatchSession.server_url
	_server_input.placeholder_text = "Server URL (dev)"
	_server_input.tooltip_text = "Development builds only: which server to sign in to"
	_server_input.add_theme_font_size_override("font_size", 13)
	_server_input.visible = ServerConfig.allow_custom_server()
	_card.add_child(_server_input)

	# Bottom left, outside the scroll: the development test stage.
	var test_btn := Button.new()
	test_btn.text = "Test"
	test_btn.tooltip_text = "Development: a local match vs AI on the original battle map"
	test_btn.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	test_btn.grow_vertical = Control.GROW_DIRECTION_BEGIN
	test_btn.offset_left = 16
	test_btn.offset_top = -16
	test_btn.offset_bottom = -16
	test_btn.custom_minimum_size = Vector2(88, 40)
	test_btn.pressed.connect(_go_to_test_stage)
	add_child(test_btn)

	for b in find_children("*", "BaseButton", true, false):
		UiTheme.add_press_feedback(b)


## The hero and the card fade up, one row after another.
func _animate_in() -> void:
	await get_tree().process_frame
	if not is_inside_tree():
		return
	_hero.modulate.a = 1.0
	_card.modulate.a = 1.0
	UiKit.stagger_in(_hero.get_children(), 0.05)
	UiKit.stagger_in(_card.get_children(), 0.06, 0.12)


func _set_mode(create: bool) -> void:
	_create = create
	_tabs.select(1 if create else 0)
	_name_row.visible = create
	_submit.text = "Create account" if create else "Sign in"
	_password.placeholder_text = "At least %d characters" % PASSWORD_MIN_LENGTH if create else "Your password"
	var saved := AccountStore.load_for(_server_url())
	if create and not saved.is_empty() and not AccountStore.is_signed_in(saved):
		_hint.text = "Your guest progress (trophies and match history) moves to this account."
		if _name.text == "":
			_name.text = str(saved.get("name", ""))
	elif create:
		_hint.text = "Your profile keeps your rank and match history on every device."
	elif not saved.is_empty() and not AccountStore.is_signed_in(saved):
		_hint.text = "Signing in replaces the guest account on this device. To keep its progress, use Create account instead."
	else:
		_hint.text = ""
	_hint.visible = _hint.text != ""
	_forgot.visible = not create
	_show_error("")


func _on_submit() -> void:
	if _busy:
		return
	var email := _email.text.strip_edges()
	var password := _password.text
	var player_name := _name.text.strip_edges()
	var problem := _check_input(email, password, player_name)
	if problem != "":
		_show_error(problem)
		return
	_set_busy(true)
	_show_error("")
	var url := _server_url()
	MatchSession.server_url = url
	if _conn.server_url != url or not _conn.is_online():
		await _conn.connect_to(url)
	if not is_inside_tree():
		return
	if not _conn.is_online():
		_set_busy(false)
		_show_error(_conn.last_error if _conn.status == GameConnection.Status.OUTDATED
			else "Can't reach the server. Check your connection, or continue as a guest.")
		return
	var session: Dictionary
	if _create:
		session = await _conn.sign_up(email, password, player_name)
	else:
		session = await _conn.sign_in(email, password)
	if not is_inside_tree():
		return
	_set_busy(false)
	if session.is_empty():
		_show_error(_friendly(_conn.last_error))
		return
	_go_to_hangar()


## Client-side checks before bothering the server ("" = fine).
func _check_input(email: String, password: String, player_name: String) -> String:
	var at := email.find("@")
	if at < 1 or at == email.length() - 1 or not email.substr(at + 1).contains("."):
		_email.grab_focus()
		return "Enter a valid email address."
	if password == "":
		_password.grab_focus()
		return "Enter your password."
	if _create and password.length() < PASSWORD_MIN_LENGTH:
		_password.grab_focus()
		return "Use at least %d characters for your password." % PASSWORD_MIN_LENGTH
	if _create and player_name == "":
		_name.grab_focus()
		return "Pick a player name."
	return ""


## Server errors, worded for players.
static func _friendly(error: String) -> String:
	if error.begins_with("wrong email or password"):
		return "That email and password don't match. Try again."
	if error.begins_with("an account with this email already exists"):
		return "An account with this email already exists. Sign in instead."
	if error.begins_with("too many"):
		return "Too many attempts. Please wait a few minutes and try again."
	if error.begins_with("server busy"):
		return "The server is busy. Try again in a moment."
	return error.left(1).to_upper() + error.substr(1) if error != "" else "Something went wrong. Try again."


func _set_busy(busy: bool) -> void:
	_busy = busy
	_submit.disabled = busy
	_guest_btn.disabled = busy
	for b in _tabs.buttons:
		b.disabled = busy
	_forgot.disabled = busy
	if busy:
		_submit.text = "Creating account…" if _create else "Signing in…"
	else:
		_submit.text = "Create account" if _create else "Sign in"


func _show_error(text: String, good := false) -> void:
	_status.text = text
	_status.visible = text != ""
	_status.add_theme_color_override("font_color", UiTheme.GOOD if good else UiTheme.DANGER)
	if text != "" and not good:
		UiKit.shake(_status)


func _on_forgot() -> void:
	if _busy:
		return
	var email := _email.text.strip_edges()
	if not email.contains("@"):
		_email.grab_focus()
		_show_error("Enter your email above, then tap Forgot password.")
		return
	_set_busy(true)
	_show_error("")
	var url := _server_url()
	MatchSession.server_url = url
	if _conn.server_url != url or not _conn.is_online():
		await _conn.connect_to(url)
	if not is_inside_tree():
		return
	if not _conn.is_online():
		_set_busy(false)
		_show_error("Can't reach the server. Check your connection and try again.")
		return
	var res := await _conn.backend.request_password_reset(email)
	if not is_inside_tree():
		return
	_set_busy(false)
	if res.get("success", false):
		_show_error("If an account uses that email, a reset link is on its way. Check your inbox.", true)
	elif int(res.get("status", 0)) == 501:
		_show_error("Password reset isn't available on this server.")
	else:
		_show_error(_friendly(str(res.get("error", ""))))


func _server_url() -> String:
	if ServerConfig.allow_custom_server() and _server_input != null and _server_input.text.strip_edges() != "":
		return _server_input.text.strip_edges().rstrip("/")
	return MatchSession.server_url if ServerConfig.allow_custom_server() else ServerConfig.default_url()


func _go_to_hangar() -> void:
	UiTheme.change_scene(get_tree(), HANGAR)


## The test stage: an offline match against the AI on a random half of the
## original hex map sheet (MatchSession.test_stage), with the saved squad.
func _go_to_test_stage() -> void:
	MatchSession.mode = MatchSession.Mode.LOCAL
	MatchSession.live = false
	MatchSession.test_stage = true
	for u in SquadStore.get_squad():
		u.ensure_slot_arrays()
	UiTheme.change_scene(get_tree(), BATTLE)


# --- Building blocks ------------------------------------------------------------

## A labelled text field; returns the LineEdit (its parent is the row).
func _field(parent: Control, caption: String, placeholder: String) -> LineEdit:
	var row := VBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	parent.add_child(row)
	row.add_child(UiTheme.caption(caption, UiTheme.TEXT_DIM, 12))
	var edit := LineEdit.new()
	edit.placeholder_text = placeholder
	edit.custom_minimum_size = Vector2(0, 44)
	row.add_child(edit)
	return edit


func _rule() -> Control:
	var line := ColorRect.new()
	line.color = UiTheme.LINE
	line.custom_minimum_size = Vector2(0, 1)
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return line


func _gap(px: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, px)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


## A soft pulsing halo behind the logo tile.
class _LogoGlow extends Control:
	var _t := 0.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _process(d: float) -> void:
		_t += d
		queue_redraw()

	func _draw() -> void:
		var c := size * 0.5
		var k := 0.5 + 0.5 * sin(_t * 1.6)
		for i in 6:
			draw_circle(c, size.x * 0.42 + i * 9.0 + k * 4.0, Color(UiTheme.ACCENT, 0.045 - i * 0.006))
