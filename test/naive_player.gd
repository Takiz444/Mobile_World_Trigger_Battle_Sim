extends RefCounted
## A simple scripted player for the bench and the tests: every character
## walks at the nearest rival it knows of (and stays put when it knows of
## none), then plays its hand from left to right as long as a card fits. It
## plays with the arena's cards (ArenaRules) from its own fogged view, so it
## knows what a player would. Same plan_for as EnemyAI.

const OFFBOARD := Vector2(100000, 100000)


static func plan_for(truth: MatchState, team: int, turn: int) -> TurnPlan:
	var key := "naive_%d" % team
	if not truth.has_meta(key):
		truth.set_meta(key, _new_game(truth, team))
	var game: Dictionary = truth.get_meta(key)
	var ms: MatchState = game["ms"]
	Visibility.apply_view(ms, Visibility.encode_view(truth, team, hash(["naive view", team, turn]), true), OFFBOARD)
	var squad: Array[UnitData] = game["squad"]
	var plan := TurnPlan.new(squad)
	var rivals: Array[UnitState] = []
	rivals.assign(ms.teams[1 - team])
	for i in squad.size():
		var us: UnitState = ms.teams[team][i]
		if us.is_bailed:
			continue
		var near := ArenaRules.nearest_known(rivals, us.pos, OFFBOARD)
		if near != -1 and us.level == 0:
			_walk(plan, ms, us, i, ArenaRules.known_pos(rivals[near], OFFBOARD))
		for slot in ArenaRules.HAND_SIZE:
			var card: TriggerCard = game["decks"][i]["hand"][slot]
			if card != null and bool(ArenaRules.play(plan, ms, us, i, card, rivals, OFFBOARD, ArenaRules.Aim.new())["ok"]):
				ArenaRules.cycle(game["decks"][i], slot)
	var own: Array[UnitState] = []
	own.assign(ms.teams[team])
	plan.sanitize(ms, own)
	return plan


static func _new_game(truth: MatchState, team: int) -> Dictionary:
	var squad: Array[UnitData] = []
	var decks: Array = []
	for u in truth.teams[team]:
		squad.append((u as UnitState).unit_data)
		decks.append(ArenaRules.new_deck((u as UnitState).unit_data))
	var ms := MatchState.new(0)
	ms.layout = truth.layout
	ms.tiles = truth.tiles
	ms.buildings = truth.buildings
	for t in 2:
		var states: Array[UnitState] = []
		for u in truth.teams[t]:
			var data := (u as UnitState).unit_data
			if t != team:
				data = UnitData.new()
				Talents.apply(data)
			states.append(UnitState.new(data, t, OFFBOARD))
		ms.setup_team(t, states)
	return { "ms": ms, "squad": squad, "decks": decks }


## As far toward `goal` as the turn allows.
static func _walk(plan: TurnPlan, ms: MatchState, us: UnitState, unit: int, goal: Vector2) -> void:
	var p := BotBrain.street_near(ms.geometry(), goal)
	if ArenaRules.add_waypoint(plan, ms, us, unit, p) != ArenaRules.Step.TOO_FAR:
		return
	var whole := TurnPlan.new(plan.units)
	var move := PlanAction.new(TriggerLibrary.get_move_card())
	move.set_point(p, 0)
	whole.add(unit, move)
	var sched := whole.move_schedule(ms, us, unit)
	var t := TurnPlan.TURN_SECONDS
	while t > 0.3:
		var at: Vector2 = TurnPlan.position_at(sched, us, t, plan.units[unit])["pos"]
		if ms.geometry().ground_ok(at) and ArenaRules.add_waypoint(plan, ms, us, unit, at) == ArenaRules.Step.OK:
			return
		t -= 0.1
