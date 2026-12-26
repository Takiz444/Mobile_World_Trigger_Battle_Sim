class_name TurnEngine
extends RefCounted
## Deterministic resolution of one turn in continuous time.
##
## Both squads' plans (TurnPlan) play out at once over TURN_SECONDS, simulated
## in fixed STEP increments. Each step:
##   1. State     — Look, stealth and placing actions that finish now
##   2. Movement  — every character advances along its route at once; a move
##                  that would bump into another character waits (fair: the
##                  same rule for everyone, whatever order they're processed in);
##                  whoever runs into an enemy wire trips
##   3. Defense   — shields that are up now (standing still = Full Guard)
##   4. Attack    — attacks whose wind-up finishes now fire, all against the
##                  same moment (simultaneous)
##   5. Resolution — damage lands, characters at 0 Trion bail out
##
## The two lanes of a plan run side by side. The Action lane keeps its planned
## times; the Movement lane runs move after move, so a move that had to wait
## finishes later (and whatever doesn't finish by the end of the turn is cut).
##
## Attacks target an enemy character. The shot only goes off if the
## attacker's team sees the target at that moment and (except curved Viper
## shots) the attacker has a clear line to it; melee needs the target within
## MELEE_RANGE on the same level. All randomness goes through MatchState.rng.

const TURN_SECONDS := TurnPlan.TURN_SECONDS
const STEP := 0.05
const HEX := 1.7320508075688772

const MELEE_RANGE := 1.0 * HEX + 0.1
const STEALTH_REVEAL_RANGE := 3.0 * HEX
const FULL_GUARD_DEF_MULT := 1.5
const WIRE_DEF_BONUS := 0.2
## Every hit's damage (attack + power - shields) is multiplied by this, so
## a few hits decide a fight.
const DAMAGE_SCALE := 3.0
## Lead Bullet: how long the target can't move (half the turn).
const WEIGHT_SECONDS := 2.5
## Starmaker: how long a marked target stays visible to the shooter's team.
const MARK_SECONDS := 5.0
## ... and how much more power every hit on it has meanwhile.
const MARK_POWER := 2
## Lead Bullet: what is left of a shield held by someone weighed down.
const HEAVY_SHIELD := 0.5
## Meteora / Tomahawk: the share of a hit the blast deals to others nearby.
const SPLASH_SHARE := 0.5
## Spider: how far a wire can be strung, and how long the first enemy to run
## into it is stopped.
const SPIDER_RANGE := 3.0 * HEX
const TRIP_SECONDS := 1.0
## Hound: its bullets still find a target that was a clear shot this long
## before they go off, wherever it ran since.
const HOMING_SECONDS := 1.0
## Lead Bullet: how long after its weight is off the next one can't take hold.
const STEADY_SECONDS := 2.5
## How far away a wire, beacon or blade trap can be set.
const PLACE_RANGE := SPIDER_RANGE
## Switchbox: Blade. How near someone walking past sets it off, what it adds
## up to (shields don't help), and how many one character can have out.
const TRAP_RADIUS := 1.2
const TRAP_DAMAGE := 18
const MAX_TRAPS := 2
## Radar Boost: how long the whole squad's radar is sharp.
const RADAR_SECONDS := 5.0
## Raygust Guard: how much more than a plain shield it stops, in front.
const WALL_MULT := 1.5
## Idaten: how near its line somebody has to stand to be cut.
const CUT_WIDTH := 1.1
## A shield covers this many degrees either side of the facing.
const SHIELD_HALF_ARC_DEG := 90.0

var time := 0.0

var _ms: MatchState
var _plans: Array = []
var _runs: Array = []   # per unit (all_units order): run state, see begin()


## Resolves a whole turn and returns its events.
func resolve(ms: MatchState, plan0: TurnPlan, plan1: TurnPlan) -> Array[CombatEvent]:
	begin(ms, plan0, plan1)
	var events: Array[CombatEvent] = []
	while not done():
		events.append_array(step())
	return events


## Prepares a turn: schedules both squads' plans from the current state.
func begin(ms: MatchState, plan0: TurnPlan, plan1: TurnPlan) -> void:
	_ms = ms
	_plans = [plan0, plan1]
	time = 0.0
	_runs.clear()
	for team in 2:
		var squad: Array = ms.teams[team]
		var plan: TurnPlan = _plans[team]
		for i in squad.size():
			var u: UnitState = squad[i]
			# Bagworm and Look last one turn; nothing carries over.
			u.stealth_active = false
			u.cloaked = false
			u.watching = false
			u.shield_active = false
			u.full_guard = false
			u.wall_up = false
			u.moving = false
			# Never plan from a spot nobody can stand on (an older turn could
			# leave a character mid-jump inside a building).
			if not u.is_bailed:
				var fix := ms.geometry().settle(u.pos, u.level)
				u.pos = fix["pos"]
				u.level = fix["level"]
			var moves: Array = []
			var acts: Array = []
			if plan != null and i < plan.units.size() and not u.is_bailed:
				moves = plan.move_schedule(ms, u, i)
				acts = plan.act_schedule(i)
			_runs.append({ "unit": u, "team": team, "index": i, "moves": moves, "move_i": 0, "seg_i": 0,
				"seg_t": 0.0, "wait_left": -1.0, "started": false, "blocked_noted": false,
				"gap_left": 0.0, "gap_set": false, "acts": acts, "act_done": {}, "locks": {},
				"cut_from": Vector2.INF, "cut_paid": -1, "cut": {} })


func done() -> bool:
	return time >= TURN_SECONDS - 1e-6 or MatchRunner.team_all_bailed(_ms, 0) or MatchRunner.team_all_bailed(_ms, 1)


## Advances one STEP; returns the events of that step.
func step() -> Array[CombatEvent]:
	var events: Array[CombatEvent] = []
	var t0 := time
	var t1 := minf(time + STEP, TURN_SECONDS)
	_state_phase(t0, t1, events)
	_movement_phase(t1, events)
	_trip_phase(t1, events)
	_defense_phase(t1, events)
	_track_homing(t1)
	var pending: Array = []
	_trap_phase(t1, events, pending)
	_cut_phase(t1, events, pending)
	pending.append_array(_attack_phase(t0, t1, events))
	_resolution_phase(pending, t1, events)
	for r in _runs:
		var u: UnitState = r["unit"]
		if u.weight_time > 0.0:
			u.weight_time = maxf(0.0, u.weight_time - (t1 - t0))
		if u.mark_time > 0.0:
			u.mark_time = maxf(0.0, u.mark_time - (t1 - t0))
		if u.steady_time > 0.0:
			u.steady_time = maxf(0.0, u.steady_time - (t1 - t0))
	for team in 2:
		_ms.radar_boost[team] = maxf(0.0, float(_ms.radar_boost[team]) - (t1 - t0))
	_scout_phase(t1, events)
	time = t1
	if done():
		_land_all(t1, events)
	return events


## End of the turn: anyone cut off in the middle of a jump, or stepping
## through a wall (blocked, weighed down, or out of time), finishes or undoes
## that step, whichever is nearer, so nobody is left floating inside a
## building or in mid-air. Anyone else somewhere illegal goes to the nearest
## legal spot.
func _land_all(t: float, events: Array[CombatEvent]) -> void:
	var geo := _ms.geometry()
	for r in _runs:
		var u: UnitState = r["unit"]
		if u.is_bailed:
			continue
		var choices: Array = []
		var moves: Array = r["moves"]
		var mi: int = r["move_i"]
		if mi < moves.size() and float(r["seg_t"]) > 0.0:
			var segs: Array = moves[mi]["segments"]
			var si: int = r["seg_i"]
			if si < segs.size() and float(segs[si]["fixed"]) > 0.0:
				var s: Dictionary = segs[si]
				var dur := TurnPlan.segment_time(s, u.unit_data)
				var done_side := { "pos": s["to"], "level": int(s["l1"]) }
				var start_side := { "pos": s["from"], "level": int(s["l0"]) }
				choices = [done_side, start_side] if float(r["seg_t"]) >= 0.5 * dur else [start_side, done_side]
		if choices.is_empty() and geo.level_ok(u.pos, u.level):
			continue
		var pick := {}
		for c in choices:
			if geo.level_ok(c["pos"], c["level"]) and not _crowded(u, c["pos"], c["level"]):
				pick = c
				break
		if pick.is_empty():
			for c in choices:
				if geo.level_ok(c["pos"], c["level"]):
					pick = c
					break
		if pick.is_empty():
			pick = geo.settle(u.pos, u.level)
		if (pick["pos"] as Vector2).distance_to(u.pos) > 0.0001 or int(pick["level"]) != u.level:
			u.pos = pick["pos"]
			u.level = pick["level"]
			events.append(CombatEvent.new(t, CombatEvent.Phase.MOVEMENT, "%s lands" % u.display_name(), u).of(CombatEvent.BLOCKED))
		u.moving = false


## Another active character on `level` within two radii of `p`.
func _crowded(me: UnitState, p: Vector2, level: int) -> bool:
	for r in _runs:
		var o: UnitState = r["unit"]
		if o != me and not o.is_bailed and o.level == level and o.pos.distance_to(p) < CityGeometry.UNIT_RADIUS * 2.0:
			return true
	return false


# --- Helpers ------------------------------------------------------------------

func _alive_runs() -> Array:
	return _runs.filter(func(r: Dictionary) -> bool: return not (r["unit"] as UnitState).is_bailed)


## Action-lane entries of `r` that finish in (t0, t1], in order.
func _finishing(r: Dictionary, t0: float, t1: float) -> Array:
	var out: Array = []
	var acts: Array = r["acts"]
	for k in acts.size():
		var e: Dictionary = acts[k]
		if r["act_done"].has(k):
			continue
		if float(e["end"]) > t0 + 1e-9 and float(e["end"]) <= t1 + 1e-9:
			out.append(k)
	return out


func _face(u: UnitState, toward: Vector2) -> void:
	var d := toward - u.pos
	if d.length() > 0.0001:
		u.facing = d.angle()


# --- 1. State -----------------------------------------------------------------

func _state_phase(t0: float, t1: float, events: Array[CombatEvent]) -> void:
	for r in _alive_runs():
		var u: UnitState = r["unit"]
		for k in _finishing(r, t0, t1):
			var a: PlanAction = r["acts"][k]["action"]
			var card := a.card
			if card.watch:
				r["act_done"][k] = true
				u.watching = true
				u.watch_point = a.point
				_face(u, a.point)
				events.append(CombatEvent.new(t1, CombatEvent.Phase.STATE, "%s turns to keep watch" % u.display_name(), u).of(CombatEvent.LOOK))
			elif card.off_radar:
				r["act_done"][k] = true
				if not u.stealth_active and spend(u, card, t1, events):
					u.stealth_active = true
					u.cloaked = false   # one cloak at a time
					events.append(CombatEvent.new(t1, CombatEvent.Phase.STATE, "%s activates Bagworm (stealth)" % u.display_name(), u).of(CombatEvent.STEALTH, card))
			elif card.invisible:
				r["act_done"][k] = true
				if not u.cloaked and spend(u, card, t1, events):
					u.cloaked = true
					u.stealth_active = false
					events.append(CombatEvent.new(t1, CombatEvent.Phase.STATE, "%s fades out with Chameleon (invisible)" % u.display_name(), u).of(CombatEvent.CLOAK, card))
			elif card.places != "":
				r["act_done"][k] = true
				if u.pos.distance_to(a.point) > PLACE_RANGE + 0.01 or not _ms.geometry().ground_ok(a.point):
					events.append(CombatEvent.new(t1, CombatEvent.Phase.STATE, "%s can't set %s there" % [u.display_name(), card.card_name], u).of(CombatEvent.NO_SPOT, card))
				elif spend(u, card, t1, events):
					_place(u, int(r["index"]), card, a.point)
					events.append(CombatEvent.new(t1, CombatEvent.Phase.STATE, "%s sets %s" % [u.display_name(), card.card_name], u).of(CombatEvent.PLACE, card))
			elif card.sharpens_radar:
				r["act_done"][k] = true
				if spend(u, card, t1, events):
					_ms.radar_boost[u.team] = RADAR_SECONDS
					events.append(CombatEvent.new(t1, CombatEvent.Phase.STATE, "%s sharpens the squad's radar with %s" % [u.display_name(), card.card_name], u).of(CombatEvent.RADAR, card))
			elif card.pause:
				r["act_done"][k] = true


## Leaves `card`'s wire, beacon or trap at `p`. One beacon and MAX_TRAPS
## traps per character: a new one replaces its oldest.
func _place(u: UnitState, index: int, card: TriggerCard, p: Vector2) -> void:
	match card.places:
		"wire":
			_ms.wires.append({ "pos": p, "team": u.team })
		"beacon":
			_ms.beacons = _ms.beacons.filter(func(b: Dictionary) -> bool: return int(b["team"]) != u.team or int(b["unit"]) != index)
			_ms.beacons.append({ "pos": p, "team": u.team, "unit": index })
		"trap":
			var own: Array = _ms.traps.filter(func(b: Dictionary) -> bool: return int(b["team"]) == u.team and int(b["unit"]) == index)
			if own.size() >= MAX_TRAPS:
				_ms.traps.erase(own[0])
			_ms.traps.append({ "pos": p, "team": u.team, "unit": index, "seen": false })


# --- 2. Movement --------------------------------------------------------------

## Advances every character along its Movement lane at once. A step that
## would bring two characters on the same level within two radii of each
## other is cancelled for the one(s) moving; repeated until nothing overlaps,
## so the result doesn't depend on processing order.
func _movement_phase(t1: float, events: Array[CombatEvent]) -> void:
	var dt := STEP
	var intents: Dictionary = {}   # run index -> {pos, level, state}
	var runs := _runs
	for ri in runs.size():
		var r: Dictionary = runs[ri]
		var u: UnitState = r["unit"]
		if u.is_bailed:
			continue
		var intent := _advance(r, dt, t1)
		if not intent.is_empty():
			intents[ri] = intent
	# Cancel conflicting moves until stable. Every round finds all conflicts
	# against the same snapshot and cancels them together, so no character
	# gets priority from being processed first.
	var limit := CityGeometry.UNIT_RADIUS * 2.0
	while true:
		var cancel: Array = []
		for ri in intents:
			var me: Dictionary = intents[ri]
			var u: UnitState = runs[ri]["unit"]
			# Someone standing out a delay is in nobody's way: holding that up
			# too would keep both here all turn.
			if (me["pos"] as Vector2).distance_to(u.pos) < 0.0001 and int(me["level"]) == u.level:
				continue
			for rj in runs.size():
				if rj == ri:
					continue
				var other: UnitState = runs[rj]["unit"]
				if other.is_bailed:
					continue
				var o_pos: Vector2 = intents[rj]["pos"] if intents.has(rj) else other.pos
				var o_level: int = intents[rj]["level"] if intents.has(rj) else other.level
				if o_level != int(me["level"]):
					continue
				# An Idaten dash goes past people, unless it would end on one.
				if _slips_past(me, o_pos, limit) or (intents.has(rj) and _slips_past(intents[rj], u.pos, limit)):
					continue
				var d_new := o_pos.distance_to(me["pos"])
				# Moving apart is always fine (even when already too close).
				var d_now := other.pos.distance_to(u.pos)
				if d_new < limit and d_new < d_now - 0.0001:
					# Someone walking off goes on; the one closing in waits.
					if intents.has(rj) and other.pos.distance_to(me["pos"]) > d_now and o_pos.distance_to(u.pos) < d_now:
						continue
					cancel.append(ri)
					break
		if cancel.is_empty():
			break
		for ri in cancel:
			intents.erase(ri)
			var u: UnitState = runs[ri]["unit"]
			if not bool(runs[ri]["blocked_noted"]):
				runs[ri]["blocked_noted"] = true
				events.append(CombatEvent.new(t1, CombatEvent.Phase.MOVEMENT, "%s has to wait (path blocked)" % u.display_name(), u).of(CombatEvent.BLOCKED))
	for ri in runs.size():
		var r: Dictionary = runs[ri]
		var u: UnitState = r["unit"]
		if u.is_bailed:
			u.moving = false
			continue
		if intents.has(ri):
			var me: Dictionary = intents[ri]
			var old := u.pos
			u.pos = me["pos"]
			u.level = me["level"]
			for key in me["state"]:
				r[key] = me["state"][key]
			r["cut_from"] = old if me["through"] != Vector2.INF else Vector2.INF
			for ev in me["events"]:
				events.append(ev)
			u.moving = old.distance_to(u.pos) > 0.0001
			if u.moving and not u.watching:
				_face(u, u.pos + (u.pos - old))
		else:
			u.moving = false
			r["cut_from"] = Vector2.INF
		if u.watching:
			_face(u, u.watch_point)


## Where `r`'s character would be after `dt` more seconds of its Movement
## lane: {pos, level, state} (state = run fields to commit), or {} when it
## stays put (idle, waiting, weighed down).
func _advance(r: Dictionary, dt: float, t1: float) -> Dictionary:
	var events: Array[CombatEvent] = []   # committed only if this step's move is
	var u: UnitState = r["unit"]
	var moves: Array = r["moves"]
	var move_i: int = r["move_i"]
	var seg_i: int = r["seg_i"]
	var seg_t: float = r["seg_t"]
	var wait_left: float = r["wait_left"]
	var started: bool = r["started"]
	var noted: bool = r["blocked_noted"]
	var gap_left: float = r["gap_left"]
	var gap_set: bool = r["gap_set"]
	if u.weight_time > 0.0:
		return {}
	var pos := u.pos
	var level := u.level
	var budget := dt
	var moved := false
	var through := Vector2.INF   # where the dash it is on ends, if it cuts
	var data := u.unit_data
	while budget > 1e-9 and move_i < moves.size():
		var e: Dictionary = moves[move_i]
		var a: PlanAction = e["action"]
		if not started:
			# A gap before this move (its block was dragged along the lane):
			# stand still for it first. It is burned from this step's budget,
			# so a move that had to wait still gets its full walking time.
			if not gap_set:
				gap_left = maxf(0.0, a.delay)
				gap_set = true
			if gap_left > 1e-9:
				var burn := minf(budget, gap_left)
				gap_left -= burn
				budget -= burn
			if gap_left > 1e-9 or budget <= 1e-9:
				break
			gap_set = false
			started = true
			noted = false
			if a.card.pause:
				wait_left = clampf(a.hold, TurnPlan.MIN_HOLD, TURN_SECONDS)
			elif not bool(e["ok"]):
				events.append(CombatEvent.new(t1, CombatEvent.Phase.MOVEMENT, "%s can't get there (move skipped)" % u.display_name(), u).of(CombatEvent.BLOCKED))
				move_i += 1
				started = false
				continue
			else:
				events.append(CombatEvent.new(t1, CombatEvent.Phase.MOVEMENT, _move_text(u, e), u).of(CombatEvent.LEAP if a.card.card_type != TriggerCard.CardType.MOVE else CombatEvent.MOVE,
					a.card if a.card.card_type != TriggerCard.CardType.MOVE else null))
		if a.card.pause:
			var use := minf(budget, wait_left)
			wait_left -= use
			budget -= use
			if wait_left <= 1e-9:
				move_i += 1
				started = false
			continue
		var segs: Array = e["segments"]
		if seg_i >= segs.size():
			move_i += 1
			seg_i = 0
			seg_t = 0.0
			started = false
			continue
		var s: Dictionary = segs[seg_i]
		var dur := TurnPlan.segment_time(s, data)
		var use := minf(budget, dur - seg_t)
		seg_t += use
		budget -= use
		var f := seg_t / maxf(dur, 0.0001)
		pos = CityGeometry.segment_pos(s, f)
		level = CityGeometry.segment_level(s, f)
		moved = true
		if a.card.cuts:
			through = e["to_pos"]
		if seg_t >= dur - 1e-9:
			level = int(s["l1"])
			pos = s["to"]
			seg_i += 1
			seg_t = 0.0
	var unchanged := not moved and move_i == int(r["move_i"]) and wait_left == float(r["wait_left"])
	unchanged = unchanged and started == bool(r["started"]) and gap_left == float(r["gap_left"])
	if unchanged and gap_set == bool(r["gap_set"]):
		return {}
	return { "pos": pos, "level": level, "events": events, "through": through, "state": { "move_i": move_i, "seg_i": seg_i,
		"seg_t": seg_t, "wait_left": wait_left, "started": started, "blocked_noted": noted,
		"gap_left": gap_left, "gap_set": gap_set } }


## Whether the mover of `intent` is on a dash that goes on past `other`.
static func _slips_past(intent: Dictionary, other: Vector2, limit: float) -> bool:
	var end: Vector2 = intent["through"]
	return end != Vector2.INF and end.distance_to(other) >= limit


func _move_text(u: UnitState, e: Dictionary) -> String:
	var a: PlanAction = e["action"]
	var to_level := int(e["to_level"])
	var floors := _ms.geometry().floors_at(e["to_pos"])
	var where := ""
	if to_level > 0:
		where = " onto a roof" if to_level >= floors else " into a building"
	elif int(e["from_level"]) > 0:
		where = " down to the street"
	if a.card.jump:
		return "%s jumps (%s)%s" % [u.display_name(), a.card.card_name, where]
	if a.card.teleport:
		return "%s teleports (%s)%s" % [u.display_name(), a.card.card_name, where]
	if a.card.dash:
		return "%s dashes (%s)" % [u.display_name(), a.card.card_name]
	return "%s moves%s" % [u.display_name(), where]


## Anyone on the move who runs into an enemy Spider wire is stopped for
## TRIP_SECONDS, and the wire snaps. Fixed order, one wire per character.
func _trip_phase(t: float, events: Array[CombatEvent]) -> void:
	if _ms.wires.is_empty():
		return
	for r in _alive_runs():
		var u: UnitState = r["unit"]
		if not u.moving or u.level != 0:
			continue
		for i in _ms.wires.size():
			var w: Dictionary = _ms.wires[i]
			if int(w["team"]) != u.team and (w["pos"] as Vector2).distance_to(u.pos) <= MatchState.WIRE_RADIUS:
				_ms.wires.remove_at(i)
				u.weight_time = maxf(u.weight_time, TRIP_SECONDS)
				events.append(CombatEvent.new(t, CombatEvent.Phase.STATE, "%s trips over a Spider wire (stopped for %.0f s)" % [u.display_name(), TRIP_SECONDS],
					u).of(CombatEvent.TRIP, TriggerLibrary.placed_by("wire")))
				break


## Anyone who walks past an enemy blade trap is cut, and the trap is spent.
## Standing still never sets one off.
func _trap_phase(t: float, events: Array[CombatEvent], pending: Array) -> void:
	if _ms.traps.is_empty():
		return
	for r in _alive_runs():
		var u: UnitState = r["unit"]
		if not u.moving or u.level != 0:
			continue
		for i in _ms.traps.size():
			var b: Dictionary = _ms.traps[i]
			if int(b["team"]) != u.team and (b["pos"] as Vector2).distance_to(u.pos) <= TRAP_RADIUS:
				_ms.traps.remove_at(i)
				var owner: UnitState = _ms.teams[int(b["team"])][int(b["unit"])]
				var card := TriggerLibrary.placed_by("trap")
				pending.append({ "target": u, "damage": TRAP_DAMAGE, "effect": "" })
				events.append(CombatEvent.new(t, CombatEvent.Phase.ATTACK, "%s runs into %s's %s for %d" % [u.display_name(), owner.display_name(), card.card_name, TRAP_DAMAGE],
					owner, u, TRAP_DAMAGE).of(CombatEvent.TRAP, card))
				break


## Idaten: everyone near the line a dash took this step is cut, once per
## dash. Shields count as against any blade from where the dash comes from.
func _cut_phase(t: float, events: Array[CombatEvent], pending: Array) -> void:
	for r in _alive_runs():
		var from: Vector2 = r["cut_from"]
		if from == Vector2.INF:
			continue
		var u: UnitState = r["unit"]
		var moves: Array = r["moves"]
		var m := mini(int(r["move_i"]), moves.size() - 1)
		while m > 0 and not (moves[m]["action"] as PlanAction).card.cuts:
			m -= 1   # the step that finished the dash is already on the next move
		var card: TriggerCard = (moves[m]["action"] as PlanAction).card
		if int(r["cut_paid"]) != m:
			r["cut_paid"] = m
			r["cut"] = {}
			_reveal(u, t, events)
			if not spend(u, card, t, events):
				r["cut"] = { "none": true }
		if r["cut"].has("none"):
			continue
		for e in _ms.teams[1 - u.team]:
			var target: UnitState = e
			if target.is_bailed or target.level != u.level or r["cut"].has(target):
				continue
			if Geometry2D.get_closest_point_to_segment(target.pos, from, u.pos).distance_to(target.pos) > CUT_WIDTH:
				continue
			r["cut"][target] = true
			var mitigation := _mitigation(target, moves[m]["from_pos"], card)
			var damage := hit_damage(float(u.unit_data.attack_rating + card.power + _mark_power(target)), mitigation)
			pending.append({ "target": target, "damage": damage, "effect": "" })
			events.append(CombatEvent.new(t, CombatEvent.Phase.ATTACK, "%s hits %s with %s for %d (shields stopped %.0f)" % [u.display_name(), target.display_name(), card.card_name, damage, mitigation * DAMAGE_SCALE],
				u, target, damage).of(CombatEvent.HIT, card, roundi(mitigation * DAMAGE_SCALE)))


## What a team finds out by looking: a beacon anyone sees is gone, and a trap
## a character on watch (Look) sees is known to its squad from then on.
func _scout_phase(t: float, events: Array[CombatEvent]) -> void:
	for i in range(_ms.beacons.size() - 1, -1, -1):
		var b: Dictionary = _ms.beacons[i]
		var by := _seen_by(1 - int(b["team"]), b["pos"], false)
		if by != null:
			_ms.beacons.remove_at(i)
			events.append(CombatEvent.new(t, CombatEvent.Phase.STATE, "%s finds a Dummy Beacon and breaks it" % by.display_name(), by).of(CombatEvent.FOUND, TriggerLibrary.placed_by("beacon")))
	for b in _ms.traps:
		if bool(b["seen"]):
			continue
		var by := _seen_by(1 - int(b["team"]), b["pos"], true)
		if by != null:
			b["seen"] = true
			events.append(CombatEvent.new(t, CombatEvent.Phase.STATE, "%s spots a Switchbox: Blade" % by.display_name(), by).of(CombatEvent.FOUND, TriggerLibrary.placed_by("trap")))


## The first character of `team` that sees street spot `p` (only those on
## watch when `watching`), or null.
func _seen_by(team: int, p: Vector2, watching: bool) -> UnitState:
	for f in _ms.teams[team]:
		if (not watching or (f as UnitState).watching) and Visibility.sees_position(_ms, f, p, 0):
			return f
	return null


# --- 3. Defense ---------------------------------------------------------------

func _defense_phase(t: float, events: Array[CombatEvent]) -> void:
	for r in _runs:
		var u: UnitState = r["unit"]
		var shield := false
		var guard_blade := false
		var full := false
		var wall := false
		if not u.is_bailed:
			for e in r["acts"]:
				if t > float(e["start"]) + 1e-9 and t <= float(e["end"]) + 1e-9:
					var card: TriggerCard = (e["action"] as PlanAction).card
					if card.card_type == TriggerCard.CardType.SHIELD:
						shield = true
						full = card.full_guard
						wall = card.wall
					elif card.guard:
						guard_blade = true
		u.shield_active = shield or guard_blade
		u.full_guard = full and not u.moving
		u.wall_up = wall
		if u.cloaked and u.shield_active:
			# Camouflage and a shield can't run together: the shield shows.
			u.cloaked = false
			events.append(CombatEvent.new(t, CombatEvent.Phase.STATE, "%s's shield gives the camouflage away" % u.display_name(), u).of(CombatEvent.REVEAL))


# --- 4. Attack ----------------------------------------------------------------

## Attacks finishing in (t0, t1], fired in a fixed order (finish time, team,
## index) against the same moment. Returns the hits to apply.
func _attack_phase(t0: float, t1: float, events: Array[CombatEvent]) -> Array:
	var shots: Array = []
	for r in _alive_runs():
		for k in _finishing(r, t0, t1):
			var e: Dictionary = r["acts"][k]
			if (e["action"] as PlanAction).is_attack():
				shots.append([float(e["end"]), int(r["team"]), int(r["index"]), r, k])
	shots.sort_custom(func(a: Array, b: Array) -> bool:
		if absf(float(a[0]) - float(b[0])) > 1e-9:
			return float(a[0]) < float(b[0])
		if int(a[1]) != int(b[1]):
			return int(a[1]) < int(b[1])
		return int(a[2]) < int(b[2]))
	var pending: Array = []
	for s in shots:
		var r: Dictionary = s[3]
		r["act_done"][s[4]] = true
		var a: PlanAction = r["acts"][s[4]]["action"]
		_resolve_attack(r["unit"], a, t1, events, pending, r["locks"].get(s[4]))
	return pending


## Notes whom each homing shot being wound up could hit right now, in its
## last HOMING_SECONDS (r.locks: action index -> target).
func _track_homing(t: float) -> void:
	for r in _alive_runs():
		var acts: Array = r["acts"]
		for k in acts.size():
			var e: Dictionary = acts[k]
			var a: PlanAction = e["action"]
			if not a.card.homing or t <= float(e["start"]) or t < float(e["end"]) - HOMING_SECONDS or t > float(e["end"]):
				continue
			var u: UnitState = r["unit"]
			var target: UnitState = null
			if a.target_unit < 0:
				target = _auto_target(u, a.card)
			elif a.target_unit < _ms.teams[1 - u.team].size():
				target = _ms.teams[1 - u.team][a.target_unit]
				if target.is_bailed or not _can_hit(u, a.card, target):
					target = null
			if target != null:
				r["locks"][k] = target


## Attacking ends Bagworm and Chameleon.
func _reveal(u: UnitState, t: float, events: Array[CombatEvent]) -> void:
	if u.stealth_active or u.cloaked:
		u.stealth_active = false
		u.cloaked = false
		events.append(CombatEvent.new(t, CombatEvent.Phase.ATTACK, "%s reveals itself attacking" % u.display_name(), u).of(CombatEvent.REVEAL))


## `lock`: whom a homing shot was tracking (null: nobody).
func _resolve_attack(attacker: UnitState, a: PlanAction, t: float, events: Array[CombatEvent], pending: Array, lock: UnitState = null) -> void:
	var card := a.card
	_reveal(attacker, t, events)
	# Ibis aimed at a building: bring it down, no target needed.
	if card.demolish and a.has_point and a.target_unit < 0:
		_blast_building(attacker, card, a.point, t, events)
		return
	var enemies: Array = _ms.teams[1 - attacker.team]
	var target: UnitState = null
	if a.target_unit >= 0:
		target = enemies[a.target_unit] if a.target_unit < enemies.size() else null
	else:
		target = _auto_target(attacker, card)
		if target == null and lock != null and not lock.is_bailed:
			target = lock
		if target == null:
			events.append(CombatEvent.new(t, CombatEvent.Phase.ATTACK, "%s's %s finds no enemy in reach" % [attacker.display_name(), card.card_name], attacker).of(CombatEvent.MISS, card))
			return
	if target == null or target.is_bailed:
		events.append(CombatEvent.new(t, CombatEvent.Phase.ATTACK, "%s's %s finds no target" % [attacker.display_name(), card.card_name], attacker).of(CombatEvent.MISS, card))
		return
	var clear := target == lock or _can_hit(attacker, card, target)
	var paid := false
	if not clear and card.demolish:
		var down := _demolition(attacker, card, target)
		if not down.is_empty():
			if not spend(attacker, card, t, events):
				return
			paid = true
			_bring_down(attacker, card, down, t, events)
			clear = _can_hit(attacker, card, target)
	if not clear:
		# Says nothing about where the target is (the target isn't attached,
		# so the other side doesn't see this either).
		events.append(CombatEvent.new(t, CombatEvent.Phase.ATTACK, "%s has no shot at %s with %s" % [attacker.display_name(), target.display_name(), card.card_name], attacker).of(CombatEvent.MISS, card))
		return
	if not paid and not spend(attacker, card, t, events):
		return
	_face(attacker, target.pos)
	if card.effect == "weight" or card.effect == "mark":
		pending.append({ "target": target, "damage": 0, "effect": card.effect })
		events.append(CombatEvent.new(t, CombatEvent.Phase.ATTACK, "%s tags %s with %s" % [attacker.display_name(), target.display_name(), card.card_name], attacker, target).of(CombatEvent.TAG, card))
		return
	var raw := float(attacker.unit_data.attack_rating + card.power + (card.charge if attacker.moving else 0) + _mark_power(target))
	var mitigation := _mitigation(target, attacker.pos, card)
	var damage := hit_damage(raw, mitigation)
	pending.append({ "target": target, "damage": damage, "effect": "stagger" if card.staggers and mitigation <= 0.0 else "" })
	events.append(CombatEvent.new(t, CombatEvent.Phase.ATTACK, "%s hits %s with %s for %d (shields stopped %.0f)" % [attacker.display_name(), target.display_name(), card.card_name, damage, mitigation * DAMAGE_SCALE], attacker, target, damage).of(CombatEvent.HIT, card, roundi(mitigation * DAMAGE_SCALE)))
	if card.splash > 0.0:
		_splash(attacker, card, target, raw, t, events, pending)


## An explosive hit (Meteora, Tomahawk) also catches every other enemy on
## the target's level within `card.splash` metres of it: SPLASH_SHARE of
## the hit, shielded as a blast coming from the target's spot. Squad order,
## so it is deterministic. (The blast is physical: it lands whether or not
## the shooter's team sees whoever it catches.)
func _splash(attacker: UnitState, card: TriggerCard, target: UnitState, raw: float, t: float,
		events: Array[CombatEvent], pending: Array) -> void:
	for e in _ms.teams[target.team]:
		var other: UnitState = e
		if other == target or other.is_bailed or other.level != target.level:
			continue
		if other.pos.distance_to(target.pos) > card.splash + 1e-6:
			continue
		var damage := hit_damage(raw * SPLASH_SHARE, _mitigation(other, target.pos, card) * SPLASH_SHARE)
		pending.append({ "target": other, "damage": damage, "effect": "" })
		events.append(CombatEvent.new(t, CombatEvent.Phase.ATTACK, "%s hits %s with %s blast for %d" % [attacker.display_name(), other.display_name(), card.card_name, damage], attacker, other, damage).of(CombatEvent.SPLASH, card))


## Damage of a hit: (attack + power - what shields stop) x DAMAGE_SCALE.
static func hit_damage(raw: float, mitigation: float) -> int:
	return maxi(0, roundi((raw - mitigation) * DAMAGE_SCALE))


## A trigger going off costs the user `card.trion_use_cost` Trion (the same
## pool hits drain). Never the last point: when the user has less than the
## cost, the trigger still goes off and takes all but 1 Trion (a last-ditch
## shot, so low characters never stall a match); at 1 Trion it fizzles.
## Returns whether it goes off. The spend event carries the amount in
## `damage` (actor = target = the user).
func spend(u: UnitState, card: TriggerCard, t: float, events: Array[CombatEvent]) -> bool:
	var cost := mini(card.trion_use_cost, u.trion_hp - 1)
	if card.trion_use_cost <= 0:
		return true
	if cost <= 0:
		events.append(CombatEvent.new(t, CombatEvent.Phase.STATE, "%s is too low on Trion for %s" % [u.display_name(), card.card_name], u).of(CombatEvent.NO_TRION, card))
		return false
	u.trion_hp -= cost
	events.append(CombatEvent.new(t, CombatEvent.Phase.STATE, "%s spends %d Trion on %s" % [u.display_name(), cost, card.card_name], u, u, cost).of(CombatEvent.SPEND, card))
	return true


## Whether `attacker` can land `card` on `target` right now: in reach, the
## team sees the target, and a clear line (curved shots go around).
func _can_hit(attacker: UnitState, card: TriggerCard, target: UnitState) -> bool:
	var dist := attacker.pos.distance_to(target.pos)
	if card.card_type == TriggerCard.CardType.MELEE:
		return dist <= card.melee_reach() and target.level == attacker.level and not (card.burrows and target.moving)
	if dist > card.attack_range:
		return false
	if not Visibility.spotted(_ms, attacker.team, target):
		return false
	return card.curved or Visibility.has_los(_ms, attacker.pos, attacker.level, target.pos, target.level)


## Auto-targeting: the nearest living enemy `card` can hit from where
## `attacker` stands right now (for Ibis, also one only buildings hide that
## the team sees). Ties go to the lower squad index. Null when none.
func _auto_target(attacker: UnitState, card: TriggerCard) -> UnitState:
	var best: UnitState = null
	var best_d := INF
	for e in _ms.teams[1 - attacker.team]:
		var u: UnitState = e
		if u.is_bailed:
			continue
		var d := attacker.pos.distance_to(u.pos)
		if d >= best_d - 1e-6:
			continue
		if _can_hit(attacker, card, u) or (card.demolish and d <= card.attack_range and Visibility.spotted(_ms, attacker.team, u)):
			best = u
			best_d = d
	return best


## A demolishing shot (Ibis) whose line to `target` is blocked by buildings:
## every enterable building the 3D shot line passes through comes down
## entirely (except the one the shooter is in or on). Only at a target in
## reach that the team sees, so a collapse never gives away a hidden enemy.
## Sealed solids (towers, temples) and decks still block. Returns what would
## come down (see _in_line).
func _demolition(attacker: UnitState, card: TriggerCard, target: UnitState) -> Array:
	if attacker.pos.distance_to(target.pos) > card.attack_range:
		return []
	if not Visibility.spotted(_ms, attacker.team, target):
		return []
	return _in_line(attacker, Vector3(target.pos.x, target.level + Visibility.BODY_HEIGHT, target.pos.y))


## Ibis aimed at a building (`point` on its footprint): the shot flies at
## the middle of that building and brings down it and every other building
## in the way. Needs no target, only reach, and costs the same as any shot.
func _blast_building(attacker: UnitState, card: TriggerCard, point: Vector2, t: float, events: Array[CombatEvent]) -> void:
	var geo := _ms.geometry()
	var floors := geo.floors_at(point)
	if attacker.pos.distance_to(point) > card.attack_range:
		events.append(CombatEvent.new(t, CombatEvent.Phase.ATTACK, "%s's %s can't reach that building" % [attacker.display_name(), card.card_name], attacker).of(CombatEvent.MISS, card))
		return
	if floors <= 0:
		events.append(CombatEvent.new(t, CombatEvent.Phase.ATTACK, "%s's %s finds no building standing there" % [attacker.display_name(), card.card_name], attacker).of(CombatEvent.MISS, card))
		return
	_face(attacker, point)
	var down := _in_line(attacker, Vector3(point.x, floors * 0.5, point.y))
	if not down.is_empty():
		if spend(attacker, card, t, events):
			_bring_down(attacker, card, down, t, events)
	else:
		events.append(CombatEvent.new(t, CombatEvent.Phase.ATTACK, "%s's %s can't bring that down" % [attacker.display_name(), card.card_name], attacker).of(CombatEvent.MISS, card))


## Every enterable building the shot line from `attacker`'s eye to `pb` passes
## through (not the one the shooter is in or on), as building ids.
func _in_line(attacker: UnitState, pb: Vector3) -> Array:
	var geo := _ms.geometry()
	var pa := Vector3(attacker.pos.x, attacker.level + Visibility.EYE_HEIGHT, attacker.pos.y)
	var to := Vector2(pb.x, pb.z)
	var length := pa.distance_to(pb)
	var own := geo.rect_at(attacker.pos) if attacker.level > 0 else -1
	var ids: Array = []
	for i in geo.sight_candidates(attacker.pos, to):
		if i >= geo.rects.size() or i == own:
			continue   # only enterable buildings (the first entries of sight)
		var hit := CityBox.segment_overlap(geo.sight[i], pa, pb, Visibility.TOUCH_PAD)
		if hit.is_empty() or (float(hit["t1"]) - float(hit["t0"])) * length < Visibility.GRAZE_EPSILON:
			continue
		ids.append(_ms.building_id(i))
	return ids


## Brings down whole buildings: every box of each one in `ids`.
func _bring_down(attacker: UnitState, card: TriggerCard, ids: Array, t: float, events: Array[CombatEvent]) -> void:
	var groups := {}
	var boxes: Array = []
	var all := _ms.all_building_rects()
	for id in ids:
		for gone in _ms.destroy_building(int(id)):
			boxes.append(all[int(gone)])
			var g := int(all[int(gone)].get("group", -1))
			groups[g if g >= 0 else -2 - int(gone)] = true
	var what := "a building and brings it" if groups.size() <= 1 else "%d buildings and brings them" % groups.size()
	events.append(CombatEvent.new(t, CombatEvent.Phase.ATTACK, "%s's %s blasts through %s down" % [attacker.display_name(), card.card_name, what], attacker).of(CombatEvent.BLAST, card))
	_after_collapse(boxes, t, events)


## Everyone in or on a collapsed building (`boxes`) drops to the nearest
## open street, and any move still planned through one is called off.
func _after_collapse(boxes: Array, t: float, events: Array[CombatEvent]) -> void:
	var geo := _ms.geometry()
	var pad := CityGeometry.UNIT_RADIUS
	for r in _alive_runs():
		var u: UnitState = r["unit"]
		var caught := false
		for b in boxes:
			if CityBox.has_point(b, u.pos, pad) and u.level > 0:
				caught = true
				break
		var moves: Array = r["moves"]
		var through := false
		for mi in range(int(r["move_i"]), moves.size()):
			var segs: Array = moves[mi].get("segments", [])
			var si0 := int(r["seg_i"]) if mi == int(r["move_i"]) else 0
			for si in range(si0, segs.size()):
				var s: Dictionary = segs[si]
				if int(s["l0"]) == 0 and int(s["l1"]) == 0 and float(s["fixed"]) == 0.0:
					continue   # street walks went around it; still fine
				for b in boxes:
					if CityBox.has_point(b, s["from"], pad) or CityBox.has_point(b, s["to"], pad):
						through = true
						break
				if through:
					break
			if through:
				break
		if not caught and not through:
			continue
		# Call off the rest of the Movement lane.
		r["move_i"] = moves.size()
		r["seg_i"] = 0
		r["seg_t"] = 0.0
		r["started"] = false
		u.moving = false
		if not geo.level_ok(u.pos, u.level):
			var fix := geo.settle(u.pos, 0)
			u.pos = fix["pos"]
			u.level = fix["level"]
			events.append(CombatEvent.new(t, CombatEvent.Phase.MOVEMENT, "%s drops to the street as the building collapses" % u.display_name(), u).of(CombatEvent.BLOCKED))
		elif through:
			events.append(CombatEvent.new(t, CombatEvent.Phase.MOVEMENT, "%s's route is gone (building collapsed)" % u.display_name(), u).of(CombatEvent.BLOCKED))


## Hit chance (0..1) of `card` from `attacker` on `target` right now. Attacks
## never miss: a shot that can be taken at all (reach, sight, a clear line;
## see _can_hit) always lands, and shields and guard decide the damage.
func hit_chance(_attacker: UnitState, _target: UnitState, _card: TriggerCard) -> float:
	return 1.0


static func _mark_power(target: UnitState) -> int:
	return MARK_POWER if target.mark_time > 0.0 else 0


func _mitigation(target: UnitState, from: Vector2, card: TriggerCard) -> float:
	if card.burrows:
		return 0.0
	var defense := float(target.unit_data.defense_rating)
	if _ms.on_team_wire(target.pos, target.level, target.team):
		defense *= 1.0 + WIRE_DEF_BONUS
	if target.weight_time > 0.0:
		defense *= HEAVY_SHIELD
	if target.full_guard:
		var guard := defense * FULL_GUARD_DEF_MULT
		return guard * 0.5 if card.piercing else guard
	if card.piercing or card.flexible or not target.shield_active:
		return 0.0
	return defense * (WALL_MULT if target.wall_up else 1.0) if in_shield_arc(target, from) else 0.0


## Whether a hit coming from `from` meets `target`'s shield (its front half).
static func in_shield_arc(target: UnitState, from: Vector2) -> bool:
	var to := from - target.pos
	if to.length() < 0.0001:
		return true
	return rad_to_deg(absf(target.forward().angle_to(to))) <= SHIELD_HALF_ARC_DEG


# --- 5. Resolution ------------------------------------------------------------

func _resolution_phase(pending: Array, t: float, events: Array[CombatEvent]) -> void:
	for p in pending:
		var target: UnitState = p["target"]
		if target.is_bailed:
			continue
		if str(p.get("effect", "")) == "weight":
			if target.steady_time > 0.0:
				events.append(CombatEvent.new(t, CombatEvent.Phase.RESOLUTION, "%s shrugs the weight off" % target.display_name(), target, target).of(CombatEvent.STEADY))
				continue
			target.weight_time = WEIGHT_SECONDS
			target.steady_time = WEIGHT_SECONDS + STEADY_SECONDS
			events.append(CombatEvent.new(t, CombatEvent.Phase.RESOLUTION, "%s is weighed down — can't move for %.1f s" % [target.display_name(), WEIGHT_SECONDS], target, target).of(CombatEvent.WEIGHT))
			continue
		if str(p.get("effect", "")) == "mark":
			target.mark_time = MARK_SECONDS
			events.append(CombatEvent.new(t, CombatEvent.Phase.RESOLUTION, "%s is marked — seen through walls for %.0f s" % [target.display_name(), MARK_SECONDS], target, target).of(CombatEvent.MARK))
			continue
		var damage: int = p["damage"]
		target.trion_hp = maxi(0, target.trion_hp - damage)
		if target.trion_hp <= 0:
			target.is_bailed = true
			target.moving = false
			target.shield_active = false
			target.full_guard = false
			events.append(CombatEvent.new(t, CombatEvent.Phase.RESOLUTION, "%s bails out after %d damage (Trion 0)" % [target.display_name(), damage], target, target, damage).of(CombatEvent.BAIL))
		else:
			if str(p.get("effect", "")) == "stagger":
				_stagger(target, t, events)
			events.append(CombatEvent.new(t, CombatEvent.Phase.RESOLUTION, "%s takes %d damage (Trion %d/%d)" % [target.display_name(), damage, target.trion_hp, target.unit_data.base_trion_hp], target, target, damage).of(CombatEvent.DAMAGE))


## Raygust Throw: the attack `u` is winding up right now is lost.
func _stagger(u: UnitState, t: float, events: Array[CombatEvent]) -> void:
	for r in _runs:
		if r["unit"] != u:
			continue
		for k in r["acts"].size():
			var e: Dictionary = r["acts"][k]
			if r["act_done"].has(k) or not (e["action"] as PlanAction).is_attack() or t <= float(e["start"]) or t >= float(e["end"]):
				continue
			r["act_done"][k] = true
			events.append(CombatEvent.new(t, CombatEvent.Phase.STATE, "%s is knocked out of its attack" % u.display_name(), u).of(CombatEvent.STAGGER))
