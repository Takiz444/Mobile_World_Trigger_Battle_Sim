extends Node
## Headless tests for bots online and the Agent Level:
##   - a search nobody answers gets a bot after bot_wait_sec, two players are
##     always paired first, a silent search gets none, and TT_BOT_WAIT_SEC < 0
##     turns bots off,
##   - everything that names the opponent says it is a bot; the bot's memory
##     and its level's workings never leave the server,
##   - a bot match runs to its end, over the network too, and goes on after a
##     server restart with the same plans the bot would have made,
##   - no rating change; coins, trophies and XP stop at their daily limits;
##     streaks and feats are for matches between players,
##   - the bot's level follows results (BotLadder),
##   - XP is granted once per match, levels pay once, old accounts start at 1.
##
## Run:
##   godot --headless --path . res://test/bot_match_test.tscn

const PORT := 18230
const URL := "http://127.0.0.1:18230"
const DIR := "user://test_bot_store"

var _failed := false
var _squad: Array = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_squad = PlanCodec.encode_squad(TriggerLibrary.sample_units())
	_test_ladder()
	_test_levels()
	_test_progress_record()
	_test_seat_filling()
	_test_labels_and_secrets()
	_test_limits()
	_test_planning_budget()
	await _test_restart()
	await _test_over_network()
	print("BOT MATCH TEST %s" % ("PASS" if not _failed else "FAIL"))
	get_tree().quit(1 if _failed else 0)


# --- Rules --------------------------------------------------------------------------

func _test_ladder() -> void:
	var d := BotLadder.fresh()
	_check(d["level"] == "easy", "everyone starts against an easy bot")
	for _i in 2:
		d = BotLadder.after(d, "easy", "win")
	_check(d["level"] == "easy", "two wins are not enough")
	d = BotLadder.after(d, "easy", "win")
	_check(d["level"] == "normal", "three wins in a row bring a stronger bot")
	d = BotLadder.after(BotLadder.after(d, "normal", "loss"), "normal", "win")
	d = BotLadder.after(d, "normal", "loss")
	_check(d["level"] == "normal", "a win between two losses keeps the level")
	d = BotLadder.after(d, "normal", "loss")
	_check(d["level"] == "easy", "two losses in a row bring a weaker one")
	d = BotLadder.after(BotLadder.after(d, "easy", "loss"), "easy", "loss")
	_check(d["level"] == "easy", "there is nothing below easy")
	_check(BotLadder.after(d, "hard", "win")["level"] == "hard" and BotLadder.after(d, "hard", "loss") == d,
		"beating a stronger bot moves up at once, losing to it costs nothing")
	_check(BotLadder.for_trophies(0)["level"] == "easy" and BotLadder.for_trophies(150)["level"] == "normal"
		and BotLadder.for_trophies(900)["level"] == "hard", "without a record, trophies decide")
	var odd: Array = [null, 5, {}, { "level": "god" }, { "level": 3, "streak": "x" }]
	_check(odd.all(func(v: Variant) -> bool: return BotLadder.clean(v) == BotLadder.fresh()), "malformed records start over")
	PracticeLevel.persist = false
	PracticeLevel.reset_for_test()
	_check(PracticeLevel.current() == "easy" and PracticeLevel.pick() == PracticeLevel.AUTO, "practice starts easy, on auto")
	for _i in 3:
		PracticeLevel.record(PracticeLevel.current(), "win")
	_check(PracticeLevel.current() == "normal", "and rises with results")
	PracticeLevel.choose("hard")
	_check(PracticeLevel.current() == "hard", "the player's pick wins over auto")


func _test_levels() -> void:
	_check(Progression.at(0) == { "level": 1, "into": 0, "need": 100 } and Progression.at(99)["level"] == 1
		and Progression.at(100) == { "level": 2, "into": 0, "need": 120 }, "level 2 at 100 XP, level 3 needs 120 more")
	var xp := 0
	for l in range(1, Progression.MAX_LEVEL):
		xp += Progression.need(l)
	_check(Progression.at(xp)["level"] == 50 and Progression.at(xp - 1)["level"] == 49 and Progression.at(xp * 9)["level"] == 50, "50 is the top")
	for l in Progression.PICKS:
		_check_quiet(ShopCatalog.items(Progression.PICKS[l]).size() > 0, "level %d picks a kind the Shop sells" % l)
	_check(range(2, 51).all(func(l: int) -> bool: return not Progression.rewards_of(l).is_empty()), "every level brings something")
	var old := MatchServer.new()._normalize_account({ "id": "x", "name": "Old", "trophies": 1200, "wins": 40 })
	_check(Progression.at(old["progress"]["xp"])["level"] == 1 and old["wallet"]["picks"] == {}, "an account from before levels starts at 1")


func _test_progress_record() -> void:
	var p := Progression.fresh()
	var got := Progression.add_match(p, "match:a", "player", "win", 2, "2026-01-01")
	_check(got["xp"] == 60 + 10 + 100 and got["levels"] == [2] and got["to"]["into"] == 70, "a first win: 60 + 2 bail-outs + 100 (%s)" % got["xp"])
	_check(Progression.add_match(p, "match:a", "player", "win", 2, "2026-01-01").is_empty() and p["xp"] == 170, "the same match never counts twice")
	_check(Progression.add_match(p, "match:b", "player", "win", 9, "2026-01-01")["xp"] == 75, "no second first win, at most three bail-outs")
	_check(Progression.add_match(p, "match:c", "bot", "loss", 0, "2026-01-01")["xp"] == 18, "a bot is worth 60%")
	var back := Progression.clean(JSON.parse_string(JSON.stringify(p)))
	_check(back["xp"] == p["xp"] and Progression.add_match(back, "match:b", "player", "win", 0, "2026-01-02").is_empty(), "the record survives storage")
	for i in 40:
		Progression.add_match(p, "bot:%d" % i, "bot", "loss", 0, "2026-01-01")
	_check(p["capped"] == Progression.CAPPED_DAILY and (p["grants"] as Dictionary).size() == Progression.GRANTS_MAX, "bot XP stops at the daily limit")
	var note := Progression.add_match(p, "bot:z", "bot", "win", 0, "2026-01-01")
	_check(note["xp"] == 0 and note["note"] != "" and Progression.add_match(p, "bot:y", "bot", "win", 0, "2026-01-02")["xp"] > 0, "and starts again the next day")
	var w := Wallet.fresh()
	Wallet.level_up(w, 3)
	Wallet.level_up(w, 3)
	_check(w["coins"] == ShopCatalog.STARTING_COINS + 50, "a level's coins are paid once")
	w = Wallet.fresh()
	Wallet.level_up(w, 3)
	_check(Wallet.pick_into(w, "skin:night_ops") != "" and Wallet.pick_into(w, "trigger:Tomahawk") == ""
		and Wallet.pick_into(w, "trigger:Senku") != "" and Wallet.has_item(w, "trigger:Tomahawk") and w["coins"] == ShopCatalog.STARTING_COINS + 50,
		"level 3: one trigger for free, of any price, and only one")
	for it in ShopCatalog.items("trigger"):
		if not Wallet.has_item(w, it["id"]):
			(w["owned"] as Array).append(it["id"])
	var before: int = w["coins"]
	Wallet.level_up(w, 6)
	_check(w["coins"] == before + 50 + Progression.PICK_COINS and w["picks"] == {}, "with nothing left to pick it pays coins")


# --- The server's seat ------------------------------------------------------------------

func _server() -> MatchServer:
	var s := MatchServer.new()
	s.persist = false
	return s


func _account(s: MatchServer, n: String) -> Dictionary:
	return s._register({ "name": n })["body"]


func _search(s: MatchServer, a: Dictionary, mode := "live") -> Dictionary:
	return s._enqueue({ "player_id": a["player_id"], "secret": a["secret"], "squad": _squad, "mode": mode })["body"]


## Makes a ticket look as if it had waited `sec`.
func _wait_for(s: MatchServer, t: Dictionary, sec: float) -> void:
	s._tickets[t["ticket"]]["queued_at"] -= sec


## A match against the bot for account `a`.
func _bot_match(s: MatchServer, a: Dictionary, mode := "live") -> Dictionary:
	var t := _search(s, a, mode)
	_wait_for(s, t, s.bot_wait_sec)
	s._run_matchmaker()
	var got: Dictionary = s._accept_ticket(t["ticket"], a["secret"])["body"]
	return s._matches[got["match_id"]]


## Plays `m` to the end with the server's stand-in plan for the player.
func _play_out(s: MatchServer, m: Dictionary, turns := 99) -> void:
	while int(m["winner"]) == -1 and turns > 0:
		turns -= 1
		s._submit(m["id"], { "token": m["tokens"][0], "turn": m["turn"],
			"plan": PlanCodec.encode_plan(MatchRunner.build_fallback_plan(m["teams"][0])) })
		s._run_bots()


func _test_seat_filling() -> void:
	var s := _server()
	var a := _account(s, "Ana")
	var t := _search(s, a)
	_check(t["status"] == "queued" and float(t["bot_in"]) > 14.0, "a search says when a bot steps in (%s s)" % t["bot_in"])
	_wait_for(s, t, 14.0)
	s._run_matchmaker()
	_check(s._tickets[t["ticket"]]["status"] == "queued", "no bot before its time")
	# A second player shows up at the last moment: they get each other.
	_wait_for(s, t, 2.0)
	var b := _account(s, "Ben")
	var tb := _search(s, b)
	_check(tb["status"] == "found" and not tb.has("bot") and s._tickets[t["ticket"]]["partner"] == tb["ticket"], "two players are paired first")
	s._cancel_ticket(tb["ticket"], b["secret"])
	s._run_matchmaker()
	var view: Dictionary = s._poll_ticket(t["ticket"], a["secret"])["body"]
	_check(view["status"] == "found" and view["bot"] == { "level": "easy", "name": "Rookie Bot" }, "nobody left: an easy bot for a new player")
	view = s._accept_ticket(t["ticket"], a["secret"])["body"]
	_check(view["status"] == "matched" and view["bot"]["level"] == "easy" and int(view["team"]) == 0, "accepting starts the match")
	var again: Dictionary = s._enqueue({ "player_id": a["player_id"], "secret": a["secret"], "squad": _squad, "mode": "live" })
	_check(again["status"] == 409 and again["body"]["active"]["bot"]["level"] == "easy", "it can be resumed, still marked as a bot match")
	# Nobody watching: no match.
	var c := _account(s, "Cat")
	t = _search(s, c)
	_wait_for(s, t, 30.0)
	s._tickets[t["ticket"]]["last_seen"] -= MatchServer.TICKET_STALE_SEC + 1.0
	s._run_matchmaker()
	_check(s._tickets[t["ticket"]]["status"] == "queued", "a silent search gets no bot")
	s._poll_ticket(t["ticket"], c["secret"])
	s._run_matchmaker()
	var count := s._matches.size()
	s._tickets[t["ticket"]]["found_at"] -= MatchServer.ACCEPT_SEC + 1.0
	s._run_matchmaker()
	_check(s._tickets[t["ticket"]]["status"] == "expired" and s._matches.size() == count, "an unconfirmed bot match never starts")
	s.bot_wait_sec = -1.0
	t = _search(s, c)
	_wait_for(s, t, 500.0)
	s._run_matchmaker()
	_check(s._tickets[t["ticket"]]["status"] == "queued" and not s._ticket_view(s._tickets[t["ticket"]]).has("bot_in"), "bots can be turned off")
	s.free()


func _test_labels_and_secrets() -> void:
	var s := _server()
	var a := _account(s, "Ana")
	var m := _bot_match(s, a)
	_play_out(s, m, 2)
	var told: Dictionary = s._get_match(m["id"], m["tokens"][0])["body"]
	_check(told["bot"] == { "seat": 1, "level": "easy", "name": "Rookie Bot" } and told["players"][1] == "BOT · Rookie Bot" and not told["ranked"],
		"the match names its bot")
	var text := JSON.stringify(told)
	_check(not text.contains("memory") and not text.contains("\"cells\"") and not text.contains(str(m["radar_key"])), "and tells nothing of how it thinks")
	_check(m["bot"]["memory"].has("turns") or m["bot"]["memory"].size() > 0, "the server keeps the bot's memory with the match")
	for team in 2:
		_check_quiet(str(m["tokens"][team]) != "", "both seats have a token")
	_check(s._get_match(m["id"], "")["body"]["bot"]["level"] == "easy", "spectators are told too")
	_play_out(s, m)
	var e: Dictionary = s._accounts[a["player_id"]]["history"][0]
	_check(e["bot"] == "easy" and e["opponent"] == "Rookie Bot" and not e["ranked"], "so does the battle log")
	s.free()


func _test_limits() -> void:
	var s := _server()
	var a := _account(s, "Ana")
	var acc: Dictionary = s._accounts[a["player_id"]]
	var rating := [acc["rating"], acc["rd"], acc["wins"]]
	var paid := 0
	var results := {}
	for i in 13:
		var m := _bot_match(s, a)
		m["history"] = [{ "turn": 1, "plans": [{}, {}], "frames": [[], []], "winner": -1 }, { "turn": 2, "plans": [{}, {}], "frames": [[], []], "winner": -1 },
			{ "turn": 3, "plans": [{}, {}], "frames": [[], []], "winner": 0 }]
		s._end_match(m, 0, "elimination")
		paid += 1 if int(m["coins"][0]) > 0 else 0
		results[m["bot"]["level"]] = int(results.get(m["bot"]["level"], 0)) + 1
	_check(paid == Wallet.FRIENDLY_DAILY, "bot wins pay coins %d times a day" % paid)
	_check(acc["trophies"] == Wallet.FRIENDLY_DAILY * Ladder.BOT_TROPHIES, "and trophies no more often (%d)" % acc["trophies"])
	_check(rating == [acc["rating"], acc["rd"], acc["wins"]], "the rating and the ranked record never move")
	_check(results == { "easy": 3, "normal": 3, "hard": 7 }, "three wins in a row bring the next level (%s)" % results)
	acc["trophies"] = Ladder.BOT_TROPHY_CAP - 4
	acc["wallet"]["friendly_count"] = 0
	for i in 2:
		s._end_match(_with_turns(_bot_match(s, a)), 0, "elimination")
	_check(acc["trophies"] == Ladder.BOT_TROPHY_CAP and Ladder.arena_index(acc["best_trophies"]) == 0, "bots never carry anyone into the first arena")
	acc["trophies"] = 800
	s._end_match(_with_turns(_bot_match(s, a)), 1, "elimination")
	_check(acc["trophies"] == 800, "a loss to a bot costs no trophies")
	var st: Dictionary = acc["stats"]
	_check(st["bot_played"] == 16 and st["bot_wins"] == 15 and st["played"] == 0 and st["best_streak"] == 0 and st["takedowns"] == 0,
		"bot matches have their own totals")
	_check(acc["badges"].keys() == ["first_sortie", "first_win"], "only the first two badges come from bots (%s)" % str(acc["badges"].keys()))
	# Leaving at once pays nothing.
	var b := _account(s, "Ben")
	var m2 := _bot_match(s, b)
	s._forfeit(m2["id"], m2["tokens"][0])
	var other: Dictionary = s._accounts[b["player_id"]]
	_check(m2["coins"] == [0, 0] and other["progress"]["xp"] == 0, "quitting at once brings neither coins nor XP")
	# XP, seen by the client once per match.
	var m3 := _with_turns(_bot_match(s, b))
	s._end_match(m3, 0, "elimination")
	var told: Dictionary = s._wallet({ "player_id": b["player_id"], "secret": b["secret"], "match_id": m3["id"] })["body"]
	_check(told["xp"]["xp"] == 136 and told["wallet"]["progress"]["level"] == 2 and told["wallet"]["coins"] == ShopCatalog.STARTING_COINS + 40 + 50,
		"the result screen gets the XP, the level and its coins (%s XP)" % told["xp"]["xp"])
	_check(told["wallet"]["rank"]["trophies"] == 15, "and the trophies")
	s.free()


func _with_turns(m: Dictionary) -> Dictionary:
	for t in 3:
		m["history"].append({ "turn": t + 1, "plans": [{}, {}], "frames": [[], []], "winner": -1 })
	return m


## One plan a frame, longest waiting first, and a bot is never late.
func _test_planning_budget() -> void:
	var s := _server()
	var matches: Array = []
	for i in 4:
		matches.append(_bot_match(s, _account(s, "P%d" % i)))
	for m in matches:
		m["submitted"] = [false, false]
	var done := func() -> int: return matches.filter(func(m: Dictionary) -> bool: return m["submitted"][1]).size()
	var steps: Array = []
	for i in 5:
		s._run_bots()
		steps.append(done.call())
	_check(steps == [1, 2, 3, 4, 4], "one bot plans per frame (%s)" % str(steps))
	var late: Dictionary = _bot_match(s, _account(s, "Late"))
	late["deadline"] = 1.0
	s._check_timeouts()
	_check(late["history"].size() == 1 and late["history"][0]["auto"] == [true, false] and late["missed"] == [1, 0], "an overdue turn still gets the bot's own plan")
	late["deadline"] = 1.0
	s._check_timeouts()
	_check(int(late["winner"]) == 1 and late["end_reason"] == "afk", "a player who left forfeits to the bot")
	s.free()


# --- Restart ----------------------------------------------------------------------------

func _test_restart() -> void:
	_wipe()
	var s1 := await _stored_server()
	var a := _account(s1, "Ana")
	var m := _bot_match(s1, a)
	_play_out(s1, m, 2)
	# The bot has planned turn 3; the server stops before the player does.
	s1._run_bots()
	var plan := JSON.stringify(PlanCodec.encode_plan(m["plans"][1]))
	s1._save()
	var id := str(m["id"])
	var token := str(m["tokens"][0])
	remove_child(s1)
	s1.free()
	var s2 := await _stored_server()
	_check(s2._matches.has(id), "a bot match is loaded again")
	var again: Dictionary = s2._matches[id]
	_check(again["bot"]["level"] == "easy" and int(again["turn"]) == int(m["turn"]) and JSON.stringify(PlanCodec.encode_plan(again["plans"][1])) == plan,
		"with its bot and the plan it had made")
	# Had the plan been lost, the bot would make the same one.
	again["plans"][1] = null
	again["submitted"][1] = false
	s2._plan_bot(again)
	_check(JSON.stringify(PlanCodec.encode_plan(again["plans"][1])) == plan, "it plans the same again from its stored memory")
	_play_out(s2, again)
	_check(int(again["winner"]) != -1 and again["tokens"][0] == token, "and the match is played to its end (%d turns)" % int(again["turn"]))
	remove_child(s2)
	s2.free()
	_wipe()


func _stored_server() -> MatchServer:
	var s := MatchServer.new()
	s.port = PORT + 10
	s.store = DirStore.new(DIR)
	add_child(s)
	await get_tree().create_timer(0.3).timeout
	s.set_process(false)
	return s


func _wipe() -> void:
	var dir := ProjectSettings.globalize_path(DIR)
	for sub in ["accounts", "tickets", "matches", "meta", ""]:
		var d := DirAccess.open(dir.path_join(sub))
		if d == null:
			continue
		for f in d.get_files():
			d.remove(f)
	DirAccess.remove_absolute(dir)


# --- Over the network ----------------------------------------------------------------------

func _test_over_network() -> void:
	var s := _server()
	s.port = PORT
	s.live_clock_scale = 0.2
	s.bot_wait_sec = 1.5
	add_child(s)
	await get_tree().create_timer(0.3).timeout
	var conn := GameConnection.new()
	add_child(conn)
	await conn.connect_to(URL)
	conn.account = (await conn.backend.register_account("Solo"))["body"]
	var seen: Array = []
	var started := Time.get_ticks_msec()
	var ticket := await conn.find_match(_squad, "live", func() -> bool: return true,
		func(t: Dictionary) -> void: seen.append(t.duplicate()))
	var took := (Time.get_ticks_msec() - started) / 1000.0
	_check(ticket.get("status") == "matched" and ticket["bot"]["level"] == "easy", "one player alone gets a match (%.1f s)" % took)
	_check(took < 6.0 and seen.any(func(t: Dictionary) -> bool: return t.has("bot_in")), "soon after the bot's time")
	var live := LiveClient.new()
	add_child(live)
	var over := [{}]
	var presence := [[]]
	var plan := PlanCodec.encode_plan(MatchRunner.build_fallback_plan(TriggerLibrary.sample_units()))
	live.state_received.connect(func(b: Dictionary) -> void:
		if int(b.get("winner", -1)) == -1:
			live.submit(int(b["turn"]), plan))
	live.turn_resolved.connect(func(_r: Dictionary, turn: int, _left: float) -> void: live.submit(turn, plan))
	live.match_over.connect(func(msg: Dictionary) -> void: over[0] = msg)
	live.presence_changed.connect(func(c: Array) -> void: presence[0] = c)
	live.open(LiveClient.derive_url(URL), str(ticket["match_id"]), str(ticket["token"]))
	var end := Time.get_ticks_msec() + 40000
	while (over[0] as Dictionary).is_empty() and Time.get_ticks_msec() < end:
		await get_tree().process_frame
	_check(not (over[0] as Dictionary).is_empty(), "the live match against the bot finishes (%s)" % str(over[0].get("reason", "?")))
	_check(presence[0] == [true, true], "the bot counts as connected")
	_check(s._matches[ticket["match_id"]]["history"].all(func(h: Dictionary) -> bool: return h["auto"] == [false, false]), "no turn had to be filled in")
	live.close()
	live.queue_free()


func _check(cond: bool, label: String) -> void:
	if cond:
		print("  ok: ", label)
	else:
		_failed = true
		printerr("  FAIL: ", label)


func _check_quiet(cond: bool, label: String) -> void:
	if not cond:
		_check(false, label)
