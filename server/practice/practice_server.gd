class_name PracticeServer
extends Node
## A small server for playing against the bot from another program on the same
## computer (a web page, a test). It only passes requests to PracticeMatch;
## all rules are the game's own.
##
## It is not the game's backend: no accounts, no storage, no players from
## outside. MatchServer does not use it, and it must stay on this computer:
##   - it listens on 127.0.0.1 only,
##   - a request naming another site (Origin) or another host name (Host) is
##     refused, so no web page but a local one can reach it.
##
## Run (or tools/practice.sh, which finds Godot first):
##   godot --headless --path . res://server/practice/practice_server.tscn
## TT_PRACTICE_PORT changes the port, TT_PRACTICE_SQUAD=starter plays the
## starter squad instead of the one saved in the Hangar, TT_PRACTICE_SEED
## fixes the first match.
##
## TT_PRACTICE_LEVEL sets the bot's level when a request names none.
##
## GET  /practice           {service, version, levels: [{id, name, pitch}], level}
## GET  /practice/cards     {cards}: every trigger, with its numbers and picture
## POST /practice/new       {level?: "easy" | "normal" | "hard"}
##                          a fresh match; without a level an easy bot. The
##                          answer and GET /practice/match say which: "level"
##                          map?: a place to fight in (PracticeMap); without
##                          one, somewhere in Tokyo
## GET  /practice/match     ?match=                      the same match again
## POST /practice/play      {match, unit, slot, target | point, level, preview}
## POST /practice/walk      {match, unit, points, extend, preview}
## POST /practice/remove    {match, unit, lane: "move" | "act", index}
## POST /practice/undo      {match}
## POST /practice/lock      {match, turn}
## A play the rules refuse is a normal answer: {ok: false, title, sub}.

const DEFAULT_PORT := 8091
const VERSION := 1
const BIND := "127.0.0.1"
## Matches kept at once; the one used longest ago goes first.
const MAX_MATCHES := 8

var port := DEFAULT_PORT
## Seed of the next match, or -1 for a random one.
var next_seed := -1
var squad: Array[UnitData] = []
## The bot's level when a request names none.
var default_level := BotLevels.EASY

var _http := HttpServer.new()
var _matches := {}        # id -> PracticeMatch, oldest first
var _origin_ok := RegEx.create_from_string("^https?://(localhost|127\\.0\\.0\\.1|\\[::1\\])(:[0-9]{1,5})?$")
var _host_ok := RegEx.create_from_string("^(localhost|127\\.0\\.0\\.1|\\[::1\\])(:[0-9]{1,5})?$")


func _ready() -> void:
	if OS.get_environment("TT_PRACTICE_PORT").is_valid_int():
		port = int(OS.get_environment("TT_PRACTICE_PORT"))
	if OS.get_environment("TT_PRACTICE_SEED").is_valid_int():
		next_seed = int(OS.get_environment("TT_PRACTICE_SEED"))
	default_level = BotLevels.clean(OS.get_environment("TT_PRACTICE_LEVEL"), default_level)
	if squad.is_empty():
		squad = TriggerLibrary.sample_units() if OS.get_environment("TT_PRACTICE_SQUAD") == "starter" else SquadStore.get_squad()
	for u in squad:
		u.ensure_slot_arrays()
	Engine.max_fps = 60
	_http.allowed_methods = ["GET", "POST", "OPTIONS"]
	if not _http.start(port, _handle, BIND):
		push_error("practice server could not listen on %s:%d (already running? set TT_PRACTICE_PORT)" % [BIND, port])
		get_tree().quit(1)
		return
	print("Practice server ready on http://%s:%d (this computer only). Ctrl+C stops it." % [BIND, port])


func _process(_delta: float) -> void:
	_http.poll()


func _exit_tree() -> void:
	_http.stop()


func _handle(method: String, path: String, body: Dictionary, ctx: Dictionary) -> Dictionary:
	var headers: Dictionary = ctx["headers"]
	var origin := str(headers.get("origin", ""))
	if _host_ok.search(str(headers.get("host", ""))) == null or (origin != "" and _origin_ok.search(origin) == null):
		return _error(403, "only pages on this computer may use the practice server")
	var out := { "status": 204, "body": {} } if method == "OPTIONS" else _route(method, path, body)
	if origin != "":
		out["headers"] = { "Access-Control-Allow-Origin": origin, "Vary": "Origin",
			"Access-Control-Allow-Methods": "GET, POST", "Access-Control-Allow-Headers": "Content-Type" }
	return out


func _route(method: String, path: String, body: Dictionary) -> Dictionary:
	if method == "GET" and path == "/practice":
		return _ok({ "service": "trion-practice", "version": VERSION, "level": default_level,
			"levels": BotLevels.IDS.map(func(id: String) -> Dictionary:
				return { "id": id, "name": BotLevels.LEVELS[id]["name"], "pitch": BotLevels.LEVELS[id]["pitch"] }) })
	if method == "GET" and path == "/practice/cards":
		return _ok({ "cards": PracticeMatch.library() })
	if method == "POST" and path == "/practice/new":
		if body.has("level") and not BotLevels.is_level(body["level"]):
			return _error(400, "level must be one of: %s" % ", ".join(BotLevels.IDS))
		var section := {}
		if body.has("map"):
			var opened := PracticeMap.open(body["map"])
			if opened.has("error"):
				return _error(400, opened["error"])
			section = opened["section"]
		return _ok(_new_match(BotLevels.clean(body.get("level"), default_level), section))
	if not (path in ["/practice/match", "/practice/play", "/practice/walk", "/practice/remove", "/practice/undo", "/practice/lock"]):
		return _error(404, "not found")
	if (method == "GET") != (path == "/practice/match"):
		return _error(405, "method not allowed")
	var key: Variant = body.get("match")
	if not (key is String) or not _matches.has(key):
		return _error(404, "no such match")
	var m: PracticeMatch = _matches[key]
	_matches.erase(key)
	_matches[key] = m   # used last
	match path:
		"/practice/match":
			var all := m.describe()
			all["state"] = m.state()
			return _ok(all)
		"/practice/undo":
			return _ok(m.undo())
		"/practice/lock":
			# A repeated request must not play the next turn unplanned.
			if not PlanCodec._in_range(body.get("turn"), 1, ArenaRules.MAX_TURNS):
				return _error(400, "malformed turn")
			if int(body["turn"]) != m.turn or m.result != "":
				return _error(409, "that turn has been played")
			return _ok(m.lock())
	if not PlanCodec._in_range(body.get("unit"), 0, PracticeMatch.SQUAD - 1):
		return _error(400, "malformed unit")
	var unit := int(body["unit"])
	var preview: bool = body.get("preview") is bool and body["preview"]
	match path:
		"/practice/play":
			if not PlanCodec._in_range(body.get("slot"), 0, ArenaRules.HAND_SIZE - 1):
				return _error(400, "malformed slot")
			var aim := ArenaRules.Aim.new()
			if body.has("target"):
				if not PlanCodec._in_range(body["target"], 0, PracticeMatch.SQUAD - 1):
					return _error(400, "malformed target")
				aim.aimed = true
				aim.target = int(body["target"])
				if not m.knows_rival(aim.target):
					return _ok({ "ok": false, "title": "That rival isn't on the map", "sub": "Out, or hidden from sight and radar" })
			if body.has("point"):
				var p: Variant = _point(body["point"])
				if p == null or not PlanCodec._in_range(body.get("level", 0), 0, PlanCodec.MAX_TARGET_FLOOR):
					return _error(400, "malformed point")
				aim.aimed = true
				aim.point = p
				aim.level = int(body.get("level", 0))
			return _ok(m.play(unit, int(body["slot"]), aim, preview))
		"/practice/walk":
			var list: Variant = body.get("points")
			if not (list is Array) or (list as Array).is_empty() or (list as Array).size() > PracticeMatch.MAX_POINTS:
				return _error(400, "malformed points")
			var points: Array[Vector2] = []
			for item in list:
				var p: Variant = _point(item)
				if p == null:
					return _error(400, "malformed points")
				points.append(p)
			return _ok(m.walk(unit, points, body.get("extend") is bool and body["extend"], preview))
	var lane: Variant = body.get("lane")
	if not (lane is String and lane in ["move", "act"]) or not PlanCodec._in_range(body.get("index"), 0, TurnPlan.MAX_ACTIONS - 1):
		return _error(400, "malformed block")
	return _ok(m.remove(unit, TurnPlan.MOVE_LANE if lane == "move" else TurnPlan.ACT_LANE, int(body["index"])))


func _new_match(level: String, section := {}) -> Dictionary:
	var seed := next_seed if next_seed >= 0 else randi() & 0x7FFFFFFF
	next_seed = -1
	var m := PracticeMatch.new(squad, seed, level, section)
	m.id = Crypto.new().generate_random_bytes(12).hex_encode()
	_matches[m.id] = m
	while _matches.size() > MAX_MATCHES:
		_matches.erase(_matches.keys()[0])
	var out := m.describe()
	out["state"] = m.state()
	return out


## [x, z] as a Vector2, or null.
static func _point(v: Variant) -> Variant:
	if not (v is Array) or (v as Array).size() != 2 or not PlanCodec._finite_number(v[0]) or not PlanCodec._finite_number(v[1]):
		return null
	return Vector2(float(v[0]), float(v[1]))


static func _ok(body: Dictionary) -> Dictionary:
	return { "status": 200, "body": body }


static func _error(status: int, message: String) -> Dictionary:
	return { "status": status, "body": { "error": message } }
