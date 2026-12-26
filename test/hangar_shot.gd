extends Node
## Renders Hangar pages (Shop tabs, Loadout with locked triggers, Squad) with
## a sample wallet and saves PNGs (visual QA; needs a window, so do NOT pass
## --headless). Never touches the player's save.
##
##   godot --path . res://test/hangar_shot.tscn -- <out_dir> [WxH]

const FRAMES := 30


func _ready() -> void:
	var args: Array = Array(OS.get_cmdline_user_args()).filter(func(a: String) -> bool: return not a.begins_with("--"))
	var out: String = args[0] if args.size() > 0 else "user://"
	var size := Vector2i(1280, 720)
	if args.size() > 1 and str(args[1]).contains("x"):
		size = Vector2i(str(args[1]).get_slice("x", 0).to_int(), str(args[1]).get_slice("x", 1).to_int())
	get_window().size = size
	SquadStore.persist = false
	PracticeLevel.persist = false
	Wallet.persist = false
	WalletClient.offline = true   # and never claim coins from a real server
	HangarUI.offline = true
	Wallet.apply({ "coins": 1840, "earned": 2310, "icon": "black_cat",
		"owned": ["trigger:Lightning", "skin:frost_operator", "icon:black_cat"] })
	var hub: HangarUI = (load("res://ui/hangar/hangar.tscn") as PackedScene).instantiate()
	add_child(hub)
	var shots := [
		["shop_triggers", "shop", { "tab": "trigger", "item": "trigger:Tomahawk" }],
		["shop_skins", "shop", { "tab": "skin", "item": "skin:golden_trion" }],
		["shop_icons", "shop", { "tab": "icon", "item": "icon:drone" }],
		["loadout", "loadout", {}],
		["squad", "squad", {}],
	]
	var failed := false
	for s in shots:
		hub.go(s[1], s[2], false)
		for i in FRAMES:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var path := out.path_join("%s.png" % s[0])
		var err := get_viewport().get_texture().get_image().save_png(path)
		failed = failed or err != OK
		print("saved %s -> %d" % [path, err])
	Wallet._listeners.clear()
	get_tree().quit(1 if failed else 0)
