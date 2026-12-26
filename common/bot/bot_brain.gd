class_name BotBrain
extends RefCounted
## Plans turns for a bot squad: the opponent of local matches (through
## EnemyAI), and usable by the server, since it needs no scene tree or UI.
##
## It knows what a player on its side knows and nothing else:
##   - its own squad (loadouts, talents) and the city map, both given once,
##   - the encoded, fog-filtered view of each turn (Visibility.encode_view),
##   - what it remembers from earlier views (`memory`).
## It works on `_ms`, its own believed match: enemies in it are blanks with
## standard stats, placed only by Visibility.apply_view. It never gets the
## real MatchState, an enemy loadout or an enemy plan.
##
## The same squad, map, seed, memory and view always give the same plan. All
## its randomness comes from its own generator, never from MatchState.rng.
##
## How it decides, one character at a time: list a few places it could walk
## (or jump, dash, blink) to this turn, play each one out against where it
## believes the enemies are (what it could hit and when, how long it would
## stand in their line of fire), and keep the best. Shields fill the time in
## which it has nothing to shoot at. When no enemy is known it searches the
## streets its squad has not looked at for longest.
##
## `traits` is the place for skill tiers and personalities: every knob of
## the scoring is in TRAITS, and a caller can override any of them. BotLevels
## holds the ones that make an easy, a normal and a hard opponent.

const TRAITS := {
	"aggression": 1.0,   # weight of the damage it could do
	"caution": 1.0,      # weight of the damage it could take
	"push": 1.6,         # worth of getting one metre closer to a fight
	"stealth": 0.5,      # chance to hide from radar on a turn without a shot
	"noise": 2.0,        # random spread between places of similar worth
	"samples": 12,       # places tried around the character, besides its route
	"reaction": 0.0,     # up to this many seconds into the turn before it attacks at all
	"shots": 12,         # most attacks one character plans in a turn
	"guard": 1.0,        # chance per character and turn that it thinks of its Shield
	"memory": 2,         # turns a spot where it lost an enemy is worth going back to
}

const OFFBOARD := Vector2(-9999, -9999)
## The last second a planned move may end at (it must fit the turn).
const MOVE_LIMIT := TurnPlan.TURN_SECONDS - 0.2
## Room kept at the end of the Action lane for rounding on the way through JSON.
const LANE_SLACK := 0.02
## How sure the bot is that an enemy is where it believes: in sight, a radar
## ghost, or only remembered.
const SURE := 1.0
const PING := 0.5
const GUESS := 0.25
## Radar turns in one place after which it looks for an enemy off the street.
const CAMP_TURNS := 2
## Damage per second it expects from an enemy that has a line to it, and how
## far it expects an enemy to shoot (it does not know their triggers).
const THREAT := 7.0
const THREAT_RANGE := Visibility.SIGHT_RANGE
## Worth of taking an enemy out, on top of the damage.
const KILL_BONUS := 25.0
## Where to stop short of an enemy when closing in with a blade.
const BLADE_GAP := 1.0
## Worth, per quiet turn, of going where it would have a line to an enemy.
const EYES_ON := 10.0
## With nobody hit last turn and an enemy this near, how often it waits for
## them instead of going (less and less while nothing happens).
const AMBUSH_RANGE := 14.0
const AMBUSH_CHANCE := 0.25
## No blind shots (nobody in line yet) before this second of the turn.
const BLIND_AFTER := 3.0
## How long to wait for a squad mate in the way.
const GIVE_WAY := 0.6
## Time step of the look-ahead (seconds).
const BEAT := 0.25
## Search grid (metres).
const SEARCH_CELL := 4.0
## Search spots tried before giving up on finding a way to one.
const SEARCH_TRIES := 12

var team: int
var traits: Dictionary
## Plain data (JSON-safe), so a server can store it with the match:
##   seen   enemy index -> {pos, level, hp, turn, sure, pings}: where it was
##          last known (or believed) to be
##   turns  turn -> {hp, spent}: our squad's Trion, and what hiding cost
##   cells  "x,y" -> last turn our squad searched that part of the street
var memory := { "seen": {}, "turns": {}, "cells": {} }

var _squad: Array[UnitData] = []
var _seed: int
var _rng := RandomNumberGenerator.new()
var _ms: MatchState
var _lattice: AStar2D
var _lattice_geo: CityGeometry
var _cells: Dictionary = {}
var _cells_geo: CityGeometry
# This turn only:
var _contacts: Array = []     # [{index, pos, level, hp, sure, claimed}]
var _taken: Array = []        # per squad mate planned so far: where it is every BEAT
var _quiet := 0
var _weapons: Array[TriggerCard] = []   # of the character being planned
var _guards := true                     # whether that one uses its Shield
var _late := 0.0                        # when that one's first attack may start


## `city` only lends its map (public: every client draws it). `seed` is any
## number; `p_traits` overrides TRAITS.
func _init(squad: Array[UnitData], p_team: int, city: MatchState, seed: int = 0, p_traits: Dictionary = {}) -> void:
	_squad = squad
	team = p_team
	_seed = seed
	traits = TRAITS.merged(p_traits, true)
	_ms = MatchState.new(0)
	_ms.layout = city.layout
	_ms.tiles = city.tiles
	_ms.buildings = city.buildings
	var own: Array[UnitState] = []
	var foes: Array[UnitState] = []
	for u in squad:
		own.append(UnitState.new(u, team, OFFBOARD))
	for i in city.teams[1 - team].size():
		var blank := UnitData.new()
		Talents.apply(blank)
		foes.append(UnitState.new(blank, 1 - team, OFFBOARD))
	_ms.setup_team(team, own)
	_ms.setup_team(1 - team, foes)


## The squad's plan for `turn`, from this turn's `view`. Asking again with
## the same view gives the same plan.
func plan(view: Dictionary, turn: int) -> TurnPlan:
	observe(view, turn)
	_rng.seed = hash([_seed, team, turn])
	_taken.clear()
	_quiet = _quiet_turns(turn)
	_contacts = _known_enemies(turn)
	var out := TurnPlan.new(_squad)
	var own: Array = _ms.teams[team]
	var hidden_cost := 0
	for i in own.size():
		if (own[i] as UnitState).is_bailed:
			_taken.append([])
			continue
		var best := _best_option(own[i], turn)
		for a in best["moves"]:
			out.add(i, a)
		for a in best["acts"]:
			out.add(i, a)
			if a.card.card_type == TriggerCard.CardType.STEALTH:
				hidden_cost += a.card.trion_use_cost
		# Never submit something the rules would refuse.
		if not out.is_unit_valid(_ms, own[i], i):
			out.clear_unit(i)
			var shield := _card_of(_squad[i], TriggerCard.CardType.SHIELD)
			if shield != null:
				out.add(i, _hold(shield, TurnPlan.TURN_SECONDS))
			best = _play_out(own[i], [], { "pos": own[i].pos, "level": 0, "contact": -1, "push": 0.0 })
		_taken.append(best["at"])
		for c in best["claims"]:
			_contacts[c]["claimed"] += best["claims"][c]
	memory["turns"][str(turn)]["spent"] = hidden_cost
	return out


# --- What it knows ---------------------------------------------------------------

## Takes in a view without planning (plan() does this for the turn's own
## view). Only the last view of a turn counts.
func observe(view: Dictionary, turn: int) -> void:
	Visibility.apply_view(_ms, view, OFFBOARD)
	var geo := _ms.geometry()
	var hp := 0
	for u in _ms.teams[team]:
		# Views round positions: step back off a wall we would be a hair into.
		if not u.is_bailed:
			var fix := geo.settle(u.pos, u.level)
			u.pos = fix["pos"]
			u.level = fix["level"]
			hp += u.trion_hp
	memory["turns"][str(turn)] = { "hp": hp, "spent": 0 }
	var hidden := false
	var foes: Array = _ms.teams[1 - team]
	for i in foes.size():
		var e: UnitState = foes[i]
		if e.is_bailed:
			memory["seen"].erase(str(i))
		elif e.fog == Visibility.State.SIGHT:
			memory["seen"][str(i)] = { "pos": [e.pos.x, e.pos.y], "level": e.level, "hp": e.trion_hp, "turn": turn, "sure": SURE }
		elif e.fog == Visibility.State.RADAR:
			var last: Dictionary = memory["seen"].get(str(i), {})
			var pings: Array = last.get("pings", []).filter(func(p: Array) -> bool:
				return int(p[0]) < turn and Vector2(p[1], p[2]).distance_to(e.ping_pos) <= 2.0 * Visibility.PING_MAX)
			pings.append([turn, e.ping_pos.x, e.ping_pos.y])
			var at := _place_ping(geo, pings, _quiet_turns(turn))
			memory["seen"][str(i)] = { "pos": [at["pos"].x, at["pos"].y], "level": at["level"], "turn": turn,
				"hp": int(last.get("hp", e.unit_data.base_trion_hp)), "sure": minf(0.8, PING + 0.1 * (pings.size() - 1)),
				"pings": pings.slice(-5) }
		else:
			hidden = true
	if hidden:
		var cells := _search_cells()
		for key in cells:
			if _would_notice(cells[key], 0):
				memory["cells"][key] = turn


## Whether our squad would see an enemy at `p` right now even if it hid from
## radar (Bagworm also hides it from eyes further away than that).
func _would_notice(p: Vector2, level: int) -> bool:
	for u in _ms.teams[team]:
		if u.pos.distance_to(p) <= Visibility.STEALTH_REVEAL_RANGE and Visibility.sees_position(_ms, u, p, level):
			return true
	return false


## Where a radar contact most likely stands: {pos, level}. `pings` are its
## last ghosts that could all be of one spot ([[turn, x, y], ...]). A ghost is
## PING_MIN to PING_MAX off, so one alone is taken as it is. Once there are
## CAMP_TURNS of one spot, their middle is close to the truth, and an enemy
## that stayed that long unseen is somewhere our squad is not looking right
## now: often indoors or on a roof. After `quiet` turns without a hit that
## guess was probably wrong, so every other one it looks round the corner.
func _place_ping(geo: CityGeometry, pings: Array, quiet: int) -> Dictionary:
	var ghost := Vector2(pings.back()[1], pings.back()[2])
	var middle := Vector2.ZERO
	for p in pings:
		middle += Vector2(p[1], p[2]) / pings.size()
	var best := { "pos": street_near(geo, ghost), "level": 0 }
	if pings.size() < CAMP_TURNS:
		return best
	var best_score := INF
	var indoors := 3.0 if quiet > 0 and quiet % 2 == 0 else 3.0 / pings.size()
	for off in [Visibility.PING_MIN, 2.5, Visibility.PING_MAX]:
		for k in 12:
			var p := ghost + Vector2.from_angle(TAU * k / 12.0) * float(off)
			var roof := geo.floors_at(p)
			for level in ([0] if roof == 0 else ([1] if roof == 1 else [1, roof])):
				var score := p.distance_to(middle) + (indoors if level > 0 else 0.0)
				if score < best_score and geo.level_ok(p, level) and not Visibility.team_sees_point(_ms, team, p, level):
					best_score = score
					best = { "pos": p, "level": level }
	return best


## The living enemies it has an idea about: seen, on radar, or lost from
## both a moment ago and not where they were last.
func _known_enemies(turn: int) -> Array:
	var out: Array = []
	var foes: Array = _ms.teams[1 - team]
	for i in foes.size():
		var s: Dictionary = memory["seen"].get(str(i), {})
		if foes[i].is_bailed or s.is_empty():
			continue
		var age := turn - int(s["turn"])
		var at := Vector2(float(s["pos"][0]), float(s["pos"][1]))
		var level := int(s["level"])
		if age > int(traits["memory"]) or (age > 0 and _would_notice(at, level)):
			continue
		out.append({ "index": i, "pos": at, "level": level, "hp": int(s["hp"]),
			"sure": float(s["sure"]) if age == 0 else GUESS, "claimed": 0.0 })
	return out


## Turns in a row in which our squad neither landed nor took a hit (either
## one costs us Trion). The longer it lasts, the less the bot hides.
func _quiet_turns(turn: int) -> int:
	var n := 0
	var turns: Dictionary = memory["turns"]
	while turns.has(str(turn - n - 1)):
		var before: Dictionary = turns[str(turn - n - 1)]
		if int(before["hp"]) - int(turns[str(turn - n)]["hp"]) > int(before["spent"]):
			break
		n += 1
	return n


# --- Choosing --------------------------------------------------------------------

## The best thing `us` can do: {moves, acts, at, claims, ...} (see _play_out).
func _best_option(us: UnitState, turn: int) -> Dictionary:
	_weapons = _cards(us.unit_data).filter(func(c: TriggerCard) -> bool:
		return c.card_type == TriggerCard.CardType.MELEE or c.card_type == TriggerCard.CardType.RANGED)
	_guards = float(traits["guard"]) >= 1.0 or _rng.randf() < float(traits["guard"])
	_late = float(traits["reaction"]) * _rng.randf() if float(traits["reaction"]) > 0.0 else 0.0
	var goal := _goal_for(us, turn)
	var best := {}
	for moves in _places(us, goal):
		var o := _play_out(us, moves, goal)
		if o.is_empty():
			continue
		o["score"] += _rng.randf() * float(traits["noise"])
		if best.is_empty() or o["score"] > best["score"]:
			best = o
	if best.is_empty():
		best = _play_out(us, [], goal)   # nowhere to go: staying always works
	_maybe_hide(us, best)
	return best


## Who (or where) this character heads for: {pos, level, contact, push}.
## `contact` is an index into _contacts, or -1 when it is searching; `push` is
## what a metre closer is worth this turn. _places adds {length, bend}: the
## walking distance, and the last corner on the way.
func _goal_for(us: UnitState, turn: int) -> Dictionary:
	var best := -1
	var best_score := INF
	for c in _contacts.size():
		var e: Dictionary = _contacts[c]
		var score := us.pos.distance_to(e["pos"]) + (1.0 - float(e["sure"])) * 6.0 + int(e["hp"]) * 0.05
		if float(e["claimed"]) >= int(e["hp"]):
			score += 6.0   # squad mates have that one
		if score < best_score:
			best_score = score
			best = c
	var goal := { "pos": Vector2.ZERO, "level": 0, "contact": best }
	if best >= 0:
		goal["pos"] = _contacts[best]["pos"]
		goal["level"] = _contacts[best]["level"]
	else:
		goal["pos"] = _search_spot(us, turn)
	goal["push"] = float(traits["push"]) * (1.0 + 0.6 * _quiet)
	return goal


## The movement lanes worth trying: stay, part or all of the way to `goal`,
## spots around, and one with each jump, blink or dash it carries.
func _places(us: UnitState, goal: Dictionary) -> Array:
	var geo := _ms.geometry()
	var data := us.unit_data
	var out: Array = [[]]
	var budget := MOVE_LIMIT - us.weight_time
	if budget < 0.5:
		return out
	# At the last point of Trion no trigger goes off any more. Once nobody has
	# been hit for a turn, make a stand instead of running for ever.
	if us.trion_hp <= 1 and _quiet > 0:
		return out
	# Two hunting each other round a block would trade places for ever if both
	# always went: some turns it waits for them to come (not for someone who
	# has no Trion left to attack with).
	if _quiet > 0 and int(goal["contact"]) >= 0 and us.pos.distance_to(goal["pos"]) < AMBUSH_RANGE \
			and int(_contacts[goal["contact"]]["hp"]) > 1 and _rng.randf() < AMBUSH_CHANCE / _quiet:
		return out
	# Nose to nose through a wall or a floor, neither can hit the other and
	# neither can pass: step back some turns, so that they can come out.
	var gun := _weapons.any(func(c: TriggerCard) -> bool: return c.card_type == TriggerCard.CardType.RANGED and c.power > 0)
	var back_off := _quiet > 0 and not gun and int(goal["contact"]) >= 0 and int(goal["level"]) != us.level \
		and us.pos.distance_to(goal["pos"]) < 2.5 and _rng.randf() < 0.5
	if back_off:
		out.clear()
	var legs := _route_to(us, goal) if not back_off else []
	if legs.is_empty() and not back_off:
		legs = _route_near(us, goal)
	goal["length"] = 0.0
	goal["bend"] = goal["pos"]
	for r in legs:
		goal["length"] += float(CityGeometry.route_cost(r)["walk"])
		goal["bend"] = r.back()["from"]
	if not legs.is_empty():
		for share in [0.5, 1.0]:
			out.append(_walk_along(legs, data, budget * float(share)))
	var move := TriggerLibrary.get_move_card()
	var reach := TurnPlan.speed(data) * budget
	var spin := _rng.randf() * TAU
	for k in int(traits["samples"]):
		var r := reach * (0.3 + 0.6 * _rng.randf())
		var p := us.pos + Vector2.from_angle(spin + TAU * k / float(traits["samples"])) * r
		if us.level == 0:
			# As far that way as the street is open.
			while r > 1.0 and not geo.ground_clear(us.pos, p):
				r *= 0.6
				p = us.pos + (p - us.pos).normalized() * r
			if r > 1.0:
				out.append([_go(move, p, 0)])
		elif geo.interior_clear(us.pos, p, us.level):
			out.append([_go(move, p, us.level)])
	for card in _cards(data):
		if card.dash and us.level == 0 and not legs.is_empty():
			var dash := _along(legs[0], data, CityGeometry.DASH_RANGE / TurnPlan.speed(data))
			if int(dash["level"]) == 0:
				out.append([_go(card, dash["pos"], 0)])
		elif card.is_leap():
			var far := (CityGeometry.JUMP_RANGE if card.jump else CityGeometry.TELEPORT_RANGE) - 0.1
			for k in 6:
				var p := us.pos + Vector2.from_angle((goal["pos"] - us.pos).angle() + TAU * k / 6.0) * far
				var level := geo.floors_at(p)
				if level > 0 and not gun and int(goal["level"]) == 0:
					continue   # no line of fire for a blade
				if geo.level_ok(p, level) and not geo.is_inside(us.pos, us.level):
					out.append([_go(card, p, level)])
	return out


## Plays `moves` out against the believed enemies and fills the Action lane
## for it: {moves, acts, at, claims, score, shots, exposed}. {} when it is not
## walkable in time, runs into somebody, or leads up a roof for nothing.
func _play_out(us: UnitState, moves: Array, goal: Dictionary) -> Dictionary:
	var data := us.unit_data
	var lane := TurnPlan.new([data] as Array[UnitData])
	for a in moves:
		lane.add(0, a)
	var sched := lane.move_schedule(_ms, us, 0)
	for e in sched:
		if not bool(e["ok"]):
			return {}
	var move_end := 0.0 if sched.is_empty() else float(sched.back()["end"])
	if move_end > MOVE_LIMIT + 0.05:
		return {}
	# Where it is every BEAT, and whom it has a clear line to each second.
	var at: Array = []
	for k in int(TurnPlan.TURN_SECONDS / BEAT) + 1:
		at.append(TurnPlan.position_at(sched, us, k * BEAT, data))
	if not moves.is_empty() and _bumps(us, at):
		# Let the squad mate go first; if that is not enough, not this way.
		if moves[0].delay > 0.0 or move_end + GIVE_WAY > MOVE_LIMIT:
			return {}
		moves[0].delay = GIVE_WAY
		return _play_out(us, moves, goal)
	var clear: Array = []
	for s in int(TurnPlan.TURN_SECONDS) + 1:
		var p: Dictionary = at[roundi(s / BEAT)]
		var row: Array = []
		for c in _contacts:
			row.append((p["pos"] as Vector2).distance_to(c["pos"]) <= Visibility.SIGHT_RANGE + Visibility.SCOPE_BONUS \
				and Visibility.has_los(_ms, p["pos"], int(p["level"]), c["pos"], int(c["level"])))
		clear.append(row)
	var end: Dictionary = at.back()
	# Off the street only for a line of fire, or after someone up there: a bot
	# that hides on roofs makes for a long wait.
	if not moves.is_empty() and int(end["level"]) > 0 and int(goal["level"]) == 0 \
			and not (clear.back().has(true) and us.trion_hp > 1):
		return {}
	var danger := _danger(us, at, clear)
	var acts := _fill_actions(us, at, move_end, clear, danger, goal)
	var score: float = float(acts["worth"]) - float(acts["risk"])
	score += _progress(us, end, clear.back(), goal)
	# Finding them comes before everything else once a fight has gone quiet.
	if clear.any(func(row: Array) -> bool: return row.has(true)):
		score += EYES_ON * _quiet
	return { "moves": moves, "acts": acts["acts"], "claims": acts["claims"], "at": at,
		"score": score, "shots": acts["shots"], "exposed": danger.max() > 0.0 }


## Whether a move runs into somebody. The engine stops both characters for as
## long as their next steps would touch, so two walking side by side on closing
## paths would stand still for the whole turn.
func _bumps(us: UnitState, at: Array) -> bool:
	var limit := CityGeometry.UNIT_RADIUS * 2.0 + 0.1
	for path in _taken:
		if path.is_empty():
			continue
		for k in range(1, at.size()):
			var gap: float = (at[k]["pos"] as Vector2).distance_to(path[k]["pos"])
			if int(at[k]["level"]) == int(path[k]["level"]) and gap < limit \
					and gap < (at[k - 1]["pos"] as Vector2).distance_to(path[k - 1]["pos"]) - 0.001:
				return true
		if int(at.back()["level"]) == int(path.back()["level"]) and (at.back()["pos"] as Vector2).distance_to(path.back()["pos"]) < 1.2:
			return true
	# An enemy in the way (behind a door, say) blocks it just the same.
	for e in _contacts:
		if float(e["sure"]) == SURE:
			for k in range(1, at.size()):
				if int(at[k]["level"]) == int(e["level"]) and (at[k]["pos"] as Vector2).distance_to(e["pos"]) < limit:
					return true
	# Those still to be planned: at least do not start by walking into them.
	var own: Array = _ms.teams[team]
	for i in range(_taken.size(), own.size()):
		var mate: UnitState = own[i]
		if mate != us and not mate.is_bailed and mate.level == int(at[1]["level"]) \
				and mate.pos.distance_to(at[1]["pos"]) < minf(limit, mate.pos.distance_to(us.pos) - 0.001):
			return true
	return false


## Expected damage per second around each second of the turn, weighed by how
## little Trion it has left and by how long nothing has happened.
func _danger(us: UnitState, at: Array, clear: Array) -> Array:
	var share := float(us.trion_hp) / us.unit_data.base_trion_hp
	var weight := float(traits["caution"]) * (1.0 + 2.0 * (1.0 - share)) * maxf(0.15, 1.0 - 0.4 * _quiet)
	var out: Array = []
	for s in clear.size():
		var rate := 0.0
		var share_of := 1.0
		for c in _contacts.size():
			if clear[s][c] and (at[roundi(s / BEAT)]["pos"] as Vector2).distance_to(_contacts[c]["pos"]) <= THREAT_RANGE:
				# Several enemies rarely all pick the same target.
				rate += THREAT * float(_contacts[c]["sure"]) * share_of
				share_of = 0.5
		out.append(rate * weight)
	return out


## How much closer the end of the move brings it to a fight (or to the
## street it is searching). In reach means in range with a clear line: a
## short distance through a building counts as the whole way round it.
func _progress(us: UnitState, end: Dictionary, clear: Array, goal: Dictionary) -> float:
	var c := int(goal["contact"])
	var length := float(goal.get("length", 0.0))
	var now := maxf(length, us.pos.distance_to(goal["pos"]))
	var left: float = (end["pos"] as Vector2).distance_to(goal["pos"])
	if c < 0 or not clear[c]:
		# Not there yet: what is left of the route, not the straight line.
		left = maxf(left, now - us.pos.distance_to(end["pos"]))
	else:
		left = maxf(0.0, left - _good_range(left))
	if int(end["level"]) != int(goal["level"]) and (c < 0 or not clear[c] or _good_range(left) == BLADE_GAP):
		left += 5.0   # on a roof with nobody to shoot from it: it has to come down again
	return float(goal["push"]) * (now - left)


## The distance this character likes to fight at.
func _good_range(distance: float) -> float:
	var best := 0.0
	var blade := false
	for card in _weapons:
		if card.power > 0 and card.card_type == TriggerCard.CardType.RANGED:
			best = maxf(best, card.attack_range * 0.7)
		elif card.card_type == TriggerCard.CardType.MELEE:
			blade = true
	return BLADE_GAP if best == 0.0 or (blade and distance < 6.0) else best


# --- The Action lane -------------------------------------------------------------

## Look, then the best shots it can make along the way, with Shield in the
## gaps: {acts, worth, risk, claims, shots}.
func _fill_actions(us: UnitState, at: Array, move_end: float, clear: Array, danger: Array, goal: Dictionary) -> Dictionary:
	var data := us.unit_data
	var limit := TurnPlan.TURN_SECONDS - LANE_SLACK
	var shield := _card_of(data, TriggerCard.CardType.SHIELD) if _guards else null
	var look := _go(TriggerLibrary.get_look_card(), _watch_spot(at.back(), clear.back(), goal), 0)
	var acts: Array = [look]
	var t := look.card.action_time / data.tempo
	var out := { "acts": acts, "worth": 0.0, "risk": 0.0, "claims": {}, "shots": 0 }
	var covered: Array = []   # shielded [from, to]
	var trion := us.trion_hp
	while true:
		var shot := _best_shot(us, at, clear, maxf(t, _late), limit, trion, out["claims"]) \
			if int(out["shots"]) < int(traits["shots"]) else {}
		var until: float = limit if shot.is_empty() else float(shot["start"])
		if not shot.is_empty() and shield != null:
			# Is keeping the shield up worth more than this shot?
			var mid: float = until + float(shot["time"]) * 0.5
			var saved := 0.6 if mid >= move_end else 0.35
			if float(danger[roundi(mid)]) * saved * float(shot["time"]) > float(shot["worth"]):
				until = minf(limit, until + float(shot["time"]))
				shot = {}
				if until < limit - 0.5:
					_shield_until(acts, shield, covered, t, until)
					t = until
					continue
		if shield != null and until - t >= TurnPlan.MIN_HOLD:
			_shield_until(acts, shield, covered, t, until)
			t = until
		if shot.is_empty() or acts.size() >= TurnPlan.MAX_ACTIONS - 1:
			break
		if until > t:
			shot["action"].delay = snappedf(until - t, 0.01)
			t = until
		acts.append(shot["action"])
		t += float(shot["time"]) + 0.001
		trion -= int(shot["cost"])
		out["worth"] += shot["worth"]
		out["shots"] += 1
		var c: int = shot["contact"]
		out["claims"][c] = float(out["claims"].get(c, 0.0)) + float(shot["damage"])
	for s in range(1, danger.size()):
		var kept := 1.0
		for span in covered:
			if s - 0.5 >= span[0] - 0.3 and s - 0.5 <= span[1] + 0.3:
				kept = 0.4 if s > move_end else 0.65
		out["risk"] += float(danger[s]) * kept
	return out


## What to watch from where the move ends: the enemy, or while a building is
## in between, the last corner on the way there (where one would appear).
static func _watch_spot(end: Dictionary, clear: Array, goal: Dictionary) -> Vector2:
	var c := int(goal["contact"])
	var bend: Vector2 = goal.get("bend", goal["pos"])
	return goal["pos"] if c < 0 or clear[c] or bend.distance_to(end["pos"]) < 2.0 else bend


## Shield from `t` to `until`, joined with a shield right before it.
static func _shield_until(acts: Array, shield: TriggerCard, covered: Array, t: float, until: float) -> void:
	var seconds := snappedf(until - t - 0.005, 0.01)
	if not covered.is_empty() and acts.back().card == shield:
		acts.back().hold = minf(acts.back().hold + seconds, TurnPlan.TURN_SECONDS)
		covered.back()[1] = until
	elif seconds >= TurnPlan.MIN_HOLD:
		acts.append(_hold(shield, seconds))
		covered.append([t, until])


## The attack that is worth most per second when started from `t` on:
## {action, start, time, cost, worth, damage, contact}, or {}.
func _best_shot(us: UnitState, at: Array, clear: Array, t: float, limit: float, trion: int, claims: Dictionary) -> Dictionary:
	var data := us.unit_data
	var best := {}
	var best_rate := 0.0
	for card in _weapons if trion > 1 else []:
		var time := card.action_time / data.tempo
		var start := t
		var wreck := _hideout(us, card, at.back()["pos"]) if _quiet > 0 and claims.is_empty() else {}
		if not wreck.is_empty() and start + time <= limit and best.is_empty():
			best_rate = 14.0 / time
			best = { "card": card, "start": start, "time": time, "cost": 0, "worth": 14.0, "damage": 1.0,
				"contact": wreck["contact"], "point": wreck["pos"], "sure": false }
		while start + time <= limit:
			var fires := start + time
			var p: Dictionary = at[roundi(fires / BEAT)]
			for c in _contacts.size():
				var e: Dictionary = _contacts[c]
				var chance := _chance(card, p, e, clear[roundi(fires)][c], fires)
				if chance <= 0.0:
					continue
				var worth := _shot_worth(us, card, e, float(claims.get(c, 0.0)) + float(e["claimed"]), trion) * chance
				var rate := worth / (time + 0.7 * (start - t))
				if rate > best_rate:
					best_rate = rate
					best = { "card": card, "start": start, "time": time, "cost": card.trion_use_cost, "worth": worth,
						"damage": _damage(us, card) * chance, "contact": c, "sure": chance >= 0.6 }
			start += BEAT
	if best.is_empty():
		return {}
	var a := PlanAction.new(best["card"])
	# Left alone an attack takes the nearest enemy it can hit when it fires,
	# which forgives a moving target. Lock on only to pick out someone else.
	if best.has("point"):
		a.set_point(best["point"])
	elif bool(best["sure"]) and _nearest(us) != int(best["contact"]):
		a.target_unit = int(_contacts[best["contact"]]["index"])
	best["action"] = a
	return best


## The building an unseen enemy seems to be in or on, when `card` (Ibis) can
## bring it down from `p`: {contact, pos}, or {}.
func _hideout(us: UnitState, card: TriggerCard, p: Vector2) -> Dictionary:
	if not card.demolish:
		return {}
	var own := _ms.geometry().rect_at(us.pos) if us.level > 0 else -1
	for c in _contacts.size():
		var e: Dictionary = _contacts[c]
		if int(e["level"]) > 0 and float(e["sure"]) < SURE and float(e["claimed"]) == 0.0 \
				and p.distance_to(e["pos"]) <= card.attack_range - 1.0 and _ms.geometry().rect_at(e["pos"]) != own:
			return { "contact": c, "pos": e["pos"] }
	return {}


## How likely `card`, fired from `p` at `fires` seconds, finds enemy `e` in
## reach. Everyone moves at once, so later shots are less certain.
func _chance(card: TriggerCard, p: Dictionary, e: Dictionary, clear: bool, fires: float) -> float:
	var d: float = (p["pos"] as Vector2).distance_to(e["pos"])
	var steady := maxf(0.4, 1.0 - 0.1 * fires) * float(e["sure"])
	# A blind try, in case they come round the corner (it costs nothing when
	# they do not): late in the turn, or all through it once it has gone quiet.
	# Never a reason to stay put, and less so the longer nothing happens.
	var blind := 0.12 * steady / (1 + _quiet) if fires >= BLIND_AFTER or _quiet > 0 else 0.0
	if card.card_type == TriggerCard.CardType.MELEE:
		if d <= card.melee_reach() and int(p["level"]) == int(e["level"]):
			return steady
		return blind if d <= card.melee_reach() + 3.0 else 0.0
	if d > card.attack_range:
		# It may walk into range (only worth a try with nothing better to do).
		return 0.1 * steady if d <= card.attack_range + 4.0 and clear else 0.0
	if clear:
		return steady
	# Curved shots and Ibis need no line, only a squad mate's eyes on it.
	if (card.curved or card.demolish) and float(e["sure"]) == SURE:
		return 0.7 * steady
	return blind


func _shot_worth(us: UnitState, card: TriggerCard, e: Dictionary, claimed: float, trion: int) -> float:
	if card.power <= 0:
		# Lead Bullet, Starmaker: one is useful, more are not.
		return 0.0 if claimed > 0.0 or float(e["sure"]) < SURE else 14.0
	var damage := _damage(us, card)
	var left := int(e["hp"]) - claimed
	var worth := damage
	if left <= 0.0:
		worth *= 0.35
	elif damage >= left:
		worth += KILL_BONUS
	elif trion - card.trion_use_cost <= 1:
		worth *= 0.5   # its last shot of the match: better one that ends something
	if card.splash > 0.0:
		for other in _contacts:
			if other != e and (other["pos"] as Vector2).distance_to(e["pos"]) <= card.splash:
				worth += damage * TurnEngine.SPLASH_SHARE
	return maxf(1.0, worth * float(traits["aggression"]) - card.trion_use_cost * 0.5)


static func _damage(us: UnitState, card: TriggerCard) -> float:
	return float(TurnEngine.hit_damage(us.unit_data.attack_rating + card.power, 0.0)) if card.power > 0 else 0.0


## The known enemy nearest to `us` (index into _contacts).
func _nearest(us: UnitState) -> int:
	var best := -1
	for c in _contacts.size():
		if best < 0 or us.pos.distance_to(_contacts[c]["pos"]) < us.pos.distance_to(_contacts[best]["pos"]):
			best = c
	return best


## On a turn without a shot, or anyone looking, it may slip off the radar.
func _maybe_hide(us: UnitState, option: Dictionary) -> void:
	var cloak := _card_of(us.unit_data, TriggerCard.CardType.STEALTH)
	if cloak == null or int(option["shots"]) > 0 or bool(option["exposed"]) or _quiet > 1:
		return
	if us.trion_hp < us.unit_data.base_trion_hp / 2 or _rng.randf() >= float(traits["stealth"]):
		return
	var time := cloak.action_time / us.unit_data.tempo
	for a in option["acts"]:
		if a.card.card_type == TriggerCard.CardType.SHIELD:
			if a.hold - time - 0.01 < TurnPlan.MIN_HOLD:
				return
			a.hold = snappedf(a.hold - time - 0.01, 0.01)
			break
	option["acts"].insert(1, PlanAction.new(cloak))


# --- Getting there ---------------------------------------------------------------

## The way to `goal` as walkable legs (each a CityGeometry route): usually
## one; several straight ones through a gap the street grid is too coarse
## for. [] when there is none.
func _route_to(us: UnitState, goal: Dictionary) -> Array:
	var geo := _ms.geometry()
	var to: Vector2 = goal["pos"]
	var level := int(goal["level"])
	if not geo.level_ok(to, level):
		to = street_near(geo, to)
		level = 0
	var r := geo.route(us.pos, us.level, to, level)
	if bool(r["ok"]):
		return [r["segments"]] if not r["segments"].is_empty() else []
	if level != 0 or us.level != 0:
		return []
	var legs: Array = []
	var from := us.pos
	for p in _lattice_path(us.pos, to):
		if p.distance_to(from) > 0.01:
			legs.append([{ "from": from, "to": p, "l0": 0, "l1": 0, "fixed": 0.0 }])
			from = p
	return legs


## The way to the street spot nearest `goal` that can be reached, for a goal
## in a nook no route leads into. [] when none is closer than `us` already is.
func _route_near(us: UnitState, goal: Dictionary) -> Array:
	var geo := _ms.geometry()
	var here := us.pos.distance_to(goal["pos"])
	for ring in [1.5, 3.0, 5.0, 7.0]:
		if ring >= here:
			break
		for k in 8:
			var p: Vector2 = goal["pos"] + Vector2.from_angle(TAU * k / 8.0) * float(ring)
			if geo.ground_ok(p) and bool(geo.route(us.pos, us.level, p, 0)["ok"]):
				return _route_to(us, { "pos": p, "level": 0 })
	return []


## Moves along `legs` for `seconds`, stopping short of the end.
func _walk_along(legs: Array, data: UnitData, seconds: float) -> Array:
	var moves: Array = []
	var card := TriggerLibrary.get_move_card()
	var left := seconds
	for k in legs.size():
		var stop := _along(legs[k], data, left, BLADE_GAP if k == legs.size() - 1 else 0.0)
		moves.append(_go(card, stop["pos"], int(stop["level"])))
		left -= float(stop["time"]) + 0.02
		if left <= 0.1 or moves.size() >= TurnPlan.MAX_ACTIONS:
			break
	return moves


## Where `seconds` of the route `segments` lead: {pos, level, time}. Never
## halfway through a door or up the stairs, and `gap` metres short of the end.
static func _along(segments: Array, data: UnitData, seconds: float, gap: float = 0.0) -> Dictionary:
	var out := { "pos": segments[0]["from"], "level": int(segments[0]["l0"]), "time": 0.0 }
	for k in segments.size():
		var s: Dictionary = segments[k]
		var time := TurnPlan.segment_time(s, data)
		var length := (s["from"] as Vector2).distance_to(s["to"])
		var share := minf(1.0, (seconds - float(out["time"])) / maxf(time, 0.0001))
		if float(s["fixed"]) > 0.0:
			if share < 1.0:
				break
		elif k == segments.size() - 1 and length > 0.0:
			share = minf(share, maxf(0.0, 1.0 - gap / length))
		out["pos"] = (s["from"] as Vector2).lerp(s["to"], share)
		out["level"] = int(s["l1"])
		out["time"] += time * share
		if share < 1.0:
			break
	return out


## A street path over a 1 m lattice with exact wall checks, for the narrow
## gaps CityGeometry's grid closes. Built only when a normal route fails.
func _lattice_path(a: Vector2, b: Vector2) -> PackedVector2Array:
	var geo := _ms.geometry()
	if _lattice == null or _lattice_geo != geo:
		_lattice_geo = geo
		_lattice = AStar2D.new()
		var size := Vector2i(geo.bounds.size)
		for x in size.x:
			for y in size.y:
				var p := geo.bounds.position + Vector2(x + 0.5, y + 0.5)
				if not geo.ground_ok(p):
					continue
				var id := x * size.y + y
				_lattice.add_point(id, p)
				for prev in [id - size.y, id - 1 if y > 0 else -1]:
					if _lattice.has_point(prev) and geo.ground_clear(p, _lattice.get_point_position(prev)):
						_lattice.connect_points(prev, id)
	if _lattice.get_point_count() == 0:
		return PackedVector2Array()
	var start := _lattice_point(geo, a)
	if start < 0:
		return PackedVector2Array()
	var raw := _lattice.get_point_path(start, _lattice.get_closest_point(b))
	if raw.is_empty():
		return PackedVector2Array()
	# Keep only the turning points.
	var out := PackedVector2Array()
	var from := a
	var k := 0
	while k < raw.size():
		var far := k
		while far + 1 < raw.size() and geo.ground_clear(from, raw[far + 1]):
			far += 1
		from = raw[far]
		out.append(from)
		k = far + 1
	return out


## The nearest lattice point `p` can walk straight to, or -1.
func _lattice_point(geo: CityGeometry, p: Vector2) -> int:
	var best := -1
	var best_d := INF
	var cell := Vector2i((p - geo.bounds.position).floor())
	for x in range(cell.x - 2, cell.x + 3):
		for y in range(cell.y - 2, cell.y + 3):
			var id := x * int(geo.bounds.size.y) + y
			if x < 0 or y < 0 or y >= int(geo.bounds.size.y) or not _lattice.has_point(id):
				continue
			var d := p.distance_to(_lattice.get_point_position(id))
			if d < best_d and geo.ground_clear(p, _lattice.get_point_position(id)):
				best_d = d
				best = id
	return best


# --- Searching -------------------------------------------------------------------

## The street spot to look at next: never or long unseen, near, near where an enemy
## was last known, away from where squad mates are heading, and reachable.
func _search_spot(us: UnitState, turn: int) -> Vector2:
	var ranked: Array = []
	var cells := _search_cells()
	for key in cells:
		var p: Vector2 = cells[key]
		var age := mini(turn - int(memory["cells"][key]), 8) if memory["cells"].has(key) else 12
		var score := age * 5.0 - us.pos.distance_to(p) * 0.6 + _rng.randf()
		for path in _taken:
			if not path.is_empty():
				score -= maxf(0.0, 12.0 - p.distance_to(path.back()["pos"]))
		for i in memory["seen"]:
			var s: Dictionary = memory["seen"][i]
			score += maxf(0.0, 12.0 - p.distance_to(Vector2(float(s["pos"][0]), float(s["pos"][1])))) * 0.5
		ranked.append([score, p])
	ranked.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	for pick in ranked.slice(0, SEARCH_TRIES):
		if not _route_to(us, { "pos": pick[1], "level": 0 }).is_empty():
			return pick[1]
	return ranked[0][1] if not ranked.is_empty() else us.pos   # a jump may still get it out


## The parts of the street to search: "x,y" -> an open spot in that part.
func _search_cells() -> Dictionary:
	var geo := _ms.geometry()
	if _cells_geo != geo:
		_cells_geo = geo
		_cells = {}
		for x in ceili(geo.bounds.size.x / SEARCH_CELL):
			for y in ceili(geo.bounds.size.y / SEARCH_CELL):
				var middle := geo.bounds.position + (Vector2(x, y) + Vector2(0.5, 0.5)) * SEARCH_CELL
				var p := street_near(geo, middle)
				if geo.ground_ok(p) and p.distance_to(middle) < SEARCH_CELL * 0.5:
					_cells["%d,%d" % [x, y]] = p
	return _cells


# --- Helpers ---------------------------------------------------------------------

## An open street point near `p` (radar ghosts can sit inside walls).
static func street_near(geo: CityGeometry, p: Vector2) -> Vector2:
	if geo.ground_ok(p):
		return p
	for r in [0.5, 1.0, 1.5, 2.5, 3.5]:
		for k in 12:
			var q: Vector2 = p + Vector2.from_angle(TAU * k / 12.0) * float(r)
			if geo.ground_ok(q):
				return q
	return p


## The character's triggers, Main slots first, each once.
static func _cards(data: UnitData) -> Array[TriggerCard]:
	var out: Array[TriggerCard] = []
	for slots in [data.main_trigger_slots, data.sub_trigger_slots]:
		for card in slots:
			if card != null and not out.has(card):
				out.append(card)
	return out


static func _card_of(data: UnitData, type: int) -> TriggerCard:
	for card in _cards(data):
		if card.card_type == type:
			return card
	return null


static func _go(card: TriggerCard, p: Vector2, level: int) -> PlanAction:
	var a := PlanAction.new(card)
	a.set_point(p, level)
	return a


static func _hold(card: TriggerCard, seconds: float) -> PlanAction:
	var a := PlanAction.new(card)
	a.hold = seconds
	return a
