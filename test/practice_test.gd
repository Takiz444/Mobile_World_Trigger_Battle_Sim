extends Node
## Headless tests for the practice server (server/practice/):
##   - no leak: what a client is told does not change when a rival it cannot
##     see moves, heals, turns or carries something else; unseen rivals have
##     no position; a rival's card is named only after it was seen in use,
##   - legality: whatever is accepted is a plan the game server would accept
##     too (PlanCodec), a refusal or a preview changes nothing, and undo gives
##     back the exact plan and hand,
##   - bot levels: easy unless asked, listed by GET /practice, anything else a 400,
##   - a match can bring its own map; a broken or walled-in one is a 400,
##   - whole matches run to a result, over HTTP too,
##   - only this computer: other sites (Origin), other host names (Host) and
##     other network addresses are refused; malformed input is a 400.
##
## Run:
##   godot --headless --path . res://test/practice_test.tscn

const PORT := 18171
const URL := "http://127.0.0.1:18171"
const PAGE := "Origin: http://localhost:5173"
const ODD_CARDS: Array[String] = ["Tomahawk", "Chameleon", "Senku"]

var _failed := false
var _server: PracticeServer


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	SquadStore.persist = false
	PracticeLevel.persist = false
	_test_no_leak()
	_test_seen_cards()
	_test_legality()
	_test_paths()
	_test_matches()
	_server = PracticeServer.new()
	_server.port = PORT
	_server.squad = TriggerLibrary.sample_units()
	add_child(_server)
	await get_tree().process_frame
	await _test_doors()
	await _test_levels()
	await _test_own_map()
	await _test_bad_input()
	await _test_match_over_http()
	print("PRACTICE TEST %s" % ("PASS" if not _failed else "FAIL"))
	get_tree().quit(1 if _failed else 0)


# --- No leak ----------------------------------------------------------------------

func _test_no_leak() -> void:
	var same := 0
	var cases := 0
	var clean := true
	for seed in range(1, 13):
		var m := PracticeMatch.new(TriggerLibrary.sample_units(), seed)
		for _t in 3:
			clean = clean and _rows_clean(m.state()["view"])
			var states := Visibility.enemy_states(m._truth, 0)
			var before := _told(m)
			var kept := PlanCodec.encode_state(m._truth)
			var loadouts: Array = []
			for e in m._truth.teams[1]:
				var u: UnitState = e
				loadouts.append(u.unit_data)
				if int(states[u]) == Visibility.State.SIGHT:
					continue
				u.trion_hp = 7
				u.facing += 1.0
				u.unit_data = _odd_unit()
				if int(states[u]) == Visibility.State.HIDDEN:
					u.pos += Vector2(0.4, 0.3)
			if Visibility.enemy_states(m._truth, 0) == states:
				cases += 1
				same += 1 if _told(m) == before else 0
			for i in loadouts.size():
				(m._truth.teams[1][i] as UnitState).unit_data = loadouts[i]
			PlanCodec.apply_state(m._truth, kept)
			var played := m.lock()
			for f in played["frames"]:
				clean = clean and _rows_clean(f["view"])
			if m.result != "":
				break
	_check(cases >= 20 and same == cases, "a rival out of sight can change without the client being told (%d of %d)" % [same, cases])
	_check(clean, "rivals out of sight come without position, health or facing, in states and in every frame")
	var m := PracticeMatch.new(TriggerLibrary.sample_units(), 987654321)
	m.id = "x"
	var told := _told(m)
	_check(not told.contains("987654321") and not told.contains("seed"), "the seed is never told")
	for e in m._ms.teams[1]:
		for slots in [(e as UnitState).unit_data.main_trigger_slots, (e as UnitState).unit_data.sub_trigger_slots]:
			for c in slots:
				_check_quiet(c == null, "the player's own copy of the match holds a rival loadout")


## Everything a client could ask for, as text.
func _told(m: PracticeMatch) -> String:
	return JSON.stringify([m.describe(), m.state()])


func _rows_clean(view: Dictionary) -> bool:
	for i in range(3, 6):
		var row: Dictionary = view["units"][i]
		if int(row["vis"]) == Visibility.State.SIGHT:
			continue
		for key in row:
			if not (key in ["vis", "ping"]):
				return false
	return (view["units"] as Array).size() == 6


func _odd_unit() -> UnitData:
	var u := TriggerLibrary.sample_units()[0]
	u.ensure_slot_arrays()
	for i in ODD_CARDS.size():
		u.main_trigger_slots[i] = TriggerLibrary.get_card(ODD_CARDS[i])
	return u


## Rivals carry cards the player's squad does not have: none is named before
## an event the player saw names it.
func _test_seen_cards() -> void:
	var early := 0
	var named := 0
	for seed in range(20, 26):
		var m := PracticeMatch.new(TriggerLibrary.sample_units(), seed)
		for e in m._truth.teams[1]:
			(e as UnitState).unit_data = _odd_unit()
		m._truth.remove_meta("bot_brain_1") if m._truth.has_meta("bot_brain_1") else null
		var texts := ""
		while m.result == "" and m.turn < 9:
			_random_draft(m, seed * 100 + m.turn)
			var frames: Array = m.lock()["frames"]
			for f in frames:
				for ev in f["events"]:
					texts += str(ev["text"]) + "\n"
				for r in f["view"]["rivals"]:
					for c in r["cards"]:
						named += 1
						early += 0 if texts.contains(c) else 1
			var told := _told(m)
			for c in ODD_CARDS:
				early += 1 if told.contains(c) and not texts.contains(c) else 0
	_check(early == 0 and named > 0, "a rival's card is told only once it was seen in use")


# --- Legality ----------------------------------------------------------------------

## Random plays: cards, paths, removals.
func _random_draft(m: PracticeMatch, seed: int, plays := 14) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var tally := { "ok": 0, "refused": 0, "changed": 0, "previews": 0, "undone": 0 }
	var b := m._ms.bounds()
	for _k in plays:
		var unit := rng.randi_range(0, 2)
		var p := b.position + Vector2(rng.randf(), rng.randf()) * b.size
		var before := _told(m)
		var preview := rng.randf() < 0.25
		var res: Dictionary
		match rng.randi_range(0, 5):
			0, 1:
				var aim := ArenaRules.Aim.new()
				if rng.randf() < 0.6:
					aim.aimed = true
					aim.point = p if rng.randf() < 0.5 else m._mine()[unit].pos + Vector2(rng.randf_range(-3, 3), rng.randf_range(-3, 3))
					aim.level = m._ms.geometry().floors_at(aim.point)
				res = m.play(unit, rng.randi_range(0, 3), aim, preview)
			2, 3, 4:
				var points: Array[Vector2] = [p]
				if rng.randf() < 0.4:
					points = [m._mine()[unit].pos.lerp(p, 0.3), p]
				res = m.walk(unit, points, rng.randf() < 0.4, preview)
			_:
				preview = false
				res = m.remove(unit, rng.randi_range(0, 1), rng.randi_range(0, 3))
		if not bool(res["ok"]) or preview:
			tally["refused" if not bool(res["ok"]) else "previews"] += 1
			tally["changed"] += 1 if _told(m) != before else 0
			continue
		tally["ok"] += 1
		# Undo now and then: everything must be as it was.
		if rng.randf() < 0.3:
			m.undo()
			tally["undone"] += 1
			tally["changed"] += 1 if _without_undo(_told(m)) != _without_undo(before) else 0
	return tally


func _without_undo(told: String) -> String:
	return told.replace("\"can_undo\":true", "").replace("\"can_undo\":false", "")


func _test_legality() -> void:
	var sum := { "ok": 0, "refused": 0, "changed": 0, "previews": 0, "undone": 0 }
	var plans := 0
	var rejected := ""
	for seed in range(40, 49):
		var m := PracticeMatch.new(TriggerLibrary.sample_units(), seed)
		while m.result == "" and m.turn <= 4:
			var t := _random_draft(m, seed * 31 + m.turn, 24)
			for k in t:
				sum[k] += t[k]
			# A path changed under a planned jump may strand it; the turn then
			# drops the jump, exactly as in the arena.
			m._plan.sanitize(m._ms, m._mine())
			var wire: Variant = JSON.parse_string(JSON.stringify(PlanCodec.encode_plan(m._plan)))
			var err := str(PlanCodec.decode_plan_checked(wire, m._squad, m._truth, m._truth.teams[0])["error"])
			plans += 1
			if err != "":
				rejected = err
			m.lock()
	_check(rejected == "", "the game server's check accepts every plan (%d plans) %s" % [plans, rejected])
	_check(int(sum["changed"]) == 0, "a refusal, a preview or an undo leaves plan and hand as they were (%s)" % str(sum))
	_check(int(sum["ok"]) > 100 and int(sum["refused"]) > 50 and int(sum["previews"]) > 50 and int(sum["undone"]) > 30, "all of them were tried")
	var m := PracticeMatch.new(TriggerLibrary.sample_units(), 5)
	var names: Array = m.state()["drafts"][0]["hand"].map(func(c: Dictionary) -> String: return c["card"])
	_check(names == ["Kogetsu", "Scorpion", "Shield", "Bagworm"] and m.state()["drafts"][0]["next"] == "Grasshopper", "the hand is dealt like the arena's")
	m.play(0, 2, ArenaRules.Aim.new())
	var d: Dictionary = m.state()["drafts"][0]
	_check(d["hand"][2]["card"] == "Grasshopper" and d["act"][0]["card"] == "Shield", "a played card is replaced by the next one")
	m.play(0, 3, ArenaRules.Aim.new())
	m.play(0, 0, ArenaRules.Aim.new())
	var late := {}
	for k in 4:
		late = m.play(0, k, ArenaRules.Aim.new())
		if not late["ok"]:
			break
	_check(not late["ok"] and late["title"] == "Not enough time" and late["sub"] != "", "a card that no longer fits is refused with the reason")


func _test_paths() -> void:
	var m := PracticeMatch.new(TriggerLibrary.sample_units(), 5)
	var b := m._ms.bounds()
	var far: Array[Vector2] = [b.position + Vector2(5, 3)]
	var res := m.walk(1, far, false)
	var d: Dictionary = m.state()["drafts"][1]
	_check(res["ok"] and absf(float(d["move_used"]) - TurnPlan.TURN_SECONDS) < 0.2 and res["title"] != "", "a spot too far away is walked towards for the whole turn")
	_check((d["path"] as Array).size() >= 2 and (d["marks"] as Array).size() == 4, "the path comes with its outline and a mark per second (%d points, %d marks, %s s)" % [d["path"].size(), d["marks"].size(), str(d["move_used"])])
	var inside: Array[Vector2] = [Vector2.ZERO]
	for r in m._ms.building_rects():
		if (r["c"] as Vector2).distance_to(m._mine()[0].pos) < 12.0:
			inside = [r["c"]]
	res = m.walk(0, inside, false)
	_check(not res["ok"] or m._ms.geometry().ground_ok((m._plan.lane(0, 0).back() as PlanAction).point), "a spot in a building is moved to the street or refused")


# --- Whole matches -------------------------------------------------------------------

func _test_matches() -> void:
	var ended := {}
	var ok := true
	for seed in range(70, 75):
		var m := PracticeMatch.new(TriggerLibrary.sample_units(), seed)
		while m.result == "":
			_autopilot(m)
			var res := m.lock()
			# The last turn stops when a squad is out.
			ok = ok and res["ok"] and (absf(float(res["frames"].back()["t"]) - TurnPlan.TURN_SECONDS) < 0.01 or m.result != "")
			for i in 3:
				var u: UnitState = m._truth.teams[0][i]
				ok = ok and int(res["frames"].back()["view"]["units"][i]["hp"]) == u.trion_hp
		ended[m.result] = int(ended.get(m.result, 0)) + 1
		var info: Dictionary = m.state()["result"]
		ok = ok and m.state()["phase"] == "over" and not m.lock()["ok"] and info["squad"].size() == 3 and m.turn <= ArenaRules.MAX_TURNS
	_check(ok, "matches run to a result, own health as in the real match (%s)" % str(ended))


## A simple player: close in on the nearest known rival and use what hits.
func _autopilot(m: PracticeMatch) -> void:
	for i in 3:
		var us := m._mine()[i]
		if us.is_bailed:
			continue
		var near := ArenaRules.nearest_known(m._rivals(), us.pos, PracticeMatch.OFFBOARD)
		if near != -1:
			var to: Array[Vector2] = [ArenaRules.known_pos(m._rivals()[near], PracticeMatch.OFFBOARD)]
			m.walk(i, to, false)
		for slot in 4:
			m.play(i, slot, ArenaRules.Aim.new())


# --- HTTP ------------------------------------------------------------------------------

func _test_doors() -> void:
	var ok := await _http("GET", "/practice", null, [PAGE])
	_check(ok["code"] == 200 and ok["body"].get("service") == "trion-practice", "a local page may ask")
	_check(ok["headers"].get("access-control-allow-origin") == "http://localhost:5173", "and is named in the CORS answer, never *")
	var none := await _http("GET", "/practice", null, [])
	_check(none["code"] == 200 and not none["headers"].has("access-control-allow-origin"), "a program without an Origin may ask too")
	var deck: Array = (await _http("GET", "/practice/cards", null, [PAGE]))["body"].get("cards", [])
	var named := {}
	for c in deck:
		named[c["name"]] = true
	_check(deck.size() == TriggerLibrary.all_cards().size() and named.size() == deck.size(), "the deck lists every trigger once")
	_check(deck.all(func(c: Dictionary) -> bool: return (c["sprite"] as Array).size() == 16 and c["fx"] != "" and c["text"] is String), "each with its picture and its effect")
	var pre := await _http("OPTIONS", "/practice/new", null, [PAGE])
	_check(pre["code"] == 204 and str(pre["headers"].get("access-control-allow-headers")) == "Content-Type", "preflight is answered")
	var before := _server._matches.size()
	for origin in ["https://example.com", "http://localhost.example.com", "http://127.0.0.1.example.com:80", "null", "file://", "http://localhost:5173@example.com"]:
		var res := await _http("POST", "/practice/new", {}, ["Origin: " + origin])
		_check(res["code"] == 403 and not res["headers"].has("access-control-allow-origin"), "origin %s is refused" % origin)
	var rebound := await _http("POST", "/practice/new", {}, ["Host: example.com:%d" % PORT])
	_check(rebound["code"] == 403, "another host name is refused")
	_check(_server._matches.size() == before, "a refused request starts no match")
	for address in IP.get_local_addresses():
		if address.contains(":") or address.begins_with("127."):
			continue
		var peer := StreamPeerTCP.new()
		peer.connect_to_host(address, PORT)
		for _k in 20:
			peer.poll()
			await get_tree().process_frame
		_check(peer.get_status() != StreamPeerTCP.STATUS_CONNECTED, "not reachable from the network")


## A small town of blocks on a 12 m grid.
func _town(half := 3.5) -> Dictionary:
	var rows: Array = []
	for x in 8:
		for z in 8:
			rows.append([6 + x * 12, 6 + z * 12, half, 3.0, 0.0, 2 + (x + z) % 5])
	return { "name": "Block Town", "area": "Centre", "credit": "made up", "size": [96, 96], "field": [32, 32, 30, 30], "buildings": rows }


func _test_own_map() -> void:
	var got: Dictionary = (await _http("POST", "/practice/new", { "map": _town() }, [PAGE]))["body"]
	_check(str(got.get("place")).begins_with("Block Town") and got["map"]["bounds"] == [32.0, 32.0, 30.0, 30.0] and got["map"]["credit"] == "made up", "a match is fought on the map it came with")
	var boxes: Array = got["map"]["buildings"]
	_check(boxes.size() >= 9 and boxes.all(func(b: Dictionary) -> bool: return fmod(float(b["c"][0]) - 6.0, 12.0) == 0.0 and b["h"] == [3.5, 3.0]), "with its buildings where they were put (%d)" % boxes.size())
	var opened := PracticeMap.open(_town())
	var ok := true
	for seed in range(200, 204):
		var m := PracticeMatch.new(TriggerLibrary.sample_units(), seed, BotLevels.EASY, opened["section"])
		while m.result == "":
			_autopilot(m)
			ok = ok and m.lock()["ok"]
	_check(ok, "matches on it run to a result")
	_check(not TokyoMap.random_section(3)["district"].begins_with("guest") and TokyoMap.add_guest({ "name": "a", "area": "b", "size": [1, 1] }) == TokyoMap.add_guest({ "name": "a", "area": "b", "size": [1, 1] }), "it never becomes one of the game's own places")
	var bad: Array = [null, [], {}, _town(5.95)]
	for change in [["size", [96]], ["size", ["a", 2]], ["field", [90, 90, 30, 30]], ["field", [0, 0, 5, 5]], ["buildings", [[1, 2, 3]]], ["buildings", [[1, 2, 3, 4, 0, 99]]], ["buildings", [[1, 2, 3, 4, 0, 1.5]]], ["buildings", "x"]]:
		var town := _town()
		town[change[0]] = change[1]
		bad.append(town)
	var codes: Array = []
	for map in bad:
		codes.append((await _http("POST", "/practice/new", { "map": map }, [PAGE]))["code"])
	_check(codes.all(func(c: int) -> bool: return c == 400), "a map that is malformed, outside the town or walled in is refused %s" % str(codes))


func _test_levels() -> void:
	var about: Dictionary = (await _http("GET", "/practice", null, [PAGE]))["body"]
	_check((about["levels"] as Array).map(func(l: Dictionary) -> String: return l["id"]) == Array(BotLevels.IDS)
		and about["level"] == BotLevels.EASY, "the levels are listed, weakest first, with the default")
	var plain: Dictionary = (await _http("POST", "/practice/new", {}, [PAGE]))["body"]
	_check(plain["level"] == BotLevels.EASY, "a request without a level gets an easy bot")
	for id in BotLevels.IDS:
		var got: Dictionary = (await _http("POST", "/practice/new", { "level": id }, [PAGE]))["body"]
		var again: Dictionary = (await _http("GET", "/practice/match?match=" + str(got["match"]), null, [PAGE]))["body"]
		var m: PracticeMatch = _server._matches[got["match"]]
		m.lock()
		_check(got["level"] == id and again["level"] == id
			and EnemyAI.brain(m._truth, 1).traits == BotBrain.new(TriggerLibrary.sample_units(), 1, m._truth, 1, BotLevels.traits(id)).traits,
			"level %s is played and reported" % id)
	var before := _server._matches.size()
	var codes: Array = []
	for bad in ["impossible", "", 2, null, ["easy"]]:
		codes.append((await _http("POST", "/practice/new", { "level": bad }, [PAGE]))["code"])
	_check(codes == [400, 400, 400, 400, 400] and _server._matches.size() == before, "an unknown level is a 400 and starts nothing (%s)" % str(codes))


func _test_bad_input() -> void:
	var match_id: String = (await _http("POST", "/practice/new", {}, [PAGE]))["body"]["match"]
	var bad: Array = [
		["/practice/play", { "unit": 3, "slot": 0 }], ["/practice/play", { "unit": 0.5, "slot": 0 }],
		["/practice/play", { "unit": 0, "slot": 4 }], ["/practice/play", { "unit": 0, "slot": "0" }],
		["/practice/play", { "unit": 0, "slot": 0, "target": 9 }], ["/practice/play", { "unit": 0, "slot": 0, "point": [1] }],
		["/practice/play", { "unit": 0, "slot": 0, "point": ["a", 2] }], ["/practice/play", { "unit": 0, "slot": 0, "point": [1e30, 2] }],
		["/practice/play", { "unit": 0, "slot": 0, "point": [1, 2], "level": -1 }],
		["/practice/walk", { "unit": 0 }], ["/practice/walk", { "unit": 0, "points": [] }],
		["/practice/walk", { "unit": 0, "points": [[1, 2, 3]] }], ["/practice/walk", { "unit": 0, "points": range(13).map(func(_i: int) -> Array: return [1, 2]) }],
		["/practice/remove", { "unit": 0, "lane": "both", "index": 0 }], ["/practice/remove", { "unit": 0, "lane": "act", "index": -1 }],
		["/practice/lock", {}], ["/practice/lock", { "turn": "1" }],
	]
	var codes := {}
	for row in bad:
		var body: Dictionary = row[1]
		body["match"] = match_id
		var res := await _http("POST", row[0], body, [PAGE])
		codes[res["code"]] = int(codes.get(res["code"], 0)) + 1
	_check(codes == { 400: bad.size() }, "malformed requests are a 400 (%s)" % str(codes))
	_check((await _http("POST", "/practice/play", { "match": "nope", "unit": 0, "slot": 0 }, [PAGE]))["code"] == 404, "an unknown match is a 404")
	_check((await _http("POST", "/practice/play", { "match": 5 }, [PAGE]))["code"] == 404, "so is a malformed one")
	_check((await _http("POST", "/practice/nothing", {}, [PAGE]))["code"] == 404, "so is an unknown path")
	_check((await _http("GET", "/practice/lock?match=%s&turn=1" % match_id, null, [PAGE]))["code"] == 405, "a GET never plays a turn")
	var off := await _http("POST", "/practice/walk", { "match": match_id, "unit": 0, "points": [[-900, 4]] }, [PAGE])
	_check(off["code"] == 200 and off["body"]["ok"] == false and off["body"]["title"] != "", "a spot off the map is refused with a reason")
	_check((await _http("GET", "/practice/match?match=" + match_id, null, [PAGE]))["body"]["state"]["turn"] == 1, "the match can be fetched again")


func _test_match_over_http() -> void:
	_server.next_seed = 71
	var info: Dictionary = (await _http("POST", "/practice/new", {}, [PAGE]))["body"]
	var key: String = info["match"]
	var st: Dictionary = info["state"]
	_check((info["map"]["buildings"] as Array).size() > 0 and str(info["map"]["credit"]).contains("OpenStreetMap"), "the map comes with its buildings and its credit")
	var m: PracticeMatch = _server._matches[key]
	var turns := 0
	while st["phase"] == "plan" and turns < 12:
		_autopilot(m)
		var res := await _http("POST", "/practice/lock", { "match": key, "turn": st["turn"] }, [PAGE])
		_check_quiet(res["code"] == 200 and ((res["body"]["frames"] as Array).size() == 21 or res["body"]["state"]["phase"] == "over"), "turn %s comes back with its frames" % str(st["turn"]))
		var again := await _http("POST", "/practice/lock", { "match": key, "turn": st["turn"] }, [PAGE])
		_check_quiet(again["code"] == 409, "a repeated lock is refused")
		st = res["body"]["state"]
		turns += 1
	_check(st["phase"] == "over" and st["result"]["outcome"] in ["win", "loss", "draw"], "a whole match over HTTP (%d turns, %s)" % [turns, str(st.get("result", {}).get("outcome"))])


func _http(method: String, path: String, body: Variant, headers: Array) -> Dictionary:
	var req := HTTPRequest.new()
	add_child(req)
	var verb: int = { "GET": HTTPClient.METHOD_GET, "POST": HTTPClient.METHOD_POST, "OPTIONS": HTTPClient.METHOD_OPTIONS }[method]
	req.request(URL + path, PackedStringArray(headers), verb, JSON.stringify(body) if body != null else "")
	var done: Array = await req.request_completed
	req.queue_free()
	var found := {}
	for h in done[2]:
		var at: int = h.find(":")
		found[h.substr(0, at).to_lower()] = h.substr(at + 1).strip_edges()
	var text: String = (done[3] as PackedByteArray).get_string_from_utf8()
	var parsed: Variant = JSON.parse_string(text) if text != "" else {}
	return { "code": int(done[1]), "headers": found, "body": parsed if parsed is Dictionary else {} }


func _check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	_failed = _failed or not ok


## For checks repeated many times: only a failure is printed.
func _check_quiet(ok: bool, what: String) -> void:
	if not ok:
		_check(false, what)
