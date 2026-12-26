class_name PracticeMatch
extends RefCounted
## One arena match against the bot, held for a client that only draws and
## asks (the practice server). It runs the same pipeline as the portrait
## arena: MatchRunner builds and resolves, EnemyAI plays the rival, ArenaRules
## deals the hands and turns played cards into the plan.
##
## `_truth` is the real match and never leaves this object. Everything a
## client is told comes from `_ms`, the player's own view: it is built with
## blank rivals and written only by Visibility.apply_view, so it cannot know
## a rival's loadout, plan or hidden position.
##
## Results are plain Dictionaries ready for JSON. Characters are numbered
## like the encoded views: 0-2 the player's squad, 3-5 the rivals. Rivals are
## numbered 0-2 where a card is aimed at one, as in a TurnPlan.

const OFFBOARD := Vector2(100000, 100000)
const PLAYER := 0
const SQUAD := PlanCodec.SQUAD_SIZE
## Waypoints accepted in one path request.
const MAX_POINTS := 12
const MAX_UNDO := 64

var id := ""
var turn := 1
## "" while the match runs, then "win", "loss" or "draw".
var result := ""
## How good the rival bot is (BotLevels).
var level := BotLevels.EASY
## How it ended: "bailout" (a squad is out) or "turns" (turn limit).
var ended_by := ""

var _truth: MatchState
var _ms: MatchState
var _squad: Array[UnitData] = []
var _plan: TurnPlan
var _decks: Array = []
var _undo: Array = []
var _tally: Array = []
var _salt_base := 0
## What the player has seen of each rival: {max_hp, cards: {name: true},
## weapon: what it was last seen fighting with}.
var _known: Array = []


## A fresh match. `seed` decides the place, the spawns and the radar noise;
## it is never told to the client, which could work out hidden spawns from it.
## `section` fights it in a given place instead (PracticeMap).
func _init(squad: Array[UnitData], seed: int, bot_level := BotLevels.EASY, section := {}) -> void:
	level = BotLevels.clean(bot_level)
	var names := {}
	for u in squad:
		var mine: UnitData = u.duplicate()
		# Battle events name characters, so names must differ within the squad.
		while names.has(mine.unit_name):
			mine.unit_name += "'"
		names[mine.unit_name] = true
		_squad.append(mine)
	var rivals := BotSquads.pick(seed, level)
	var blanks: Array[UnitData] = []
	for i in rivals.size():
		var blank := UnitData.new()
		blank.unit_name = rivals[i].unit_name
		Talents.apply(blank)
		blank.ensure_slot_arrays()
		blanks.append(blank)
		_known.append({ "max_hp": 0, "cards": {}, "weapon": "" })
	if section.is_empty():
		section = TokyoMap.arena_section(seed)
	if section.is_empty():
		section = TokyoMap.random_section(seed)
	# The squad starts at the south end, the rivals at the north end.
	_truth = MatchRunner.build_match(_squad, rivals, seed, section, Vector2(0, 1))
	_ms = MatchRunner.build_match(_squad, blanks, seed, section, Vector2(0, 1))
	_salt_base = hash([seed, "practice radar"])
	_tally = BattleTally.empty(_truth)
	for u in _squad:
		_decks.append(ArenaRules.new_deck(u))
	_begin_turn()


func _salt(n: int) -> int:
	return hash([_salt_base, turn, n])


func _begin_turn() -> void:
	Visibility.apply_view(_ms, Visibility.encode_view(_truth, PLAYER, _salt(0), true), OFFBOARD)
	_note_seen(_ms.all_units())
	_plan = TurnPlan.new(_squad)
	_undo.clear()


func _mine() -> Array[UnitState]:
	var out: Array[UnitState] = []
	out.assign(_ms.teams[PLAYER])
	return out


func _rivals() -> Array[UnitState]:
	var out: Array[UnitState] = []
	out.assign(_ms.teams[1 - PLAYER])
	return out


## Full Trion of a rival is known once it has been in sight.
func _note_seen(units: Array[UnitState]) -> void:
	for i in SQUAD:
		if units[SQUAD + i].fog == Visibility.State.SIGHT:
			_known[i]["max_hp"] = (_truth.teams[1 - PLAYER][i] as UnitState).unit_data.base_trion_hp


# --- What the client is told ------------------------------------------------------

## Everything that stays the same for the whole match: place, map, squad,
## rules numbers and the cards the squad can play.
func describe() -> Dictionary:
	var squad: Array = []
	var cards := {}
	for u in _squad:
		var own: Array = []
		for c in _plan.get_available_actions(squad.size()):
			own.append(c.card_name)
			cards[c.card_name] = card_info(c)
		squad.append({ "name": u.unit_name, "role": ArenaRules.role(u), "max_hp": u.base_trion_hp, "weapon": _main_weapon(u),
			"speed": snappedf(TurnPlan.speed(u), 0.01), "cards": own })
	return {
		"match": id,
		"level": level,
		"place": TokyoMap.place_name(_ms.section),
		"turn_seconds": TurnPlan.TURN_SECONDS,
		"max_turns": ArenaRules.MAX_TURNS,
		"squad": squad,
		"rivals": _rivals().map(func(e: UnitState) -> String: return "Rival " + e.unit_data.unit_name),
		"cards": cards,
		"map": map_info(_ms),
	}


## What a card puts in a character's hands, for drawing: "blade", "rifle",
## "cubes" or "".
static func weapon_of(card: TriggerCard) -> String:
	if card == null:
		return ""
	if card.card_type == TriggerCard.CardType.MELEE:
		return "blade"
	if card.card_type == TriggerCard.CardType.RANGED:
		return "rifle" if card.attack_range > 12.0 else "cubes"
	return ""


static func _main_weapon(u: UnitData) -> String:
	return { "Sniper": "rifle", "Attacker": "blade", "Shooter": "cubes" }[ArenaRules.role(u)]


## A card as the player reads it: name, what it needs, and its rules text.
static func card_info(c: TriggerCard) -> Dictionary:
	var needs := "none"
	if c.card_type == TriggerCard.CardType.MELEE or c.card_type == TriggerCard.CardType.RANGED:
		needs = "rival"
	elif c.is_leap():
		needs = "roof_or_street"
	elif c.dash or c.card_type == TriggerCard.CardType.MOVE:
		needs = "street"
	var reach := 0.0
	match needs:
		"rival":
			reach = c.melee_reach() if c.card_type == TriggerCard.CardType.MELEE else c.attack_range
		"roof_or_street":
			reach = CityGeometry.JUMP_RANGE if c.jump else CityGeometry.TELEPORT_RANGE
		"street":
			reach = c.dash_range() if c.dash else 0.0
	# Look and Spider may be aimed at a spot, but don't have to be.
	return {
		"name": c.card_name,
		"label": PixelCard.label_of(c),
		"type": TriggerCard._type_name(c.card_type),
		"lane": "move" if TurnPlan.is_move_card(c) else "act",
		"needs": needs,
		"may_aim": c.takes_spot(),
		"reach": snappedf(reach, 0.1),
		"cost": c.trion_use_cost,
		"text": c.trait_text(),
	}


## Every trigger there is, for a page that shows the whole deck: what card_info
## tells, its numbers, and the card's picture (DosStyle.ART: 16 rows of palette
## digits) with the name of its combat effect.
static func library() -> Array:
	return TriggerLibrary.all_cards().map(func(c: TriggerCard) -> Dictionary:
		var out := card_info(c)
		var art: Dictionary = DosStyle.ART.get(c.card_name, {})
		out.merge({ "time": snappedf(c.action_time, 0.01), "power": c.power, "equip": c.trion_equip_cost, "role": c.role,
			"sprite": art.get("sprite", []), "frame": art.get("frame", DosStyle.LGRAY), "core": art.get("core", DosStyle.WHITE), "edge": art.get("edge", DosStyle.LGRAY),
			"fx": art.get("fx", ""), "word": art.get("word", "") })
		return out)


## The map as the rules use it: what stands on it, in metres (a floor is one
## metre high), and the outlines of what lies on the ground, for drawing.
## Boxes are {c, h, a, y0, y1}: centre, half size, angle, bottom, top.
static func map_info(ms: MatchState) -> Dictionary:
	var b := ms.bounds()
	var out := {
		"bounds": [b.position.x, b.position.y, b.size.x, b.size.y],
		"buildings": ms.all_building_rects().map(_box),
		"solids": ms.solid_boxes().map(_box),
		"decks": ms.deck_boxes().map(_box),
		"roads": [], "rail": [], "water": [], "credit": "",
	}
	if ms.layout == null or ms.layout.district == null:
		return out
	var d: TokyoDistrict = ms.layout.district
	var frame := PackedVector2Array([b.position, Vector2(b.end.x, b.position.y), b.end, Vector2(b.position.x, b.end.y)])
	out["credit"] = d.attribution
	for key in ["roads", "rail"]:
		for r in (d.roads if key == "roads" else d.rail):
			for part in Geometry2D.intersect_polyline_with_polygon(r["pts"], frame):
				out[key].append({ "w": snappedf(float(r["w"]), 0.01), "pts": _points(part) })
	for w in d.water:
		if not (w["rings"] as Array).is_empty():
			for part in Geometry2D.intersect_polygons(w["rings"][0], frame):
				if not Geometry2D.is_polygon_clockwise(part):
					out["water"].append(_points(part))
	return out


static func _box(r: Dictionary) -> Dictionary:
	return { "c": _xz(r["c"]), "h": _xz(r["h"]), "a": snappedf(float(r["a"]), 0.0001),
		"y0": snappedf(float(r["y0"]), 0.01), "y1": snappedf(float(r["y1"]), 0.01) }


static func _xz(p: Vector2) -> Array:
	return [snappedf(p.x, 0.001), snappedf(p.y, 0.001)]


static func _points(pts: PackedVector2Array) -> Array:
	return Array(pts).map(_xz)


## Where the match stands: the player's view of the board, and every own
## character's hand and draft plan.
func state() -> Dictionary:
	var drafts: Array = []
	for i in _squad.size():
		drafts.append(_draft(i))
	var out := {
		"match": id, "turn": turn, "phase": "over" if result != "" else "plan",
		"view": _view(Visibility.encode_view(_truth, PLAYER, _salt(0), true)),
		"drafts": drafts, "can_undo": not _undo.is_empty(),
	}
	if result != "":
		out["result"] = _result_info()
	return out


func _result_info() -> Dictionary:
	var standing := [0, 0]
	for u in _truth.all_units():
		if not u.is_bailed:
			standing[u.team] += 1
	# Totals of the player's own characters only.
	var rows: Array = []
	for i in _squad.size():
		var row: Dictionary = _tally[PLAYER][i]
		rows.append({ "name": _squad[i].unit_name, "damage": int(row["damage"]), "hits": int(row["hits"]),
			"takedowns": int(row["takedowns"]), "taken": int(row["taken"]) })
	return { "outcome": result, "by": ended_by, "turn": turn, "standing": standing, "squad": rows }


## An encoded view (Visibility.encode_view, already fog-filtered) plus what
## the player has learned about each rival so far.
func _view(view: Dictionary) -> Dictionary:
	var rivals: Array = []
	for k in _known:
		rivals.append({ "max_hp": k["max_hp"], "cards": (k["cards"] as Dictionary).keys(), "weapon": k["weapon"] })
	view["rivals"] = rivals
	return view


## One character's hand and planned lanes.
func _draft(i: int) -> Dictionary:
	var us := _mine()[i]
	var data := _squad[i]
	var deck: Dictionary = _decks[i]
	var hand: Array = []
	for c in deck["hand"]:
		hand.append(_hand_card(i, c) if c != null else null)
	var next: Variant = (deck["queue"][0] as TriggerCard).card_name if not (deck["queue"] as Array).is_empty() else null
	var sched := _plan.move_schedule(_ms, us, i)
	var moves: Array = []
	var path: Array = []
	for k in sched.size():
		var e: Dictionary = sched[k]
		var walk := (e["action"] as PlanAction).card.card_type == TriggerCard.CardType.MOVE
		for s in e["segments"]:
			if path.is_empty():
				path.append(_xz(s["from"]) + [int(s["l0"])])
			path.append(_xz(s["to"]) + [int(s["l1"])])
		if walk and not moves.is_empty() and bool(moves.back()["walk"]):
			moves.back()["end"] = snappedf(e["end"], 0.01)
			continue
		moves.append({ "index": k, "walk": walk, "card": (e["action"] as PlanAction).card.card_name,
			"start": snappedf(e["start"], 0.01), "end": snappedf(e["end"], 0.01) })
	var acts: Array = []
	for e in _plan.act_schedule(i):
		var a: PlanAction = e["action"]
		var row := { "index": acts.size(), "card": a.card.card_name, "start": snappedf(e["start"], 0.01), "end": snappedf(e["end"], 0.01) }
		if a.target_unit >= 0:
			row["target"] = a.target_unit
		if a.has_point:
			row["point"] = _xz(a.point)
		acts.append(row)
	# Where the path has it at each full second.
	var marks: Array = []
	var used := 0.0 if sched.is_empty() else float(sched.back()["end"])
	for t in range(1, int(TurnPlan.TURN_SECONDS) + 1):
		if float(t) < used - 0.05:
			var at := TurnPlan.position_at(sched, us, float(t), data)
			marks.append(_xz(at["pos"]) + [int(at["level"])])
	return {
		"out": us.is_bailed, "hp": us.trion_hp, "spend": _plan.planned_spend(us, i),
		"hand": hand, "next": next, "move": moves, "act": acts, "path": path, "marks": marks,
		"move_used": snappedf(used, 0.01), "act_used": snappedf(_plan.act_used(i), 0.01),
		"fits": not us.is_bailed and ArenaRules.anything_fits(_plan, us, i, deck["hand"]),
	}


## A card in hand: its cost for this character now, and whether it can be
## played as things stand (tried on the plan and taken back).
func _hand_card(i: int, card: TriggerCard) -> Dictionary:
	var us := _mine()[i]
	var data := _squad[i]
	var out := { "card": card.card_name, "time": float(PixelCard.card_time(card, data.tempo)), "cost": card.trion_use_cost, "ok": true, "why": "", "hint": "" }
	if card.dash:
		out["time"] = 0.0   # as long as the dash
	if card.power > 0:
		out["damage"] = TurnEngine.hit_damage(float(data.attack_rating + card.power), 0.0)
	if us.is_bailed:
		out["ok"] = false
		return out
	if card.is_leap() or card.dash:
		out["hint"] = "needs a spot"
		if not _plan.can_afford(us, i, card):
			out["ok"] = false
			out["why"] = "Not enough Trion"
		elif TurnPlan.TURN_SECONDS - _plan.move_used(_ms, us, i) < card.action_time / data.tempo:
			out["ok"] = false
			out["why"] = "Not enough time"
		return out
	var draft := _snapshot()
	var played := ArenaRules.play(_plan, _ms, us, i, card, _rivals(), OFFBOARD, ArenaRules.Aim.new())
	_restore(draft)
	out["ok"] = played["ok"]
	out["why"] = played["title"]
	out["hint"] = played["sub"]
	if card_info(card)["needs"] == "rival":
		out["targets"] = _targets(i, card)
	return out


## Which rivals the squad knows of, how far each is from where this character
## will be when the card goes off, and whether that is a hit as things stand
## (nobody knows where the rival will have moved by then).
func _targets(i: int, card: TriggerCard) -> Array:
	var us := _mine()[i]
	var fires := _plan.act_used(i) + card.action_time / _squad[i].tempo
	var at := TurnPlan.position_at(_plan.move_schedule(_ms, us, i), us, fires, _squad[i])
	var reach: float = card.melee_reach() if card.card_type == TriggerCard.CardType.MELEE else card.attack_range
	var out: Array = []
	for k in SQUAD:
		var e := _rivals()[k]
		var p := ArenaRules.known_pos(e, OFFBOARD)
		if e.is_bailed or p == Vector2.INF:
			continue
		var d := (at["pos"] as Vector2).distance_to(p)
		var seen := e.fog == Visibility.State.SIGHT
		var verdict := "clear"
		if d > reach:
			verdict = "far"
		elif not seen:
			verdict = "unseen"
		elif card.card_type == TriggerCard.CardType.MELEE:
			verdict = "clear" if e.level == int(at["level"]) else "level"
		elif not card.curved and not Visibility.has_los(_ms, at["pos"], at["level"], e.pos, e.level):
			verdict = "blocked"
		out.append({ "rival": k, "distance": snappedf(d, 0.1), "reach": snappedf(reach, 0.1), "verdict": verdict })
	return out


# --- Planning -----------------------------------------------------------------------
# Each returns {ok, title, sub, state} (and `draft` alone for a preview).

func play(unit: int, slot: int, aim: ArenaRules.Aim, preview := false) -> Dictionary:
	var no := _cannot_plan(unit)
	if no != "":
		return _refused(no)
	var card: TriggerCard = _decks[unit]["hand"][slot]
	if card == null:
		return _refused("No card there")
	var before := _snapshot()
	var played := ArenaRules.play(_plan, _ms, _mine()[unit], unit, card, _rivals(), OFFBOARD, aim)
	if not bool(played["ok"]):
		return _refused(played["title"], played["sub"])
	ArenaRules.cycle(_decks[unit], slot)
	return _accepted(before, unit, preview)


## Walks character `unit` through `points` (snapped to open street), as far
## as the turn allows. `extend` keeps the path planned so far.
func walk(unit: int, points: Array[Vector2], extend: bool, preview := false) -> Dictionary:
	var no := _cannot_plan(unit)
	if no != "":
		return _refused(no)
	var us := _mine()[unit]
	if us.level != 0:
		return _refused("On a roof", "Use Jump (Grasshopper) to get down")
	var before := _snapshot()
	if not extend:
		ArenaRules.clear_path(_plan, unit)
	var steps := 0
	var capped := false
	for p in points:
		var q := BotBrain.street_near(_ms.geometry(), p)
		if not _ms.geometry().ground_ok(q):
			continue
		var step := ArenaRules.add_waypoint(_plan, _ms, us, unit, q)
		if step == ArenaRules.Step.TOO_FAR:
			capped = true
			steps += 1 if _walk_towards(unit, q) else 0
			break
		steps += 1 if step == ArenaRules.Step.OK else 0
	if steps == 0:
		_restore(before)
		if capped:
			return _refused("%.0f s of running" % TurnPlan.TURN_SECONDS, "That's as far as this turn goes")
		return _refused("Can't walk there", "Pick a spot on the open street")
	var out := _accepted(before, unit, preview)
	if capped:
		out["title"] = "%.0f s of running" % TurnPlan.TURN_SECONDS
		out["sub"] = "That's as far as this turn goes"
	return out


## Adds the part of the route to `p` that still fits the turn.
func _walk_towards(unit: int, p: Vector2) -> bool:
	var us := _mine()[unit]
	var whole := TurnPlan.new(_squad)
	var after := 0.0   # what jumps planned after the path take
	for e in _plan.move_schedule(_ms, us, unit):
		var a: PlanAction = e["action"]
		if a.card.card_type == TriggerCard.CardType.MOVE:
			whole.add(unit, a)
		else:
			after += float(e["end"]) - float(e["start"])
	var walked := whole.move_used(_ms, us, unit)
	var last := PlanAction.new(TriggerLibrary.get_move_card())
	last.set_point(p, 0)
	whole.add(unit, last)
	var sched := whole.move_schedule(_ms, us, unit)
	var t := TurnPlan.TURN_SECONDS - after
	while t > walked + 0.1:
		var at: Vector2 = TurnPlan.position_at(sched, us, t, _squad[unit])["pos"]
		if _ms.geometry().ground_ok(at) and ArenaRules.add_waypoint(_plan, _ms, us, unit, at) == ArenaRules.Step.OK:
			return true
		t -= 0.05
	return false


func remove(unit: int, lane: int, index: int) -> Dictionary:
	var no := _cannot_plan(unit)
	if no != "":
		return _refused(no)
	var before := _snapshot()
	if not ArenaRules.remove_block(_plan, unit, lane, index):
		return _refused("Nothing planned there")
	return _accepted(before, unit, false)


## Takes the last change back, hand included.
func undo() -> Dictionary:
	if result != "" or _undo.is_empty():
		return _refused("Nothing to undo")
	_restore(_undo.pop_back())
	return { "ok": true, "title": "", "sub": "", "state": state() }


## Whether a card can be aimed at rival `k`: the squad sees it or has it on
## radar, and it is still in.
func knows_rival(k: int) -> bool:
	return not _rivals()[k].is_bailed and ArenaRules.known_pos(_rivals()[k], OFFBOARD) != Vector2.INF


func _cannot_plan(unit: int) -> String:
	if result != "":
		return "The match is over"
	if _mine()[unit].is_bailed:
		return "%s has bailed out" % _squad[unit].unit_name
	return ""


func _refused(title: String, sub := "") -> Dictionary:
	return { "ok": false, "title": title, "sub": sub }


func _accepted(before: Dictionary, unit: int, preview: bool) -> Dictionary:
	if preview:
		var draft := _draft(unit)
		_restore(before)
		return { "ok": true, "title": "", "sub": "", "draft": draft }
	_undo.append(before)
	if _undo.size() > MAX_UNDO:
		_undo.pop_front()
	return { "ok": true, "title": "", "sub": "", "state": state() }


func _snapshot() -> Dictionary:
	var decks: Array = []
	for d in _decks:
		decks.append({ "hand": (d["hand"] as Array).duplicate(), "queue": (d["queue"] as Array).duplicate() })
	var lanes: Array = []
	for i in _squad.size():
		for lane in [TurnPlan.MOVE_LANE, TurnPlan.ACT_LANE]:
			lanes.append(_plan.lane(i, lane).duplicate())
	return { "decks": decks, "lanes": lanes }


func _restore(s: Dictionary) -> void:
	_decks = s["decks"]
	for i in _squad.size():
		for lane in [TurnPlan.MOVE_LANE, TurnPlan.ACT_LANE]:
			_plan.lane(i, lane).assign(s["lanes"][i * 2 + lane])


# --- Playing the turn out --------------------------------------------------------------

## Locks the plan and plays the turn: {ok, turn, frames, state}. Frames are
## MatchRunner's for the player's side: {t, view, events}.
func lock() -> Dictionary:
	if result != "":
		return _refused("The match is over")
	_plan.sanitize(_ms, _mine())
	var rival_plan := EnemyAI.plan_for(_truth, 1 - PLAYER, turn, level)
	var recorded: Array = MatchRunner.record_turn(_truth, _plan, rival_plan, _salt, _tally)[PLAYER]
	var frames: Array = []
	for f in recorded:
		var events: Array = []
		for ev in f["events"]:
			events.append(_event(ev))
		Visibility.apply_view(_ms, f["view"], OFFBOARD)
		_note_seen(_ms.all_units())
		frames.append({ "t": f["t"], "view": _view(f["view"]), "events": events })
	var played := turn
	var winner := MatchRunner.winner(_truth)
	ended_by = "bailout"
	if winner == -1 and turn >= ArenaRules.MAX_TURNS:
		winner = MatchRunner.tiebreak_winner(_truth)
		ended_by = "turns"
	if winner != -1:
		result = "draw" if winner == MatchRunner.DRAW else ("win" if winner == PLAYER else "loss")
	else:
		turn += 1
	_begin_turn()
	return { "ok": true, "turn": played, "frames": frames, "state": state() }


## The group a page draws each CombatEvent as.
const KINDS := {
	CombatEvent.LOOK: "state", CombatEvent.STEALTH: "state", CombatEvent.CLOAK: "state", CombatEvent.PLACE: "state",
	CombatEvent.NO_TRION: "state", CombatEvent.NO_SPOT: "state", CombatEvent.SPEND: "spend",
	CombatEvent.MOVE: "move", CombatEvent.BLOCKED: "move", CombatEvent.LEAP: "leap",
	CombatEvent.HIT: "hit", CombatEvent.TAG: "hit", CombatEvent.SPLASH: "hit",
	CombatEvent.BLAST: "blast", CombatEvent.REVEAL: "reveal", CombatEvent.MISS: "miss",
	CombatEvent.WEIGHT: "effect", CombatEvent.STEADY: "effect", CombatEvent.TRAP: "hit", CombatEvent.RADAR: "state", CombatEvent.FOUND: "state", CombatEvent.STAGGER: "effect", CombatEvent.TRIP: "state", CombatEvent.MARK: "effect", CombatEvent.DAMAGE: "damage", CombatEvent.BAIL: "bailout",
}


## An encoded combat event with numbers and a kind in place of names:
## {time, kind, event, actor, target, card, weapon, damage, stopped, text}.
## `kind` is one of a few groups (KINDS), `event` the exact one (CombatEvent). It
## holds nothing the player's own event did not say.
func _event(ev: Dictionary) -> Dictionary:
	var text := str(ev["message"])
	var actor := int(ev["a"])
	var card := str(ev["card"])
	var weapon := weapon_of(TriggerLibrary.get_card(card))
	if actor >= SQUAD and card != "":
		_known[actor - SQUAD]["cards"][card] = true
		if weapon != "":
			_known[actor - SQUAD]["weapon"] = weapon
	return { "time": ev["time"], "kind": "effect" if ev["kind"] == CombatEvent.DAMAGE and int(ev["damage"]) == 0 else KINDS[ev["kind"]], "event": ev["kind"], "stopped": ev["stopped"], "actor": actor, "target": int(ev["t"]),
		"card": card, "weapon": weapon, "damage": ev["damage"], "text": text.replace("T0.", "").replace("T1.", "Rival ") }
