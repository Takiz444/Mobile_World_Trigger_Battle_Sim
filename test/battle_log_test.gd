extends Node
## Headless tests for the profile battle log:
##   - BattleTally credits damage, hits and bail-outs to the right character
##     (synthetic events, then whole AI-vs-AI matches on the real engine:
##     every bail-out credited exactly once, damage dealt == damage taken),
##   - Achievements (progress badges, feats, the badge board),
##   - the server records per-character stats, MVPs, badges and the last-10
##     battle log, never sends the tally to players, and keeps it all (and
##     backfills badges for older accounts) across a restart.
##
## Run:
##   godot --headless --path . res://test/battle_log_test.tscn

const PORT := 18140
const DIR := "user://test_battle_log_store"

var _failed := false
var _server: MatchServer
var _b: HttpBackend


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_tally_attribution()
	_test_tally_real_matches()
	_test_achievements()
	_wipe(DIR)
	_server = await _start_server(DirStore.new(DIR))
	_b = HttpBackend.new()
	_b.server_url = "http://127.0.0.1:%d" % PORT
	add_child(_b)
	await _test_server_battle_log()
	_stop_server(_server)
	_wipe(DIR)
	print("BATTLE LOG TEST %s" % ("PASS" if not _failed else "FAIL"))
	get_tree().quit(1 if _failed else 0)


# --- BattleTally --------------------------------------------------------------------

func _test_tally_attribution() -> void:
	var ms := MatchRunner.build_match(TriggerLibrary.sample_units(), TriggerLibrary.sample_units(), 7,
		TokyoMap.random_section(7))
	var a: UnitState = ms.teams[0][0]
	var c: UnitState = ms.teams[0][2]
	var t: UnitState = ms.teams[1][1]
	var tally := BattleTally.empty(ms)
	# One step: A tags T with Lead Bullet, A hits for 30, C hits for 50 (T
	# bails), A's third shot is skipped (T already out: no RESOLUTION event).
	t.is_bailed = true
	t.trion_hp = 0
	var A := CombatEvent.Phase.ATTACK
	var R := CombatEvent.Phase.RESOLUTION
	var events: Array[CombatEvent] = [
		CombatEvent.new(1.0, A, "tag", a, t),
		CombatEvent.new(1.0, A, "hit", a, t, 30),
		CombatEvent.new(1.0, A, "hit", c, t, 50),
		CombatEvent.new(1.0, A, "hit", a, t, 30),
		CombatEvent.new(1.0, CombatEvent.Phase.STATE, "spends", a, a, 5),
		CombatEvent.new(1.0, R, "weighed down", t, t),
		CombatEvent.new(1.0, R, "takes 30", t, t, 30),
		CombatEvent.new(1.0, R, "bails out", t, t, 50),
	]
	BattleTally.add_step(tally, ms, events)
	_check(tally[0][0] == { "damage": 30, "hits": 1, "takedowns": 0, "taken": 0 },
		"attacker who didn't finish: damage and hit, no bail-out (%s)" % str(tally[0][0]))
	_check(tally[0][2] == { "damage": 50, "hits": 1, "takedowns": 1, "taken": 0 },
		"the finishing hit gets the bail-out (%s)" % str(tally[0][2]))
	_check(int(tally[1][1]["taken"]) == 80 and int(tally[1][1]["hits"]) == 0, "target's damage taken")
	_check(BattleTally.mvp(tally, 0) == 2 and BattleTally.mvp(tally, 1) == -1, "MVP: bail-outs first; nobody when nobody hit")
	var round_trip := BattleTally.from_json(JSON.parse_string(JSON.stringify(tally)), ms)
	_check(round_trip == tally, "tally survives JSON")
	_check(BattleTally.from_json("junk", ms) == BattleTally.empty(ms), "unreadable tally -> zeroes")


func _test_tally_real_matches() -> void:
	var total_takedowns := 0
	for seed in [11, 12, 13, 14, 15, 16]:
		var ms := MatchRunner.build_match(TriggerLibrary.sample_units(), TriggerLibrary.sample_units(), seed,
			TokyoMap.random_section(seed))
		var tally := BattleTally.empty(ms)
		var turn := 1
		while MatchRunner.winner(ms) == -1 and turn <= 20:
			MatchRunner.record_turn(ms, EnemyAI.plan_for(ms, 0, turn), EnemyAI.plan_for(ms, 1, turn),
				func(n: int) -> int: return n, tally)
			turn += 1
		for team in 2:
			var takedowns := 0
			var dealt := 0
			var taken := 0
			var bailed := 0
			for i in ms.teams[team].size():
				takedowns += int(tally[team][i]["takedowns"])
				dealt += int(tally[team][i]["damage"])
			for i in ms.teams[1 - team].size():
				taken += int(tally[1 - team][i]["taken"])
				if (ms.teams[1 - team][i] as UnitState).is_bailed:
					bailed += 1
			total_takedowns += takedowns
			_check(takedowns == bailed, "seed %d team %d: %d bail-outs credited for %d enemies out" % [seed, team, takedowns, bailed])
			_check(dealt == taken, "seed %d team %d: damage dealt %d == damage taken %d" % [seed, team, dealt, taken])
	_check(total_takedowns > 0, "the AI matches had bail-outs to credit (%d)" % total_takedowns)


# --- Achievements ---------------------------------------------------------------------

func _test_achievements() -> void:
	var ids := {}
	for b in Achievements.BADGES:
		_check(not ids.has(b["id"]) and b["tier"] in Achievements.TIERS and (b.has("stat") != b.has("feat")),
			"badge %s is well formed" % b["id"])
		ids[b["id"]] = true
	var acc := { "stats": { "played": 25, "wins": 3, "best_streak": 3, "takedowns": 9 }, "wins": 1,
		"best_trophies": 320, "move_counts": { "Asteroid": 4, "Shield": 2, "Look": 3 } }
	var got := Achievements.newly_earned(acc, {})
	for id in ["first_sortie", "first_win", "ranked_debut", "veteran", "hot_streak", "b_rank"]:
		_check(id in got, "progress badge %s earned from totals" % id)
	for id in ["trion_breaker", "centurion", "flawless", "full_arsenal"]:
		_check(not (id in got), "%s not earned yet" % id)
	_check(Achievements.newly_earned(acc, { "veteran": 1.0 }).find("veteran") == -1, "earned badges aren't earned twice")
	var flawless := { "result": "win", "reason": "elimination", "turns": 3, "standing": 3, "squad_size": 3, "best_takedowns": 3 }
	var f := Achievements.newly_earned({}, {}, flawless)
	_check("flawless" in f and "blitz" in f and "one_man_squad" in f and not ("last_stand" in f), "feats from one match")
	var forfeit := flawless.duplicate()
	forfeit["reason"] = "forfeit"
	forfeit["best_takedowns"] = 0
	_check(Achievements.newly_earned({}, {}, forfeit).is_empty(), "a surrender win is no feat")
	var board := Achievements.board(acc, { "veteran": 5.0 })
	var trion: Dictionary = board.filter(func(r: Dictionary) -> bool: return r["id"] == "trion_breaker")[0]
	var vet: Dictionary = board.filter(func(r: Dictionary) -> bool: return r["id"] == "veteran")[0]
	_check(board.size() == Achievements.BADGES.size() and int(trion["progress"]) == 9 and int(trion["goal"]) == 10
		and not bool(trion["earned"]) and bool(vet["earned"]) and float(vet["earned_at"]) == 5.0, "badge board with progress")


# --- Server ---------------------------------------------------------------------------

func _test_server_battle_log() -> void:
	var host: Dictionary = (await _b.register_account("Osamu"))["body"]
	var guest: Dictionary = (await _b.register_account("Kuga"))["body"]
	var squad := PlanCodec.encode_squad(TriggerLibrary.sample_units())

	# One real match, resolved turn by turn by the server (AI plans both sides).
	var created := await _b.create_match(squad, "async", host)
	var id := str(created["body"]["match_id"])
	await _b.join_match(id, squad, guest)
	var m: Dictionary = _server._matches[id]
	var turn := 1
	while int(m["winner"]) == -1 and turn <= int(m["max_turns"]):
		m["plans"] = [EnemyAI.plan_for(m["ms"], 0, turn), EnemyAI.plan_for(m["ms"], 1, turn)]
		_server._resolve_turn(m)
		turn += 1
	_check(int(m["winner"]) != -1, "AI match finished (%s after %d turns)" % [m["end_reason"], int(m["turn"])])
	var view := await _b.get_match(id, str(created["body"]["token"]))
	_check(view.get("success", false) and not JSON.stringify(view["body"]).contains("tally")
		and not JSON.stringify(view["body"]).contains("takedowns"), "players never get the tally")

	var p := await _profile(host)
	var e: Dictionary = p["history"][0]
	var squad_rows: Array = e.get("squad", [])
	var enemies_out := 0
	for u in m["ms"].teams[1]:
		if u.is_bailed:
			enemies_out += 1
	var sum := 0
	for r in squad_rows:
		sum += int(r["takedowns"])
	_check(squad_rows.size() == 3 and sum == enemies_out and int(e["takedowns"]) == enemies_out
		and int(p["stats"]["takedowns"]) == enemies_out, "history entry: each character's bail-outs (%d)" % enemies_out)
	_check((str(e["mvp"]) != "") == (sum > 0 or int(e["damage"]) > 0), "history entry names an MVP when someone landed a hit")
	var fav: Dictionary = p["stats"]["favorite_character"]
	_check(not fav.is_empty() and int(fav["played"]) == 1 and fav.get("unit") is Dictionary
		and (fav["unit"]["main"] as Array).size() == UnitData.MAX_MAIN_SLOTS, "favorite character with its loadout")
	_check((p["stats"]["characters"] as Array).size() == 3, "every squad member has a record")
	var board: Array = p["badges"]
	_check(board.size() == Achievements.BADGES.size() and _earned(board).has("first_sortie"), "first match: First Sortie")
	_check(("first_sortie" in e["badges"]), "the history entry says which badges the match earned")
	_check(int(p["recent"]["played"]) == 1, "recent record")

	# Eleven more (the guest surrenders): the log shows the newest 10.
	for i in 11:
		var c := await _b.create_match(squad, "async", host)
		var j := await _b.join_match(str(c["body"]["match_id"]), squad, guest)
		await _b.forfeit(str(c["body"]["match_id"]), str(j["body"]["token"]))
	p = await _profile(host)
	_check((p["history"] as Array).size() == MatchServer.RECENT_MAX and int(p["stats"]["played"]) == 12
		and int(p["recent"]["played"]) == 10 and int(p["recent"]["wins"]) == 10, "battle log: the last 10 of 12 matches")
	_check(_earned(p["badges"]).has("hot_streak") and _earned(p["badges"]).has("first_win"), "streak badges")
	_check(not _earned(p["badges"]).has("flawless") or str(m["end_reason"]) != "forfeit", "surrender wins earn no feats")
	var fav_played := int(p["stats"]["favorite_character"]["played"])
	_check(fav_played == 12, "characters count every match (%d)" % fav_played)
	var earned_at := float(_earned(p["badges"])["first_sortie"])

	# Restart: everything is in the account record. Drop one account's badges
	# on disk (an account from before badges): they come back from its totals.
	_stop_server(_server)
	await get_tree().create_timer(0.3).timeout
	var path := "%s/accounts/%s.json" % [DIR, guest["player_id"]]
	var old: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	old.erase("badges")
	old.erase("characters")
	GameStore.write_atomic(path, JSON.stringify(old))
	_server = await _start_server(DirStore.new(DIR))
	var again := await _profile(host)
	_check(JSON.stringify(again["stats"]) == JSON.stringify(p["stats"])
		and float(_earned(again["badges"])["first_sortie"]) == earned_at
		and (again["history"] as Array).size() == 10, "battle log, characters and badges survive a restart")
	var g := await _profile(guest)
	_check(_earned(g["badges"]).has("first_sortie") and (g["stats"]["characters"] as Array).is_empty()
		and int(g["stats"]["played"]) == 12, "older account: badges backfilled, no characters yet")
	await get_tree().create_timer(0.2).timeout
	_server._save()
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	_check(saved.get("badges") is Dictionary and (saved["badges"] as Dictionary).has("first_sortie"),
		"backfilled badges are written back")


func _profile(acc: Dictionary) -> Dictionary:
	var res := await _b.profile(str(acc["player_id"]), str(acc["secret"]))
	return res.get("body", {}) if res.get("success", false) else {}


static func _earned(board: Array) -> Dictionary:
	var out := {}
	for b in board:
		if bool(b["earned"]):
			out[b["id"]] = b["earned_at"]
	return out


# --- Helpers -----------------------------------------------------------------------

func _start_server(store: GameStore) -> MatchServer:
	var s := MatchServer.new()
	s.store = store
	s.port = PORT
	s.password_iterations = 2000
	add_child(s)
	await _wait(func() -> bool: return s._http._tcp.is_listening(), 5.0)
	return s


func _stop_server(s: MatchServer) -> void:
	remove_child(s)
	s.queue_free()


func _wait(cond: Callable, timeout_sec: float) -> void:
	var end := Time.get_ticks_msec() + int(timeout_sec * 1000.0)
	while not cond.call() and Time.get_ticks_msec() < end:
		await get_tree().process_frame


func _wipe(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	for kind in GameStore.KINDS:
		var dir := "%s/%s" % [path, kind]
		for f in DirAccess.get_files_at(dir):
			DirAccess.remove_absolute("%s/%s" % [dir, f])
		DirAccess.remove_absolute(dir)
	DirAccess.remove_absolute(path)


func _check(cond: bool, label: String) -> void:
	if cond:
		print("  ok: ", label)
	else:
		_failed = true
		printerr("  FAIL: ", label)
