class_name MatchController
extends Node
## Orchestrates a match in two modes:
##   LOCAL  — vs the built-in enemy AI. The real match lives in `_truth`, a
##            copy the player never sees; each turn is recorded exactly like
##            the server does (MatchRunner.record_turn) and only our team's
##            fog-filtered frames reach the board. So local play and online
##            play run the same pipeline, and the planning UI can't leak
##            hidden enemies in either.
##   ONLINE — the server resolves turns; we submit plans and replay the
##            frames it sends (async polling, or pushed over the live channel
##            with a short turn clock: whatever is planned when it runs out is
##            locked in automatically).
##
## `_ms` is always our team's view: our characters exactly, enemies where we
## see them, radar ghosts for the rest (unseen enemies are parked OFFBOARD).
##
## Tapping one of your characters on the board commands it and takes the
## camera into its eyes (BoardCamera first person): plan from there (taps
## still aim and place moves), watch the replay through its eyes, and leave
## with Map view or Esc. Picking a character from the squad strip keeps the
## current view (in first person it switches whose eyes you look through).

const POLL_INTERVAL := 1.0
const MATCH_SEED := 12345
## Where hidden enemies are parked in the client's MatchState, so nothing in
## the planning UI can use their real position.
const OFFBOARD := Vector2(100000, 100000)
## Tapping within this distance of a character picks it.
const PICK_RADIUS := 0.9
## Height (m) of a figure plus its HP bar and name, for tapping by screen.
const PICK_HEIGHT := 2.5

var _board: CityBoard
var _ui_layer: CanvasLayer
var _timeline: TimelineUI
var _event_log: EventLogUI
var _units_view: BoardUnits
var _presenter: CombatPresenter
var _camera: BoardCamera

var _player_states: Array[UnitState] = []
var _enemy_states: Array[UnitState] = []
var _enemy_data: Array[UnitData] = []
var _data_teams: Array = []   # [team 0 UnitData squad, team 1 UnitData squad]
var _ms: MatchState           # our view of the match
var _truth: MatchState        # local mode: the real match (never shown)
var _truth_turn_salt := 0
var _enemy_plan: TurnPlan
var _level := BotLevels.EASY  # local mode: how good the bot is this match
## Who sits opposite in an online match: a name, and the bot's level if the
## server's bot does ("" = a player).
var _rival := ""
var _rival_bot := ""
var _resolving := false
var _turn := 1
var _hover_point := Vector2.INF
## Enemy drawn under the pointer when it last moved (-1: none).
var _hover_enemy := -1
var _hover_level := 0

# Online mode
var _online := false
var _backend: HttpBackend
var _match_id := ""
var _team := 0
var _token := ""

# Live mode (ONLINE + MatchSession.live)
## Seconds before the server deadline at which the current plan auto-locks.
const LIVE_AUTO_LOCK_SEC := 1.5
var _live: LiveClient
var _live_deadline_ms := -1
var _live_queue: Array[Dictionary] = []
var _live_replaying := false
var _live_over: Dictionary = {}
var _opponent_online := true
## Whether the opponent has connected at least once (loading vs. reconnecting).
var _opponent_seen := false
var _opponent_locked := false
var _over_shown := false
var _clock_label: Label

# Surrender (all modes): two taps within SURRENDER_CONFIRM_MS.
const SURRENDER_CONFIRM_MS := 3000
var _surrender_btn: Button
var _cards_btn: Button
var _deck: CardDeck   # the card collection, while it is open
var _surrender_armed_until := 0

# Match-over / waiting overlay
var _overlay: Control
var _result_label: Label
var _reward_row: HBoxContainer
var _reward_coins: CoinCounter
var _reward_note: Label
var _xp: XpPanel
var _turn_info: Label
var _btn_row: HBoxContainer
var _rematch_btn: Button
var _hangar_btn: Button
var _prediction_label: Label
var _wait_map: MapPreview

# Focus on the character being commanded.
## Camera zoom (ortho size) when a character is selected.
const FOCUS_SIZE := 17.0
var _spotlight: Spotlight
var _markers: SquadMarkers
var _place: PlaceBanner
var _tutorial_mode := false
var _tutorial: TutorialDirector
## First person: the HUD's way back to the overview, and its hint.
var _fp_bar: Control
var _fp_label: Label
var _cutaway_radius := TokyoCity.CUTAWAY_RADIUS


func setup(board: CityBoard, timeline: TimelineUI, event_log: EventLogUI, ui_layer: CanvasLayer, camera: BoardCamera = null) -> void:
	_board = board
	_timeline = timeline
	_event_log = event_log
	_camera = camera
	_ui_layer = ui_layer

	_units_view = BoardUnits.new()
	_units_view.name = "BoardUnits"
	_board.add_child(_units_view)
	_presenter = CombatPresenter.new()
	_presenter.name = "CombatPresenter"
	_presenter.units_view = _units_view
	_presenter.camera = camera
	_presenter.offboard = OFFBOARD
	add_child(_presenter)

	_spotlight = Spotlight.new()
	_spotlight.name = "Spotlight"
	_spotlight.camera = camera
	ui_layer.add_child(_spotlight)
	ui_layer.move_child(_spotlight, 0)   # under every HUD panel
	_markers = SquadMarkers.new()
	_markers.name = "SquadMarkers"
	_markers.camera = camera
	ui_layer.add_child(_markers)
	ui_layer.move_child(_markers, 1)     # over the spotlight, under the HUD
	_markers.unit_tapped.connect(func(i: int) -> void:
		if not _resolving and not _over_shown:
			_timeline.select_unit(i)
		else:
			_focus_camera_only(i))

	_build_prediction_label(ui_layer)
	_place = PlaceBanner.new()
	ui_layer.add_child(_place)
	ui_layer.move_child(_place, 2)       # over the board, under the HUD panels
	_build_overlay(ui_layer)
	_build_surrender_button(ui_layer)
	_build_first_person_bar(ui_layer)
	if _camera != null:
		_camera.view_changed.connect(_on_view_changed)

	_board.point_selected.connect(_on_point_selected)
	_board.point_hovered.connect(_on_point_hovered)
	_timeline.plan_submitted.connect(_on_plan_submitted)
	_timeline.unit_selected.connect(_on_unit_selected)
	_timeline.selection_changed.connect(_update_targeting)

	_online = MatchSession.mode == MatchSession.Mode.ONLINE
	_tutorial_mode = not _online and MatchSession.tutorial
	if _online:
		_setup_online()
	elif _tutorial_mode:
		_start_tutorial()
	else:
		_start_match()


# --- Match Setup ------------------------------------------------------------

## Resets to a fresh local match (also used by the Rematch button).
func _start_match() -> void:
	var player_data := SquadStore.get_squad()
	_level = PracticeLevel.current()
	# A new seed every match: the play area, start positions, and hit rolls
	# all differ each time.
	var seed := randi() & 0x7FFFFFFF
	if MatchSession.local_seed >= 0:
		seed = MatchSession.local_seed
		MatchSession.local_seed = -1
	_enemy_data = BotSquads.pick(seed, _level)
	_data_teams = [player_data, _enemy_data]
	var section := TokyoMap.random_section(seed)
	if MatchSession.test_stage:
		# Development test stage: a random half of the original map sheet
		# (a new one every match, from the seed).
		section = { "district": TokyoMap.SHEET, "rect": MapData.random_section(seed) }
	_truth = MatchRunner.build_match(player_data, _enemy_data, seed, section)
	_truth_turn_salt = randi()
	_build_view(player_data, _enemy_data, seed, section)
	_apply_view(Visibility.encode_view(_truth, _team, _salt(0), true))
	_build_board_view()
	_board.clear_overlays()
	_board.clear_trails()
	_units_view.clear_ghost()
	if _prediction_label != null:
		_prediction_label.visible = false
	_turn = 1
	_over_shown = false
	_live_over = {}
	_reset_surrender_button()
	_overlay.visible = false
	_reward_row.visible = false
	_xp.hide_all()
	_btn_row.visible = true
	_event_log.set_turn(_turn)
	_event_log.clear()
	_event_log.add_message("Match started — plan your turn (%.0f seconds per character)." % TurnPlan.TURN_SECONDS, Color(0.6, 0.9, 0.6))
	_event_log.add_message("Your rival is a bot (%s)." % BotLevels.name_of(_level), Color(0.6, 0.85, 1.0))
	_event_log.add_message(_battlefield_text(), Color(0.6, 0.85, 1.0))
	_timeline.setup(_data_teams[_team])
	_timeline.bind(_ms, _player_states)
	_timeline.set_locked(false)
	_sync_unit_status()
	_timeline.begin_new_turn()
	_focus_unit(_timeline.get_current_unit())


## Starts or restarts the deterministic 1v1 continuous-time Tutorial v2 match.
func _start_tutorial() -> void:
	var c := TriggerLibrary.sample_cards()
	var trainee := UnitData.new()
	trainee.unit_name = "Trainee"
	trainee.main_trigger_slots = [c["Kogetsu"], c["Asteroid"], c["Shield"], null]
	trainee.sub_trigger_slots = [c["Shield"], c["Grasshopper"], null, null]
	# 3 Stamina: tempo 1.3, so Shield (1.5 s) and then Asteroid (1.46 s) both fit
	# in the 5-second Actions lane, and the bot's 1.46 s shot lands under the
	# shield.
	trainee.talent_stamina = 3
	Talents.apply(trainee)
	trainee.ensure_slot_arrays()

	var bot := UnitData.new()
	bot.unit_name = "Training Bot"
	bot.main_trigger_slots = [c["Asteroid"], c["Shield"], null, null]
	bot.sub_trigger_slots = [c["Shield"], null, null, null]
	bot.talent_stamina = 3   # tempo 1.3 -> Turn 2 Asteroid fires at 1.46s inside 1.5s Shield
	Talents.apply(bot)
	# 30 (Asteroid T2) + 9 (its own Asteroid) + 42 (Kogetsu T3) = 81 -> clean
	# Turn 3 bail-out (hits are x TurnEngine.DAMAGE_SCALE 3).
	bot.base_trion_hp = 60
	bot.ensure_slot_arrays()

	var player_data: Array[UnitData] = [trainee]
	_enemy_data = [bot]
	_data_teams = [player_data, _enemy_data]

	_truth = _build_tutorial_state(player_data, _enemy_data)
	_truth_turn_salt = 101
	_ms = _build_tutorial_state(player_data, _enemy_data)
	_player_states = _ms.teams[0]
	_enemy_states = _ms.teams[1]

	_apply_view(Visibility.encode_view(_truth, _team, _salt(0), true))
	_build_board_view()
	_board.clear_overlays()
	_board.clear_trails()
	_units_view.clear_ghost()
	if _prediction_label != null:
		_prediction_label.visible = false
	_fit_prediction_label()
	_turn = 1
	_over_shown = false
	_live_over = {}
	if _surrender_btn != null:
		_surrender_btn.visible = false
		_cards_btn.visible = false   # one thing at a time
	_overlay.visible = false
	_btn_row.visible = true
	_event_log.set_turn(_turn)
	_event_log.clear()
	_event_log.add_message("Tutorial started — 3 turns to master Trion Tactics.", Color(0.6, 0.9, 0.6))
	_timeline.setup(_data_teams[_team])
	_timeline.bind(_ms, _player_states)
	_sync_unit_status()
	_timeline.begin_new_turn()
	_focus_tutorial_camera(0.0)
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_on_tutorial_viewport_resized):
		vp.size_changed.connect(_on_tutorial_viewport_resized)
	if _tutorial == null:
		_tutorial = TutorialDirector.new()
		_tutorial.name = "TutorialDirector"
		add_child(_tutorial)
		_tutorial.setup(self, _timeline, _board, _ui_layer)
	else:
		_tutorial.restart()


func restart_tutorial() -> void:
	if _resolving:
		return
	_start_tutorial()


func get_tutorial_player() -> UnitState:
	return _player_states[0] if not _player_states.is_empty() else null


func get_tutorial_enemy() -> UnitState:
	return _enemy_states[0] if not _enemy_states.is_empty() else null


## Frames both Trainee and Training Bot clearly below the top prompt panel
## (and widens zoom on portrait viewports so both stay inside the narrow width).
func _focus_tutorial_camera(duration: float) -> void:
	if _camera == null or _player_states.is_empty() or _enemy_states.is_empty():
		return
	var mid := (_player_states[0].pos + _enemy_states[0].pos) * 0.5
	var vs := get_viewport().get_visible_rect().size if is_inside_tree() else Vector2(1280, 720)
	var zoom := 20.0 if vs.x < vs.y else 14.0
	_camera.focus_on(Vector3(mid.x, HexCoord.GROUND_Y, mid.y - 1.4), zoom, duration)


func _on_tutorial_viewport_resized() -> void:
	if _tutorial_mode and not _resolving:
		_focus_tutorial_camera(0.0)


static func _build_tutorial_state(player_data: Array[UnitData], enemy_data: Array[UnitData]) -> MatchState:
	var ms := MatchState.new(MATCH_SEED)
	var arena := MapData.tutorial_arena()
	ms.section = { "district": TokyoMap.SHEET, "rect": Rect2i(0, 0, 12, 10) }
	ms.tiles = arena.tiles
	ms.buildings = arena.buildings
	var p3 := HexCoord.axial_to_world(arena.spawns[0][0], 1.0)
	var b3 := HexCoord.axial_to_world(arena.spawns[1][0], 1.0)
	var p_pos := Vector2(p3.x, p3.z)
	var b_pos := Vector2(b3.x, b3.z)
	var p_unit := UnitState.new(player_data[0], 0, p_pos, (b_pos - p_pos).angle())
	var b_unit := UnitState.new(enemy_data[0], 1, b_pos, (p_pos - b_pos).angle())
	ms.setup_team(0, [p_unit])
	ms.setup_team(1, [b_unit])
	return ms


## Our view of a match built from the same squads, map and seed (positions
## are then overwritten by the views we receive).
func _build_view(squad0: Array, squad1: Array, seed: int, section: Dictionary) -> void:
	var a: Array[UnitData] = []
	a.assign(squad0)
	var b: Array[UnitData] = []
	b.assign(squad1)
	_ms = MatchRunner.build_match(a, b, seed, section)
	_player_states = _ms.teams[_team]
	_enemy_states = _ms.teams[1 - _team]


## Local radar salt for frame `n` of the current turn (secret, like the server's).
func _salt(n: int) -> int:
	return hash([_truth_turn_salt, _turn, n])


func _battlefield_text() -> String:
	if TokyoMap.is_sheet(_ms.section):
		return "Battlefield: test stage (original map)." if MatchSession.test_stage else "Battlefield: training sheet."
	return "Battlefield: %s, Tokyo." % TokyoMap.place_name(_ms.section)


## Builds the map, props, and unit markers for _ms and frames the camera.
func _build_board_view() -> void:
	_board.set_city(_ms)
	if _place != null:
		_place.show_place(_ms.section)
	_board.set_placed(_ms)
	_units_view.setup(_ms.all_units(), _board.hex_size)
	_units_view.set_map_bounds(_ms.bounds())
	_units_view.refresh()
	_markers.view = _units_view
	_markers.set_units(_player_states)
	_markers.visible = true
	if _camera != null:
		_camera.set_bounds(_board.get_bounds())
	_warm_up_board()


## Web build: compile the board's shaders a few per frame behind a curtain
## instead of all in the first frame (which froze the page; see ShaderWarmup).
func _warm_up_board() -> void:
	if not GfxLite.enabled() or _ui_layer == null:
		return
	var extras := _units_view.add_warmup_extras()
	var warm := ShaderWarmup.start(_board, _camera, _ui_layer)
	warm.finished.connect(func() -> void:
		for n in extras:
			if is_instance_valid(n):
				n.queue_free())


func _setup_online() -> void:
	_match_id = MatchSession.match_id
	_team = MatchSession.team
	_token = MatchSession.token
	_backend = HttpBackend.new()
	_backend.name = "HttpBackend"
	_backend.server_url = MatchSession.server_url
	add_child(_backend)

	_show_waiting("Connecting to server…")
	var info := await _backend.get_match(_match_id, _token)
	if not info.get("success", false):
		_show_waiting("Could not reach server:\n%s" % str(info.get("error", "?")))
		return
	var body: Dictionary = info["body"]
	# Host waits for an opponent to join.
	if not bool(body.get("ready", false)):
		_show_waiting("Waiting for opponent to join…\nMatch ID: %s" % _match_id)
		var waiting_on := TokyoMap.section_from(body.get("map"))
		if not waiting_on.is_empty() and not TokyoMap.is_sheet(waiting_on):
			_wait_map.visible = true
			_wait_map.show_section(waiting_on)
		while true:
			await get_tree().create_timer(POLL_INTERVAL).timeout
			var poll := await _backend.get_match(_match_id, _token)
			if poll.get("success", false) and bool(poll["body"].get("ready", false)):
				body = poll["body"]
				break
		_wait_map.visible = false

	var teams: Array = body.get("teams", [])
	var squad0 := PlanCodec.decode_squad(teams[0]) if teams.size() > 0 and teams[0] != null else []
	var squad1 := PlanCodec.decode_squad(teams[1]) if teams.size() > 1 and teams[1] != null else []
	_data_teams = [squad0, squad1]
	# The server sends the play area; positions come from the fogged view.
	_build_view(squad0, squad1, MATCH_SEED, TokyoMap.section_from(body.get("map")))
	var view: Variant = body.get("view")
	if view is Dictionary:
		_apply_view(view)
	_build_board_view()

	_timeline.setup(_data_teams[_team])
	_timeline.bind(_ms, _player_states)
	_sync_unit_status()
	_turn = int(body.get("turn", 1))
	var names: Variant = body.get("players")
	_rival = str(names[1 - _team]) if names is Array and (names as Array).size() == 2 else ""
	if body.get("bot") is Dictionary and BotLevels.is_level(body["bot"].get("level")):
		_rival_bot = str(body["bot"]["level"])
	_overlay.visible = false
	_btn_row.visible = true
	_event_log.set_turn(_turn)
	_event_log.clear()
	_event_log.add_message("Online match %s — you are team %d." % [_match_id, _team], Color(0.6, 0.9, 0.6))
	if _rival != "":
		_event_log.add_message("Your opponent: %s%s" % [_rival, ", level %s" % BotLevels.name_of(_rival_bot).to_lower() if _rival_bot != "" else ""],
			Color(1.0, 0.8, 0.4))
	_event_log.add_message(_battlefield_text(), Color(0.6, 0.85, 1.0))
	var winner := int(body.get("winner", -1))
	if winner != -1:
		_show_match_over(winner)
		return
	_timeline.set_locked(false)
	_timeline.begin_new_turn()
	_focus_unit(_timeline.get_current_unit())
	if MatchSession.live:
		_start_live(body)


# --- Targeting from the board --------------------------------------------------

func _on_point_selected(p: Vector2, level: int, building: int) -> void:
	if _resolving or _over_shown:
		return
	# Tapping another character's figure commands it, even mid-aim: the
	# quickest way to switch who you are planning for. (Tapping the one you
	# already command keeps aiming, so a spot at its own feet still works.)
	var own_clicked := _own_at_screen(_board.last_tap_screen)
	if own_clicked != -1 and own_clicked != _timeline.get_current_unit():
		_timeline.select_unit(own_clicked)
		return
	var sel := _timeline.get_selection()
	var a: PlanAction = sel.get("action")
	# Attacks auto-target the nearest enemy in reach when they fire. Tapping
	# an enemy locks on to it; tapping it again goes back to auto. Ibis can
	# also be aimed at a building to bring it down.
	if a != null and a.is_attack():
		var enemy := _enemy_at_screen(_board.last_tap_screen)
		if enemy == -1:
			enemy = _enemy_near(p)
		if enemy != -1:
			if a.target_unit == enemy:
				a.target_unit = -1
				_timeline.flash("%s back on auto: it hits the nearest enemy in reach." % a.card.card_name)
			else:
				a.target_unit = enemy
				a.has_point = false
				_timeline.flash("%s locked on %s. Tap them again for auto." % [a.card.card_name, _enemy_states[enemy].unit_data.unit_name])
			_timeline.plan_edited()
			return
		if a.card.demolish and building >= 0 and p != CityBoard.OFF_BOARD:
			var geo := _ms.geometry()
			if a.has_point and geo.rect_at(a.point) != -1 and geo.rect_at(a.point) == geo.rect_at(p):
				a.has_point = false
				_timeline.flash("%s back on auto: it hits the nearest enemy in reach." % a.card.card_name)
			else:
				a.set_point(p, 0)
				a.target_unit = -1
				_timeline.flash("%s will bring that building down. Tap it again for auto." % a.card.card_name)
			_timeline.plan_edited()
			return
	if p == CityBoard.OFF_BOARD:
		if a != null and a.is_attack():
			_timeline.flash(_auto_hint(a))
		return
	# Tapping one of your characters commands it (unless placing a point)
	# and looks through its eyes.
	var own := own_clicked if own_clicked != -1 else _own_near(p)
	if own != -1 and (a == null or not (a.needs_target() and _wants_point(a))):
		if own != _timeline.get_current_unit():
			_timeline.select_unit(own)
		else:
			_focus_unit(own)
		_enter_first_person(own)
		return
	if a == null or not _wants_point(a):
		if a != null and a.is_attack():
			_timeline.flash(_auto_hint(a))
		return
	_place_point(a, p, level, building)


## Sets a Move / Jump / Look / Spider target, refusing spots it can't use.
func _place_point(a: PlanAction, p: Vector2, level: int, building: int) -> void:
	var unit := _timeline.get_current_unit()
	var us := _player_states[unit]
	var geo := _ms.geometry()
	var target_level := 0
	if a.card.is_leap():
		var landing := _jump_landing(a, p, level, building)
		if not str(landing.get("why", "")).is_empty():
			_timeline.flash(landing["why"])
			return
		p = landing["pos"]
		level = landing["level"]
	elif _board.last_tap_wall and TurnPlan.is_move_card(a.card):
		# A wall tapped (from the street, or in first person): walk in to the
		# ground floor.
		level = 1
	if TurnPlan.is_move_card(a.card):
		target_level = level
		# Tapping the same building again goes down to its ground floor (Move
		# only; buildings have just a ground floor and a roof).
		if not a.card.is_leap() and building >= 0 and a.has_point and a.level > 1 \
				and geo.rect_at(a.point) == geo.rect_at(p) and geo.rect_at(p) != -1:
			target_level = 1
		if not geo.level_ok(p, target_level):
			_timeline.flash(_cant_stand_text(p, target_level, a.card.is_leap()))
			return
	else:
		target_level = 0
	if a.card.places != "" and not geo.ground_ok(p):
		_timeline.flash("%s goes on the street." % a.card.card_name)
		return
	var old := a.duplicate_action()
	a.set_point(p, target_level)
	var plan := _timeline.get_plan()
	if TurnPlan.is_move_card(a.card):
		for e in plan.move_schedule(_ms, us, unit):
			if e["action"] == a and not bool(e["ok"]):
				_restore(a, old)
				_timeline.flash("Can't get there%s." % _reach_note(a.card))
				return
		if plan.move_used(_ms, us, unit) > TurnPlan.TURN_SECONDS + TurnPlan.TIME_EPSILON:
			var need := plan.move_used(_ms, us, unit)
			_restore(a, old)
			_timeline.flash("Too far for this turn (needs %.1f s of %.0f)." % [need, TurnPlan.TURN_SECONDS])
			return
	_timeline.plan_edited()


## Why a leap or dash can't get somewhere, in words (" (...)" or "").
static func _reach_note(card: TriggerCard) -> String:
	if card.jump:
		return " (jumps reach %.1f m)" % CityGeometry.JUMP_RANGE
	if card.teleport:
		return " (Teleporter reaches %.1f m)" % CityGeometry.TELEPORT_RANGE
	if card.dash:
		return " (%s dashes up to %.0f m %s)" % [card.card_name, card.dash_range(), "in a straight line" if card.cuts else "along the street"]
	return ""


## How far a leap card reaches, and its route (Grasshopper or Teleporter).
static func _leap_reach(card: TriggerCard) -> float:
	return CityGeometry.TELEPORT_RANGE if card.teleport else CityGeometry.JUMP_RANGE


func _leap_ok(card: TriggerCard, a: Vector2, la: int, b: Vector2, lb: int) -> bool:
	var geo := _ms.geometry()
	return bool((geo.teleport_route(a, la, b, lb) if card.teleport else geo.jump_route(a, la, b, lb))["ok"])


## Where a Grasshopper jump aimed at (p, level, building) lands: {pos, level}
## or {why} (refused, in words). Players can't always see a roof (from the
## street, in first person) and the middle of one is rarely within reach, so
## tapping any part of a building (roof, wall, or the street plane inside its
## footprint) means "onto that roof": the landing is the spot on that roof
## nearest the tap that the jump can reach. A street tap beyond reach is
## shortened to the farthest legal spot toward it.
func _jump_landing(a: PlanAction, p: Vector2, level: int, building: int) -> Dictionary:
	var unit := _timeline.get_current_unit()
	var geo := _ms.geometry()
	var start := _player_states[unit].pos
	var start_level := _player_states[unit].level
	for e in _timeline.get_plan().move_schedule(_ms, _player_states[unit], unit):
		if e["action"] == a:
			start = e["from_pos"]
			start_level = int(e["from_level"])
			break
	var reach := _leap_reach(a.card) - 0.02
	var verb := "Teleports reach" if a.card.teleport else "jumps reach"
	var ri := geo.rect_at(p)
	if ri != -1 and (building >= 0 or level > 0 or _board.last_tap_wall or geo.floors_at(p) > 0):
		var box: Dictionary = geo.rects[ri]
		var roof := int(box["floors"])
		var inset := 2.0 * CityGeometry.WALL_MARGIN + 0.05
		var at_tap := CityBox.clamp_inside(box, p, inset)
		var nearest := CityBox.clamp_inside(box, start, inset)
		if start.distance_to(nearest) > reach:
			return { "why": "That roof is %.1f m away: %s %.1f m. Get closer first." % [
				start.distance_to(nearest), verb.to_lower(), _leap_reach(a.card)] }
		# The farthest point toward the tap still in reach (the roof is convex).
		var lo := 0.0
		var hi := 1.0
		if start.distance_to(at_tap) > reach:
			for _i in 20:
				var mid := (lo + hi) * 0.5
				if start.distance_to(nearest.lerp(at_tap, mid)) <= reach:
					lo = mid
				else:
					hi = mid
		else:
			lo = 1.0
		for q in [nearest.lerp(at_tap, lo), nearest]:
			if geo.level_ok(q, roof) and _leap_ok(a.card, start, start_level, q, roof):
				return { "pos": q, "level": roof }
		return { "why": "Can't land on that roof from here." }
	if p == CityBoard.OFF_BOARD:
		return { "why": "Tap a spot on the board to jump to." }
	# The street: as tapped when in reach, else the farthest legal spot toward it.
	if start.distance_to(p) <= reach:
		return { "pos": p, "level": level }
	var dir := (p - start).normalized()
	for k in 30:
		var q := start + dir * (reach - 0.1 * k)
		if q.distance_to(start) < 0.3:
			break
		if geo.level_ok(q, 0) and _leap_ok(a.card, start, start_level, q, 0):
			return { "pos": q, "level": 0 }
	return { "why": "Too far: %s %.1f m." % [verb.to_lower(), _leap_reach(a.card)] }


## Why a spot can't be a move target, in words.
func _cant_stand_text(p: Vector2, level: int, jump: bool) -> String:
	match _ms.geometry().why_not(p, level):
		"outside":
			return "That's outside the battle zone (the red line)."
		"edge":
			return "Too close to the edge of the battle zone."
		"water":
			var nm := ""
			if _ms.layout != null and _ms.layout.district != null:
				nm = str(_ms.layout.district.water_at(p).get("name", ""))
			var what := ("the %s" % nm) if nm != "" else "water"
			if jump:
				return "That's %s: nobody can land in the water. Jump to the other bank instead." % what
			return "That's %s: nobody can stand in the water. Cross at a bridge, or jump a narrow stretch with Grasshopper." % what
		"rail":
			return "Railway tracks are fenced off: cross at a level crossing or a bridge."
		"sealed":
			return "That building is sealed: nobody can get in or up onto it."
		"wall":
			return "That's inside a building: tap its roof, or tap it twice for the ground floor."
		"floor":
			return "There's no floor to stand on there."
	return "Nobody can stand there."


func _restore(a: PlanAction, old: PlanAction) -> void:
	a.point = old.point
	a.level = old.level
	a.has_point = old.has_point


## What tapping can do with attack `a`.
static func _auto_hint(a: PlanAction) -> String:
	var extra := ", or a building to bring it down" if a.card.demolish else ""
	return "%s auto-targets the nearest enemy in reach. Tap an enemy to lock on%s." % [a.card.card_name, extra]


## The enemy an auto-targeting attack `a` fired from (pos, lvl) would pick,
## going by what we know now (enemies in sight, radar pings): the nearest in
## reach with a shot at it. -1 when none.
func _predict_auto(a: PlanAction, pos: Vector2, lvl: int) -> int:
	var melee := a.card.card_type == TriggerCard.CardType.MELEE
	var reach := a.card.melee_reach() if melee else a.card.attack_range
	var best := -1
	var best_d := INF
	for i in _enemy_states.size():
		var e := _enemy_states[i]
		if e.is_bailed:
			continue
		var tp := _known_pos(e)
		if tp == OFFBOARD:
			continue
		var d := pos.distance_to(tp)
		if d > reach or d >= best_d:
			continue
		var tl := e.level if e.fog == Visibility.State.SIGHT else 0
		if melee and tl != lvl:
			continue
		if not melee and not a.card.curved and not a.card.demolish and not Visibility.has_los(_ms, pos, lvl, tp, tl):
			continue
		best = i
		best_d = d
	return best


static func _wants_point(a: PlanAction) -> bool:
	return TurnPlan.is_move_card(a.card) or a.card.takes_spot()


func _own_near(p: Vector2) -> int:
	var best := -1
	var best_d := PICK_RADIUS
	for i in _player_states.size():
		var u := _player_states[i]
		if not u.is_bailed and u.pos.distance_to(p) <= best_d:
			best_d = u.pos.distance_to(p)
			best = i
	return best


## Index of the known enemy (in sight or a radar ping) nearest `p`, or -1.
func _enemy_near(p: Vector2) -> int:
	var best := -1
	var best_d := PICK_RADIUS * 1.5
	for i in _enemy_states.size():
		var e := _enemy_states[i]
		if e.is_bailed:
			continue
		var at := _known_pos(e)
		if at == OFFBOARD:
			continue
		var d := at.distance_to(p)
		if d <= best_d:
			best_d = d
			best = i
	return best


## The enemy drawn at screen point `screen` (its body, HP bar, or name, all
## stacked above its feet), or -1. The board's tap point is where the camera
## ray meets the ground or a roof, which lands well behind a standing figure
## (about 0.8 m per meter of height at this camera angle), so tapping a body
## or a name label used to miss the enemy's ground spot.
func _enemy_at_screen(screen: Vector2) -> int:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam == null or not screen.is_finite():
		return -1
	var best := -1
	var best_d := INF
	for i in _enemy_states.size():
		var e := _enemy_states[i]
		if e.is_bailed:
			continue
		var at := _known_pos(e)
		if at == OFFBOARD:
			continue
		# Radar pings are drawn on the street.
		var lvl := e.level if e.fog == Visibility.State.SIGHT else 0
		var foot := Vector3(at.x, HexCoord.GROUND_Y + lvl * HexCoord.FLOOR_HEIGHT, at.y)
		var top := foot + Vector3(0, PICK_HEIGHT, 0)
		if cam.is_position_behind(foot) or cam.is_position_behind(top):
			continue
		var a := cam.unproject_position(foot)
		var b := cam.unproject_position(top)
		var reach := clampf(a.distance_to(b) / PICK_HEIGHT * PICK_RADIUS, 22.0, 90.0)
		var d := Geometry2D.get_closest_point_to_segment(screen, a, b).distance_to(screen)
		if d <= reach and d < best_d:
			best_d = d
			best = i
	return best


## One of our characters drawn at screen point `screen` (its body, HP bar or
## name), or -1. Same stacked figure test as _enemy_at_screen: the tap point is
## where the camera ray meets the ground, well behind a standing figure.
func _own_at_screen(screen: Vector2) -> int:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam == null or not screen.is_finite():
		return -1
	var best := -1
	var best_d := INF
	for i in _player_states.size():
		var u := _player_states[i]
		if u.is_bailed:
			continue
		var foot := _board.world_at(u.pos, u.level)
		var top := foot + Vector3(0, PICK_HEIGHT, 0)
		if cam.is_position_behind(foot) or cam.is_position_behind(top):
			continue
		var a := cam.unproject_position(foot)
		var b := cam.unproject_position(top)
		var reach := clampf(a.distance_to(b) / PICK_HEIGHT * PICK_RADIUS, 22.0, 90.0)
		var d := Geometry2D.get_closest_point_to_segment(screen, a, b).distance_to(screen)
		if d <= reach and d < best_d:
			best_d = d
			best = i
	return best


## Where we believe an enemy is: exact in sight, the ping on radar, else OFFBOARD.
func _known_pos(e: UnitState) -> Vector2:
	if e.fog == Visibility.State.SIGHT and e.pos != OFFBOARD:
		return e.pos
	if e.fog == Visibility.State.RADAR:
		return e.ping_pos
	return OFFBOARD


func _on_point_hovered(p: Vector2, level: int) -> void:
	_hover_point = p
	_hover_level = level
	_hover_enemy = _enemy_at_screen(_board.last_tap_screen)
	var a := _timeline.get_selected_action()
	if a != null and a.needs_target():
		_update_targeting(true)


# --- Planning previews --------------------------------------------------------

func _on_unit_selected(i: int) -> void:
	_focus_unit(i)


## Zooms the camera onto character `i` and lights it up.
func _focus_unit(i: int) -> void:
	if i < 0 or i >= _player_states.size() or _player_states[i].is_bailed:
		return
	var u := _player_states[i]
	if _camera != null:
		if _camera.first_person:
			_enter_first_person(i)
		else:
			_camera.focus_on(_board.world_at(u.pos, u.level), minf(_camera.size, FOCUS_SIZE))
	_update_targeting()


func _focus_camera_only(i: int) -> void:
	if _camera == null or i < 0 or i >= _player_states.size():
		return
	var u := _player_states[i]
	if not u.is_bailed:
		_camera.focus_on(_board.world_at(u.pos, u.level))


func _sync_unit_status() -> void:
	for i in _player_states.size():
		var u := _player_states[i]
		_timeline.set_unit_status(i, u.trion_hp, u.unit_data.base_trion_hp, u.is_bailed)


## Redraws every planning preview for the selected character: the squad's
## planned trails, the selected action's reach, where it will be and look,
## the spotlight, and the squad's vision.
## `hover_only` is the pointer moving over the board while aiming: only the
## hover preview changes then, so the trails (which cost a route each) are
## left alone.
func _update_targeting(hover_only := false) -> void:
	_board.clear_overlays()
	if _resolving or _over_shown or _player_states.is_empty():
		_board.clear_trails()
		_units_view.clear_ghost()
		_units_view.clear_vision()
		_spotlight.clear()
		_units_view.hide_squad_vision()
		if _prediction_label != null:
			_prediction_label.visible = false
		return
	if not hover_only:
		_refresh_squad_trails()
	var idx := _timeline.get_current_unit()
	if idx < 0 or idx >= _player_states.size():
		return
	var u := _player_states[idx]
	_units_view.set_selected(u)
	_markers.selected = idx
	var plan := _timeline.get_plan()
	var sched := plan.move_schedule(_ms, u, idx)
	var color := BoardUnits.team_color(u.team).lerp(Color.WHITE, 0.3)
	var sel := _timeline.get_selection()
	var a: PlanAction = sel.get("action")
	# When the selected action happens, and where the character is then.
	var t := _action_time(plan, idx, sel)
	var at := TurnPlan.position_at(sched, u, t, u.unit_data)
	var pos: Vector2 = at["pos"]
	var lvl: int = at["level"]
	var facing := _facing_at(plan, idx, sched, t)
	# Preview the spot being aimed at (hover) for moves.
	if a != null and a.needs_target() and TurnPlan.is_move_card(a.card) and _hover_point != Vector2.INF:
		_units_view.show_ghost(u, _hover_point, _hover_level, (_hover_point - pos).angle())
	elif a != null and TurnPlan.is_move_card(a.card) and a.has_point:
		_units_view.show_ghost(u, a.point, a.level)
	else:
		_units_view.clear_ghost()
	_draw_reach(a, pos, lvl, color)
	# Vision where (and how) it will be when the action happens.
	var own_rect: Dictionary = {}
	if _ms.geometry().is_inside(pos, lvl):
		var ri := _ms.geometry().rect_at(pos)
		if ri != -1:
			own_rect = _ms.building_rects()[ri]
	_units_view.show_vision(u, pos, lvl, facing, own_rect)
	_update_squad_vision(idx)
	# The spotlight darkens the overview outside the vision cone; in first
	# person the view already is the character's sight.
	if _camera != null and _camera.first_person:
		_spotlight.clear()
	else:
		_spotlight.focus_shape(_units_view.vision_center(), _units_view.vision_outline())
	_update_prediction(a, u, pos, lvl)


# --- Planning trails ----------------------------------------------------------

## A dot on a character's planned trail every this many seconds, so the route
## can be read against the timeline.
const TRAIL_DOT_SEC := 0.5


## Draws every living character's plan as a ghost trail on the board: the
## selected character's bright, the rest faint, so switching units never
## loses where the others are going. Rebuilt only when a plan or the
## selection changes (see _update_targeting's hover_only).
func _refresh_squad_trails() -> void:
	_board.clear_trails()
	if _timeline == null or _ms == null:
		return
	var plan := _timeline.get_plan()
	if plan == null:
		return
	var sel := _timeline.get_current_unit()
	for i in _player_states.size():
		var u: UnitState = _player_states[i]
		if u.is_bailed:
			continue
		_draw_character_trail(plan, i, u, i == sel)


## One character's ghost trail: its Movement route, a dot every
## TRAIL_DOT_SEC along it, and a line for every planned action that points
## somewhere (an attack's target, a Look spot, a Spider wire).
func _draw_character_trail(plan: TurnPlan, i: int, u: UnitState, selected: bool) -> void:
	var sched := plan.move_schedule(_ms, u, i)
	var base := BoardUnits.team_color(u.team)
	var color := base.lerp(Color.WHITE, 0.35) if selected else base
	var alpha := 0.75 if selected else 0.35
	var width := 0.10 if selected else 0.07
	# The route, with a marker at each stop.
	for e in sched:
		if not bool(e["ok"]) or (e["segments"] as Array).is_empty():
			continue
		var pts: Array = []
		for s in e["segments"]:
			pts.append(_board.world_at(s["from"], int(s["l0"])))
			if s.has("apex"):
				# A jump's line goes up to its apex, over whatever it clears.
				pts.append(_board.world_at(s["from"], int(s["apex"])))
				pts.append(_board.world_at(s["to"], int(s["apex"])))
			pts.append(_board.world_at(s["to"], int(s["l1"])))
		_board.add_path(pts, Color(color, alpha), width, true)
		_board.add_marker(e["to_pos"], int(e["to_level"]), Color(color, minf(alpha + 0.15, 1.0)),
			0.3 if selected else 0.18, true)
	# The trail's little clock: a dot every TRAIL_DOT_SEC of movement.
	var used := plan.move_used(_ms, u, i)
	var dots: Array = []
	var t := TRAIL_DOT_SEC
	while t <= used + 0.001:
		var at := TurnPlan.position_at(sched, u, t, u.unit_data)
		dots.append(_board.world_at(at["pos"], int(at["level"])))
		t += TRAIL_DOT_SEC
	if not dots.is_empty():
		# The dots read as beads on the ribbon: a little wider, and paler.
		_board.add_dots(dots, 0.18 if selected else 0.12,
			Color(color.lerp(Color.WHITE, 0.5), 1.0 if selected else 0.6), true)
	# The Action lane's lines: where each planned action goes off.
	for e in plan.act_schedule(i):
		var a: PlanAction = e["action"]
		var to := Vector2.INF
		var to_level := 0
		if a.is_attack() and a.target_unit >= 0 and a.target_unit < _enemy_states.size():
			var target: UnitState = _enemy_states[a.target_unit]
			to = _known_pos(target)
			to_level = target.level if target.fog == Visibility.State.SIGHT else 0
		elif a.has_point and not TurnPlan.is_move_card(a.card):
			to = a.point
			to_level = a.level
		if to == Vector2.INF or to == OFFBOARD:
			continue
		# Attacks fire at the end of their block; Look and Spider act at its start.
		var when := float(e["end"]) if a.is_attack() else float(e["start"])
		var at := TurnPlan.position_at(sched, u, when, u.unit_data)
		var from := _board.world_at(at["pos"], int(at["level"])) + Vector3(0, 0.06, 0)
		var dest := _board.world_at(to, to_level)
		_board.add_path([from, dest], Color(color, alpha * 0.9), width * 0.6, true)
		_board.add_dots([dest], 0.14 if selected else 0.1,
			Color(color.lerp(Color.WHITE, 0.5), 0.95 if selected else 0.5), true)


## Start time of the selected action (its end for attacks, which fire then);
## the end of the plan's movement when nothing is selected.
func _action_time(plan: TurnPlan, idx: int, sel: Dictionary) -> float:
	var u := _player_states[idx]
	if sel.is_empty():
		return plan.move_used(_ms, u, idx)
	var lane_id: int = sel["lane"]
	var i: int = sel["index"]
	var sched := plan.move_schedule(_ms, u, idx) if lane_id == TurnPlan.MOVE_LANE else plan.act_schedule(idx)
	if i >= sched.size():
		return 0.0
	var a: PlanAction = sel["action"]
	return float(sched[i]["end"]) if a.is_attack() or lane_id == TurnPlan.MOVE_LANE else float(sched[i]["start"])


## Facing at time `t`: the last Look before it, else the direction of travel,
## else the current facing.
func _facing_at(plan: TurnPlan, idx: int, sched: Array, t: float) -> float:
	var u := _player_states[idx]
	var facing := u.facing
	var watch := Vector2.INF
	for e in plan.act_schedule(idx):
		var a: PlanAction = e["action"]
		if a.card.watch and a.has_point and float(e["end"]) <= t + 0.001:
			watch = a.point
	var at := TurnPlan.position_at(sched, u, t, u.unit_data)
	if watch != Vector2.INF:
		var d: Vector2 = watch - (at["pos"] as Vector2)
		return d.angle() if d.length() > 0.001 else facing
	var dir: Vector2 = at["moving_dir"]
	if dir != Vector2.ZERO:
		return dir.angle()
	# Stopped: the direction of the last leg walked before t.
	for e in sched:
		if bool(e["ok"]) and float(e["end"]) <= t + 0.001 and not (e["segments"] as Array).is_empty():
			var s: Dictionary = (e["segments"] as Array).back()
			var d: Vector2 = (s["to"] as Vector2) - (s["from"] as Vector2)
			if d.length() > 0.001:
				facing = d.angle()
	return facing


## Range circle for the selected action, drawn where it will happen.
func _draw_reach(a: PlanAction, pos: Vector2, lvl: int, color: Color) -> void:
	if a == null:
		return
	var reach := 0.0
	if a.is_attack():
		reach = a.card.melee_reach() if a.card.card_type == TriggerCard.CardType.MELEE else a.card.attack_range
	elif a.card.is_leap():
		reach = _leap_reach(a.card)
	elif a.card.dash:
		reach = a.card.dash_range()
	elif a.card.places != "":
		reach = TurnEngine.SPIDER_RANGE
	if reach > 0.0:
		_board.add_range(pos, lvl, reach, Color(1.0, 0.6, 0.3, 0.8))
	if a.is_attack() and a.target_unit >= 0 and a.target_unit < _enemy_states.size():
		var tp := _known_pos(_enemy_states[a.target_unit])
		if tp != OFFBOARD:
			_board.add_marker(tp, _enemy_states[a.target_unit].level, Color(1.0, 0.4, 0.3, 0.9), 0.55)
	elif a.is_auto():
		# Who auto-targeting would hit, as things stand (a softer marker).
		var ai := _predict_auto(a, pos, lvl)
		if ai != -1:
			var e := _enemy_states[ai]
			_board.add_marker(_known_pos(e), e.level if e.fog == Visibility.State.SIGHT else 0, Color(1.0, 0.7, 0.35, 0.7), 0.5)
	if a.has_point and not TurnPlan.is_move_card(a.card):
		_board.add_marker(a.point, 0, Color(color, 0.9), 0.4)


## Faint vision for every other living character in the squad.
func _update_squad_vision(selected_idx: int) -> void:
	var entries: Array = []
	for i in _player_states.size():
		var u := _player_states[i]
		if i == selected_idx or u.is_bailed:
			continue
		var own_rect: Dictionary = {}
		if _ms.geometry().is_inside(u.pos, u.level):
			var ri := _ms.geometry().rect_at(u.pos)
			if ri != -1:
				own_rect = _ms.building_rects()[ri]
		entries.append({ "unit": u, "pos": u.pos, "level": u.level, "facing": u.facing, "own_rect": own_rect })
	_units_view.show_squad_vision(entries)


## Hit-chance readout for the selected attack against its target (or the
## enemy under the pointer), from where the attacker will be when it fires.
func _update_prediction(a: PlanAction, u: UnitState, pos: Vector2, lvl: int) -> void:
	if _prediction_label == null:
		return
	_prediction_label.visible = false
	if a == null or not a.is_attack():
		return
	var melee := a.card.card_type == TriggerCard.CardType.MELEE
	var reach := a.card.melee_reach() if melee else a.card.attack_range
	var damage := TurnEngine.hit_damage(u.unit_data.attack_rating + a.card.power, 0.0)
	var text := ""
	# Ibis aimed at a building.
	if a.card.demolish and a.has_point and a.target_unit < 0:
		var bd := pos.distance_to(a.point)
		text = "%s » building: %.1f m (reach %.1f m)" % [a.card.card_name, bd, reach]
		text += "  ·  out of reach from there" if bd > reach else "  ·  brings it (and anything in the way) down"
		_prediction_label.text = text
		_prediction_label.visible = true
		return
	var ti := a.target_unit
	var auto := ti < 0
	if auto:
		ti = _predict_auto(a, pos, lvl)
		if ti < 0:
			_prediction_label.text = "%s (auto): no enemy in reach from there yet. It hits the nearest enemy in reach when it fires." % a.card.card_name
			_prediction_label.visible = true
			return
	if ti >= _enemy_states.size():
		return
	var target := _enemy_states[ti]
	var tp := _known_pos(target)
	if tp == OFFBOARD:
		return
	var dist := pos.distance_to(tp)
	text = "%s » %s%s: %.1f m (reach %.1f m)" % [a.card.card_name, target.unit_data.unit_name, " (auto)" if auto else "", dist, reach]
	if dist > reach:
		text += "  ·  out of reach from there"
	elif not melee and not a.card.curved and not a.card.demolish and not Visibility.has_los(_ms, pos, lvl, tp, target.level):
		text += "  ·  no clear line"
	else:
		text += "  ·  always hits, %d damage before shields" % damage
		if a.card.demolish and not melee and not Visibility.has_los(_ms, pos, lvl, tp, target.level):
			text += " (blasts through the buildings in the way)"
	if target.fog != Visibility.State.SIGHT:
		text += "  ·  (radar only: must be seen when it fires)"
	_prediction_label.text = text
	_prediction_label.visible = true


# --- Submit / Resolve -------------------------------------------------------

## Makes the plan submittable as it stands (the live buzzer): drops actions
## that were never aimed or can't be walked, then trims each lane from the
## end until it fits the turn. What the player did plan still happens.
func _sanitize_plan() -> void:
	_timeline.get_plan().sanitize(_ms, _player_states)
	_timeline.plan_edited()


func _on_plan_submitted() -> void:
	if _resolving:
		return
	if _tutorial_mode and _tutorial != null and not _tutorial.can_submit_now():
		return
	_resolving = true
	_timeline.set_locked(true)
	if _live != null:
		_submit_live()
	elif _online:
		await _submit_online()
	else:
		await _submit_local()


## Local turn: the AI plans on the real match, the turn is recorded like the
## server does it, and we replay our team's view of it.
func _submit_local() -> void:
	if _tutorial_mode and _tutorial != null:
		_tutorial.on_turn_resolving(_turn)
	_build_enemy_plan()
	var plans := [_timeline.get_plan(), _enemy_plan] if _team == 0 else [_enemy_plan, _timeline.get_plan()]
	var frames := MatchRunner.record_turn(_truth, plans[0], plans[1], func(n: int) -> int: return _salt(n))
	var winner := await _replay_frames(frames[_team])
	winner = MatchRunner.winner(_truth)
	_after_resolution(winner)


func _submit_online() -> void:
	var plan_dict := PlanCodec.encode_plan(_timeline.get_plan())
	var submit := await _backend.submit_plan(_match_id, _token, _turn, plan_dict)
	# 409 = stale turn (e.g. the server auto-resolved while we were away):
	# fall through to catch-up instead of failing.
	if not submit.get("success", false) and int(submit.get("status", 0)) != 409:
		_show_waiting("Submit failed:\n%s" % str(submit.get("error", "?")))
		_resolving = false
		_timeline.set_locked(false)
		return

	_show_waiting("Plan submitted.\nWaiting for opponent…")
	var poll := await _poll_for_result()
	if poll.is_empty():
		if is_inside_tree():
			_show_waiting("This match is no longer available.")
			_btn_row.visible = true
		_resolving = false
		return
	_overlay.visible = false

	var body: Dictionary = poll["body"]
	var winner := await _catch_up(body)
	if winner == -1:
		# Ended without a new turn result (e.g. the opponent forfeited).
		winner = int(body.get("winner", -1))
	_after_resolution(winner)
	if winner != -1 and bool(body.get("ranked", false)):
		var delta := int((body.get("rating_change", [0, 0]) as Array)[_team])
		_turn_info.text += "\nRanked: rating %+d" % delta
		_event_log.add_message("Rating %+d" % delta, Color(0.6, 0.85, 1.0))


## Waits for the turn's result. Correspondence turns can take hours, so this
## never gives up on its own: it polls slower over time, rides out network
## blips ("Reconnecting…"), and only stops for an answer the server will not
## change (the match or our seat is gone).
func _poll_for_result() -> Dictionary:
	var polls := 0
	var failures := 0
	while is_inside_tree():
		var wait := POLL_INTERVAL if polls < 60 else (5.0 if polls < 300 else 15.0)
		await get_tree().create_timer(wait).timeout
		if not is_inside_tree():
			break
		polls += 1
		var resp := await _backend.get_match(_match_id, _token, _turn)
		if not resp.get("success", false):
			var status := int(resp.get("status", 0))
			if status == 404 or status == 403:
				return {}
			failures += 1
			if failures == 3:
				_show_waiting("Connection lost.\nReconnecting…")
			continue
		if failures >= 3:
			_show_waiting("Plan submitted.\nWaiting for opponent…")
		failures = 0
		var b: Dictionary = resp["body"]
		if int(b.get("winner", -1)) != -1:
			return resp
		var result: Variant = b.get("result")
		if result is Dictionary and int(result.get("turn", -1)) >= _turn:
			return resp
	return {}


## Replays every server result from our current turn onward (more than one if
## turns were auto-resolved while we weren't polling). Returns the winner.
func _catch_up(body: Dictionary) -> int:
	var history: Array = body.get("history", [])
	var winner := -1
	for result in history:
		if int(result.get("turn", -1)) < _turn:
			continue
		_turn = int(result["turn"])
		_event_log.set_turn(_turn)
		_units_view.learn_rivals(_enemy_states, result.get("rivals", []), _ms.all_units())
		winner = await _replay_frames(result.get("frames", []))
		if int(result.get("winner", -1)) != -1:
			winner = int(result["winner"])
			break
	return winner




## Replays one turn from its frames ({t, events, view}): the board glides
## from frame to frame in real time and events play at their moment. Returns
## the winner as far as our view can tell (the server's word comes after).
func _replay_frames(frames: Array) -> int:
	_begin_replay()
	await get_tree().create_timer(0.3).timeout
	var last_t := 0.0
	for i in frames.size():
		if not is_inside_tree():
			return -1
		var frame: Dictionary = frames[i]
		var t := float(frame.get("t", 0.0))
		var dt := maxf(0.0, t - last_t)
		last_t = t
		var before := {}
		for u in _ms.all_units():
			before[u] = { "fog": u.fog, "pos": u.pos }
		_apply_view(frame.get("view", {}))
		_board.set_placed(_ms)
		var events: Array = frame.get("events", [])
		for ev in events:
			_event_log.add_event_dict(ev)
		_units_view.update_labels()
		_units_view.apply_fog()
		_sync_unit_status()
		for u in _ms.all_units():
			var was: Dictionary = before[u]
			if u.fog != Visibility.State.SIGHT or u.pos == OFFBOARD:
				continue
			if int(was["fog"]) != Visibility.State.SIGHT or was["pos"] == OFFBOARD or i == 0:
				_units_view.snap(u)
			else:
				_units_view.glide_to(u, _board.world_at(u.pos, u.level), u.facing, maxf(dt, 0.05))
		_present_frame_events(events)
		if dt > 0.0:
			await get_tree().create_timer(dt).timeout
	await get_tree().create_timer(0.25).timeout
	return MatchRunner.winner(_ms)


## Applies a view (Visibility.encode_view) to our MatchState. Unseen enemies
## are parked OFFBOARD; RADAR ones keep only a ping position.
func _apply_view(view: Dictionary) -> void:
	Visibility.apply_view(_ms, view, OFFBOARD)
	if view.has("destroyed"):
		_board.set_destroyed(_ms)


## Combat effects for one frame's events (cosmetic; CombatPresenter owns them).
func _present_frame_events(events: Array) -> void:
	_presenter.team = _team
	_presenter.present_frame(events, _ms)


func _begin_replay() -> void:
	_spotlight.clear()
	_units_view.hide_squad_vision()
	_event_log.clear()
	_board.clear_overlays()
	_board.clear_trails()
	_units_view.clear_ghost()
	_units_view.clear_vision()
	_units_view.set_selected(null)
	if _prediction_label != null:
		_prediction_label.visible = false
	_event_log.add_message("Resolving turn %d…" % _turn, Color(0.7, 0.8, 1.0))


func _after_resolution(winner: int) -> void:
	if _over_shown:
		_resolving = false
		return
	if winner != -1:
		if _tutorial_mode and _tutorial != null and winner == _team:
			_resolving = false
			_sync_unit_status()
			_tutorial.on_turn_resolved(_turn, winner)
			return
		_show_match_over(winner)
		_resolving = false
		return
	var finished_turn := _turn
	_turn += 1
	if not _online:
		_apply_view(Visibility.encode_view(_truth, _team, _salt(0), true))
		_units_view.refresh()
		_board.set_placed(_ms)
	_event_log.set_turn(_turn)
	_event_log.add_message("Turn %d — plan your next move." % _turn, Color(0.6, 0.9, 0.6))
	_resolving = false
	_timeline.set_locked(false)
	_sync_unit_status()
	_timeline.begin_new_turn()
	if _tutorial_mode and _tutorial != null:
		_focus_tutorial_camera(0.35)
		_tutorial.on_turn_resolved(finished_turn, -1)
	else:
		_focus_unit(_timeline.get_current_unit())


# --- Targeting / Camera -----------------------------------------------------

func _build_prediction_label(ui_layer: CanvasLayer) -> void:
	_prediction_label = Label.new()
	_prediction_label.name = "PredictionLabel"
	_prediction_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prediction_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_prediction_label.add_theme_font_size_override("font_size", 16)
	_prediction_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prediction_label.visible = false
	ui_layer.add_child(_prediction_label)
	_fit_prediction_label()
	get_viewport().size_changed.connect(_fit_prediction_label)


func _fit_prediction_label() -> void:
	if _prediction_label == null:
		return
	var vs := get_viewport().get_visible_rect().size
	if _tutorial_mode:
		_prediction_label.position = Vector2(0, vs.y - TimelineUI.panel_height() - 32.0)
	else:
		_prediction_label.position = Vector2(0, TimelineUI.TOP_BAR_HEIGHT + 4.0)
	_prediction_label.size = Vector2(vs.x, 34)


# --- Match-Over / Waiting Overlay ------------------------------------------

func _build_overlay(ui_layer: CanvasLayer) -> void:
	_overlay = Control.new()
	_overlay.name = "MatchOverlay"
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_overlay.visible = false
	_fit_overlay()
	get_viewport().size_changed.connect(_fit_overlay)

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(center)

	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.09, 0.14, 0.95)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(28)
	panel.add_theme_stylebox_override("panel", sb)
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	panel.add_child(vbox)

	_result_label = Label.new()
	_result_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_label.add_theme_font_size_override("font_size", 44)
	vbox.add_child(_result_label)

	_turn_info = Label.new()
	_turn_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_turn_info.add_theme_font_size_override("font_size", 18)
	_turn_info.modulate = Color(0.8, 0.85, 0.9)
	vbox.add_child(_turn_info)

	# A hosted room's battlefield while waiting for the friend (MapPreview).
	_wait_map = MapPreview.new()
	_wait_map.custom_minimum_size = Vector2(520, 230)
	_wait_map.visible = false
	vbox.add_child(_wait_map)

	# Coins this match paid (Wallet), counting up under the result.
	_reward_row = HBoxContainer.new()
	_reward_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_reward_row.add_theme_constant_override("separation", 14)
	_reward_row.visible = false
	vbox.add_child(_reward_row)
	_reward_coins = CoinCounter.new(0, 32, 30)
	_reward_row.add_child(_reward_coins)
	_reward_note = Label.new()
	_reward_note.add_theme_font_size_override("font_size", 16)
	_reward_note.modulate = Color(0.8, 0.85, 0.9)
	_reward_note.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_reward_row.add_child(_reward_note)
	_xp = XpPanel.new(420)
	vbox.add_child(_xp)

	_btn_row = HBoxContainer.new()
	_btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_btn_row.add_theme_constant_override("separation", 16)
	vbox.add_child(_btn_row)

	_rematch_btn = Button.new()
	_rematch_btn.text = "Rematch"
	_rematch_btn.pressed.connect(_start_match)
	_btn_row.add_child(_rematch_btn)

	_hangar_btn = Button.new()
	_hangar_btn.text = "Return to Hangar"
	_hangar_btn.pressed.connect(func() -> void:
		UiTheme.change_scene(get_tree(), "res://ui/hangar/hangar.tscn"))
	_btn_row.add_child(_hangar_btn)

	ui_layer.add_child(_overlay)


func _fit_overlay() -> void:
	if _overlay == null:
		return
	_overlay.position = Vector2.ZERO
	_overlay.size = get_viewport().get_visible_rect().size


func _show_waiting(text: String) -> void:
	_result_label.text = "Waiting…"
	_result_label.add_theme_color_override("font_color", Color(0.7, 0.85, 1.0))
	_turn_info.text = text
	_btn_row.visible = false
	_overlay.visible = true


func _show_match_over(winner: int) -> void:
	if _over_shown:
		return
	_over_shown = true
	_wait_map.visible = false
	if _camera != null and _camera.first_person:
		_camera.exit_first_person()
	_spotlight.clear()
	_markers.visible = false
	_units_view.hide_squad_vision()
	var won := winner == _team
	var draw := winner == MatchRunner.DRAW
	_result_label.text = "DRAW" if draw else ("VICTORY" if won else "DEFEAT")
	_result_label.add_theme_color_override("font_color",
		Color(0.85, 0.85, 0.6) if draw else (Color(0.4, 0.95, 0.5) if won else Color(1.0, 0.4, 0.4)))
	_turn_info.text = "Match ended after %d turns" % _turn
	if _rival != "":
		_turn_info.text += "\nAgainst %s%s" % [_rival, " (%s)" % BotLevels.name_of(_rival_bot) if _rival_bot != "" else ""]
	if not _live_over.is_empty():
		_turn_info.text += _live_result_text(_live_over)
	if _clock_label != null:
		_clock_label.visible = false
	_surrender_btn.visible = false
	_cards_btn.visible = false
	# Rematch replays the local AI match; online matches go back to the Hangar.
	_rematch_btn.visible = not _online
	_btn_row.visible = true
	_overlay.visible = true
	_timeline.set_locked(true)
	_board.clear_overlays()
	_board.clear_trails()
	_units_view.clear_ghost()
	if _prediction_label != null:
		_prediction_label.visible = false
	_event_log.add_message(
		"Match over — %s!" % ("Draw" if draw else ("Victory" if won else "Defeat")),
		Color(0.4, 0.95, 0.5) if won else Color(1.0, 0.4, 0.4))
	var result := "draw" if draw else ("win" if won else "loss")
	if not _online and not _tutorial_mode:
		_turn_info.text += "\nAgainst a bot (%s)" % BotLevels.name_of(_level)
		var next := PracticeLevel.record(_level, result)
		if next != "":
			_turn_info.text += "\n" + next
	_pay_out(result)


## Shows the match's coins on the result panel and counts them up. Coins
## live on the server account: an online match was paid when it ended; a
## practice match or the tutorial claims (WalletClient.settle).
func _pay_out(result: String) -> void:
	var kind := "tutorial" if _tutorial_mode else "practice"
	var got := await WalletClient.settle(self, result, kind, MatchSession.match_id if _online else "")
	if not is_inside_tree():
		return
	_xp.play(got.get("xp", {}))
	var paid := int(got.get("paid", 0))
	var note := str(got.get("note", ""))
	if paid <= 0:
		if note != "":
			_reward_row.visible = true
			_reward_coins.visible = false
			_reward_note.text = note
		return
	var title: String = "Tutorial bonus" if _tutorial_mode else {"win": "Victory", "draw": "Draw", "loss": "Good fight"}[result]
	_reward_row.visible = true
	_reward_coins.visible = true
	_reward_coins.set_value(0, false)
	_reward_note.text = "%s  ·  +%d coins  ·  %s in the bank" % [title, paid, CoinCounter._fmt(Wallet.balance())]
	_event_log.add_message("+%d coins" % paid, Color(1.0, 1.0, 0.33))
	# Count up once the panel has faded in.
	get_tree().create_timer(0.35).timeout.connect(func() -> void:
		if is_inside_tree():
			_reward_coins.set_value(paid))


# --- Live Mode ----------------------------------------------------------------
# Live ranked / friendly matches: the server runs a short turn clock and
# pushes results over the live WebSocket. The client mirrors the clock,
# auto-locks the current plan just before it runs out, and replays pushed
# results in order (several can queue up after a reconnect).

func _start_live(body: Dictionary) -> void:
	_build_clock_label()
	_set_live_deadline(float(body.get("seconds_left", -1.0)))
	_live = LiveClient.new()
	_live.name = "LiveClient"
	add_child(_live)
	_live.state_received.connect(_on_live_state)
	_live.turn_resolved.connect(_on_live_resolved)
	_live.opponent_locked.connect(func(turn: int) -> void:
		if turn == _turn:
			_opponent_locked = true)
	_live.submit_acked.connect(_on_live_ack)
	_live.match_over.connect(_on_live_match_over)
	_live.presence_changed.connect(func(connected: Array) -> void:
		_opponent_online = bool(connected[1 - _team])
		_opponent_seen = _opponent_seen or _opponent_online)
	_live.connection_changed.connect(func(connected: bool) -> void:
		if not connected:
			_event_log.add_message("Connection lost — reconnecting…", Color(1.0, 0.7, 0.4)))
	var url := MatchSession.live_url if MatchSession.live_url != "" else LiveClient.derive_url(MatchSession.server_url)
	_live.open(url, _match_id, _token)


func _set_live_deadline(seconds_left: float) -> void:
	_live_deadline_ms = Time.get_ticks_msec() + int(seconds_left * 1000.0) if seconds_left >= 0.0 else -1


func _submit_live() -> void:
	_live.submit(_turn, PlanCodec.encode_plan(_timeline.get_plan()))
	_event_log.add_message("Plan locked in.", Color(0.7, 0.85, 1.0))


func _process(_delta: float) -> void:
	if _live == null or _clock_label == null or _over_shown:
		return
	_live.since_turn = _turn   # a reconnect only needs turns we haven't replayed
	var left := -1.0
	if _live_deadline_ms >= 0:
		left = maxf(0.0, (_live_deadline_ms - Time.get_ticks_msec()) / 1000.0)
	var status := ""
	if _resolving and not _live_replaying:
		status = "  ·  locked in"
	if _opponent_locked and _rival_bot == "":
		status += "  ·  opponent locked in"
	if not _opponent_online:
		status += "  ·  opponent reconnecting…" if _opponent_seen else "  ·  opponent loading…"
	if not _live.is_open():
		status += "  ·  reconnecting…"
	var clock := "--:--"
	if left >= 0.0:
		clock = "%d:%02d" % [int(left) / 60, int(left) % 60]
	_clock_label.text = "Turn %d/%d   %s%s%s" % [_turn, Ladder.LIVE_MAX_TURNS, clock, status,
		"\nvs %s" % _rival if _rival != "" else ""]
	_clock_label.modulate = Color(1.0, 0.45, 0.4) if left >= 0.0 and left < 10.0 else Color(1, 1, 1)
	# Buzzer: lock in whatever is planned (the server would otherwise fall
	# back to "Stand Ground + Shield").
	if left >= 0.0 and left <= LIVE_AUTO_LOCK_SEC and not _resolving and not _live_replaying:
		_sanitize_plan()
		_on_plan_submitted()


## Full state after every (re)connect: queue any turn results we missed.
func _on_live_state(body: Dictionary) -> void:
	_set_live_deadline(float(body.get("seconds_left", -1.0)))
	for result in body.get("history", []):
		if int(result.get("turn", -1)) >= _turn and not _queued(int(result["turn"])):
			_live_queue.append(result)
	var winner := int(body.get("winner", -1))
	if winner != -1 and _live_over.is_empty():
		_live_over = { "winner": winner, "reason": body.get("end_reason", ""),
			"rating_change": body.get("rating_change", [0, 0]), "trophy_change": body.get("trophy_change", [0, 0]) }
	elif winner == -1 and _resolving and not _live_replaying and int(body.get("turn", 0)) == _turn:
		# Locked in, but the plan may have been lost with the connection
		# (the server ignores a second copy).
		_live.submit(_turn, PlanCodec.encode_plan(_timeline.get_plan()))
	_drain_live()


func _on_live_resolved(result: Dictionary, _next_turn: int, seconds_left: float) -> void:
	_set_live_deadline(seconds_left)
	if int(result.get("turn", -1)) >= _turn and not _queued(int(result["turn"])):
		_live_queue.append(result)
	_drain_live()


func _on_live_ack(msg: Dictionary) -> void:
	# 409 = stale turn: the turn already resolved; its result is on the way.
	if msg.has("error") and int(msg.get("code", 0)) != 409:
		_event_log.add_message("Submit rejected: %s" % str(msg["error"]), Color(1.0, 0.4, 0.4))
		_resolving = false
		_timeline.set_locked(false)


func _on_live_match_over(msg: Dictionary) -> void:
	_live_over = msg
	_drain_live()


func _queued(turn: int) -> bool:
	for r in _live_queue:
		if int(r.get("turn", -1)) == turn:
			return true
	return false


## Replays queued results one at a time, then shows the result if the match
## is over.
func _drain_live() -> void:
	if _live_replaying:
		return
	_live_replaying = true
	while not _live_queue.is_empty():
		var result: Dictionary = _live_queue.pop_front()
		if int(result.get("turn", -1)) < _turn:
			continue
		_resolving = true
		_timeline.set_locked(true)
		_overlay.visible = false
		var winner := await _catch_up({ "history": [result] })
		_opponent_locked = false
		if winner != -1:
			_live_replaying = false
			_show_match_over(winner)
			return
		_after_resolution(-1)
	_live_replaying = false
	if not _live_over.is_empty():
		_show_match_over(int(_live_over.get("winner", -1)))


func _live_result_text(msg: Dictionary) -> String:
	var reason := str(msg.get("reason", ""))
	var text := ""
	match reason:
		"turn_cap":
			text = "\nTurn limit — decided on units and Trion left"
		"forfeit":
			text = "\nOpponent surrendered" if int(msg.get("winner", -1)) == _team else "\nYou surrendered"
		"afk":
			text = "\nDecided by inactivity"
	var trophies := int((msg.get("trophy_change", [0, 0]) as Array)[_team])
	if trophies != 0:
		text += "\nTrophies %+d" % trophies
	return text


func _build_clock_label() -> void:
	_clock_label = Label.new()
	_clock_label.name = "LiveClock"
	_clock_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_clock_label.add_theme_font_size_override("font_size", 20)
	_clock_label.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_clock_label.add_theme_constant_override("font_outline_size", 6)
	_clock_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prediction_label.get_parent().add_child(_clock_label)
	_fit_clock_label()
	get_viewport().size_changed.connect(_fit_clock_label)


func _fit_clock_label() -> void:
	_clock_label.position = Vector2(0, 84)
	_clock_label.size = Vector2(get_viewport().get_visible_rect().size.x, 28)


# --- First person -------------------------------------------------------------

## Zooms onto our character `i` and looks through its eyes (not in the
## tutorial, whose steps are framed for the overview).
func _enter_first_person(i: int) -> void:
	if _camera == null or _tutorial_mode or _over_shown or i < 0 or i >= _player_states.size():
		return
	var u := _player_states[i]
	if u.is_bailed:
		return
	var switching := _camera.first_person
	_camera.enter_first_person(func() -> Dictionary: return _units_view.eye_of(u))
	if switching:
		_units_view.set_viewer(u)
		_fp_label.text = "Looking through %s's eyes" % u.unit_data.unit_name


func _on_view_changed(first_person: bool) -> void:
	_fp_bar.visible = first_person
	if first_person:
		var i := _timeline.get_current_unit()
		var u := _player_states[i] if i >= 0 and i < _player_states.size() else null
		_units_view.set_viewer(u)
		_fp_label.text = "Looking through %s's eyes" % (u.unit_data.unit_name if u != null else "")
		_cutaway_radius = _board.cutaway_radius
		_board.cutaway_radius = 0.0
		_markers.visible = false
	else:
		_units_view.set_viewer(null)
		_board.cutaway_radius = _cutaway_radius
		_markers.visible = not _over_shown
	_update_targeting()


## Top-centre while in first person: whose eyes, how to look, Map view.
func _build_first_person_bar(ui_layer: CanvasLayer) -> void:
	var bar := HBoxContainer.new()
	bar.name = "FirstPersonBar"
	bar.add_theme_constant_override("separation", 10)
	# Top-left under Surrender (the event log owns the top-right).
	bar.position = Vector2(12, TimelineUI.TOP_BAR_HEIGHT + 52.0)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.visible = false
	ui_layer.add_child(bar)
	_fp_bar = bar
	var back := Button.new()
	back.text = "Map view"
	back.tooltip_text = "Back to the overview (Esc)"
	back.custom_minimum_size = Vector2(140, 40)
	back.focus_mode = Control.FOCUS_NONE
	back.pressed.connect(func() -> void:
		if _camera != null:
			_camera.exit_first_person())
	UiTheme.add_press_feedback(back)
	bar.add_child(back)
	var words := VBoxContainer.new()
	words.add_theme_constant_override("separation", 0)
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(words)
	_fp_label = Label.new()
	_fp_label.add_theme_font_size_override("font_size", 16)
	words.add_child(_fp_label)
	var hint := Label.new()
	hint.text = "Drag to look · pinch to zoom"
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", GameStyle.dim_color())
	words.add_child(hint)


# --- Surrender --------------------------------------------------------------

func _build_surrender_button(ui_layer: CanvasLayer) -> void:
	_surrender_btn = Button.new()
	_surrender_btn.name = "SurrenderButton"
	_surrender_btn.custom_minimum_size = Vector2(150, 40)
	# Top-left, under the unit bar (the event log owns the top-right).
	_surrender_btn.position = Vector2(12, TimelineUI.TOP_BAR_HEIGHT + 6.0)
	_surrender_btn.icon = _white_flag_icon()
	_surrender_btn.pressed.connect(_on_surrender_pressed)
	ui_layer.add_child(_surrender_btn)
	_cards_btn = Button.new()
	_cards_btn.name = "CardsButton"
	_cards_btn.text = "Cards"
	_cards_btn.focus_mode = Control.FOCUS_NONE
	_cards_btn.custom_minimum_size = Vector2(80, 44)
	_cards_btn.position = _surrender_btn.position + Vector2(170, 0)
	_cards_btn.pressed.connect(_open_deck)
	ui_layer.add_child(_cards_btn)
	_reset_surrender_button()


## The card collection over the match: nothing is planned or stopped by it.
func _open_deck() -> void:
	if _deck != null and is_instance_valid(_deck):
		return
	_deck = CardDeck.open(self, _data_teams[_team], func() -> String:
		var clock := " · " + _clock_label.text if _clock_label != null and _clock_label.visible and _clock_label.text != "" else ""
		return "TURN %d%s" % [_turn, clock])


## A small white flag on a pole, drawn in code (no asset needed).
static func _white_flag_icon() -> ImageTexture:
	var img := Image.create(20, 20, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	img.fill_rect(Rect2i(3, 2, 2, 17), Color(0.75, 0.75, 0.78))     # pole
	for y in range(2, 11):
		# Flag with a notched (swallowtail) fly end.
		var notch := 3 - absi(y - 6) if absi(y - 6) < 3 else 0
		img.fill_rect(Rect2i(5, y, 13 - notch, 1), Color(0.97, 0.97, 0.97))
	return ImageTexture.create_from_image(img)


func _reset_surrender_button() -> void:
	if _surrender_btn == null:
		return
	_surrender_btn.text = "Surrender"
	_surrender_btn.disabled = false
	_surrender_btn.visible = true
	_cards_btn.visible = true
	_surrender_btn.modulate = Color(1, 1, 1)
	_surrender_armed_until = 0


## First tap arms the button; a second tap within SURRENDER_CONFIRM_MS
## concedes. Online, the server ends the match (trophies apply) and pushes or
## returns the result.
func _on_surrender_pressed() -> void:
	if _over_shown:
		return
	var now := Time.get_ticks_msec()
	if now > _surrender_armed_until:
		_surrender_armed_until = now + SURRENDER_CONFIRM_MS
		_surrender_btn.text = "Tap again to confirm"
		_surrender_btn.modulate = Color(1.0, 0.55, 0.5)
		await get_tree().create_timer(SURRENDER_CONFIRM_MS / 1000.0).timeout
		if not _over_shown and Time.get_ticks_msec() >= _surrender_armed_until:
			_reset_surrender_button()
		return
	_surrender_btn.disabled = true
	if not _online:
		_live_over = { "winner": 1 - _team, "reason": "forfeit" }
		_show_match_over(1 - _team)
		return
	if _live != null and _live.is_open():
		_live.forfeit()   # match_over arrives over the live channel
		return
	var res := await _backend.forfeit(_match_id, _token)
	if not res.get("success", false) and int(res.get("status", 0)) != 409:
		_event_log.add_message("Surrender failed: %s" % str(res.get("error", "?")), Color(1.0, 0.4, 0.4))
		_reset_surrender_button()
		return
	var info := await _backend.get_match(_match_id, _token)
	var body: Dictionary = info.get("body", {})
	_live_over = { "winner": int(body.get("winner", 1 - _team)), "reason": body.get("end_reason", "forfeit"),
		"trophy_change": body.get("trophy_change", [0, 0]) }
	_show_match_over(int(_live_over["winner"]))




# --- Enemy AI (local mode only) --------------------------------------------
# EnemyAI owns the opponent's planning (shared with the portrait arena).

func _build_enemy_plan() -> void:
	var ai_team := 1 - _team
	if _tutorial_mode:
		var data: Array[UnitData] = []
		for u in _truth.teams[ai_team]:
			data.append((u as UnitState).unit_data)
		_enemy_plan = TurnPlan.new(data)
		_build_tutorial_bot_plan()
		return
	_enemy_plan = EnemyAI.plan_for(_truth, ai_team, _turn, _level)


## Deterministic Training Bot script for the 3-turn tutorial.
func _build_tutorial_bot_plan() -> void:
	if _truth.teams[0].is_empty() or _truth.teams[1].is_empty():
		return
	var player: UnitState = _truth.teams[0][0]
	var bot: UnitState = _truth.teams[1][0]
	if bot.is_bailed:
		return
	if _turn == 2:
		var shot := PlanAction.new(TriggerLibrary.get_card("Asteroid"))
		shot.target_unit = 0
		_enemy_plan.add(0, shot)
	else:
		var look := PlanAction.new(TriggerLibrary.get_look_card())
		look.set_point(player.pos, player.level)
		_enemy_plan.add(0, look)
