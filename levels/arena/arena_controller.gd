class_name ArenaController
extends Node
## Portrait Clash-style arena on a compact square cut from a Tokyo battle
## zone: a local match against a bot, or a live match on the server when
## MatchSession is online (LiveMatch; the server's clock runs the turns). Your squad starts at the bottom of the screen,
## the rival squad at the top.
##
## Turn loop: one character is planned at a time (it is drawn larger and
## ringed). Drag from it on the map to draw its path (the Movement lane);
## tap a card to play it on the Action lane (attacks auto-target the nearest
## known rival) or drag a card onto the map to aim it. Once no card in hand
## fits the time left in its 5 s, the character locks and the next one comes
## up; after the last one the turn plays out, simultaneously, for both sides.
##
## Rules are the shared ones: TurnPlan, MatchRunner.record_turn on a hidden
## `_truth` (the real match), and our fog-filtered view in `_ms`, like
## MatchController's local mode. Online there is no `_truth`: the server
## resolves and sends our view. The hand, and what a played card or a drawn
## path turns into, are ArenaRules. Only presentation and input live here.

const OFFBOARD := Vector2(100000, 100000)
## Ortho size (vertical world extent of the window) while planning.
const CAMERA_SIZE := 30.0
const UNIT_SCALE := 1.5
const PLAN_SECONDS := 60.0
## Replay time scale between hit-stops (a 5 s turn plays in ~3.7 s).
const REPLAY_SPEED := 1.35
## Metres between waypoints of a drawn path.
const PATH_STEP := 1.4
## Finger reach (px) around the planned character to start drawing.
const PICK_PX := 46.0
## Pause before auto-advancing to the next character.
const ADVANCE_DELAY := 0.6
const PATH_COLOR := Color(1.0, 0.97, 0.82, 1.0)
const PATH_OTHER := Color(0.35, 0.7, 1.0, 0.55)
const TARGET_COLOR := Color(1.0, 0.35, 0.3, 0.95)

## Online: lock in what is planned this long before the server's clock ends.
const AUTO_LOCK_SEC := 1.5
## A second tap on the exit within this time surrenders an online match.
const SURRENDER_SEC := 3.0

## WAIT: online, our plan is in and the server has not resolved the turn yet.
enum Phase { PLAN, WAIT, RESOLVE, OVER }

var _board: CityBoard
var _hud: ArenaHUD
var _camera: BoardCamera
var _units_view: BoardUnits
var _presenter: CombatPresenter

var _truth: MatchState
var _ms: MatchState
var _squad: Array[UnitData] = []
var _player_states: Array[UnitState] = []
var _enemy_states: Array[UnitState] = []
var _plan: TurnPlan
var _team := 0
var _turn := 1
var _shown_destroyed: Array = []   # buildings shown as brought down (Ibis)
var _salt_base := 0
var _phase := Phase.PLAN
var _active := 0
var _done: Array[bool] = []
## Per character: {hand: [4 TriggerCard or null], queue: [TriggerCard]}.
var _decks: Array = []
var _level := BotLevels.EASY   # how good the rival bot is this match
var _live: LiveMatch           # online matches only
var _rival := "RIVAL"
var _rival_is_bot := false
var _refused := false          # the server turned this turn's plan down
var _surrender_ms := -100000
var _deck: CardDeck            # the card collection, while it is open
var _clock := PLAN_SECONDS
var _advance_serial := 0
var _feed: Array[String] = []

# Path drawing
var _drawing := false
var _draw_from := Vector2.ZERO     # last committed waypoint
var _draw_time := 0.0              # seconds the committed path takes
var _draw_travel := 0.0            # finger metres since the last waypoint
var _draw_last := Vector2.ZERO     # last finger ground point
var _draw_capped := false


func setup(board: CityBoard, hud: ArenaHUD, camera: BoardCamera) -> void:
	_board = board
	_hud = hud
	_camera = camera
	_units_view = BoardUnits.new()
	_units_view.name = "BoardUnits"
	_units_view.unit_scale = UNIT_SCALE
	_units_view.pixel_tags = true
	_board.add_child(_units_view)
	_presenter = CombatPresenter.new()
	_presenter.name = "CombatPresenter"
	_presenter.units_view = _units_view
	_presenter.camera = camera
	_presenter.offboard = OFFBOARD
	_presenter.punch = true
	_presenter.play_speed = REPLAY_SPEED
	add_child(_presenter)
	_presenter.hit_landed.connect(_on_hit_landed)

	_hud.card_tapped.connect(func(slot: int) -> void: _play_card(slot, Vector2.INF))
	_hud.card_dropped.connect(_on_card_dropped)
	_hud.card_dragging.connect(_on_card_dragging)
	_hud.chip_tapped.connect(_on_chip_tapped)
	_hud.block_tapped.connect(_on_block_tapped)
	_hud.lock_pressed.connect(func() -> void:
		if _phase == Phase.PLAN:
			_advance())
	_hud.rematch_pressed.connect(_start_match)
	_hud.exit_pressed.connect(_on_exit_pressed)
	_hud.deck_pressed.connect(_open_deck)
	if MatchSession.mode == MatchSession.Mode.ONLINE:
		_start_online()
	else:
		_start_match()


# --- Match ---------------------------------------------------------------------

func _start_match() -> void:
	Engine.time_scale = 1.0
	_hud.hide_result()
	_squad = SquadStore.get_squad()
	_level = PracticeLevel.current()
	_hud.set_rival("BOT · %s" % BotLevels.name_of(_level).to_upper())
	var seed := MatchSession.local_seed if MatchSession.local_seed >= 0 else randi() & 0x7FFFFFFF
	MatchSession.local_seed = -1   # a rematch is a new map
	var enemy_data := BotSquads.pick(seed, _level)
	var section := ArenaPool.pick(seed)
	if section.is_empty():
		section = TokyoMap.random_section(seed)
	# Screen-down on the board is toward the camera: our squad starts there.
	var home := Vector2(sin(_camera.yaw), cos(_camera.yaw))
	_truth = MatchRunner.build_match(_squad, enemy_data, seed, section, home)
	_ms = MatchRunner.build_match(_squad, enemy_data, seed, section, home)
	_player_states = _ms.teams[_team]
	_enemy_states = _ms.teams[1 - _team]
	_salt_base = randi()
	_turn = 1
	Visibility.apply_view(_ms, Visibility.encode_view(_truth, _team, _salt(0), true), OFFBOARD)
	_show_board()
	_hud.toast("FIGHT!", "%s bot · %s" % [BotLevels.name_of(_level), TokyoMap.place_name(_ms.section)], 1.4)
	_begin_turn()


## Puts `_ms` on the board, with fresh hands.
func _show_board() -> void:
	_board.set_city(_ms)
	_board.set_placed(_ms)
	_shown_destroyed = []
	_board.set_destroyed(_ms)   # a rematch starts with every building up
	_units_view.setup(_ms.all_units(), _board.hex_size)
	_units_view.set_map_bounds(_ms.bounds())
	_units_view.refresh()
	_camera.set_bounds(_board.get_bounds())
	_decks.clear()
	for u in _squad:
		_decks.append(ArenaRules.new_deck(u))
	_feed.clear()
	_hud.set_feed([])


## Joins the server's live match MatchSession points at (also mid-match).
func _start_online() -> void:
	_phase = Phase.WAIT
	_hud.set_online()
	_hud.set_locked(true)
	_hud.set_hint("Connecting…")
	_live = LiveMatch.new()
	_live.name = "LiveMatch"
	add_child(_live)
	_live.submit_refused.connect(_on_submit_refused)
	_live.waiting.connect(func(code: String) -> void: _hud.set_hint("Waiting for your friend · room code %s" % code))
	_live.lost.connect(func(reason: String) -> void:
		if _phase != Phase.OVER:
			_phase = Phase.OVER
			_hud.show_result("DISCONNECTED", reason, ArenaHUD.TEXT))
	var body := await _live.open()
	if not is_inside_tree():
		return
	if body.is_empty():
		_phase = Phase.OVER
		_hud.show_result("NO CONNECTION", "%s\nThe match goes on: rejoin it from the Hangar." % _live.last_error, ArenaHUD.TEXT)
		return
	_team = _live.team
	_turn = _live.turn
	BoardUnits.own_team = _team
	_presenter.team = _team
	# Our side of the map is at the bottom of the screen for both players.
	if _team == 1:
		_camera.yaw += PI
	var names: Variant = body.get("players")
	if names is Array and (names as Array).size() == 2 and str(names[1 - _team]) != "":
		_rival = str(names[1 - _team])
	if body.get("bot") is Dictionary and not (body["bot"] as Dictionary).is_empty():
		_rival_is_bot = true
		_rival = "BOT · %s" % BotLevels.name_of(str(body["bot"].get("level", ""))).to_upper()
	_hud.set_rival(_rival)
	var teams: Array = body["teams"]
	var squads: Array = [PlanCodec.decode_squad(teams[0]), PlanCodec.decode_squad(teams[1])]
	_squad = squads[_team]
	_ms = MatchRunner.build_match(squads[0], squads[1], 1, TokyoMap.section_from(body.get("map")))
	_player_states = _ms.teams[_team]
	_enemy_states = _ms.teams[1 - _team]
	if body.get("view") is Dictionary:
		Visibility.apply_view(_ms, body["view"], OFFBOARD)
	_show_board()
	if not _live.over.is_empty():
		_show_over(int(_live.over["winner"]))
		return
	_hud.toast("FIGHT!" if _turn == 1 else "TURN %d" % _turn, "vs %s · %s" % [_rival, TokyoMap.place_name(_ms.section)], 1.4)
	_begin_turn()


## Online, every frame: the server's clock, the buzzer, and results to show.
func _process_online() -> void:
	if _phase == Phase.OVER or _phase == Phase.RESOLVE or _ms == null:
		return
	var left := _live.seconds_left()
	_clock = maxf(0.0, left)
	var result := _live.next_result()
	if not result.is_empty():
		_play_result(result)
		return
	if not _live.over.is_empty():
		_show_over(int(_live.over["winner"]))
		return
	if _phase == Phase.PLAN and _plan != null and not _refused and left >= 0.0 and left <= AUTO_LOCK_SEC:
		_resolve()
	_refresh_top()


## Plays back a turn the server resolved, then plans the next one.
func _play_result(result: Dictionary) -> void:
	if _phase == Phase.PLAN:
		_close_planning()   # the server's clock was ahead of ours
	_phase = Phase.RESOLVE
	_turn = _live.turn
	_refresh_top()
	_hud.set_hint("")
	_hud.toast("GO!", "Turn %d plays out" % _turn, 0.45)
	_units_view.learn_rivals(_enemy_states, result.get("rivals", []), _ms.all_units())
	await _play_frames(result.get("frames", []))
	if not is_inside_tree() or _phase == Phase.OVER:
		return
	var winner := int(result.get("winner", -1))
	_live.turn_done()
	if winner != -1:
		# The closing message brings the reason and the trophies.
		for i in 40:
			if not _live.over.is_empty():
				break
			await get_tree().create_timer(0.05).timeout
			if not is_inside_tree():
				return
		_show_over(winner)
		return
	_turn = _live.turn
	_units_view.refresh()
	_begin_turn()


func _on_submit_refused(reason: String) -> void:
	if _phase != Phase.WAIT:
		return
	_hud.toast("Plan refused", reason, 1.6)
	_begin_turn()
	_refused = true   # no automatic second try at the buzzer


## The card collection, over the match: nothing is planned or stopped by it,
## its header keeps showing the turn and the clock.
func _open_deck() -> void:
	if _drawing or (_deck != null and is_instance_valid(_deck)):
		return
	_deck = CardDeck.open(self, _squad, func() -> String: return "TURN %d · %s" % [_turn, _hud.clock_text()])


func _on_exit_pressed() -> void:
	if _live == null or _phase == Phase.OVER or not _live.is_connected_now():
		_exit()
		return
	var now := Time.get_ticks_msec()
	if now - _surrender_ms > SURRENDER_SEC * 1000.0:
		_surrender_ms = now
		_hud.toast("Surrender?", "Tap the cross again to give up", SURRENDER_SEC - 0.4)
		return
	_live.forfeit()


func _salt(n: int) -> int:
	return hash([_salt_base, _turn, n])


func _begin_turn() -> void:
	_phase = Phase.PLAN
	_refused = false
	_plan = TurnPlan.new(_squad)
	_done.clear()
	for u in _player_states:
		_done.append(u.is_bailed)
	_clock = PLAN_SECONDS
	_hud.set_locked(false)
	_board.clear_overlays()
	var first := _next_open(-1)
	if first == -1:
		return
	_set_active(first, true)


func _next_open(after: int) -> int:
	for k in _player_states.size():
		var i := (after + 1 + k) % _player_states.size()
		if not _done[i] and not _player_states[i].is_bailed:
			return i
	return -1


func _set_active(i: int, snap := false) -> void:
	_active = i
	var u := _player_states[i]
	_units_view.set_focus_unit(u)
	_units_view.set_selected(u)
	_camera.focus_on(_board.world_at(u.pos, u.level), CAMERA_SIZE, 0.0 if snap else 0.45)
	if _anything_fits():
		_hud.set_hint("Drag %s to draw a path · tap or drag cards" % u.unit_data.unit_name)
	else:
		_hud.set_hint("%s is out of Trion for triggers · draw a path or LOCK" % u.unit_data.unit_name)
	_refresh()


func _advance() -> void:
	if _phase != Phase.PLAN:
		return
	_advance_serial += 1
	_done[_active] = true
	var who := _player_states[_active].unit_data.unit_name
	var nxt := _next_open(_active)
	if nxt == -1:
		_refresh()
		_resolve()
		return
	_hud.toast("%s locked in" % who, "Now planning %s" % _player_states[nxt].unit_data.unit_name, 0.8)
	_set_active(nxt)


## Whether the planned character has a card it can still play.
func _anything_fits() -> bool:
	return ArenaRules.anything_fits(_plan, _player_states[_active], _active, _decks[_active]["hand"])


## Locks the character once no card in its hand fits the time it has left
## (or it can pay for nothing and has drawn its path). A character with
## nothing planned at all waits for the player.
func _check_full() -> void:
	if _anything_fits():
		return
	if _plan.act_used(_active) < 0.01 and _plan.lane(_active, TurnPlan.MOVE_LANE).is_empty():
		return
	_advance_serial += 1
	var serial := _advance_serial
	await get_tree().create_timer(ADVANCE_DELAY).timeout
	if serial == _advance_serial and _phase == Phase.PLAN:
		_advance()


func _process(delta: float) -> void:
	_units_view.tag_area = _hud.field_rect()
	if _live != null:
		_process_online()
		return
	if _phase != Phase.PLAN or _plan == null:
		return
	_clock -= delta
	if _clock <= 0.0:
		_clock = 0.0
		_resolve()
		return
	_refresh_top()


# --- Input: drawing paths ------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if _phase != Phase.PLAN:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		var own := _own_at_screen(event.position)
		if own == -1:
			return
		get_viewport().set_input_as_handled()
		if own != _active:
			_done[own] = false
			_set_active(own)
		_begin_path()


func _input(event: InputEvent) -> void:
	if not _drawing:
		return
	if event is InputEventMouseMotion:
		var p := _ground_at(event.position)
		if p != Vector2.INF:
			_extend_path(p)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		var p := _ground_at(event.position)
		if p != Vector2.INF:
			_extend_path(p, true)
		_end_path()


func _begin_path() -> void:
	var u := _player_states[_active]
	if u.level != 0:
		_hud.toast("On a roof", "Use Jump (Grasshopper) to get down")
		return
	# A new path replaces the old one (jumps stay planned).
	ArenaRules.clear_path(_plan, _active)
	_drawing = true
	_draw_from = u.pos
	_draw_last = u.pos
	_draw_travel = 0.0
	_draw_time = _plan.move_used(_ms, u, _active)
	_draw_capped = false
	_hud.set_hand_floating(true)
	_hud.set_hint("")
	_refresh()


## Adds waypoints as the finger travels; each one is a Move action, routed
## around buildings by the rules (TurnPlan.move_schedule), until 5 s are used.
func _extend_path(p: Vector2, final := false) -> void:
	if _draw_capped:
		return
	_draw_travel += p.distance_to(_draw_last)
	_draw_last = p
	if _draw_travel < PATH_STEP and not (final and p.distance_to(_draw_from) > 0.6):
		_refresh(p)
		return
	_draw_travel = 0.0
	var geo := _ms.geometry()
	if not geo.ground_ok(p):
		_refresh(p)
		return
	var u := _player_states[_active]
	match ArenaRules.add_waypoint(_plan, _ms, u, _active, p):
		ArenaRules.Step.TOO_FAR:
			_draw_capped = true
			_hud.toast("%.0f s of running" % TurnPlan.TURN_SECONDS, "That's as far as this turn goes", 0.6)
		ArenaRules.Step.OK:
			_draw_from = p
			_draw_time = _plan.move_used(_ms, u, _active)
	_refresh(p)


func _end_path() -> void:
	_drawing = false
	_hud.set_hand_floating(false)
	_refresh()
	_check_full()   # nothing to pay for: the path was all it could do


## Our character drawn at screen point `screen` (feet to head), or -1.
func _own_at_screen(screen: Vector2) -> int:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return -1
	var best := -1
	var best_d := PICK_PX
	for i in _player_states.size():
		var u := _player_states[i]
		if u.is_bailed:
			continue
		var foot := _board.world_at(u.pos, u.level)
		var d := _screen_dist(cam, screen, foot, foot + Vector3(0, 2.0 * UNIT_SCALE, 0))
		if i == _active:
			d *= 0.7   # the planned character wins close calls
		if d < best_d:
			best_d = d
			best = i
	return best


## Known rival drawn at screen point `screen`, or -1.
func _enemy_at_screen(screen: Vector2) -> int:
	var cam := get_viewport().get_camera_3d()
	if cam == null or not screen.is_finite():
		return -1
	var best := -1
	var best_d := PICK_PX * 1.3
	for i in _enemy_states.size():
		var e := _enemy_states[i]
		var at := _known_pos(e)
		if e.is_bailed or at == OFFBOARD:
			continue
		var lvl := e.level if e.fog == Visibility.State.SIGHT else 0
		var foot := _board.world_at(at, lvl)
		var d := _screen_dist(cam, screen, foot, foot + Vector3(0, 2.0 * UNIT_SCALE, 0))
		if d < best_d:
			best_d = d
			best = i
	return best


func _screen_dist(cam: Camera3D, screen: Vector2, a3: Vector3, b3: Vector3) -> float:
	if cam.is_position_behind(a3):
		return INF
	var a := cam.unproject_position(a3)
	var b := cam.unproject_position(b3)
	return Geometry2D.get_closest_point_to_segment(screen, a, b).distance_to(screen)


## Where a screen ray meets the street (roofs ignored), or INF.
func _ground_at(screen: Vector2) -> Vector2:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return Vector2.INF
	var o := cam.project_ray_origin(screen)
	var n := cam.project_ray_normal(screen)
	if absf(n.y) < 1e-6:
		return Vector2.INF
	var t := (HexCoord.GROUND_Y - o.y) / n.y
	if t < 0.0:
		return Vector2.INF
	var g := o + n * t
	return Vector2(g.x, g.z)


## Where our squad believes `e` is, or OFFBOARD.
func _known_pos(e: UnitState) -> Vector2:
	var p := ArenaRules.known_pos(e, OFFBOARD)
	return p if p != Vector2.INF else OFFBOARD


# --- Input: cards --------------------------------------------------------------

func _on_card_dropped(slot: int, screen: Vector2) -> void:
	if _hud.over_hand(screen):
		return   # dropped back into the hand: cancelled
	var lr := _hud.lane_rect(TurnPlan.ACT_LANE).grow(8)
	var on_lane := lr.has_point(screen) or _hud.lane_rect(TurnPlan.MOVE_LANE).grow(8).has_point(screen)
	_play_card(slot, Vector2.INF if on_lane else screen)


func _on_card_dragging(slot: int, screen: Vector2) -> void:
	var card: TriggerCard = _decks[_active]["hand"][slot]
	if card == null:
		return
	var preview := {}
	if not TurnPlan.is_move_card(card):
		var start := _plan.act_used(_active)
		var a := PlanAction.new(card)
		var d := _duration(a, TurnPlan.TURN_SECONDS - start)
		preview = { "lane": TurnPlan.ACT_LANE, "start": start, "end": start + d, "label": PixelCard.label_of(card), "color": PixelCard.color_of(card) }
	_refresh(Vector2.INF, preview)
	if card.card_type == TriggerCard.CardType.MELEE or card.card_type == TriggerCard.CardType.RANGED:
		var e := _enemy_at_screen(screen)
		if e != -1:
			_board.add_marker(_known_pos(_enemy_states[e]), 0, TARGET_COLOR, 0.9 * UNIT_SCALE)
	elif not _hud.covers(screen):
		var p := _ground_at(screen)
		if p != Vector2.INF:
			_board.add_marker(p, 0, PixelCard.color_of(card), 0.5)


## Plays the card in hand `slot` for the planned character. `screen` is where
## it was dropped on the map (INF: tapped, or dropped on the lanes).
func _play_card(slot: int, screen: Vector2) -> bool:
	if _phase != Phase.PLAN:
		return false
	var deck: Dictionary = _decks[_active]
	var card: TriggerCard = deck["hand"][slot]
	if card == null:
		return false
	var aim := ArenaRules.Aim.new()
	if screen != Vector2.INF:
		aim.aimed = true
		if card.is_leap() or card.dash:
			var hit := _board.pick(screen)
			if not hit.is_empty():
				aim.point = hit["point"]
				aim.level = int(hit["level"])
		else:
			aim.point = _ground_at(screen)
			aim.target = _enemy_at_screen(screen)
	var played := ArenaRules.play(_plan, _ms, _player_states[_active], _active, card, _enemy_states, OFFBOARD, aim)
	if not bool(played["ok"]):
		return _refuse(slot, played["title"], played["sub"])
	_hud.play_card_fx(slot, played["lane"], played["start"])
	ArenaRules.cycle(deck, slot)
	_refresh()
	if card.trion_use_cost > 0:
		_hud.pulse_trion()
	_check_full()
	return true


func _refuse(slot: int, title: String, sub := "") -> bool:
	_hud.reject_card(slot)
	_hud.toast(title, sub, 0.9)
	_refresh()
	return false


func _nearest_known(from: Vector2) -> int:
	return ArenaRules.nearest_known(_enemy_states, from, OFFBOARD)


func _duration(a: PlanAction, left: float) -> float:
	if a.uses_hold():
		return minf(TurnPlan.DEFAULT_SHIELD_HOLD, left)
	return TurnPlan.action_time(_squad[_active], a)


func _on_chip_tapped(i: int) -> void:
	if _phase != Phase.PLAN or _player_states[i].is_bailed:
		return
	_advance_serial += 1
	_done[i] = false
	_set_active(i)


## Tapping a planned block takes it back (the whole path for a Move).
func _on_block_tapped(lane_id: int, index: int) -> void:
	if _phase != Phase.PLAN:
		return
	_advance_serial += 1
	if not ArenaRules.remove_block(_plan, _active, lane_id, index):
		return
	_done[_active] = false
	_refresh()


# --- Presentation (planning) ---------------------------------------------------

func _refresh(finger := Vector2.INF, preview: Dictionary = {}) -> void:
	if _plan == null:
		return
	_refresh_top()
	var chips: Array = []
	for i in _player_states.size():
		var u := _player_states[i]
		chips.append({ "tag": u.unit_data.unit_name.left(1), "face": PixelAgent.headshot(u.unit_data, i), "name": u.unit_data.unit_name, "hp": u.trion_hp,
			"max_hp": u.unit_data.base_trion_hp, "done": _done[i], "bailed": u.is_bailed })
	_hud.set_squad(chips, _active)
	var u := _player_states[_active]
	var data := _squad[_active]
	var deck: Dictionary = _decks[_active]
	var queue: Array = deck["queue"]
	var afford: Array = []
	for c in deck["hand"]:
		afford.append(c == null or _plan.can_afford(u, _active, c))
	_hud.set_hand(deck["hand"], queue[0] if not queue.is_empty() else null, data.tempo, afford)
	_hud.set_trion(u.trion_hp, data.base_trion_hp, _plan.planned_spend(u, _active))
	# Lanes: consecutive Moves read as one "Path" block.
	var move_blocks: Array = []
	var sched := _plan.move_schedule(_ms, u, _active)
	for k in sched.size():
		var e: Dictionary = sched[k]
		var a: PlanAction = e["action"]
		var is_walk := a.card.card_type == TriggerCard.CardType.MOVE
		if is_walk and not move_blocks.is_empty() and bool(move_blocks.back().get("walk", false)):
			move_blocks.back()["end"] = e["end"]
			move_blocks.back()["label"] = "Path %.1fs" % (float(e["end"]) - float(move_blocks.back()["start"]))
			continue
		move_blocks.append({ "start": e["start"], "end": e["end"], "index": k, "walk": is_walk,
			"label": ("Path %.1fs" % (float(e["end"]) - float(e["start"]))) if is_walk else PixelCard.label_of(a.card),
			"color": ArenaHUD.BLUE if is_walk else PixelCard.color_of(a.card) })
	var act_blocks: Array = []
	var acts := _plan.act_schedule(_active)
	for k in acts.size():
		var e: Dictionary = acts[k]
		var a: PlanAction = e["action"]
		act_blocks.append({ "start": e["start"], "end": e["end"], "index": k,
			"label": "%s %.1f" % [PixelCard.label_of(a.card), float(e["end"]) - float(e["start"])], "color": PixelCard.color_of(a.card) })
	var mu := 0.0 if sched.is_empty() else float(sched.back()["end"])
	_hud.set_lanes("%s · %s" % [u.unit_data.unit_name.to_upper(), ArenaRules.role(data)], move_blocks, act_blocks, mu, _plan.act_used(_active), preview)
	_draw_overlays(finger)


func _refresh_top() -> void:
	var own: Array = []
	for u in _player_states:
		own.append(not u.is_bailed)
	var rival: Array = []
	for e in _enemy_states:
		rival.append(not e.is_bailed)
	var clock := ""
	match _phase:
		Phase.PLAN:
			clock = "PLAN %d:%02d" % [int(ceil(_clock)) / 60, int(ceil(_clock)) % 60]
		Phase.WAIT:
			clock = "LOCKED %d:%02d" % [int(ceil(_clock)) / 60, int(ceil(_clock)) % 60]
		Phase.RESOLVE:
			clock = "PLAYING"
	if _live != null and _phase in [Phase.PLAN, Phase.WAIT]:
		if not _live.is_connected_now():
			clock = "RECONNECTING…"
		_hud.set_rival(_rival + ("" if _rival_is_bot else
			(" · AWAY" if not _live.opponent_online and _live.opponent_seen else (" · READY" if _live.opponent_locked else ""))))
	_hud.set_top(_turn, clock, own, rival)


## Planned paths on the map: the active character's bright, with a dot per
## second and a ghost where it ends; the rest of the squad's faint. Targets
## of its attacks are ringed.
func _draw_overlays(finger := Vector2.INF) -> void:
	_board.clear_overlays()
	for i in _player_states.size():
		var u := _player_states[i]
		if u.is_bailed:
			continue
		var sched := _plan.move_schedule(_ms, u, i)
		var pts: Array = []
		for e in sched:
			for s in e["segments"]:
				if pts.is_empty():
					pts.append(_board.world_at(s["from"], int(s["l0"])))
				pts.append(_board.world_at(s["to"], int(s["l1"])))
		var on := i == _active and _phase == Phase.PLAN
		if pts.size() >= 2:
			_board.add_path(pts, PATH_COLOR if on else PATH_OTHER, 0.4 if on else 0.2)
		if on:
			var used := 0.0 if sched.is_empty() else float(sched.back()["end"])
			for t in range(1, 6):
				if float(t) < used:
					var at := TurnPlan.position_at(sched, u, float(t), _squad[i])
					_board.add_marker(at["pos"], int(at["level"]), Color(1, 0.86, 0.3, 1.0), 0.32)
			if used > 0.0:
				var end := TurnPlan.position_at(sched, u, used, _squad[i])
				_units_view.show_ghost(u, end["pos"], int(end["level"]), u.facing)
			else:
				_units_view.clear_ghost()
			if _drawing and finger != Vector2.INF:
				var from := _board.world_at(_draw_from)
				_board.add_path([from, _board.world_at(finger)], Color(1, 1, 1, 0.35), 0.12)
			for a in _plan.lane(i, TurnPlan.ACT_LANE):
				if a.is_attack() and a.target_unit >= 0:
					var p := _known_pos(_enemy_states[a.target_unit])
					if p != OFFBOARD:
						_board.add_marker(p, 0, TARGET_COLOR, 0.8 * UNIT_SCALE)
	if _phase != Phase.PLAN:
		_units_view.clear_ghost()


# --- Resolution ----------------------------------------------------------------

func _resolve() -> void:
	if _phase != Phase.PLAN:
		return
	_close_planning()
	if _live != null:
		_phase = Phase.WAIT
		_live.submit(_plan)
		_hud.set_hint("Locked in" if _rival_is_bot else "Locked in · waiting for %s" % _rival)
		_refresh_top()
		return
	_phase = Phase.RESOLVE
	_refresh_top()
	_hud.toast("GO!", "Turn %d plays out" % _turn, 0.45)
	var enemy_plan := EnemyAI.plan_for(_truth, 1 - _team, _turn, _level)
	var frames := MatchRunner.record_turn(_truth, _plan, enemy_plan, func(n: int) -> int: return _salt(n))
	await _play_frames(frames[_team])
	if not is_inside_tree():
		return
	var winner := MatchRunner.winner(_truth)
	if winner == -1 and _turn >= ArenaRules.MAX_TURNS:
		winner = MatchRunner.tiebreak_winner(_truth)
	if winner != -1:
		_show_over(winner)
		return
	_turn += 1
	Visibility.apply_view(_ms, Visibility.encode_view(_truth, _team, _salt(0), true), OFFBOARD)
	_units_view.refresh()
	_board.set_placed(_ms)
	_sync_destroyed()
	_begin_turn()


## Ends planning: the plan is final, and the panel shows it as it will play.
func _close_planning() -> void:
	_phase = Phase.RESOLVE
	_advance_serial += 1
	_drawing = false
	_hud.set_hand_floating(false)
	_hud.set_locked(true)
	_hud.set_hint("")
	_plan.sanitize(_ms, _player_states)
	var rows := _plan_rows()
	_units_view.set_focus_unit(null)
	_units_view.set_selected(null)
	_units_view.clear_ghost()
	_draw_overlays()
	_hud.set_resolve_rows(rows)


## Plays one turn's frames of our side, a little faster than real time.
func _play_frames(frames: Array) -> void:
	await get_tree().create_timer(0.5).timeout
	_board.clear_overlays()
	Engine.time_scale = REPLAY_SPEED
	_presenter.play_speed = REPLAY_SPEED
	await _replay(frames)
	_presenter.play_speed = 1.0
	Engine.time_scale = 1.0


func _plan_rows() -> Array:
	var rows: Array = []
	for i in _player_states.size():
		var u := _player_states[i]
		var moves: Array = []
		for e in _plan.move_schedule(_ms, u, i):
			moves.append([e["start"], e["end"]])
		var acts: Array = []
		for e in _plan.act_schedule(i):
			acts.append({ "start": e["start"], "end": e["end"], "color": PixelCard.color_of((e["action"] as PlanAction).card) })
		rows.append({ "name": u.unit_data.unit_name.left(6), "color": ArenaHUD.TEXT if not u.is_bailed else ArenaHUD.DIM, "move": moves, "act": acts })
	return rows


func _replay(frames: Array) -> void:
	var last_t := 0.0
	for i in frames.size():
		if not is_inside_tree():
			return
		var frame: Dictionary = frames[i]
		var t := float(frame.get("t", 0.0))
		var dt := maxf(0.0, t - last_t)
		last_t = t
		var before := {}
		for u in _ms.all_units():
			before[u] = { "fog": u.fog, "pos": u.pos }
		Visibility.apply_view(_ms, frame.get("view", {}), OFFBOARD)
		_board.set_placed(_ms)
		_sync_destroyed()
		var events: Array = frame.get("events", [])
		_add_feed(events)
		_units_view.update_labels()
		_units_view.apply_fog()
		for u in _ms.all_units():
			var was: Dictionary = before[u]
			if u.fog != Visibility.State.SIGHT or u.pos == OFFBOARD:
				continue
			if int(was["fog"]) != Visibility.State.SIGHT or was["pos"] == OFFBOARD or i == 0:
				_units_view.snap(u)
			else:
				_units_view.glide_to(u, _board.world_at(u.pos, u.level), u.facing, maxf(dt, 0.05))
		_presenter.present_frame(events, _ms)
		_hud.set_playhead(t)
		_follow_action(maxf(dt, 0.2))
		_refresh_top()
		if dt > 0.0:
			await get_tree().create_timer(dt).timeout
	await get_tree().create_timer(0.35).timeout


## Brings down on the board the buildings Ibis destroyed (only on change).
func _sync_destroyed() -> void:
	var now := _ms.destroyed_list()
	if now != _shown_destroyed:
		_shown_destroyed = now
		_board.set_destroyed(_ms)


## Keeps our standing characters and every rival in sight in frame.
func _follow_action(duration: float) -> void:
	var pts: Array[Vector2] = []
	for u in _ms.all_units():
		if not u.is_bailed and u.pos != OFFBOARD and (u.team == _team or u.fog == Visibility.State.SIGHT):
			pts.append(u.pos)
	if pts.is_empty():
		return
	var r := Rect2(pts[0], Vector2.ZERO)
	for p in pts:
		r = r.expand(p)
	var span := maxf(r.size.x, r.size.y)
	_camera.focus_on(_board.world_at(r.get_center()), clampf(CAMERA_SIZE + span * 0.45, CAMERA_SIZE, CAMERA_SIZE * 1.7), duration)


func _add_feed(events: Array) -> void:
	for ev in events:
		var phase := int(ev.get("phase", -1))
		if phase != CombatEvent.Phase.ATTACK and phase != CombatEvent.Phase.RESOLUTION:
			continue
		var msg := str(ev.get("message", "")).replace("T%d." % _team, "").replace("T%d." % (1 - _team), "Rival ")
		_feed.append(msg)
	while _feed.size() > 2:
		_feed.pop_front()
	_hud.set_feed(_feed)


func _on_hit_landed(target: UnitState, _damage: int, bailed: bool) -> void:
	if target.team == _team:
		_refresh_squad_only()
	if bailed:
		_hud.toast("BAIL OUT", "%s%s is out" % ["" if target.team == _team else "Rival ", target.unit_data.unit_name], 0.7)


func _refresh_squad_only() -> void:
	var chips: Array = []
	for i in _player_states.size():
		var u := _player_states[i]
		chips.append({ "tag": u.unit_data.unit_name.left(1), "face": PixelAgent.headshot(u.unit_data, i), "name": u.unit_data.unit_name, "hp": u.trion_hp,
			"max_hp": u.unit_data.base_trion_hp, "done": true, "bailed": u.is_bailed })
	_hud.set_squad(chips, -1)


func _show_over(winner: int) -> void:
	_phase = Phase.OVER
	_refresh_top()
	var result := "win" if winner == _team else ("draw" if winner == MatchRunner.DRAW else "loss")
	if winner == _team:
		_hud.show_result("VICTORY", "Turn %d · %s" % [_turn, TokyoMap.place_name(_ms.section)], ArenaHUD.ACTIVE)
	elif winner == MatchRunner.DRAW:
		_hud.show_result("DRAW", "Turn %d" % _turn, ArenaHUD.TEXT)
	else:
		_hud.show_result("DEFEAT", "Turn %d" % _turn, ArenaHUD.RED)
	if _camera != null:
		_camera.shake(0.6)
	if _live != null:
		_hud.set_locked(true)
		_hud.set_hint("")
		_hud.add_result_line("Against %s" % _rival)
		if _live.over_text() != "":
			_hud.add_result_line(_live.over_text())
		var paid := await WalletClient.settle(self, result, "practice", _live.match_id)
		if is_inside_tree():
			_hud.show_reward(int(paid.get("paid", 0)), str(paid.get("note", "")))
			_hud.show_xp(paid.get("xp", {}))
		return
	var next := PracticeLevel.record(_level, result)
	if next != "":
		_hud.add_result_line(next)
	# Coins live on the server account: an arena match claims practice coins.
	var got := await WalletClient.settle(self, result, "practice")
	if is_inside_tree():
		_hud.show_reward(int(got.get("paid", 0)), str(got.get("note", "")))
		_hud.show_xp(got.get("xp", {}))


func _exit() -> void:
	Engine.time_scale = 1.0
	var root := get_tree().root
	root.content_scale_size = Vector2i(1280, 720)
	if DisplayServer.get_name() != "headless" and not OS.has_feature("mobile") and not OS.has_feature("web"):
		DisplayServer.window_set_size(Vector2i(1280, 720))
	UiTheme.change_scene(get_tree(), "res://ui/hangar/hangar.tscn")


func _exit_tree() -> void:
	Engine.time_scale = 1.0
	BoardUnits.own_team = 0
