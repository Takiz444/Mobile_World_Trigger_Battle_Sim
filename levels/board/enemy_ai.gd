class_name EnemyAI
extends RefCounted
## The built-in opponent for local matches (MatchController and ArenaController).
##
## It plays fair under fog of war: it works on the real match but only uses
## what its own team can see (enemies in sight; radar ghosts for the rest),
## walks the same routes, and its plans pass the same timing rules.


## A full turn plan for `ai_team` on the real match `truth`.
static func plan_for(truth: MatchState, ai_team: int, turn: int) -> TurnPlan:
	var units: Array = truth.teams[ai_team]
	var data: Array[UnitData] = []
	for u in units:
		data.append((u as UnitState).unit_data)
	var plan := TurnPlan.new(data)
	var seen := Visibility.enemy_states(truth, ai_team)
	for i in units.size():
		if not (units[i] as UnitState).is_bailed:
			_plan_unit(plan, truth, turn, i, units[i], seen)
			# Never submit something the rules would refuse.
			if not plan.is_unit_valid(truth, units[i], i):
				plan.clear_unit(i)
				if has_card(data[i], "Shield"):
					plan.add(i, hold_action("Shield", TurnPlan.TURN_SECONDS))
	return plan


static func _plan_unit(plan: TurnPlan, truth: MatchState, turn: int, i: int, u: UnitState, seen: Dictionary) -> void:
	var data := u.unit_data
	var melee := best_card(data, TriggerCard.CardType.MELEE)
	var ranged := best_card(data, TriggerCard.CardType.RANGED)
	var shield_ok := has_card(data, "Shield")
	var low_hp := u.trion_hp <= data.base_trion_hp * 0.25

	# Panic defense: bunker down when nearly bailed out.
	if low_hp and shield_ok:
		plan.add(i, hold_action("Shield", TurnPlan.TURN_SECONDS))
		return

	var target := _pick(truth, u, seen, true)
	var goal := target if target != null else _pick(truth, u, seen, false)
	var goal_pos := Vector2.INF
	if goal != null:
		goal_pos = goal.pos if int(seen.get(goal, Visibility.State.HIDDEN)) == Visibility.State.SIGHT \
			else Visibility.radar_ping(truth, goal, goal.team, turn)
	var geo := truth.geometry()

	# Movement: close in (melee all the way, shooters to firing range).
	if goal_pos != Vector2.INF and u.level == 0:
		var want := TurnEngine.MELEE_RANGE * 0.7 if melee != null and (ranged == null or u.pos.distance_to(goal_pos) < 8.0) \
			else (ranged.attack_range * 0.7 if ranged != null else 2.0)
		if u.pos.distance_to(goal_pos) > want + 0.5:
			var path := geo.nav_path(u.pos, ground_near(geo, goal_pos))
			if path.size() >= 2:
				# Walk at most 3/4 of the turn, so the move always fits it.
				var dest := along(path, maxf(0.0, geo.path_length(path) - want),
					TurnPlan.speed(data) * TurnPlan.TURN_SECONDS * 0.75)
				if dest.distance_to(u.pos) > 0.5 and geo.ground_ok(dest):
					var mv := PlanAction.new(TriggerLibrary.get_move_card())
					mv.set_point(dest, 0)
					plan.add(i, mv)
		var look := PlanAction.new(TriggerLibrary.get_look_card())
		look.set_point(goal_pos, 0)
		plan.add(i, look)

	# Actions: attack what the team sees, as often as the turn allows.
	var weapon: TriggerCard = melee if melee != null and target != null and u.pos.distance_to(target.pos) < 4.0 else ranged
	if weapon == null:
		weapon = melee
	if target != null and weapon != null:
		var enemy_index: int = truth.teams[target.team].find(target)
		while plan.act_used(i) + weapon.action_time / data.tempo <= TurnPlan.TURN_SECONDS and plan.can_afford(u, i, weapon):
			var shot := PlanAction.new(weapon)
			shot.target_unit = enemy_index
			plan.add(i, shot)
	elif shield_ok:
		var left := TurnPlan.TURN_SECONDS - plan.act_used(i)
		if left >= TurnPlan.MIN_HOLD:
			plan.add(i, hold_action("Shield", snappedf(left - 0.01, 0.01)))


## The weakest enemy in sight (ties: nearest); with `sight_only` false, the
## nearest known contact (radar included).
static func _pick(truth: MatchState, u: UnitState, seen: Dictionary, sight_only: bool) -> UnitState:
	var best: UnitState = null
	var best_score := INF
	for p in truth.teams[1 - u.team]:
		var e: UnitState = p
		if e.is_bailed:
			continue
		var state := int(seen.get(e, Visibility.State.HIDDEN))
		if state == Visibility.State.HIDDEN or (sight_only and state != Visibility.State.SIGHT):
			continue
		var score := u.pos.distance_to(e.pos) + (e.trion_hp * 10.0 if sight_only else 0.0)
		if score < best_score:
			best_score = score
			best = e
	return best


## The point `dist` metres along `path`, but no further than `cap` metres.
static func along(path: PackedVector2Array, dist: float, cap: float) -> Vector2:
	var left := minf(dist, cap)
	for k in range(1, path.size()):
		var seg := path[k - 1].distance_to(path[k])
		if left <= seg:
			return path[k - 1].lerp(path[k], left / maxf(seg, 0.0001))
		left -= seg
	return path[path.size() - 1]


## An open street point near `p` (radar ghosts can sit inside walls).
static func ground_near(geo: CityGeometry, p: Vector2) -> Vector2:
	if geo.ground_ok(p):
		return p
	for r in [0.5, 1.0, 1.5, 2.5, 3.5]:
		for k in 12:
			var q: Vector2 = p + Vector2.from_angle(TAU * k / 12.0) * float(r)
			if geo.ground_ok(q):
				return q
	return p


static func best_card(data: UnitData, type: int) -> TriggerCard:
	var best: TriggerCard = null
	for slots in [data.main_trigger_slots, data.sub_trigger_slots]:
		for c in slots:
			var card: TriggerCard = c
			if card != null and card.card_type == type and card.power > 0 and (best == null or card.power > best.power):
				best = card
	return best


static func has_card(data: UnitData, card_name: String) -> bool:
	for slots in [data.main_trigger_slots, data.sub_trigger_slots]:
		for c in slots:
			if c != null and (c as TriggerCard).card_name == card_name:
				return true
	return false


static func hold_action(card_name: String, seconds: float) -> PlanAction:
	var a := PlanAction.new(TriggerLibrary.get_card(card_name))
	a.hold = seconds
	return a
