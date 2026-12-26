extends Node
## Headless tests for the bot (common/bot/, EnemyAI):
##   - fair: over FAIR_SEEDS positions, moving an enemy its side cannot see
##     (and changing the health, height, facing and loadout of every enemy out
##     of sight) leaves the encoded view, and with it the plan, unchanged,
##   - deterministic for a seed, and its memory survives a trip through JSON,
##   - every plan passes the server's check (PlanCodec), with the starter
##     squad and with random legal ones that use the whole catalog,
##   - it finds an enemy that hides from radar and never moves,
##   - squad mates standing side by side do not block each other,
##   - every level (BotLevels) makes legal plans, keeps moving, and hard beats
##     easy (bot_bench measures the steps between levels in bulk),
##   - whole bot-vs-bot matches keep moving: a sample of what bot_bench plays
##     in bulk, with the spawns no plain walking route connects among them.
##
## Run:
##   godot --headless --path . res://test/bot_test.tscn

const Bench := preload("res://test/bot_bench.gd")

const FAIR_SEEDS := 500
## An enemy that never moves at the far end of an arena is found by then.
const SEARCH_TURNS := 14
## Arena seeds the maps of the position tests come from.
const MAPS := [1, 2, 3, 4, 5, 6]
const ARENA_SEEDS := [5, 15, 24, 40, 59]
const ZONE_SEEDS := [3, 8, 53]

var _failed := false
var _matches: Array = []   # MatchState per MAPS seed
var _spots: Array = []     # its open street spots
var _plans := 0
var _rejected := 0


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	for seed in MAPS:
		var ms := Bench.build("arena", seed)
		_matches.append(ms)
		_spots.append(MatchRunner._street_spots(ms))
	_test_fair()
	_test_sees_what_is_visible()
	_test_deterministic()
	_test_random_squads()
	_test_search()
	_test_squad_mates()
	_test_matches()
	_test_levels()
	_check(_rejected == 0, "PlanCodec accepts every plan (%d rejected of %d)" % [_rejected, _plans])
	print("BOT TEST %s" % ("PASS" if not _failed else "FAIL"))
	get_tree().quit(1 if _failed else 0)


# --- Fairness ---------------------------------------------------------------------

func _test_fair() -> void:
	var same := 0
	var cases := 0
	var tries := 0
	while cases < FAIR_SEEDS and tries < FAIR_SEEDS * 4:
		tries += 1
		var rng := RandomNumberGenerator.new()
		rng.seed = tries
		var m := tries % _matches.size()
		var ms: MatchState = _matches[m]
		_scatter(ms, _spots[m], rng)
		# One, two or three characters of its own to plan for.
		for k in range(1, 3):
			(ms.teams[0][k] as UnitState).is_bailed = k > (tries / _matches.size()) % 3
		# Half the time the bot has seen everyone a turn ago (and remembers).
		var remembers := rng.randf() < 0.5
		var foes: Array = ms.teams[1]
		for e in foes:
			(e as UnitState).stealth_active = false
		var before := Visibility.encode_view(ms, 0, tries, true)
		for e in foes:
			(e as UnitState).stealth_active = rng.randf() < 0.6
		var states := Visibility.enemy_states(ms, 0)
		var hidden := foes.filter(func(e: UnitState) -> bool: return int(states[e]) == Visibility.State.HIDDEN)
		if hidden.is_empty():
			continue
		var view := JSON.stringify(_view(ms, 2))
		var plan := _plan_after(ms, before if remembers else {})
		# Move one enemy the bot cannot see, and change all that it cannot know.
		var mover: UnitState = hidden[rng.randi_range(0, hidden.size() - 1)]
		var home := mover.pos
		var moved := false
		for _k in 20:
			mover.pos = _spots[m][rng.randi_range(0, _spots[m].size() - 1)]
			if mover.pos.distance_to(home) > 1.0 and JSON.stringify(_view(ms, 2)) == view:
				moved = true
				break
		if not moved:
			continue
		for e in foes:
			var foe: UnitState = e
			if int(states[foe]) != Visibility.State.SIGHT:
				foe.trion_hp = rng.randi_range(1, 120)
				foe.facing = rng.randf_range(-PI, PI)
				foe.unit_data = _random_unit(rng)
		if JSON.stringify(_view(ms, 2)) != view:
			continue
		cases += 1
		same += 1 if _plan_after(ms, before if remembers else {}) == plan else 0
	_check(cases == FAIR_SEEDS and same == cases,
		"moving a hidden enemy never changes the plan (%d of %d seeds the same)" % [same, cases])


## The control for _test_fair: what the bot does see has to matter.
func _test_sees_what_is_visible() -> void:
	var changed := 0
	var cases := 0
	for seed in range(1, 41):
		var rng := RandomNumberGenerator.new()
		rng.seed = seed
		var m := seed % _matches.size()
		var ms: MatchState = _matches[m]
		_scatter(ms, _spots[m], rng)
		var states := Visibility.enemy_states(ms, 0)
		for e in ms.teams[1]:
			if int(states[e]) == Visibility.State.SIGHT:
				var plan := _plan_after(ms, {})
				(e as UnitState).pos = _spots[m][rng.randi_range(0, _spots[m].size() - 1)]
				cases += 1
				changed += 1 if _plan_after(ms, {}) != plan else 0
				break
	_check(cases >= 10 and changed >= cases * 9 / 10, "moving an enemy in sight does (%d of %d)" % [changed, cases])


## The view EnemyAI hands to team 0's bot on `turn`.
func _view(ms: MatchState, turn: int) -> Dictionary:
	return Visibility.encode_view(ms, 0, EnemyAI.view_salt(0, turn), true)


## Turn 2's plan (as sent) of a bot on team 0 that saw `before` on turn 1 and
## nothing else (one brain per map, to save setting it up).
func _plan_after(ms: MatchState, before: Dictionary) -> String:
	EnemyAI.brain(ms, 0).memory = { "seen": {}, "turns": {}, "cells": {} }
	if not before.is_empty():
		EnemyAI.brain(ms, 0).observe(before, 1)
	return _checked(ms, 0, EnemyAI.plan_for(ms, 0, 2))


# --- Determinism and memory ---------------------------------------------------------

func _test_deterministic() -> void:
	var ms: MatchState = _matches[0]
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	_scatter(ms, _spots[0], rng)
	var squad := _squad_of(ms, 0)
	var repeat := 0
	var other_seed := 0
	var stored := 0
	var a := BotBrain.new(squad, 0, ms, 1)
	var b := BotBrain.new(squad, 0, ms, 1)
	var c := BotBrain.new(squad, 0, ms, 2)
	var turns := 12
	for turn in range(1, turns + 1):
		_scatter(ms, _spots[0], rng)
		for e in ms.teams[1]:
			(e as UnitState).stealth_active = rng.randf() < 0.5
		var view := Visibility.encode_view(ms, 0, turn, true)
		var plan := _checked(ms, 0, a.plan(view, turn))
		repeat += 1 if plan == _checked(ms, 0, a.plan(view, turn)) else 0   # asked twice
		stored += 1 if plan == _checked(ms, 0, b.plan(view, turn)) else 0
		other_seed += 1 if plan != _checked(ms, 0, c.plan(view, turn)) else 0
		# As a server would: a new brain each turn with the stored memory.
		var memory: Dictionary = JSON.parse_string(JSON.stringify(b.memory))
		b = BotBrain.new(squad, 0, ms, 1)
		b.memory = memory
	_check(repeat == turns, "same seed and view, same plan (%d/%d)" % [repeat, turns])
	_check(stored == turns, "a brain rebuilt from stored memory plans the same (%d/%d)" % [stored, turns])
	_check(other_seed > 0, "another seed plays differently (%d/%d)" % [other_seed, turns])


# --- Any legal squad ------------------------------------------------------------------

func _test_random_squads() -> void:
	var used := {}
	var legal := 0
	var rejected := _rejected
	var plans := _plans
	for seed in range(1, 41):
		var rng := RandomNumberGenerator.new()
		rng.seed = seed * 31
		var m := seed % _matches.size()
		var ms: MatchState = _matches[m]
		_scatter(ms, _spots[m], rng)
		for u in ms.teams[0]:
			(u as UnitState).unit_data = _random_unit(rng)
			(u as UnitState).trion_hp = rng.randi_range(1, 120)
			if rng.randf() < 0.2:
				(u as UnitState).weight_time = rng.randf_range(0.1, 2.5)
		legal += 1 if PlanCodec.validate_squad(PlanCodec.encode_squad(_squad_of(ms, 0))) == "" else 0
		ms.remove_meta("bot_brain_0")
		for turn in [1, 2, 3]:
			var plan := EnemyAI.plan_for(ms, 0, turn)
			_checked(ms, 0, plan)
			Bench._count_cards(plan, ms.teams[0], used)
	_check(legal == 40 and _rejected == rejected, "random legal squads: %d plans, %d rejected" % [_plans - plans, _rejected - rejected])
	var missing: Array = []
	for card in TriggerLibrary.all_cards():
		if card.power > 0 and not used.has(card.card_name):
			missing.append(card.card_name)
	_check(missing.is_empty(), "every trigger that does damage gets used (never: %s)" % str(missing))


# --- Search ---------------------------------------------------------------------------

func _test_search() -> void:
	var found: Array = []
	for m in _matches.size():
		var ms: MatchState = _matches[m]
		var rng := RandomNumberGenerator.new()
		rng.seed = 90 + m
		_scatter(ms, _spots[m], rng, false)
		# One enemy left, under Bagworm all match, as far away as it gets.
		var foes: Array = ms.teams[1]
		foes[1].is_bailed = true
		foes[2].is_bailed = true
		var foe: UnitState = foes[0]
		for p in _spots[m]:
			if _nearest_own(ms, p) > _nearest_own(ms, foe.pos):
				foe.pos = p
		foe.stealth_active = true
		var idle := TurnPlan.new(_squad_of(ms, 1))
		var turn := 1
		ms.remove_meta("bot_brain_0")
		while turn <= SEARCH_TURNS and foe.trion_hp == foe.unit_data.base_trion_hp:
			MatchRunner.resolve_turn(ms, EnemyAI.plan_for(ms, 0, turn), idle)
			foe.stealth_active = true
			turn += 1
		found.append(turn - 1 if foe.trion_hp < foe.unit_data.base_trion_hp else 99)
	_check(found.max() <= SEARCH_TURNS, "finds and hits an enemy that hides from radar (turns: %s)" % str(found))


func _nearest_own(ms: MatchState, p: Vector2) -> float:
	var best := INF
	for u in ms.teams[0]:
		best = minf(best, (u as UnitState).pos.distance_to(p))
	return best


# --- Moving as a squad -----------------------------------------------------------------

## The engine holds two characters whose next steps would touch. Two squad
## mates starting shoulder to shoulder toward the same enemy used to stand
## there all turn, every turn.
func _test_squad_mates() -> void:
	var stuck := 0
	var cases := 0
	for m in _matches.size():
		var ms: MatchState = _matches[m]
		var rng := RandomNumberGenerator.new()
		rng.seed = 40 + m
		_scatter(ms, _spots[m], rng, false)
		var own: Array = ms.teams[0]
		own[2].is_bailed = true
		var beside: Vector2 = own[0].pos
		for k in 12:
			var q: Vector2 = own[0].pos + Vector2.from_angle(TAU * k / 12.0) * 0.64
			if ms.geometry().ground_ok(q):
				beside = q
				break
		if beside == own[0].pos:
			continue
		own[1].pos = beside
		var far: UnitState = ms.teams[1][0]
		for p in _spots[m]:
			if own[0].pos.distance_to(p) > own[0].pos.distance_to(far.pos):
				far.pos = p
		ms.teams[1][1].is_bailed = true
		ms.teams[1][2].is_bailed = true
		ms.remove_meta("bot_brain_0")
		var from := [own[0].pos, own[1].pos]
		MatchRunner.resolve_turn(ms, EnemyAI.plan_for(ms, 0, 1), TurnPlan.new(_squad_of(ms, 1)))
		cases += 1
		if from[0].distance_to(own[0].pos) < 1.0 and from[1].distance_to(own[1].pos) < 1.0:
			stuck += 1
	_check(cases > 0 and stuck == 0, "squad mates side by side get going (%d of %d stuck)" % [stuck, cases])


# --- Whole matches ----------------------------------------------------------------------

func _test_matches() -> void:
	for map in ["arena", "zone"]:
		var results: Array = []
		for seed in (ARENA_SEEDS if map == "arena" else ZONE_SEEDS):
			results.append(Bench.play(map, seed, [EnemyAI, EnemyAI]))
		var s := Bench.summary(results)
		_plans += s["plans"]
		_rejected += s["rejected"]
		_check(int(s["stalled"]) <= 1, "%s: %d of %d matches had %d turns in a row without damage" % [
			map, s["stalled"], s["matches"], Bench.STALL_TURNS])
		_check(results.all(func(r: Dictionary) -> bool: return int(r["first_hit"]) in [1, 2, 3, 4]), "%s: every match sees damage early" % map)
		print("  %s: %.1f turns, wins %s, planning %.0f ms per squad and turn (worst %.0f)" % [
			map, s["turns_avg"], str(s["wins"]), s["plan_ms_avg"], s["plan_ms_max"]])


func _test_levels() -> void:
	for level in BotLevels.IDS:
		_check(BotLevels.traits(level).keys().all(func(k: String) -> bool: return BotBrain.TRAITS.has(k)), "%s only sets traits the bot has" % level)
	var results: Array = []
	for seed in range(1, 9):
		results.append(Bench.play("arena", seed, [Bench.side("hard"), Bench.side("easy")]))
	for seed in range(1, 5):
		results.append(Bench.play("arena", seed, [Bench.side("easy"), Bench.side("normal")]))
	var s := Bench.summary(results)
	_plans += s["plans"]
	_rejected += s["rejected"]
	var hard := results.slice(0, 8).filter(func(r: Dictionary) -> bool: return int(r["winner"]) == 0).size()
	_check(hard >= 6, "hard beats easy (%d of 8)" % hard)
	_check(int(s["stalled"]) <= 1, "easy and normal bots keep moving too (%d of %d matches stalled)" % [s["stalled"], s["matches"]])


# --- Helpers ------------------------------------------------------------------------------

## Sends `plan` the way a client does and returns it as sent.
func _checked(ms: MatchState, team: int, plan: TurnPlan) -> String:
	var wire := JSON.stringify(PlanCodec.encode_plan(plan))
	var checked := PlanCodec.decode_plan_checked(JSON.parse_string(wire), plan.units, ms, ms.teams[team])
	_plans += 1
	if checked["error"] != "":
		_rejected += 1
		print("  rejected: %s" % checked["error"])
	return wire


## Fresh starter squads at random spots (some on roofs, unless `roofs` is off).
func _scatter(ms: MatchState, spots: Array[Vector2], rng: RandomNumberGenerator, roofs := true) -> void:
	var geo := ms.geometry()
	ms.set_destroyed([])
	ms.wires.clear()
	var taken: Array[Vector2] = []
	for team in 2:
		var states: Array[UnitState] = []
		for data in TriggerLibrary.sample_units():
			data.ensure_slot_arrays()
			var p := spots[rng.randi_range(0, spots.size() - 1)]
			while taken.any(func(q: Vector2) -> bool: return q.distance_to(p) < 1.5):
				p = spots[rng.randi_range(0, spots.size() - 1)]
			taken.append(p)
			var u := UnitState.new(data, team, p, rng.randf_range(-PI, PI))
			if roofs and rng.randf() < 0.15 and not geo.rects.is_empty():
				var c: Vector2 = (geo.rects[rng.randi_range(0, geo.rects.size() - 1)]["aabb"] as Rect2).get_center()
				if geo.level_ok(c, geo.floors_at(c)) and not taken.any(func(q: Vector2) -> bool: return q.distance_to(c) < 1.5):
					u.pos = c
					u.level = geo.floors_at(c)
					taken.append(c)
			states.append(u)
		ms.setup_team(team, states)


func _squad_of(ms: MatchState, team: int) -> Array[UnitData]:
	var out: Array[UnitData] = []
	for u in ms.teams[team]:
		out.append((u as UnitState).unit_data)
	return out


## A character with random triggers inside the slot and Trion limits.
func _random_unit(rng: RandomNumberGenerator) -> UnitData:
	var u := UnitData.new()
	u.unit_name = "Unit 1"
	u.talent_stamina = rng.randi_range(0, 3)
	Talents.apply(u)
	u.ensure_slot_arrays()
	var cards := TriggerLibrary.all_cards()
	for k in 8:
		var card := cards[rng.randi_range(0, cards.size() - 1)]
		if u.can_assign_slot(card, k >= UnitData.MAX_MAIN_SLOTS, k % UnitData.MAX_MAIN_SLOTS):
			u.set_slot(card, k >= UnitData.MAX_MAIN_SLOTS, k % UnitData.MAX_MAIN_SLOTS)
	return u


func _check(ok: bool, what: String) -> void:
	print("  [%s] %s" % ["ok" if ok else "FAIL", what])
	if not ok:
		_failed = true
