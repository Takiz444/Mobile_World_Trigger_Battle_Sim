extends Node
## Headless test of the portrait arena on a live server match: two arenas in
## one process, one per seat, play a whole match, one of them losing its
## connection on the way:
##   - both see their own squad at the bottom of the screen and in the "ours"
##     colour, on a compact map with the squads on opposite sides,
##   - both play back every turn once and agree on the result,
##   - no turn is filled in by the server.
##
## Run:
##   godot --headless --path . res://test/arena_online_test.tscn

const PORT := 18270

var _failed := false
var _server: MatchServer
var _arenas: Array[ArenaController] = []
var _planned := [0, 0]


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	SquadStore.persist = false
	Wallet.persist = false
	WalletClient.offline = true
	_server = MatchServer.new()
	_server.persist = false
	_server.port = PORT
	add_child(_server)
	await get_tree().create_timer(0.3).timeout
	var b := HttpBackend.new()
	b.server_url = "http://127.0.0.1:%d" % PORT
	add_child(b)
	var squad := PlanCodec.encode_squad(TriggerLibrary.sample_units())
	var made: Dictionary = (await b.create_match(squad, "live"))["body"]
	var id := str(made["match_id"])
	var joined: Dictionary = (await b.join_match(id, squad))["body"]
	var tokens := [str(made["token"]), str(joined["token"])]
	MatchSession.mode = MatchSession.Mode.ONLINE
	MatchSession.live = true
	MatchSession.live_url = ""
	MatchSession.server_url = b.server_url
	MatchSession.match_id = id
	for team in 2:
		MatchSession.team = team
		MatchSession.token = tokens[team]
		var arena: Node = load("res://levels/arena/arena.tscn").instantiate()
		get_tree().root.add_child(arena)
		_arenas.append(arena.get_node("ArenaController"))
		await _until(func() -> bool: return _arenas[team]._phase == ArenaController.Phase.PLAN, 30.0)
	var m: Dictionary = _server._matches[id]
	_check(_arenas[0]._ms.bounds().size.x <= ArenaPool.SIDE + 1, "live matches use a compact map")
	for team in 2:
		var a := _arenas[team]
		var toward := Vector2(sin(a._camera.yaw), cos(a._camera.yaw))
		var own := 0.0
		for u in a._player_states:
			own += u.pos.dot(toward)
		var mid := a._ms.bounds().get_center().dot(toward)
		_check(own / a._player_states.size() > mid, "team %d starts at the bottom of its screen" % team)
		_check(a._player_states.all(func(u: UnitState) -> bool: return u.team == team and u.pos != ArenaController.OFFBOARD), "team %d plans its own squad" % team)
	var dropped := false
	var end := Time.get_ticks_msec() + 240000
	while int(m["winner"]) == -1 and Time.get_ticks_msec() < end:
		for team in 2:
			_play(team)
		if not dropped and m["history"].size() == 1 and _arenas[1]._phase == ArenaController.Phase.WAIT:
			# Team 1 drops off right after locking in turn 2 and misses its result.
			dropped = true
			_arenas[1]._live._live._ws.close()
		await get_tree().process_frame
	_check(int(m["winner"]) != -1, "the match ends (%s after %d turns)" % [m["end_reason"], m["history"].size()])
	_check(dropped, "a client lost its connection during turn 2")
	await _until(func() -> bool: return _arenas.all(func(a: ArenaController) -> bool: return a._phase == ArenaController.Phase.OVER), 60.0)
	_check(m["history"].all(func(h: Dictionary) -> bool: return h["auto"] == [false, false]), "every turn was planned by its player")
	for team in 2:
		_check(_planned[team] == m["history"].size(), "team %d planned each turn once (%d)" % [team, _planned[team]])
		var title: String = _arenas[team]._hud._result_title.text
		_check(title == ("DRAW" if m["winner"] == MatchRunner.DRAW else ("VICTORY" if m["winner"] == team else "DEFEAT")), "team %d sees %s" % [team, title])
	print("ARENA ONLINE TEST %s" % ("PASS" if not _failed else "FAIL"))
	Engine.time_scale = 1.0
	get_tree().quit(1 if _failed else 0)


## Walks toward the middle, plays what fits and locks in, once per turn.
func _play(team: int) -> void:
	var a := _arenas[team]
	if a._phase != ArenaController.Phase.PLAN:
		return
	_planned[team] += 1
	while a._phase == ArenaController.Phase.PLAN:
		var u := a._player_states[a._active]
		ArenaRules.add_waypoint(a._plan, a._ms, u, a._active, u.pos.move_toward(a._ms.bounds().get_center(), 5.0))
		for slot in 4:
			a._play_card(slot, Vector2.INF)
		a._advance()


func _until(cond: Callable, sec: float) -> void:
	var end := Time.get_ticks_msec() + int(sec * 1000.0)
	while not cond.call() and Time.get_ticks_msec() < end:
		await get_tree().process_frame
	if not cond.call():
		_check(false, "timed out")


func _check(cond: bool, label: String) -> void:
	if cond:
		print("  ok: ", label)
	else:
		_failed = true
		printerr("  FAIL: ", label)
