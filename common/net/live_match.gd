class_name LiveMatch
extends Node
## A live match on the server as a battle scene plays it: fetches the match,
## keeps the live channel open (LiveClient reconnects by itself), and hands
## over turn results one at a time and in order, also those missed while the
## connection was down.
##
##   var body := await live.open()        {} when it failed (last_error)
##   live.submit(plan)                    locks in the plan for `turn`
##   var r := live.next_result()          the next turn to play back, or {}
##   live.turn_done()                     that turn was shown; plan the next
##   live.over                            the match_over message once it ended

## The server turned the plan down; the turn can be planned again.
signal submit_refused(reason: String)
## The server will not have us back (bad token, another device, old version).
signal lost(reason: String)
## A room without a second player yet: this is its code.
signal waiting(code: String)

const RETRY_SEC := 2.0
const TRIES := 5

var match_id := ""
var team := 0
var token := ""
var turn := 1
## The final message ({winner, reason, trophy_change, …}); {} while it runs.
var over: Dictionary = {}
var last_error := ""
## The opponent has locked in this turn / is connected / was seen at all.
var opponent_locked := false
var opponent_online := false
var opponent_seen := false

var _queue: Array = []
## Our plan for this turn until the server has confirmed it (it may have been
## lost with the connection: it is sent again after a reconnect).
var _unconfirmed: Dictionary = {}
var _deadline_ms := -1
var _live: LiveClient
var _backend: HttpBackend


## Fetches the match MatchSession points at and connects. Waits for the
## opponent of a room to join. Returns the server's state, {} on failure.
func open() -> Dictionary:
	match_id = MatchSession.match_id
	team = MatchSession.team
	token = MatchSession.token
	_backend = HttpBackend.new()
	_backend.server_url = MatchSession.server_url
	add_child(_backend)
	var body := {}
	var tries := 0
	while not bool(body.get("ready", false)):
		var info := await _backend.get_match(match_id, token)
		if not is_inside_tree():
			return {}
		if info.get("success", false):
			body = info["body"]
			tries = 0
		else:
			last_error = str(info.get("error", "no answer"))
			tries += 1
			if tries >= TRIES:
				return {}
		if not bool(body.get("ready", false)):
			waiting.emit(match_id)
			await get_tree().create_timer(RETRY_SEC).timeout
			if not is_inside_tree():
				return {}
	turn = int(body.get("turn", 1))
	_set_deadline(float(body.get("seconds_left", -1.0)))
	if int(body.get("winner", -1)) != -1:
		over = _over_from(body)
		return body
	_live = LiveClient.new()
	add_child(_live)
	_live.since_turn = turn
	_live.state_received.connect(_on_state)
	_live.turn_resolved.connect(func(result: Dictionary, _next: int, left: float) -> void:
		_set_deadline(left)
		_add(result))
	_live.opponent_locked.connect(func(t: int) -> void:
		if t == turn:
			opponent_locked = true)
	_live.submit_acked.connect(func(msg: Dictionary) -> void:
		if int(msg.get("turn", 0)) == turn:
			_unconfirmed = {}
		# 409 = the turn resolved without it; its result is on the way.
		if msg.has("error") and int(msg.get("code", 0)) != 409:
			submit_refused.emit(str(msg["error"])))
	_live.match_over.connect(func(msg: Dictionary) -> void: over = msg)
	_live.presence_changed.connect(func(connected: Array) -> void:
		opponent_online = bool(connected[1 - team])
		opponent_seen = opponent_seen or opponent_online)
	_live.rejected.connect(func(reason: String) -> void: lost.emit(reason))
	_live.outdated.connect(func() -> void: lost.emit("This version is too old for the server."))
	_live.open(MatchSession.live_url if MatchSession.live_url != "" else LiveClient.derive_url(MatchSession.server_url), match_id, token)
	return body


func is_connected_now() -> bool:
	return _live != null and _live.is_open()


## Seconds left on the server's clock for this turn, -1 without one.
func seconds_left() -> float:
	return maxf(0.0, (_deadline_ms - Time.get_ticks_msec()) / 1000.0) if _deadline_ms >= 0 else -1.0


func submit(plan: TurnPlan) -> void:
	_unconfirmed = PlanCodec.encode_plan(plan)
	_live.submit(turn, _unconfirmed)


func forfeit() -> void:
	_live.forfeit()


func next_result() -> Dictionary:
	while not _queue.is_empty():
		var r: Dictionary = _queue.pop_front()
		if int(r.get("turn", -1)) >= turn:
			turn = int(r["turn"])
			return r
	return {}


func turn_done() -> void:
	turn += 1
	opponent_locked = false
	_unconfirmed = {}
	if _live != null:
		_live.since_turn = turn   # a reconnect only needs what we haven't shown


func _on_state(body: Dictionary) -> void:
	_set_deadline(float(body.get("seconds_left", -1.0)))
	for r in body.get("history", []):
		_add(r)
	if int(body.get("winner", -1)) != -1 and over.is_empty():
		over = _over_from(body)
	elif int(body.get("turn", 0)) == turn and not _unconfirmed.is_empty():
		_live.submit(turn, _unconfirmed)


func _add(result: Dictionary) -> void:
	var t := int(result.get("turn", -1))
	if t >= turn and not _queue.any(func(r: Dictionary) -> bool: return int(r["turn"]) == t):
		_queue.append(result)


func _over_from(body: Dictionary) -> Dictionary:
	return { "winner": int(body["winner"]), "reason": str(body.get("end_reason", "")),
		"trophy_change": body.get("trophy_change", [0, 0]) }


func _set_deadline(left: float) -> void:
	_deadline_ms = Time.get_ticks_msec() + int(left * 1000.0) if left >= 0.0 else -1


## How the match ended and what it did to the trophies, for the result panel.
func over_text() -> String:
	var text := ""
	match str(over.get("reason", "")):
		"turn_cap":
			text = "Turn limit: decided on characters and Trion left"
		"forfeit":
			text = "Your rival surrendered" if int(over.get("winner", -1)) == team else "You surrendered"
		"afk":
			text = "Decided by inactivity"
	var change := int((over.get("trophy_change", [0, 0]) as Array)[team])
	if change != 0:
		text += ("\n" if text != "" else "") + "Trophies %+d" % change
	return text
