class_name EnemyAI
extends RefCounted
## The built-in opponent for local matches (MatchController and
## ArenaController): keeps one BotBrain per squad and match, and hands it the
## same fog-filtered view a player on that side would get. All planning is in
## BotBrain; this only sits between it and the local match.


## A full turn plan for `ai_team` on the real match `truth`. `level` is one of
## BotLevels; a match keeps the one it started with.
static func plan_for(truth: MatchState, ai_team: int, turn: int, level := BotLevels.HARD) -> TurnPlan:
	return brain(truth, ai_team, level).plan(Visibility.encode_view(truth, ai_team, view_salt(ai_team, turn), true), turn)


## Which radar ghosts the bot sees on `turn`.
static func view_salt(ai_team: int, turn: int) -> int:
	return hash(["bot view", ai_team, turn])


## The brain playing `ai_team` in this match. It lives as long as the match
## does (kept on `truth`), so what it remembers never carries over.
static func brain(truth: MatchState, ai_team: int, level := BotLevels.HARD) -> BotBrain:
	var key := "bot_brain_%d" % ai_team
	if not truth.has_meta(key):
		var squad: Array[UnitData] = []
		for u in truth.teams[ai_team]:
			squad.append((u as UnitState).unit_data)
		truth.set_meta(key, BotBrain.new(squad, ai_team, truth, hash([str(truth.section), ai_team]),
			BotLevels.traits(level)))
	return truth.get_meta(key)


## An open street point near `p` (radar ghosts can sit inside walls).
static func ground_near(geo: CityGeometry, p: Vector2) -> Vector2:
	return BotBrain.street_near(geo, p)


static func best_card(data: UnitData, type: int) -> TriggerCard:
	var best: TriggerCard = null
	for slots in [data.main_trigger_slots, data.sub_trigger_slots]:
		for c in slots:
			var card: TriggerCard = c
			if card != null and card.card_type == type and card.power > 0 and (best == null or card.power > best.power):
				best = card
	return best
