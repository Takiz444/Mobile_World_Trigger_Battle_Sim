extends Node
## Plays headless bot-vs-bot matches and prints how they went (not part of
## CI; bot_test runs a small sample of the same matches):
##
##   godot --headless --path . res://test/bot_bench.tscn -- map=arena from=1 count=50
##
## map=arena  the portrait arena: 30 m square, squads on opposite ends, 10 turns
## map=zone   a whole battle zone, everyone at a random spot, up to 20 turns
## ai=PATH    plan with another script that has EnemyAI's plan_for (to
##            compare with an older version kept outside the project)
## ai=LEVEL   plan at a BotLevels level (easy, normal, hard), or as the
##            simple scripted player (naive), or with traits of its own:
##            ai='{"reaction":1.5,"shots":2}'
## vs=PATH    (or a level, or naive) the other side plans with that script instead: which side is
##            which changes with every seed, and wins are counted per script
## squads=...  starter (default: both sides), picked (both sides the same
##            BotSquads), rival (ai: starter, vs: BotSquads, as a new player
##            meets them)
## verbose=1  also prints every turn of a stalled match (2: of all)
##
## A match is "stalled" when STALL_TURNS turns in a row pass without damage
## from a hit (Trion spent on the bot's own triggers does not count).

const Naive := preload("res://test/naive_player.gd")
const STALL_TURNS := 3
const CAPS := { "arena": 10, "zone": 20 }
static var squads := "starter"
static var rival_level := ""
## Where the arena puts team 0 (ArenaController: toward the camera, yaw 45).
const HOME := Vector2(0.70710678, 0.70710678)


func _ready() -> void:
	var opt := { "map": "arena", "from": "1", "count": "50", "ai": "", "vs": "", "verbose": "0", "squads": "starter" }
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		if kv.size() == 2:
			opt[kv[0]] = kv[1]
	squads = opt["squads"]
	rival_level = opt["vs"] if squads == "rival" else ""
	var ai: Variant = side(opt["ai"])
	var vs: Variant = ai if opt["vs"] == "" else side(opt["vs"])
	if ai == null or vs == null:
		get_tree().quit(1)
		return
	var results: Array = []
	for seed in range(int(opt["from"]), int(opt["from"]) + int(opt["count"])):
		var r := play(opt["map"], seed, [ai, vs] if seed % 2 == 0 else [vs, ai])
		if ai != vs and int(r["winner"]) != MatchRunner.DRAW:
			r["winner"] = int(r["winner"]) if seed % 2 == 0 else 1 - int(r["winner"])   # 0 = ai, 1 = vs
		results.append(r)
		print("MATCH %s" % JSON.stringify(r.duplicate().merged({ "log": [] }, true)))
		if opt["verbose"] == "2" or (opt["verbose"] == "1" and int(r["longest_dry"]) >= STALL_TURNS):
			for line in r["log"]:
				print("    " + line)
	print("SUMMARY %s %s" % [opt["map"], JSON.stringify(summary(results))])
	get_tree().quit(0)


## What plays one side: something with plan_for (see `ai` above).
static func side(what: String) -> Variant:
	if what == "":
		return EnemyAI
	if what == "naive":
		return Naive
	if BotLevels.is_level(what):
		return TraitSide.new(BotLevels.traits(what))
	if what.begins_with("{"):
		return TraitSide.new(JSON.parse_string(what))
	return load(what)


class TraitSide extends RefCounted:
	var traits: Dictionary

	func _init(p_traits: Dictionary) -> void:
		traits = BotBrain.TRAITS.merged(p_traits, true)

	func plan_for(truth: MatchState, team: int, turn: int) -> TurnPlan:
		EnemyAI.brain(truth, team).traits = traits
		return EnemyAI.plan_for(truth, team, turn)


static func build(map: String, seed: int) -> MatchState:
	var sides: Array = []
	for team in 2:
		# (_ready puts `ai` on team 0 for even seeds.)
		var starter := squads == "starter" or (squads == "rival" and team == seed % 2)
		sides.append(TriggerLibrary.sample_units() if starter else BotSquads.pick(seed, rival_level))
	for squad in sides:
		for u in squad:
			(u as UnitData).ensure_slot_arrays()
	if map == "arena":
		return MatchRunner.build_match(sides[0], sides[1], seed, TokyoMap.arena_section(seed), HOME)
	return MatchRunner.build_match(sides[0], sides[1], seed, TokyoMap.random_section(seed))


## One whole match, team t planned by `ais[t]` (a script with plan_for). Every plan also goes through
## the server's check (PlanCodec.decode_plan_checked), and the decoded copy
## is what gets played, as in an online match.
static func play(map: String, seed: int, ais: Array) -> Dictionary:
	var ms := build(map, seed)
	var r := { "seed": seed, "winner": -1, "turns": 0, "longest_dry": 0, "dry_turns": 0, "first_hit": 0,
		"rejected": 0, "plans": 0, "plan_ms": 0.0, "plan_ms_max": 0.0, "hits": 0,
		"why": {}, "cards": {}, "log": [] }
	var dry := 0
	for turn in range(1, int(CAPS[map]) + 1):
		var plans: Array = []
		for team in 2:
			var t := Time.get_ticks_usec()
			var plan: TurnPlan = ais[team].plan_for(ms, team, turn)
			var took := (Time.get_ticks_usec() - t) / 1000.0
			r["plan_ms"] += took
			r["plan_ms_max"] = maxf(r["plan_ms_max"], took)
			r["plans"] += 1
			var wire: Variant = JSON.parse_string(JSON.stringify(PlanCodec.encode_plan(plan)))
			var checked := PlanCodec.decode_plan_checked(wire, plan.units, ms, ms.teams[team])
			if checked["error"] != "":
				r["rejected"] += 1
				r["log"].append("turn %d team %d REJECTED: %s" % [turn, team, checked["error"]])
				plans.append(plan)
			else:
				plans.append(checked["plan"])
			_count_cards(plan, ms.teams[team], r["cards"])
		r["log"].append("turn %d" % turn)
		for team in 2:
			r["log"].append_array(_describe(ms, team, plans[team]))
		var damage := _resolve(ms, plans[0], plans[1], r)
		r["turns"] = turn
		r["log"].append("  damage %d" % damage)
		if damage > 0:
			dry = 0
			if r["first_hit"] == 0:
				r["first_hit"] = turn
		else:
			dry += 1
			r["dry_turns"] += 1
			r["longest_dry"] = maxi(r["longest_dry"], dry)
		r["winner"] = MatchRunner.winner(ms)
		if r["winner"] != -1:
			break
	r["by_cap"] = r["winner"] == -1
	if r["by_cap"]:
		r["winner"] = MatchRunner.tiebreak_winner(ms)
	return r


## Plays the turn out; returns the damage hits did, and counts why planned
## attacks did not go off.
static func _resolve(ms: MatchState, plan0: TurnPlan, plan1: TurnPlan, r: Dictionary) -> int:
	var engine := TurnEngine.new()
	engine.begin(ms, plan0, plan1)
	var damage := 0
	while not engine.done():
		for ev in engine.step():
			if ev.phase == CombatEvent.Phase.RESOLUTION:
				damage += ev.damage
			elif ev.phase == CombatEvent.Phase.ATTACK:
				if ev.damage > 0:
					r["hits"] += 1
				elif ev.message.contains("has no shot at"):
					var why := _why_no_shot(ms, ev)
					r["why"][why] = int(r["why"].get(why, 0)) + 1
				elif ev.kind == CombatEvent.MISS:
					r["why"]["no target"] = int(r["why"].get("no target", 0)) + 1
	return damage


static func _why_no_shot(ms: MatchState, ev: CombatEvent) -> String:
	var u: UnitState = ev.actor
	for e in ms.teams[1 - u.team]:
		var foe: UnitState = e
		if ev.message.contains("no shot at %s with" % foe.display_name()):
			var card := ev.card
			var d := u.pos.distance_to(foe.pos)
			if card.card_type == TriggerCard.CardType.MELEE:
				return "blade: out of reach" if d > card.melee_reach() else "blade: other level"
			if d > card.attack_range:
				return "gun: out of range"
			if not Visibility.has_los(ms, u.pos, u.level, foe.pos, foe.level):
				return "gun: building in the way"
			return "gun: target not seen"
	return "?"


static func _count_cards(plan: TurnPlan, states: Array, cards: Dictionary) -> void:
	for i in plan.units.size():
		if (states[i] as UnitState).is_bailed:
			continue
		var used := {}
		for lane_id in 2:
			for a in plan.lane(i, lane_id):
				used[a.card.card_name] = true
		for name in used:
			cards[name] = int(cards.get(name, 0)) + 1


static func _describe(ms: MatchState, team: int, plan: TurnPlan) -> Array:
	var seen := Visibility.enemy_states(ms, team)
	var eyes: Array = []
	for e in ms.teams[1 - team]:
		eyes.append(["SEE", "radar", "-"][int(seen[e])] if not (e as UnitState).is_bailed else "out")
	var out: Array = ["  team %d sees %s" % [team, str(eyes)]]
	for i in ms.teams[team].size():
		var u: UnitState = ms.teams[team][i]
		if u.is_bailed:
			continue
		var text: Array = []
		for lane_id in 2:
			for a in plan.lane(i, lane_id):
				var s := a.card.card_name
				if a.has_point:
					s += "(%.0f,%.0f,%d)" % [a.point.x, a.point.y, a.level]
				if a.target_unit >= 0:
					s += ">%d" % a.target_unit
				if a.uses_hold():
					s += "[%.1f]" % a.hold
				text.append(s)
		out.append("    %d at (%.1f,%.1f) L%d hp %d: %s" % [i, u.pos.x, u.pos.y, u.level, u.trion_hp, " ".join(text)])
	return out


static func summary(results: Array) -> Dictionary:
	var n := maxi(1, results.size())
	var s := { "matches": results.size(), "stalled": 0, "wins": [0, 0, 0], "by_cap": 0, "rejected": 0, "plans": 0,
		"plan_ms_avg": 0.0, "plan_ms_max": 0.0, "turns_avg": 0.0, "dry_turns_avg": 0.0, "first_hit_avg": 0.0,
		"hits_avg": 0.0, "why": {}, "cards": {} }
	for r in results:
		s["stalled"] += 1 if int(r["longest_dry"]) >= STALL_TURNS else 0
		s["wins"][int(r["winner"])] += 1
		s["by_cap"] += 1 if r["by_cap"] else 0
		s["rejected"] += r["rejected"]
		s["plans"] += r["plans"]
		s["plan_ms_avg"] += r["plan_ms"]
		s["plan_ms_max"] = maxf(s["plan_ms_max"], r["plan_ms_max"])
		s["turns_avg"] += float(r["turns"]) / n
		s["dry_turns_avg"] += float(r["dry_turns"]) / n
		s["first_hit_avg"] += float(r["first_hit"]) / n
		s["hits_avg"] += float(r["hits"]) / n
		for key in ["why", "cards"]:
			for k in r[key]:
				s[key][k] = int(s[key].get(k, 0)) + int(r[key][k])
	s["plan_ms_avg"] /= maxf(1.0, s["plans"])
	return s
