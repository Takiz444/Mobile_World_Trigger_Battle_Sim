class_name BattleTally
extends RefCounted
## Per-character combat totals for one match (the battle log): damage dealt,
## hits landed, bail-outs forced, damage taken. Built from the full,
## unfiltered resolution events, so only the side that holds the true match
## state keeps one (the server; local matches on their hidden copy). A tally
## is plain JSON-ready data so it is stored with the match:
##   [team][unit index] -> {damage, hits, takedowns, taken}
##
## Attribution: the engine fires every attack in a step and then applies the
## hits in the same order (TurnEngine.step: _attack_phase, then
## _resolution_phase), one RESOLUTION event per applied hit. Hits on a target
## that already bailed out this step are skipped without an event, and those
## are always the last ones queued against it. So a per-target queue of
## attackers, reset every step, says whose hit each RESOLUTION event is.

const KEYS: Array[String] = ["damage", "hits", "takedowns", "taken"]


## An all-zero tally for the squads in `ms`.
static func empty(ms: MatchState) -> Array:
	var out: Array = []
	for team in 2:
		var rows: Array = []
		for _u in ms.teams[team]:
			rows.append(_row())
		out.append(rows)
	return out


## Adds one engine step's events (TurnEngine.step) to `tally`.
static func add_step(tally: Array, ms: MatchState, events: Array[CombatEvent]) -> void:
	var queues := {}      # target UnitState -> attackers, in hit order
	var last_hit := {}    # target UnitState -> attacker of its last applied hit
	for ev in events:
		if ev.actor == null or ev.target == null:
			continue
		if ev.phase == CombatEvent.Phase.ATTACK and ev.actor.team != ev.target.team:
			# A hit or a Lead Bullet tag: either becomes one pending hit.
			if not queues.has(ev.target):
				queues[ev.target] = []
			queues[ev.target].append(ev.actor)
		elif ev.phase == CombatEvent.Phase.RESOLUTION and ev.actor == ev.target:
			var q: Array = queues.get(ev.target, [])
			if q.is_empty():
				continue
			var attacker: UnitState = q.pop_front()
			var a := _row_of(tally, ms, attacker)
			var t := _row_of(tally, ms, ev.target)
			if a.is_empty() or t.is_empty() or ev.damage <= 0:
				continue   # a Lead Bullet tag, or a hit the shields stopped
			a["damage"] = int(a["damage"]) + ev.damage
			a["hits"] = int(a["hits"]) + 1
			t["taken"] = int(t["taken"]) + ev.damage
			last_hit[ev.target] = attacker
	# Hits stop applying once a target bails out, so whoever landed the last
	# one on a target that is out now forced the bail-out (a target already
	# out before this step takes no hits, so it is never in last_hit).
	for target in last_hit:
		if (target as UnitState).is_bailed:
			var a := _row_of(tally, ms, last_hit[target])
			a["takedowns"] = int(a["takedowns"]) + 1


## A stored tally checked and fixed up (JSON numbers, missing rows), sized
## to the squads in `ms`.
static func from_json(v: Variant, ms: MatchState) -> Array:
	var out := empty(ms)
	if not (v is Array):
		return out
	for team in mini(2, (v as Array).size()):
		var rows: Variant = v[team]
		if not (rows is Array):
			continue
		for i in mini((out[team] as Array).size(), (rows as Array).size()):
			var src: Variant = rows[i]
			if src is Dictionary:
				for key in KEYS:
					out[team][i][key] = maxi(0, int(src.get(key, 0)))
	return out


## The character of `team` who did most this match: bail-outs, then damage,
## then hits (earlier squad slot on a tie). -1 when nobody landed anything.
static func mvp(tally: Array, team: int) -> int:
	var best := -1
	var rows: Array = tally[team] if team < tally.size() else []
	for i in rows.size():
		var r: Dictionary = rows[i]
		if int(r["hits"]) == 0 and int(r["takedowns"]) == 0:
			continue
		if best == -1 or _better(r, rows[best]):
			best = i
	return best


static func _better(a: Dictionary, b: Dictionary) -> bool:
	if int(a["takedowns"]) != int(b["takedowns"]):
		return int(a["takedowns"]) > int(b["takedowns"])
	if int(a["damage"]) != int(b["damage"]):
		return int(a["damage"]) > int(b["damage"])
	return int(a["hits"]) > int(b["hits"])


static func _row() -> Dictionary:
	var r := {}
	for key in KEYS:
		r[key] = 0
	return r


static func _row_of(tally: Array, ms: MatchState, u: UnitState) -> Dictionary:
	if u.team < 0 or u.team > 1 or u.team >= tally.size():
		return {}
	var i: int = (ms.teams[u.team] as Array).find(u)
	if i < 0 or i >= (tally[u.team] as Array).size():
		return {}
	return tally[u.team][i]
