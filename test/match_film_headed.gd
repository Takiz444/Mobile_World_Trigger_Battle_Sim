extends Node
## HEADED film driver: plays one short, seeded portrait-arena match through real
## viewport pointer events (path drags, card drags and taps, the LOCK button)
## so it can be recorded with Godot's Movie Maker at a fixed frame rate.
##
##   godot --path . --fixed-fps 30 --write-movie /abs/out.avi \
##       res://test/match_film_headed.tscn -- seed=7 [squad=lancer,flame,trapper] [out=/dir]
##
## A portrait movie needs the window size set before start-up (Movie Maker
## ignores --resolution here): put a temporary override.cfg in the project
## root with [display] window/size/window_width_override=780 and
## window_height_override=1688 (2x the 390x844 design), then delete it.
##
## The "player" is the built-in EnemyAI planning for our team at the start of
## each turn (it only uses what our team can see). The driver then enters that
## plan through the UI like a person would:
##   - draws the path through the AI's move points;
##   - drags each attack card onto the AI's target (the weapon it wanted when
##     it is in hand, otherwise another attack card in hand);
##   - drags Look onto the AI's look point when the AI had no target;
##   - taps Shield when the AI bunkers; fills the rest with what fits;
##   - drops traps, wires, beacons and dashes where the AI wanted them;
##   - presses LOCK if the lane still has room.
## Uses the default squad (not the player's saved one), or three BotSquads
## builds (`squad=`), and a fixed RNG seed,
## so a seed replays the same match. The receipt is written to OUT_DIR during
## the run: runs/seed_<n>.json. Refuses --headless.

const OUT_DIR := "res://docs/tutorial/2026-11-30-match-film/"
const MAX_TURNS := ArenaRules.MAX_TURNS
const HOLD_END_SEC := 3.5

var _arena: Node
var _ctl: ArenaController
var _hud: ArenaHUD
var _seed := 7
var _out := OUT_DIR
var _builds: PackedStringArray = []
var _ai: TurnPlan
var _receipt := {}
var _turns: Array = []
var _cards_played: Dictionary = {}
var _last := Vector2.ZERO


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("match_film_headed must run headed")
		get_tree().quit(2)
		return
	for a in OS.get_cmdline_user_args():
		if a.begins_with("seed="):
			_seed = int(a.trim_prefix("seed="))
		elif a.begins_with("squad="):
			_builds = a.trim_prefix("squad=").split(",")
		elif a.begins_with("out="):
			_out = a.trim_prefix("out=").trim_suffix("/") + "/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out + "runs/"))
	SquadStore.persist = false
	PracticeLevel.persist = false
	Wallet.persist = false   # nor the player's coins
	WalletClient.offline = true   # and never claim coins from a real server
	HangarUI.offline = true
	SquadStore.reset_to_defaults()
	var squad := SquadStore.get_squad()
	for i in mini(_builds.size(), squad.size()):
		squad[i] = BotSquads.build(_builds[i], squad[i].unit_name)
	seed(_seed)
	_arena = load("res://levels/arena/arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(_arena)
	await get_tree().create_timer(2.0).timeout
	_ctl = _arena.get_node("ArenaController")
	_hud = _arena.get_node("UILayer/ArenaHUD")
	_receipt["seed"] = _seed
	_receipt["movie"] = Engine.get_write_movie_path()
	_receipt["place"] = TokyoMap.place_name(_ctl._ms.section)
	_receipt["window"] = [DisplayServer.window_get_size().x, DisplayServer.window_get_size().y]
	var frames0 := Engine.get_process_frames()
	await _play()
	_receipt["turns"] = _turns
	_receipt["cards_played"] = _cards_played
	_receipt["result"] = _result()
	_receipt["frames"] = Engine.get_process_frames() - frames0
	_save()
	await get_tree().create_timer(HOLD_END_SEC).timeout
	print("MATCH FILM seed %d: %s after %d turns" % [_seed, _receipt["result"], _turns.size()])
	get_tree().quit(0)


func _play() -> void:
	while _turns.size() < MAX_TURNS:
		if _ctl._phase == ArenaController.Phase.OVER:
			return
		while _ctl._phase != ArenaController.Phase.PLAN:
			if _ctl._phase == ArenaController.Phase.OVER:
				return
			await get_tree().process_frame
		var turn := _ctl._turn
		_ai = EnemyAI.plan_for(_ctl._truth, _ctl._team, turn)
		await get_tree().create_timer(1.0).timeout   # turn-start toast
		var planned := 0
		while _ctl._phase == ArenaController.Phase.PLAN and _ctl._turn == turn and planned < 3:
			var i := _ctl._active
			await _plan_agent(i)
			planned += 1
			var wait := 0
			while _ctl._phase == ArenaController.Phase.PLAN and _ctl._active == i and not _ctl._done[i] and wait < 60:
				await get_tree().process_frame
				wait += 1
			await get_tree().create_timer(ArenaController.ADVANCE_DELAY + 0.2).timeout
		while _ctl._phase == ArenaController.Phase.PLAN and _ctl._turn == turn:
			await get_tree().process_frame
		while _ctl._phase == ArenaController.Phase.RESOLVE:
			await get_tree().process_frame
		var hp: Array = []
		for u in _ctl._truth.all_units():
			hp.append([u.team, u.unit_data.unit_name, u.trion_hp, u.is_bailed])
		_turns.append({ "turn": turn, "hp": hp })


func _plan_agent(i: int) -> void:
	await get_tree().create_timer(0.6).timeout   # camera glide
	var geo := _ctl._ms.geometry()
	var u := _ctl._player_states[i]
	# Path through the AI's move points.
	var route := PackedVector2Array()
	var at := u.pos
	for a in _ai.lane(i, TurnPlan.MOVE_LANE):
		if a.card.card_type != TriggerCard.CardType.MOVE:
			continue
		var leg := geo.nav_path(at, a.point)
		for k in leg.size():
			if route.is_empty() or k > 0:
				route.append(leg[k])
		at = a.point
	if route.size() >= 2:
		await _draw_path(route)
	# What the AI wanted from the action lane.
	var target := -1
	var weapon: TriggerCard = null
	var look := Vector2.INF
	var shield := false
	for a in _ai.lane(i, TurnPlan.ACT_LANE):
		if a.is_attack() and target == -1:
			target = a.target_unit
			weapon = a.card
		elif a.card.card_name == "Look" and look == Vector2.INF:
			look = a.point
		elif a.card.card_type == TriggerCard.CardType.SHIELD:
			shield = true
	await _play_gadgets(i)
	var tries := 0
	while _ctl._phase == ArenaController.Phase.PLAN and _ctl._active == i and not _ctl._done[i] and tries < 8:
		tries += 1
		var before := _act_count(i)
		var slot := -1
		if target != -1 and not _ctl._enemy_states[target].is_bailed:
			slot = _fitting_slot(i, func(c: TriggerCard) -> bool: return c == weapon)
			if slot == -1:
				slot = _fitting_slot(i, func(c: TriggerCard) -> bool: return PlanAction.new(c).is_attack())
			if slot != -1:
				await _drag_card_to(slot, _ctl._known_pos(_ctl._enemy_states[target]))
		if slot == -1 and look != Vector2.INF and before == 0:
			slot = _fitting_slot(i, func(c: TriggerCard) -> bool: return c.card_name == "Look")
			if slot != -1:
				await _drag_card_to(slot, look)
		if slot == -1 and (shield or target == -1):
			slot = _hand_slot(i, func(c: TriggerCard) -> bool: return c.card_type == TriggerCard.CardType.SHIELD)
			if slot != -1:
				await _tap_card(slot)
				shield = false
		if slot == -1:
			break
		_count(i, slot, before)
		await get_tree().create_timer(0.22).timeout
	# Room left in the lane: lock in.
	await get_tree().create_timer(0.3).timeout
	if _ctl._phase == ArenaController.Phase.PLAN and _ctl._active == i and not _ctl._done[i]:
		await _tap_at(_hud._lock_btn.get_global_rect().get_center())


## Cards that go to a spot or just go off: one of each the AI planned, when
## it is in hand.
func _play_gadgets(i: int) -> void:
	for lane in [TurnPlan.MOVE_LANE, TurnPlan.ACT_LANE]:
		for a in _ai.lane(i, lane):
			var card: TriggerCard = a.card
			if a.is_attack() or card.free_action or card.card_type == TriggerCard.CardType.SHIELD:
				continue
			var slot := _hand_slot(i, func(c: TriggerCard) -> bool: return c == card)
			if slot == -1 or _ctl._active != i or _ctl._phase != ArenaController.Phase.PLAN:
				continue
			var name := card.card_name
			if a.has_point:
				await _drag_card_to(slot, a.point)
			else:
				await _tap_card(slot)
			if _ctl._plan.lane(i, lane).any(func(b: PlanAction) -> bool: return b.card == card):
				_cards_played[name] = int(_cards_played.get(name, 0)) + 1
			await get_tree().create_timer(0.22).timeout


func _act_count(i: int) -> int:
	return _ctl._plan.lane(i, TurnPlan.ACT_LANE).size()


func _count(i: int, _slot: int, before: int) -> void:
	var lane := _ctl._plan.lane(i, TurnPlan.ACT_LANE)
	if lane.size() > before:
		var name: String = lane.back().card.card_name
		_cards_played[name] = int(_cards_played.get(name, 0)) + 1


## A hand slot whose card matches `want`, fits the time left and can be paid.
func _fitting_slot(i: int, want: Callable) -> int:
	var hand: Array = _ctl._decks[i]["hand"]
	var left := TurnPlan.TURN_SECONDS - _ctl._plan.act_used(i)
	for k in hand.size():
		var card: TriggerCard = hand[k]
		if card == null or not want.call(card):
			continue
		if card.action_time / _ctl._squad[i].tempo > left + TurnPlan.TIME_EPSILON:
			continue
		if _ctl._plan.can_afford(_ctl._player_states[i], i, card):
			return k
	return -1


func _hand_slot(i: int, want: Callable) -> int:
	if TurnPlan.TURN_SECONDS - _ctl._plan.act_used(i) < TurnPlan.MIN_HOLD:
		return -1
	var hand: Array = _ctl._decks[i]["hand"]
	for k in hand.size():
		if hand[k] != null and want.call(hand[k]):
			return k
	return -1


func _draw_path(route: PackedVector2Array) -> void:
	var cam := get_viewport().get_camera_3d()
	var u := _ctl._player_states[_ctl._active]
	var from := cam.unproject_position(_ctl._board.world_at(u.pos) + Vector3(0, 1.2, 0))
	var pts: Array[Vector2] = []
	for k in range(1, route.size()):
		var seg := route[k - 1].distance_to(route[k])
		var steps := maxi(1, int(seg / 0.4))
		for s in steps:
			pts.append(cam.unproject_position(_ctl._board.world_at(route[k - 1].lerp(route[k], float(s + 1) / steps))))
	if pts.is_empty():
		return
	_press(from)
	await get_tree().process_frame
	for p in pts:
		_motion(p)
		await get_tree().process_frame
	_release(pts.back())
	await get_tree().create_timer(0.25).timeout


func _drag_card_to(slot: int, world_pos: Vector2) -> void:
	var c: Control = _hud._cards[slot]
	var at := c.get_global_rect().get_center()
	var cam := get_viewport().get_camera_3d()
	var drop := cam.unproject_position(_ctl._board.world_at(world_pos) + Vector3(0, 1.0, 0))
	_press(at)
	await get_tree().process_frame
	for k in 12:
		_motion(at.lerp(drop, float(k + 1) / 12.0))
		await get_tree().process_frame
	await get_tree().create_timer(0.12).timeout
	_release(drop)
	await get_tree().create_timer(0.3).timeout


func _tap_card(slot: int) -> void:
	await _tap_at((_hud._cards[slot] as Control).get_global_rect().get_center())


func _tap_at(at: Vector2) -> void:
	_press(at)
	await get_tree().process_frame
	_release(at)
	await get_tree().process_frame


func _press(p: Vector2) -> void:
	_motion(p)
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = true
	e.position = p
	e.global_position = p
	e.button_mask = MOUSE_BUTTON_MASK_LEFT
	get_viewport().push_input(e, true)


func _release(p: Vector2) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = false
	e.position = p
	e.global_position = p
	get_viewport().push_input(e, true)


func _motion(p: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.position = p
	e.global_position = p
	e.relative = p - _last
	e.button_mask = MOUSE_BUTTON_MASK_LEFT
	_last = p
	get_viewport().push_input(e, true)


func _result() -> String:
	if _ctl._phase != ArenaController.Phase.OVER:
		return "UNFINISHED"
	var w := MatchRunner.winner(_ctl._truth)
	if w == -1:
		w = MatchRunner.tiebreak_winner(_ctl._truth)
	if w == _ctl._team:
		return "VICTORY"
	return "DRAW" if w == MatchRunner.DRAW else "DEFEAT"


func _save() -> void:
	var path := _out + "runs/seed_%d.json" % _seed
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(_receipt, "  "))
	f.close()
	print("receipt: ", ProjectSettings.globalize_path(path))
