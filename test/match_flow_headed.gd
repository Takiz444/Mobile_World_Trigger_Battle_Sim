extends Node
## HEADED walk through a search nobody else answers, as a player sees it,
## against a real server in the same process, on an upright phone window:
##   Hangar -> Practice levels -> BATTLE -> search -> bot found -> splash ->
##   battle -> result with coins and XP -> Hangar at the new level
## Saves a picture of each step to `out=<dir>` and checks what they must say.
## Refuses --headless; never touches the player's save.
##
##   godot --path . res://test/match_flow_headed.tscn -- out=/abs/dir [size=390x844]

const PORT := 18250

var _out := "user://"
var _hub: HangarUI
var _server: MatchServer
var _fail := 0
var _finished := false


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("match_flow_headed must run headed")
		get_tree().quit(2)
		return
	var size := Vector2i(390, 844)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			_out = a.trim_prefix("out=")
		elif a.begins_with("size="):
			size = Vector2i(a.trim_prefix("size=").get_slice("x", 0).to_int(), a.get_slice("x", 1).to_int())
	DirAccess.make_dir_recursive_absolute(_out)
	SquadStore.persist = false
	PracticeLevel.persist = false
	Wallet.persist = false
	MatchSession.server_url = "http://127.0.0.1:%d" % PORT
	get_window().size = size
	_server = MatchServer.new()
	_server.persist = false
	_server.port = PORT
	_server.bot_wait_sec = 8.0
	add_child(_server)
	# Outlive the scene changes.
	get_tree().current_scene = null
	await get_tree().create_timer(0.3).timeout
	await _run()
	_check(_finished, "every step was reached")
	print("MATCH FLOW %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	AccountStore.clear_for(MatchSession.server_url)
	get_tree().quit(1 if _fail else 0)


func _run() -> void:
	await _open_hangar()
	await _snap("01_hangar")
	var home: HomePage = _hub._pages["home"]
	home._tabs.select(1)
	home._set_mode(1)
	await get_tree().create_timer(0.8).timeout
	await _snap("02_practice_levels")
	home._tabs.select(0)
	home._set_mode(0)
	_hub._levels.open(1)
	await _snap("03_level_list")
	_hub._levels.visible = false
	_hub.find_ranked("live", "Mika")
	await _until(func() -> bool: return _hub._queue._bot_note.text.contains("bot"), 60)
	await _snap("04_searching")
	_check(_hub._queue._bot_note.text.begins_with("A bot steps in"), "the search says when a bot steps in")
	await _until(func() -> bool: return _hub._queue._found, 120)
	await _snap("05_bot_found")
	_check(_hub._queue._bot_note.text.contains("BOT"), "the opponent is marked as a bot")
	await _until(func() -> bool: return _hub._busy, 60)
	await _snap("06_splash", 20)
	await _until(func() -> bool: return get_tree().current_scene != null and not get_tree().current_scene is HangarUI, 90)
	await get_tree().create_timer(4.0).timeout
	await _snap("07_battle")
	var m: Dictionary = _server._matches[MatchSession.match_id]
	if get_tree().current_scene.has_node("ArenaController"):
		# Two turns through the arena: a card and a path, lock in, watch.
		var ctl: ArenaController = get_tree().current_scene.get_node("ArenaController")
		for t in 2:
			await _until(func() -> bool: return ctl._phase == ArenaController.Phase.PLAN and ctl._turn == t + 1, 90)
			var u: UnitState = ctl._player_states[ctl._active]
			ctl._begin_path()
			ctl._extend_path(u.pos + Vector2.from_angle(u.facing) * 4.0, true)
			ctl._end_path()
			ctl._play_card(0, Vector2.INF)
			await _snap("07_plan%d" % (t + 1))
			while ctl._phase == ArenaController.Phase.PLAN:
				ctl._advance()
			await _until(func() -> bool: return ctl._phase == ArenaController.Phase.RESOLVE, 60)
			await get_tree().create_timer(1.5).timeout
			await _snap("07_turn%d" % (t + 1))
		await _until(func() -> bool: return ctl._phase == ArenaController.Phase.PLAN, 90)
		_check(m["history"].size() == 2 and m["history"][0]["auto"] == [false, false], "two turns were played on the server")
		_check(ctl._turn == 3 and ctl._rival == "BOT · EASY", "the arena plans turn 3 against the bot")
		ctl._on_exit_pressed()
		_check(ctl._phase == ArenaController.Phase.PLAN and int(m["winner"]) == -1, "one tap on the cross does not surrender")
	# The rest of the match, decided by the server.
	_check(m["bot"]["level"] == "easy", "a new player meets an easy bot")
	for t in range(m["history"].size(), 3):
		m["history"].append({ "turn": t + 1, "plans": [{}, {}], "frames": [[], []], "winner": -1 })
	_server._end_match(m, 0, "elimination")
	await get_tree().create_timer(7.0).timeout
	await _snap("08_result")
	get_tree().current_scene.queue_free()
	get_tree().root.content_scale_size = HangarUI.WIDE
	await _open_hangar()
	await get_tree().create_timer(2.0).timeout
	await _snap("09_hangar_after")
	_check(int(Wallet.progress["level"]) == 2 and _hub.account().has("trophies"), "the Hangar shows level 2 and the trophies")
	for id in ["shop", "loadout"]:
		_hub.go(id, {}, false)
		await _snap("10_%s" % id)
	_finished = true


func _open_hangar() -> void:
	_hub = (load("res://ui/hangar/hangar.tscn") as PackedScene).instantiate()
	get_tree().root.add_child(_hub)
	get_tree().current_scene = _hub
	await get_tree().create_timer(1.0).timeout


func _until(cond: Callable, sec: float) -> void:
	var end := Time.get_ticks_msec() + int(sec * 1000.0)
	while not cond.call() and Time.get_ticks_msec() < end:
		await get_tree().process_frame
	if not cond.call():
		_check(false, "timed out")


func _snap(id: String, frames := 6) -> void:
	for i in frames:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_out.path_join(id + ".png"))
	print("  saved ", id)


func _check(ok: bool, what: String) -> void:
	print("  %s: %s" % ["ok" if ok else "FAIL", what])
	_fail += 0 if ok else 1
