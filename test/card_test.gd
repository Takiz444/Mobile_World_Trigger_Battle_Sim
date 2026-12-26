extends Node
## Headless checks for the triggers as a set:
##   - every one is complete: stable id, rules text, picture, effect, a price
##     or a place among the starters, and slots it fits into,
##   - what each newer one does, and what beats it,
##   - what a rival may and may not learn about beacons and traps,
##   - bots field them, and use every one of them,
##   - the numbers of the rules match NetProtocol.RULES (see _rules_version).
##
##   godot --headless --path . res://test/card_test.tscn

const Sim := preload("res://test/card_sim.gd")
const FULL := TriggerLibrary.STANDARD_TRION_HP
## Every combat recipe CombatPresenter knows.
const FX := ["blade_heavy", "blade_quick", "blade_guard", "blade_long", "blade_whip", "blade_thrust", "blade_throw",
	"blade_mole", "blade_trap", "dash_cut", "cubes", "cubes_curve", "cubes_homing", "cubes_blast", "cubes_curve_blast",
	"cubes_homing_blast", "cube_heavy", "drill", "tracer", "beam", "beam_heavy", "beam_quick", "shield", "cloak", "jump",
	"wire", "beacon", "radar", "dash", "blink"]
## Matches the bots play to show that they use everything.
const BOT_MATCHES := 30

var _failed := false


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_complete()
	_rules_version()
	_events_name_their_card()
	_reworked()
	_ibis_pays_for_buildings()
	_gimlet()
	_salamander()
	_mantis()
	_spear()
	_throw()
	_mole()
	_guard()
	_radar_and_beacon()
	_switchbox()
	_idaten()
	_bot_squads()
	_bots_use_them()
	print("CARD TEST %s" % ("FAIL" if _failed else "PASS"))
	get_tree().quit(1 if _failed else 0)


# --- The table -------------------------------------------------------------------

func _complete() -> void:
	var ids := {}
	for card in TriggerLibrary.all_cards():
		var n := card.card_name
		var bad: Array[String] = []
		if card.id == "" or ids.has(card.id):
			bad.append("id")
		ids[card.id] = true
		if card.role == "" or card.describe().split("\n").size() < 2 and card.power <= 0:
			bad.append("role or rules text")
		if not DosStyle.ART.has(n):
			bad.append("picture")
		else:
			var art: Dictionary = DosStyle.ART[n]
			if (art["sprite"] as Array).size() != 16 or (art["sprite"] as Array).any(func(r: String) -> bool: return r.length() != 16):
				bad.append("picture size")
			if not str(art["fx"]) in FX:
				bad.append("effect '%s'" % art["fx"])
		if card.action_time < 0.0 or card.action_time > 3.0 or card.trion_equip_cost < 5 or card.trion_equip_cost > 30:
			bad.append("time or equip cost")
		if card.power > 0 and card.trion_use_cost <= 0:
			bad.append("free damage")
		var label := (card.short_name if card.short_name != "" else PixelCard.label_of(card).get_slice(" ", 0)).to_upper()
		if DosStyle.text_width(label) > 60:
			bad.append("label too long")
		_check(bad.is_empty(), "%s is complete%s" % [n, "" if bad.is_empty() else ": " + ", ".join(bad)])
	var shown := {}
	for card in TriggerLibrary.all_cards():
		var label := card.short_name if card.short_name != "" else PixelCard.label_of(card)
		_check(not shown.has(label), "'%s' stands for one card only" % label)
		shown[label] = true


## Client and server must play by the same numbers. Whoever changes a card or
## a rule gets a new fingerprint here: raise NetProtocol.VERSION (and
## MIN_SUPPORTED) together with NetProtocol.RULES.
func _rules_version() -> void:
	var now := rules_fingerprint()
	_check(now == NetProtocol.RULES, "the rules are those of protocol %d (fingerprint %s, NetProtocol.RULES %s)" % [NetProtocol.VERSION, now, NetProtocol.RULES])
	_check(NetProtocol.MIN_SUPPORTED <= NetProtocol.VERSION, "this build supports itself")


static func rules_fingerprint() -> String:
	var parts: Array = []
	var skip := ["price", "rarity", "pitch", "note", "short", "role"]   # nothing the resolution reads
	for n in TriggerLibrary.TABLE:
		var row: Dictionary = (TriggerLibrary.TABLE[n] as Dictionary).duplicate()
		for key in skip:
			row.erase(key)
		parts.append([n, row])
	for script in [TurnEngine, TurnPlan, CityGeometry, Visibility, MatchState, Talents, ArenaRules]:
		var consts: Dictionary = (script as Script).get_script_constant_map()
		# As Strings: StringNames sort by where they are in memory, not by letter.
		var keys: Array = consts.keys().map(func(k: StringName) -> String: return String(k))
		keys.sort()
		for k in keys:
			if typeof(consts[k]) in [TYPE_INT, TYPE_FLOAT, TYPE_BOOL]:
				parts.append([k, consts[k]])
	return JSON.stringify(parts, "", true, true).md5_text().left(12)


## Clients show events by their card; the text must say the same one.
func _events_name_their_card() -> void:
	var wrong := 0
	var seen := 0
	for seed in 4:
		var ms := MatchRunner.build_match(BotSquads.pick(seed), BotSquads.pick(seed + 50), seed, TokyoMap.arena_section(seed), Sim.HOME)
		for turn in range(1, 5):
			for ev in MatchRunner.resolve_turn(ms, EnemyAI.plan_for(ms, 0, turn), EnemyAI.plan_for(ms, 1, turn)):
				seen += 1
				if ev.kind == "" or (ev.card != null and not ev.message.contains(ev.card.card_name)):
					wrong += 1
	_check(wrong == 0 and seen > 100, "every battle event says what it is and names its card (%d events)" % seen)


# --- Changed rules of the older cards ----------------------------------------------

func _reworked() -> void:
	# Hound: the target breaks the line in the last second; Asteroid loses it.
	for card_name in ["Hound", "Asteroid"]:
		var ms := _arena(_block(6, 7, 7, 9, 3))
		var box := _box(ms)
		# Shooter south of the building, target slips behind its north side.
		_duel(ms, Vector2(box.position.x - 1.5, box.end.y + 3.0), Vector2(box.position.x - 0.6, box.position.y - 0.4))
		var p1 := _plan(ms, 1)
		p1.add(0, _hold("Wait", 2.6), TurnPlan.MOVE_LANE)
		p1.add(0, _point("Move", Vector2(box.get_center().x + 1.0, box.position.y - 1.0)))
		var p0 := _plan(ms, 0)
		var wait := _attack(card_name)
		wait.delay = 1.6
		p0.add(0, wait)
		_resolve(ms, p0, p1)
		if card_name == "Hound":
			_check(_hp(ms, 1) < FULL, "Hound still finds a target that got behind a wall in the last second")
		else:
			_check(_hp(ms, 1) == FULL, "... where Asteroid finds nobody")

	# Lead Bullet can't be chained.
	var ms := _arena()
	_duel(ms, Vector2(5, 10), Vector2(10, 10))
	var p0 := _plan(ms, 0)
	for k in 3:
		p0.add(0, _attack("Lead Bullet"))
	var evs := _resolve(ms, p0, _plan(ms, 1))
	_check(_count(evs, CombatEvent.WEIGHT) == 1 and _count(evs, CombatEvent.STEADY) == 2, "a second Lead Bullet right away does nothing")

	var plain := _hit("Asteroid", 5.0, "full")
	ms = _arena()
	_duel(ms, Vector2(5, 10), Vector2(10, 10))
	p0 = _attack_plan(ms, "Lead Bullet", 0)
	p0.add(0, _attack("Asteroid"))
	var guard := _plan(ms, 1)
	guard.add(0, _hold("Shield", 5.0))
	_resolve(ms, p0, guard)
	_check(FULL - _hp(ms, 1) > plain, "... and a shield held under its weight stops less (%d, else %d)" % [FULL - _hp(ms, 1), plain])
	ms = _arena()
	_duel(ms, Vector2(5, 10), Vector2(10, 10))
	p0 = _attack_plan(ms, "Starmaker", 0)
	p0.add(0, _attack("Asteroid"))
	_resolve(ms, p0, _plan(ms, 1))
	_check(FULL - _hp(ms, 1) == _hit("Asteroid", 5.0) + roundi(TurnEngine.MARK_POWER * TurnEngine.DAMAGE_SCALE), "a target marked by Starmaker takes more from every hit")

	# Spider: runs into it and stops; the owner's side doesn't.
	var far: Array[float] = []
	for owner in [0, 1]:
		ms = _arena()
		_duel(ms, Vector2(3, 20), Vector2(16, 10))
		ms.wires.append({ "pos": Vector2(12, 10), "team": owner })
		var p1 := _plan(ms, 1)
		p1.add(0, _point("Move", Vector2(2, 10)))
		evs = _resolve(ms, _plan(ms, 0), p1)
		_check(_count(evs, CombatEvent.TRIP) == (1 if owner == 0 else 0) and ms.wires.size() == owner, "a Spider wire of team %d %s" % [owner, "trips an enemy, once" if owner == 0 else "lets its own side pass"])
		far.append((ms.teams[1][0] as UnitState).pos.x)
	_check(far[0] > far[1] + 1.0, "tripping costs %.1f m of way" % (far[0] - far[1]))

	# Chameleon and a shield, or Bagworm, don't run together.
	ms = _arena()
	_duel(ms, Vector2(4, 10), Vector2(11, 10))
	var p := _plan(ms, 1)
	p.add(0, PlanAction.new(_card("Chameleon")))
	p.add(0, _hold("Shield", 1.0))
	_resolve(ms, _plan(ms, 0), p)
	_check(not ms.teams[1][0].cloaked, "raising a shield gives Chameleon away")
	ms = _arena()
	_duel(ms, Vector2(4, 10), Vector2(11, 10))
	p = _plan(ms, 1)
	p.add(0, PlanAction.new(_card("Bagworm")))
	p.add(0, PlanAction.new(_card("Chameleon")))
	_resolve(ms, _plan(ms, 0), p)
	_check(ms.teams[1][0].cloaked and not ms.teams[1][0].stealth_active, "Chameleon replaces Bagworm")


func _ibis_pays_for_buildings() -> void:
	var cost := _card("Ibis").trion_use_cost
	var ms := _arena(_block(6, 7, 6, 9, 2))
	var box := _box(ms)
	_duel(ms, Vector2(box.position.x - 3.0, box.get_center().y), Vector2(3, 25))
	var p0 := _plan(ms, 0)
	p0.add(0, _point("Ibis", box.get_center()))
	_resolve(ms, p0, _plan(ms, 1))
	_check(not ms.destroyed.is_empty() and _hp(ms, 0) == FULL - cost, "bringing a building down with Ibis costs %d Trion" % cost)
	ms = _arena(_block(6, 7, 6, 9, 2))
	_duel(ms, Vector2(box.position.x - 3.0, box.get_center().y), Vector2(3, 25))
	ms.teams[0][0].trion_hp = 1
	p0 = _plan(ms, 0)
	p0.add(0, _point("Ibis", box.get_center()))
	_resolve(ms, p0, _plan(ms, 1))
	_check(ms.destroyed.is_empty() and _hp(ms, 0) == 1, "... and with nothing left to spend it stays up")


# --- The newer cards, and what beats them ------------------------------------------

func _gimlet() -> void:
	var shielded := _hit("Gimlet", 5.0, "front")
	_check(shielded == _hit("Gimlet", 5.0) and _hit("Asteroid", 5.0, "front") < _hit("Asteroid", 5.0), "Gimlet goes through a front shield (%d)" % shielded)
	_check(_hit("Gimlet", 5.0, "full") < shielded, "beaten by: standing still in a Full Guard (%d)" % _hit("Gimlet", 5.0, "full"))


func _salamander() -> void:
	var ms := _arena()
	_duel(ms, Vector2(5, 10), Vector2(10, 10), Vector2(11.4, 10))
	_resolve(ms, _attack_plan(ms, "Salamander", 0), _plan(ms, 1))
	_check(_hp(ms, 1) < FULL and _hp(ms, 1, 1) < FULL and _hp(ms, 1) < _hp(ms, 1, 1), "Salamander's blast reaches a second enemy")
	ms = _arena()
	_duel(ms, Vector2(5, 10), Vector2(10, 10), Vector2(10, 13))
	_resolve(ms, _attack_plan(ms, "Salamander", 0), _plan(ms, 1))
	_check(_hp(ms, 1, 1) == FULL, "beaten by: keeping apart")


func _mantis() -> void:
	_check(_hit("Mantis", 3.3) > 0 and _hit("Mantis", 3.3, "front") == _hit("Mantis", 3.3) and _hit("Scorpion", 3.3) == 0,
		"Mantis bends around a front shield from 3.3 m, out of Scorpion's reach")
	_check(_hit("Mantis", 3.3, "full") < _hit("Mantis", 3.3), "beaten by: a Full Guard")


func _spear() -> void:
	var still := _hit("Kogetsu Spear", 2.4)
	var ms := _arena()
	_duel(ms, Vector2(4, 10), Vector2(10, 10))
	var p0 := _attack_plan(ms, "Kogetsu Spear", 0)
	p0.add(0, _point("Move", Vector2(9, 10)))
	p0.lane(0, TurnPlan.ACT_LANE)[0].delay = 0.3
	_resolve(ms, p0, _plan(ms, 1))
	var charging := FULL - _hp(ms, 1)
	_check(still > 0 and charging == still + roundi(_card("Kogetsu Spear").charge * TurnEngine.DAMAGE_SCALE), "Kogetsu Spear hits harder on the run (%d, standing %d)" % [charging, still])
	ms = _arena()
	_duel(ms, Vector2(4, 10), Vector2(10, 10))
	ms.wires.append({ "pos": Vector2(7, 10), "team": 1 })
	p0 = _attack_plan(ms, "Kogetsu Spear", 0)
	p0.add(0, _point("Move", Vector2(9, 10)))
	p0.lane(0, TurnPlan.ACT_LANE)[0].delay = 0.3
	_resolve(ms, p0, _plan(ms, 1))
	_check(_hp(ms, 1) == FULL, "beaten by: anything that stops the run (a Spider wire)")


func _throw() -> void:
	var out: Array[int] = []
	for shield in [false, true]:
		var ms := _arena()
		_duel(ms, Vector2(5, 10), Vector2(9.5, 10))
		var p1 := _plan(ms, 1)
		if shield:
			p1.add(0, _hold("Shield", 2.0))
		var slow := _attack("Ibis")
		slow.delay = 0.0 if shield else 0.3
		p1.add(0, slow)
		var evs := _resolve(ms, _attack_plan(ms, "Raygust Throw", 0), p1)
		out.append(FULL - _hp(ms, 0) - _card("Raygust Throw").trion_use_cost)
		_check(_count(evs, CombatEvent.STAGGER) == (0 if shield else 1), "Raygust Throw %s" % ("doesn't reach through a shield" if shield else "knocks its target out of an attack"))
	_check(out[0] == 0 and out[1] > 0, "... so the attack never comes (beaten by: shielding first, %d damage back)" % out[1])


func _mole() -> void:
	_check(_hit("Mole Claw", 2.8) > 0 and _hit("Mole Claw", 2.8, "full") == _hit("Mole Claw", 2.8), "Mole Claw ignores a Full Guard")
	var ms := _arena()
	_duel(ms, Vector2(5, 10), Vector2(7.0, 8.0))
	var p1 := _plan(ms, 1)
	p1.add(0, _point("Move", Vector2(7.0, 16.0)))
	_resolve(ms, _attack_plan(ms, "Mole Claw", 0), p1)
	_check(_hp(ms, 1) == FULL, "beaten by: not standing still")


func _guard() -> void:
	_check(_hit("Asteroid", 5.0, "wall") < _hit("Asteroid", 5.0, "front"), "Raygust Guard stops more than a Shield in front (%d / %d)" % [_hit("Asteroid", 5.0, "wall"), _hit("Asteroid", 5.0, "front")])
	_check(_hit("Asteroid", 5.0, "wall_back") == _hit("Asteroid", 5.0), "beaten by: getting behind it")
	_check(_hit("Scorpion", 1.5, "wall") == _hit("Scorpion", 1.5) and _hit("Gimlet", 5.0, "wall") == _hit("Gimlet", 5.0), "... and by blades that bend and shots that pierce")


func _radar_and_beacon() -> void:
	var ms := _arena(_block(6, 7, 0, 14, 4))
	_duel(ms, Vector2(3, 10), Vector2(20, 10))
	var foe: UnitState = ms.teams[1][0]
	var at := func() -> Vector2:
		var row: Dictionary = Visibility.encode_view(ms, 0, 7, true)["units"][1]
		return Vector2(row["ping"][0], row["ping"][1]) if int(row["vis"]) == Visibility.State.RADAR else Vector2.INF
	_check((at.call() as Vector2).distance_to(foe.pos) >= Visibility.PING_MIN - 0.02, "a plain blip is off by at least %.1f m" % Visibility.PING_MIN)
	# Dummy Beacon.
	var p1 := _plan(ms, 1)
	p1.add(0, _point("Dummy Beacon", foe.pos + Vector2(0, 5)))
	p1.add(0, _hold("Wait", 1.0), TurnPlan.MOVE_LANE)
	p1.add(0, _point("Move", foe.pos + Vector2(0, -7)))
	_resolve(ms, _plan(ms, 0), p1)
	_check(ms.beacons.size() == 1 and (at.call() as Vector2).distance_to(Vector2(20, 15)) <= Visibility.PING_MAX + 0.02 and foe.pos.distance_to(Vector2(20, 15)) > 10.0, "a Dummy Beacon takes the blip")
	foe.stealth_active = true
	_check((at.call() as Vector2).distance_to(Vector2(20, 15)) <= Visibility.PING_MAX + 0.02, "... also while its owner hides with Bagworm")
	foe.stealth_active = false
	var view := Visibility.encode_view(ms, 0, 7, true)
	_check((view["beacons"] as Array).is_empty() and (Visibility.encode_view(ms, 1, 7, true)["beacons"] as Array).size() == 1, "only its own side is told that it is a beacon")
	# Radar Boost beats it.
	var p0 := _plan(ms, 0)
	var boost := PlanAction.new(_card("Radar Boost"))
	boost.delay = 3.0
	p0.add(0, boost)
	_resolve(ms, p0, _plan(ms, 1))
	_check((at.call() as Vector2).distance_to(foe.pos) <= Visibility.PING_SHARP + 0.02 and float(ms.radar_boost[0]) > 2.0, "Radar Boost shows the true spot into the next turn (beats a beacon)")
	foe.stealth_active = true
	ms.beacons.clear()
	_check(at.call() == Vector2.INF, "beaten by: Bagworm")
	foe.stealth_active = false
	_resolve(ms, _plan(ms, 0), _plan(ms, 1))
	_check(float(ms.radar_boost[0]) == 0.0, "... and it runs out")
	# A beacon somebody looks at is gone.
	ms = _arena()
	_duel(ms, Vector2(5, 10), Vector2(20, 20))
	ms.beacons.append({ "pos": Vector2(9, 10), "team": 1, "unit": 0 })
	var evs := _resolve(ms, _plan(ms, 0), _plan(ms, 1))
	_check(ms.beacons.is_empty() and _count(evs, CombatEvent.FOUND) == 1, "a beacon breaks when an enemy sees it")


func _switchbox() -> void:
	var ms := _arena()
	_duel(ms, Vector2(4, 10), Vector2(14, 10))
	var p0 := _plan(ms, 0)
	for x in [8.0, 8.5, 9.0]:
		p0.add(0, _point("Switchbox: Blade", Vector2(x, 10)))
	_resolve(ms, p0, _plan(ms, 1))
	_check(ms.traps.size() == TurnEngine.MAX_TRAPS and is_equal_approx((ms.traps[0]["pos"] as Vector2).x, 8.5), "a third blade trap replaces the oldest")
	_check((Visibility.encode_view(ms, 1, 1, true)["traps"] as Array).is_empty() and (Visibility.encode_view(ms, 0, 1, true)["traps"] as Array).size() == 2,
		"rivals aren't told about a trap")
	var copy := _arena()
	_duel(copy, Vector2(4, 10), Vector2(14, 10))
	ms.beacons.append({ "pos": Vector2(3, 3), "team": 0, "unit": 0 })
	ms.radar_boost[1] = 1.5
	var snap: Dictionary = JSON.parse_string(JSON.stringify(PlanCodec.encode_state(ms)))
	PlanCodec.apply_state(copy, snap)
	_check(copy.traps.size() == 2 and copy.beacons.size() == 1 and PlanCodec.state_matches(copy, snap), "snapshots carry traps, beacons and the radar")
	# Standing on one is safe; walking past is not, shield or no shield.
	var hp := _hp(ms, 1)
	var p1 := _plan(ms, 1)
	p1.add(0, _hold("Shield", 4.0))
	p1.add(0, _point("Move", Vector2(6.0, 10)))
	var evs := _resolve(ms, _plan(ms, 0), p1)
	_check(_count(evs, CombatEvent.TRAP) == 2 and _hp(ms, 1) == hp - 2 * TurnEngine.TRAP_DAMAGE and ms.traps.is_empty(), "walking past costs %d each, once" % TurnEngine.TRAP_DAMAGE)
	# Look finds it.
	ms = _arena()
	_duel(ms, Vector2(4, 10), Vector2(14, 10))
	ms.traps.append({ "pos": Vector2(9, 10), "team": 0, "unit": 0, "seen": false })
	_resolve(ms, _plan(ms, 0), _plan(ms, 1))
	_check(not bool(ms.traps[0]["seen"]), "just facing a trap doesn't give it away")
	p1 = _plan(ms, 1)
	p1.add(0, _point("Look", Vector2(5, 10)))
	_resolve(ms, _plan(ms, 0), p1)
	_check(bool(ms.traps[0]["seen"]) and (Visibility.encode_view(ms, 1, 1, true)["traps"] as Array).size() == 1, "beaten by: Look, which shows it to that squad")


func _idaten() -> void:
	var card := _card("Idaten")
	var ms := _arena()
	_duel(ms, Vector2(5, 10), Vector2(8, 10), Vector2(8.5, 14))
	var p0 := _plan(ms, 0)
	p0.add(0, _point("Idaten", Vector2(10.5, 10)))
	_check(p0.unit_error(ms, ms.teams[0][0], 0) == "" and p0.planned_spend(ms.teams[0][0], 0) == card.trion_use_cost, "Idaten goes in the Movement lane and costs Trion")
	_resolve(ms, p0, _plan(ms, 1))
	var u: UnitState = ms.teams[0][0]
	_check(u.pos.distance_to(Vector2(10.5, 10)) < 0.05 and _hp(ms, 1) == FULL - TurnEngine.hit_damage(5 + card.power, 0.0) and _hp(ms, 1, 1) == FULL,
		"it dashes through an enemy, cuts it once (%d), and nobody further off" % (FULL - _hp(ms, 1)))
	_check(_hp(ms, 0) == FULL - card.trion_use_cost, "... for %d Trion" % card.trion_use_cost)
	p0 = _plan(ms, 0)
	p0.add(0, _point("Idaten", Vector2(6, 10)))
	p0.add(0, _point("Idaten", Vector2(10, 10)))
	_check(p0.unit_error(ms, u, 0) != "" and p0.sanitize(ms, ms.teams[0]) == 1 and p0.unit_error(ms, u, 0) == "", "only once a turn")
	var bent := _plan(ms, 0)
	bent.add(0, _point("Idaten", u.pos + Vector2(CityGeometry.CUT_RANGE + 0.5, 0)))
	_check(bent.unit_error(ms, u, 0) != "", "no further than %.0f m" % CityGeometry.CUT_RANGE)
	ms = _arena()
	_duel(ms, Vector2(5, 10), Vector2(8, 10))
	var p1 := _plan(ms, 1)
	p1.add(0, _hold("Shield", 4.0))
	p0 = _plan(ms, 0)
	var wait := _hold("Wait", 0.5)
	p0.add(0, wait, TurnPlan.MOVE_LANE)
	p0.add(0, _point("Idaten", Vector2(10.5, 10)))
	_resolve(ms, p0, p1)
	var guarded := FULL - _hp(ms, 1)
	ms = _arena()
	_duel(ms, Vector2(5, 10), Vector2(8, 10))
	ms.wires.append({ "pos": Vector2(6.8, 10), "team": 1 })
	p0 = _plan(ms, 0)
	p0.add(0, _hold("Wait", 4.0), TurnPlan.MOVE_LANE)
	p0.add(0, _point("Idaten", Vector2(10.5, 10)))
	_resolve(ms, p0, _plan(ms, 1))
	_check(guarded < TurnEngine.hit_damage(5 + card.power, 0.0) and _hp(ms, 1) == FULL, "beaten by: a shield (%d), or a wire across the way" % guarded)


# --- Bots ------------------------------------------------------------------------

func _bot_squads() -> void:
	var fielded := {}
	for n in BotSquads.BUILDS:
		var u := BotSquads.build(n, "Unit 1")
		var err := PlanCodec._validate_unit(PlanCodec.encode_unit(u))
		_check(err == "" and u.talent_stamina + u.talent_hp + u.talent_atk == Talents.POINTS / TriggerLibrary.SQUAD_SIZE, "rival build '%s' is legal %s" % [n, err])
		for slots in [u.main_trigger_slots, u.sub_trigger_slots]:
			for c in slots:
				if c != null:
					fielded[c.card_name] = true
	for card in TriggerLibrary.all_cards():
		_check(fielded.has(card.card_name), "some rival carries %s" % card.card_name)
	var a := PlanCodec.encode_squad(BotSquads.pick(9))
	_check(a == PlanCodec.encode_squad(BotSquads.pick(9)) and PlanCodec.validate_squad(a) == "", "the same seed fields the same rivals, a legal squad")
	var starter: Array = PlanCodec.encode_squad(TriggerLibrary.sample_units())
	var fresh := range(20).map(func(seed: int) -> int:
		var easy: Array = PlanCodec.encode_squad(BotSquads.pick(seed, BotLevels.EASY))
		return range(3).filter(func(k: int) -> bool: return easy[k]["main"] != starter[k]["main"]).size())
	_check(fresh.all(func(n: int) -> bool: return n == 1), "an easy bot brings one build and two starter loadouts")


func _bots_use_them() -> void:
	var used := {}
	for seed in BOT_MATCHES:
		var ms := MatchRunner.build_match(BotSquads.pick(seed * 2), BotSquads.pick(seed * 2 + 1), seed, TokyoMap.arena_section(seed), Sim.HOME)
		for turn in range(1, ArenaRules.MAX_TURNS + 1):
			var plans := [EnemyAI.plan_for(ms, 0, turn), EnemyAI.plan_for(ms, 1, turn)]
			for team in 2:
				for i in 3:
					for lane in 2:
						for a in (plans[team] as TurnPlan).lane(i, lane):
							used[a.card.card_name] = true
			MatchRunner.resolve_turn(ms, plans[0], plans[1])
			if MatchRunner.winner(ms) != -1:
				break
	var idle: Array = TriggerLibrary.all_cards().map(func(c: TriggerCard) -> String: return c.card_name) \
		.filter(func(n: String) -> bool: return not used.has(n))
	_check(idle.is_empty(), "bots use every trigger within %d matches%s" % [BOT_MATCHES, "" if idle.is_empty() else "; not " + ", ".join(idle)])


# --- Helpers ---------------------------------------------------------------------

static func _card(card_name: String) -> TriggerCard:
	return TriggerLibrary.get_card(card_name)


## An open 16 x 16-hex square of street (about 24 x 28 m), with optional
## buildings (map hex -> floors).
static func _arena(buildings: Dictionary = {}) -> MatchState:
	var ms := MatchState.new(1)
	for col in 16:
		for row in 16:
			ms.tiles[MapData.offset_to_axial(col, row)] = true
	ms.buildings = buildings
	return ms


static func _block(c0: int, c1: int, r0: int, r1: int, floors: int) -> Dictionary:
	var out := {}
	for c in range(c0, c1 + 1):
		for r in range(r0, r1 + 1):
			out[MapData.offset_to_axial(c, r)] = floors
	return out


static func _box(ms: MatchState) -> Rect2:
	var box := BuildingRects.bounds(ms.building_rects()[0])
	for r in ms.building_rects():
		box = box.merge(BuildingRects.bounds(r))
	return box


## One character against one (or two), facing each other, with plain stats.
static func _duel(ms: MatchState, a: Vector2, b: Vector2, c := Vector2.INF) -> void:
	var mine: Array[UnitState] = [UnitState.new(_blank(), 0, a, (b - a).angle())]
	var theirs: Array[UnitState] = [UnitState.new(_blank(), 1, b, (a - b).angle())]
	if c != Vector2.INF:
		theirs.append(UnitState.new(_blank(), 1, c, (a - c).angle()))
	ms.setup_team(0, mine)
	ms.setup_team(1, theirs)


static func _blank() -> UnitData:
	var u := UnitData.new()
	u.unit_name = "Unit"
	Talents.apply(u)
	u.ensure_slot_arrays()
	return u


static func _plan(ms: MatchState, team: int) -> TurnPlan:
	var units: Array[UnitData] = []
	for u in ms.teams[team]:
		units.append((u as UnitState).unit_data)
	return TurnPlan.new(units)


static func _attack(card_name: String) -> PlanAction:
	var a := PlanAction.new(_card(card_name))
	a.target_unit = 0
	return a


static func _attack_plan(ms: MatchState, card_name: String, team: int) -> TurnPlan:
	var p := _plan(ms, team)
	p.add(0, _attack(card_name))
	return p


static func _point(card_name: String, p: Vector2) -> PlanAction:
	var a := PlanAction.new(_card(card_name))
	a.set_point(p, 0)
	return a


static func _hold(card_name: String, seconds: float) -> PlanAction:
	var a := PlanAction.new(_card(card_name))
	a.hold = seconds
	return a


static func _resolve(ms: MatchState, p0: TurnPlan, p1: TurnPlan) -> Array[CombatEvent]:
	return TurnEngine.new().resolve(ms, p0, p1)


static func _count(events: Array[CombatEvent], kind: String) -> int:
	return events.filter(func(e: CombatEvent) -> bool: return e.kind == kind).size()


static func _hp(ms: MatchState, team: int, index := 0) -> int:
	return ms.teams[team][index].trion_hp


## Damage `card_name` does from `gap` metres to a target with its defence up:
## "" none, "full" a standing Shield, "front" a Shield while sidestepping,
## "wall" / "wall_back" a Raygust Guard facing the attacker / away from it.
static func _hit(card_name: String, gap: float, defence := "") -> int:
	var ms := _arena()
	_duel(ms, Vector2(5, 10), Vector2(5 + gap, 10))
	var target: UnitState = ms.teams[1][0]
	var p1 := _plan(ms, 1)
	match defence:
		"full":
			p1.add(0, _hold("Shield", 5.0))
		"front":
			# Two short steps sideways, watching the attacker.
			p1.add(0, _point("Look", Vector2(5, 10)))
			p1.add(0, _hold("Shield", 4.5))
			for k in 12:
				p1.add(0, _point("Move", target.pos + Vector2(0, 0.5 if k % 2 == 0 else 0.0)))
		"wall":
			p1.add(0, _hold("Raygust Guard", 5.0))
		"wall_back":
			target.facing = 0.0
			p1.add(0, _hold("Raygust Guard", 5.0))
	_resolve(ms, _attack_plan(ms, card_name, 0), p1)
	return FULL - target.trion_hp


func _check(ok: bool, what: String) -> void:
	if ok:
		print("  ok: ", what)
	else:
		_failed = true
		printerr("  FAIL: ", what)
