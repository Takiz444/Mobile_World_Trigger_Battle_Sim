extends Node
## Measures how the cards do in bot-vs-bot matches (not part of CI; card_test
## has the quick checks). Whole matches in the arena, planned by EnemyAI, both
## squads the same three characters but for the card under test, sides swapped
## on every map:
##
##   godot --headless --path . res://test/card_sim.tscn -- mode=weapons from=0 count=400
##
## mode=weapons  every weapon against every other: three characters with one
##               weapon and a Shield each. A fair weapon wins about half.
## mode=support  every other card: a squad that carries it against the same
##               squad without it. Above half: worth its slot.
## cards=A,B     only these (weapons: against the whole field)
## set=Card.property:value,...  try other numbers without editing the table
##
## Prints one ROW per card: {games, wins, draws, used: share of the turns its
## holders were in that they planned it, fired: times it went off per holder
## and match, damage, trion}, and one SUMMARY. The bot's habits are not a
## player's: read differences of less than ten points, or for a card it plays
## clumsily, as "no idea".

const HOME := Vector2(0.70710678, 0.70710678)

var _rows := {}
var _summary := { "matches": 0, "by_cap": 0, "turns": 0, "first_turn_bails": 0 }


func _ready() -> void:
	var opt := { "mode": "weapons", "from": "0", "count": "100", "cards": "", "set": "" }
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		if kv.size() == 2:
			opt[kv[0]] = kv[1]
	for s in str(opt["set"]).split(",", false):
		var card := TriggerLibrary.get_card(s.get_slice(".", 0))
		var key := s.get_slice(".", 1).get_slice(":", 0)
		var value: Variant = str_to_var(s.get_slice(":", 1))
		card.set(key, float(value) if card.get(key) is float else value)
	var only: PackedStringArray = str(opt["cards"]).split(",", false)
	var games := fixtures(opt["mode"], only)
	for g in range(int(opt["from"]), int(opt["from"]) + int(opt["count"])):
		var f: Array = games[(g / 2) % games.size()]
		play(f, g / 2, g % 2)
	for card_name in _rows:
		print("ROW %s %s" % [card_name, JSON.stringify(_rows[card_name])])
	print("SUMMARY %s" % JSON.stringify(_summary))
	get_tree().quit(0)


static func is_weapon(c: TriggerCard) -> bool:
	return c.power > 0 and not c.dash


## The pairings of a mode: [[card, rival card or ""], ...].
static func fixtures(mode: String, only: PackedStringArray) -> Array:
	var weapons: Array = []
	var support: Array = []
	for c in TriggerLibrary.all_cards():
		if is_weapon(c):
			weapons.append(c.card_name)
		elif not c.full_guard:
			support.append(c.card_name)
	var out: Array = []
	if mode == "support":
		for n in support:
			if only.is_empty() or n in only:
				out.append([n, ""])
		return out
	for i in weapons.size():
		for j in range(i + 1, weapons.size()):
			if only.is_empty() or weapons[i] in only or weapons[j] in only:
				out.append([weapons[i], weapons[j]])
	# So that a short run still sees every card about as often.
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	for i in range(out.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp: Array = out[i]
		out[i] = out[j]
		out[j] = tmp
	return out


## Three characters with one talent point in everything. Support cards come
## with a mixed set of weapons (the same for both sides).
static func squad(card_name: String, support: bool, round_index: int) -> Array[UnitData]:
	var arms := ["Kogetsu", "Asteroid", "Egret", "Scorpion", "Viper", "Hound", "Meteora", "Ibis"]
	var out: Array[UnitData] = []
	for i in 3:
		var u := UnitData.new()
		u.unit_name = "Unit %d" % (i + 1)
		u.talent_stamina = 1
		u.talent_hp = 1
		u.talent_atk = 1
		Talents.apply(u)
		u.ensure_slot_arrays()
		u.main_trigger_slots[0] = TriggerLibrary.get_card(arms[(round_index + i * 3) % arms.size()] if support else card_name)
		u.main_trigger_slots[1] = TriggerLibrary.get_card("Shield")
		if support and card_name != "":
			u.main_trigger_slots[2] = TriggerLibrary.get_card(card_name)
		out.append(u)
	return out


func play(f: Array, round_index: int, side: int) -> void:
	var support: bool = f[1] == ""
	var squads := [squad(f[0], support, round_index), squad(f[1], support, round_index)]
	var seed := 5000 + round_index
	var ms := MatchRunner.build_match(squads[side], squads[1 - side], seed, TokyoMap.arena_section(seed), HOME)
	var stats: Array = [_blank(), _blank()]
	var winner := -1
	for turn in range(1, ArenaRules.MAX_TURNS + 1):
		var plans: Array = [EnemyAI.plan_for(ms, 0, turn), EnemyAI.plan_for(ms, 1, turn)]
		for team in 2:
			var name: String = f[team if side == 0 else 1 - team]
			for i in 3:
				if (ms.teams[team][i] as UnitState).is_bailed:
					continue
				stats[team]["unit_turns"] += 1
				for lane in 2:
					if (plans[team] as TurnPlan).lane(i, lane).any(func(a: PlanAction) -> bool: return a.card.card_name == name):
						stats[team]["used"] += 1
						break
		for ev in MatchRunner.resolve_turn(ms, plans[0], plans[1]):
			if ev.card == null or ev.actor == null:
				continue
			var team := ev.actor.team
			if ev.card.card_name != f[team if side == 0 else 1 - team]:
				continue
			match ev.kind:
				CombatEvent.SPEND:
					stats[team]["trion"] += ev.damage
				CombatEvent.HIT, CombatEvent.SPLASH, CombatEvent.TRAP:
					stats[team]["damage"] += ev.damage
			if ev.kind in [CombatEvent.HIT, CombatEvent.TAG, CombatEvent.PLACE, CombatEvent.STEALTH, CombatEvent.CLOAK, CombatEvent.LEAP, CombatEvent.RADAR]:
				stats[team]["fired"] += 1
		_summary["turns"] += 1
		if turn == 1:
			_summary["first_turn_bails"] += ms.all_units().filter(func(u: UnitState) -> bool: return u.is_bailed).size()
		winner = MatchRunner.winner(ms)
		if winner != -1:
			break
	_summary["matches"] += 1
	if winner == -1:
		_summary["by_cap"] += 1
		winner = MatchRunner.tiebreak_winner(ms)
	for team in 2:
		var name: String = f[team if side == 0 else 1 - team]
		if name == "":
			continue
		if not _rows.has(name):
			_rows[name] = _blank()
		var row: Dictionary = _rows[name]
		for key in stats[team]:
			row[key] += stats[team][key]
		row["games"] += 1
		row["wins"] += 1 if winner == team else 0
		row["draws"] += 1 if winner == MatchRunner.DRAW else 0


static func _blank() -> Dictionary:
	return { "games": 0, "wins": 0, "draws": 0, "unit_turns": 0, "used": 0, "fired": 0, "damage": 0, "trion": 0 }
