extends Node
## Pictures and films of the card collection (CardDeck, FoilCard) for visual
## QA (needs a window, so do NOT pass --headless; the window is the picture):
##   godot --path . --resolution 390x844 res://test/deck_shot.tscn -- out=/dir [name=phone] [cards=Kogetsu,Viper]
##   godot --path . --resolution 390x844 --fixed-fps 30 --write-movie /abs/film.avi res://test/deck_shot.tscn -- mode=film
##
## (the film takes the project's window size: put 390x844 in a local override.cfg)
##
## mode=shots  the deck, then each of `cards` at three tilts
## mode=film   the deck scrolls, a card is tapped, turned by a finger, flicked on
## mode=hangar the deck opened from the Hangar's menu
## mode=board  the landscape board's Cards button, and the deck over it
## mode=arena  the arena's deck button, and the deck open over the match

const TILTS := { "left": Vector2(-0.42, 0.1), "flat": Vector2(0.02, 0.0), "right": Vector2(0.4, -0.22) }

var _opt := { "out": "user://deck_shot", "mode": "shots", "name": "phone", "cards": "Kogetsu,Viper,Shield,Teleporter" }


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("deck_shot must run headed")
		get_tree().quit(2)
		return
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		if kv.size() == 2:
			_opt[kv[0]] = kv[1]
	DirAccess.make_dir_recursive_absolute(_opt["out"])
	SquadStore.persist = false
	PracticeLevel.persist = false
	Wallet.persist = false
	WalletClient.offline = true
	HangarUI.offline = true
	SquadStore.reset_to_defaults()
	Wallet.apply({ "coins": 1840, "earned": 2310, "owned": ["trigger:Lightning", "trigger:Senku", "trigger:Thruster"] })
	await get_tree().process_frame
	var size := get_window().size
	get_tree().root.content_scale_size = Vector2i(390, 844) if size.y > size.x else Vector2i(1280, 720)
	match str(_opt["mode"]):
		"film":
			await _film()
		"hangar":
			await _hangar()
		"board":
			await _board()
		"arena":
			await _arena()
		_:
			await _shots()
	get_tree().quit()


func _save(nm: String, frames := 6) -> void:
	for i in frames:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(str(_opt["out"]).path_join("%s_%s.png" % [_opt["name"], nm]))
	print("saved ", nm)


func _shots() -> void:
	var deck := CardDeck.open(self, SquadStore.get_squad())
	await _save("deck", 12)
	deck.show_kind(2)
	await _save("deck_guns")
	deck.show_kind(0)
	for nm in str(_opt["cards"]).split(","):
		for i in deck.shown.size():
			if deck.shown[i].card_name == nm:
				deck.inspect(i)
		for t in TILTS:
			deck._foil.pinned = TILTS[t]
			await _save("%s_%s" % [deck.shown[deck.index].id, t])


func _hangar() -> void:
	var hangar := load("res://ui/hangar/hangar.tscn").instantiate() as HangarUI
	add_child(hangar)
	await _save("hangar_menu", 20)
	(hangar._nav_buttons["cards"] as Button).pressed.emit()
	await _save("hangar_deck", 12)


func _arena() -> void:
	MatchSession.local_seed = 5
	var arena: Node = load("res://levels/arena/arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	await _save("arena_button", 60)
	(arena.get("_hud") as ArenaHUD).deck_pressed.emit()
	await _save("arena_deck", 12)


func _board() -> void:
	MatchSession.local_seed = 5
	var board: Node = load("res://levels/board/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(board)
	await _save("board_button", 60)
	(board.find_child("CardsButton", true, false) as Button).pressed.emit()
	await _save("board_deck", 12)


# --- Film --------------------------------------------------------------------------

func _wait(seconds: float) -> void:
	var t := 0.0
	while t < seconds:
		await get_tree().process_frame
		t += get_process_delta_time()


func _film() -> void:
	var deck := CardDeck.open(self, SquadStore.get_squad())
	await _wait(0.7)
	var tw := create_tween()
	tw.tween_property(deck._scroll, "scroll_vertical", 260, 0.9).set_trans(Tween.TRANS_SINE)
	await tw.finished
	tw = create_tween()
	tw.tween_property(deck._scroll, "scroll_vertical", 0, 0.5).set_trans(Tween.TRANS_SINE)
	await tw.finished
	deck.inspect(0, 1)
	await _wait(1.0)
	await _finger(deck._foil, 2.2)
	await _wait(0.5)
	for i in deck.shown.size():
		if deck.shown[i].card_name == "Hound":
			deck.inspect(i - 1, 1)
	await _wait(0.9)
	deck.turn(1)
	await _finger(deck._foil, 1.3)
	await _wait(0.6)


## A finger drawing a loop over the card for `seconds`.
func _finger(foil: FoilCard, seconds: float) -> void:
	var t := 0.0
	while t < seconds:
		var a := t / seconds * TAU * 1.5
		foil._touch = foil.size * 0.5 + Vector2(sin(a) * 130.0, sin(a * 0.6 + 0.4) * 130.0) * minf(1.0, t * 4.0)
		await get_tree().process_frame
		t += get_process_delta_time()
	foil._touch = Vector2.INF
