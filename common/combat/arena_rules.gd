class_name ArenaRules
extends RefCounted
## The card-hand side of an arena match: which cards a character holds, how a
## played card becomes a planned action, and why it can't. Used by the
## portrait arena (ArenaController) and the practice server
## (server/practice/), so both deal, cycle and refuse in the same way.
##
## Everything here works on one team's own view of the match (`ms`, its
## `enemies` fogged by Visibility.apply_view) and on its TurnPlan. No scene
## tree, no input, no drawing.
##
## A deck is {hand: [HAND_SIZE TriggerCard or null], queue: [TriggerCard]}.

const HAND_SIZE := 4
const MAX_TURNS := 10


# --- Hand ----------------------------------------------------------------------

## The cards a character cycles through: its triggers (once each) and Look.
static func new_deck(u: UnitData) -> Dictionary:
	var cards: Array[TriggerCard] = []
	var seen := {}
	for slots in [u.main_trigger_slots, u.sub_trigger_slots]:
		for c in slots:
			var card: TriggerCard = c
			if card != null and not seen.has(card.card_name):
				seen[card.card_name] = true
				cards.append(card)
	cards.append(TriggerLibrary.get_look_card())
	var hand: Array = []
	var queue: Array = []
	for k in cards.size():
		if k < HAND_SIZE:
			hand.append(cards[k])
		else:
			queue.append(cards[k])
	while hand.size() < HAND_SIZE:
		hand.append(null)
	return { "hand": hand, "queue": queue }


## The played card goes to the back of the queue; the next one takes its slot.
static func cycle(deck: Dictionary, slot: int) -> void:
	var hand: Array = deck["hand"]
	var queue: Array = deck["queue"]
	queue.append(hand[slot])
	hand[slot] = queue.pop_front()


## Whether any card in the hand still fits the time character `unit` has left
## and can be paid for (Shield and moves don't count).
static func anything_fits(plan: TurnPlan, us: UnitState, unit: int, hand: Array) -> bool:
	var left := TurnPlan.TURN_SECONDS - plan.act_used(unit)
	var data := plan.units[unit]
	for c in hand:
		var card: TriggerCard = c
		if card == null or TurnPlan.is_move_card(card) or card.card_type == TriggerCard.CardType.SHIELD:
			continue
		if card.action_time / data.tempo <= left + TurnPlan.TIME_EPSILON and plan.can_afford(us, unit, card):
			return true
	return false


static func role(u: UnitData) -> String:
	var melee := EnemyAI.best_card(u, TriggerCard.CardType.MELEE)
	var ranged := EnemyAI.best_card(u, TriggerCard.CardType.RANGED)
	if ranged != null and ranged.attack_range > 12.0:
		return "Sniper"
	if melee != null and (ranged == null or melee.power >= ranged.power):
		return "Attacker"
	return "Shooter"


# --- What the team knows of its rivals -------------------------------------------

## Where the team believes `e` is (its radar blip when out of sight), or
## Vector2.INF when it has no idea.
static func known_pos(e: UnitState, offboard: Vector2) -> Vector2:
	if e.fog == Visibility.State.SIGHT and e.pos != offboard:
		return e.pos
	if e.fog == Visibility.State.RADAR:
		return e.ping_pos
	return Vector2.INF


## The nearest rival the team knows of (one in sight beats any blip), or -1.
static func nearest_known(enemies: Array[UnitState], from: Vector2, offboard: Vector2) -> int:
	var best := -1
	var best_d := INF
	for i in enemies.size():
		var e := enemies[i]
		var at := known_pos(e, offboard)
		if e.is_bailed or at == Vector2.INF:
			continue
		var d := from.distance_to(at) + (0.0 if e.fog == Visibility.State.SIGHT else 50.0)
		if d < best_d:
			best_d = d
			best = i
	return best


# --- Playing a card ----------------------------------------------------------------

## Where a card was aimed. `aimed` false: just played (attacks take the
## nearest known rival). `point` is Vector2.INF when the aim met no ground.
class Aim extends RefCounted:
	var aimed := false
	var point := Vector2.INF
	var level := 0
	var target := -1


## Adds `card` to character `unit`'s plan, or says why it can't:
## {ok, title, sub, lane, start}. `ms` is the team's own view, `us` the
## character in it, `enemies` the rivals in it (parked at `offboard` while
## unseen). On a refusal the plan is unchanged.
static func play(plan: TurnPlan, ms: MatchState, us: UnitState, unit: int, card: TriggerCard,
		enemies: Array[UnitState], offboard: Vector2, aim: Aim) -> Dictionary:
	var data := plan.units[unit]
	var geo := ms.geometry()
	var a := PlanAction.new(card)
	var lane := TurnPlan.lane_for(card)
	var start := plan.act_used(unit)
	var left := TurnPlan.TURN_SECONDS - start
	# Where the character will be when this action starts (attacks aim from there).
	var where: Dictionary = TurnPlan.position_at(plan.move_schedule(ms, us, unit), us, start, data)
	if not plan.can_afford(us, unit, card):
		return _no("Not enough Trion", "%s needs Trion to spend; this plan leaves %d" % [card.card_name, us.trion_hp - plan.planned_spend(us, unit)])
	if card.once and plan.lane(unit, lane).any(func(b: PlanAction) -> bool: return b.card == card):
		return _no("%s is planned already" % card.card_name, "It works once a turn")
	if card.is_leap() or card.dash:
		# Grasshopper / Teleporter land on the spot aimed at (street or
		# roof); a Thruster dash runs along the street to it.
		if not aim.aimed:
			if card.dash:
				return _no("Drag %s onto the map" % PixelCard.label_of(card), "Drop it where to dash (street)")
			return _no("Drag %s onto the map" % PixelCard.label_of(card), "Drop it where to land (street or roof)")
		var level := 0 if card.dash else aim.level
		if aim.point == Vector2.INF or not geo.level_ok(aim.point, level):
			return _no("Can't dash there" if card.dash else "Can't land there")
		a.set_point(aim.point, level)
	elif a.is_attack():
		var target := aim.target if aim.aimed else -1
		if target == -1:
			target = nearest_known(enemies, where["pos"], offboard)
		if target == -1:
			return _no("No rival spotted", "Move up, or Look to find them")
		a.target_unit = target
	elif card.watch:
		var p := aim.point if aim.aimed else Vector2.INF
		if p == Vector2.INF:
			var e := nearest_known(enemies, where["pos"], offboard)
			p = known_pos(enemies[e], offboard) if e != -1 else (where["pos"] as Vector2) + us.forward() * 6.0
			p = p.clamp(ms.bounds().position, ms.bounds().end)   # facing the edge of the map
		a.set_point(p, 0)
	elif card.places != "":
		var p: Vector2 = aim.point if aim.aimed else where["pos"]
		if not geo.ground_ok(p):
			return _no("%s goes on the street" % card.card_name)
		a.set_point(p, 0)
	if lane == TurnPlan.ACT_LANE:
		if a.uses_hold():
			if left < TurnPlan.MIN_HOLD:
				return _no("No time left", "%.1f s" % left)
			a.hold = snappedf(minf(TurnPlan.DEFAULT_SHIELD_HOLD, left), 0.01)
		elif TurnPlan.action_time(data, a) > left + TurnPlan.TIME_EPSILON:
			return _no("Not enough time", "%s needs %.1f s, %.1f s left" % [card.card_name, TurnPlan.action_time(data, a), left])
	plan.add(unit, a, lane)
	if lane == TurnPlan.MOVE_LANE:
		var sched := plan.move_schedule(ms, us, unit)
		if not bool(sched.back()["ok"]) or float(sched.back()["end"]) > TurnPlan.TURN_SECONDS + TurnPlan.TIME_EPSILON:
			plan.remove(unit, lane, plan.lane(unit, lane).size() - 1)
			if card.teleport:
				return _no("Can't teleport there", "Teleporter reaches %.1f m" % CityGeometry.TELEPORT_RANGE)
			if card.dash:
				return _no("Can't dash there", "%s dashes up to %.0f m %s" % [card.card_name, card.dash_range(), "in a straight line" if card.cuts else "along the street"])
			return _no("Can't jump there", "Jumps reach %.1f m" % CityGeometry.JUMP_RANGE)
	return { "ok": true, "title": "", "sub": "", "lane": lane,
		"start": start if lane == TurnPlan.ACT_LANE else plan.move_used(ms, us, unit) }


static func _no(title: String, sub := "") -> Dictionary:
	return { "ok": false, "title": title, "sub": sub, "lane": -1, "start": 0.0 }


# --- Paths ---------------------------------------------------------------------------

enum Step { OK, BLOCKED, TOO_FAR }


## Takes the drawn path back (jumps stay planned).
static func clear_path(plan: TurnPlan, unit: int) -> void:
	var lane := plan.lane(unit, TurnPlan.MOVE_LANE)
	for k in range(lane.size() - 1, -1, -1):
		if lane[k].card.card_type == TriggerCard.CardType.MOVE:
			lane.remove_at(k)


## Adds one waypoint to the end of the path (before any planned jump, so the
## path is walked first), routed around buildings by the rules
## (TurnPlan.move_schedule). The plan is unchanged unless it returns Step.OK.
static func add_waypoint(plan: TurnPlan, ms: MatchState, us: UnitState, unit: int, p: Vector2) -> Step:
	var a := PlanAction.new(TriggerLibrary.get_move_card())
	a.set_point(p, 0)
	var lane := plan.lane(unit, TurnPlan.MOVE_LANE)
	var at := 0
	while at < lane.size() and lane[at].card.card_type == TriggerCard.CardType.MOVE:
		at += 1
	lane.insert(at, a)
	var sched := plan.move_schedule(ms, us, unit)
	for e in sched:
		if not bool(e["ok"]):
			lane.remove_at(at)
			return Step.BLOCKED
	if float(sched.back()["end"]) > TurnPlan.TURN_SECONDS + TurnPlan.TIME_EPSILON:
		lane.remove_at(at)
		return Step.TOO_FAR
	return Step.OK


## Takes a planned block back (the whole path for a Move). False when there
## is no such block.
static func remove_block(plan: TurnPlan, unit: int, lane_id: int, index: int) -> bool:
	var lane := plan.lane(unit, lane_id)
	if index < 0 or index >= lane.size():
		return false
	if lane_id == TurnPlan.MOVE_LANE and lane[index].card.card_type == TriggerCard.CardType.MOVE:
		clear_path(plan, unit)
	else:
		lane.remove_at(index)
	return true
