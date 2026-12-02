extends Node
## Renders the Profile screen (battle log, favorite character, badges) with
## a sample profile and saves a PNG (visual QA; needs a window, so do NOT
## pass --headless).
##
##   godot --path . res://test/profile_shot.tscn -- <out.png> [full|new] [WxH] [--style=classic]
##
## `full` (default): a player with a season of matches; `new`: one match.

const FRAMES := 20


func _ready() -> void:
	var args: Array = Array(OS.get_cmdline_user_args()).filter(func(a: String) -> bool: return not a.begins_with("--"))
	var out: String = args[0] if args.size() > 0 else "user://profile.png"
	var which: String = args[1] if args.size() > 1 else "full"
	var size := Vector2i(1280, 720)
	if args.size() > 2 and str(args[2]).contains("x"):
		size = Vector2i(str(args[2]).get_slice("x", 0).to_int(), str(args[2]).get_slice("x", 1).to_int())
	get_window().size = size
	ProfileUI.preview = _sample(which == "new")
	var ui: Control = (load("res://ui/profile/profile.tscn") as PackedScene).instantiate()
	add_child(ui)
	for i in FRAMES:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var err := img.save_png(out)
	print("saved %s (%s) -> %d" % [out, which, err])
	get_tree().quit(0 if err == OK else 1)


func _sample(fresh: bool) -> Dictionary:
	var units := TriggerLibrary.sample_units()
	var names := ["Kage", "Mira", "Tachi"]
	for i in units.size():
		units[i].unit_name = names[i]
	var now := Time.get_unix_time_from_system()
	var results := ["win", "win", "loss", "win", "draw", "win", "loss", "win", "win", "loss"]
	var reasons := ["elimination", "turn_cap", "elimination", "forfeit", "turn_cap", "elimination", "afk",
		"elimination", "turn_cap", "elimination"]
	var history: Array = []
	var count := 1 if fresh else results.size()
	for i in count:
		var r: String = results[i]
		history.append({
			"match_id": "m%d" % i, "ended_at": now - 1800.0 * (i + 1) - 40000.0 * i,
			"mode": "live" if i % 3 != 2 else "async", "ranked": i % 2 == 0, "result": r,
			"reason": reasons[i], "turns": 3 + (i * 5) % 6, "opponent": ["Yotaro", "Hyuse", "", "Chika"][i % 4],
			"units_left": [3 - i % 3, 0] if r == "win" else [0, 1 + i % 2],
			"trophy_change": (28 if r == "win" else -24) if i % 2 == 0 and r != "draw" else 0,
			"rating_change": 12 if r == "win" else -9, "trophies": 820,
			"top_move": ["Asteroid", "Kogetsu", "Egret", "Shield"][i % 4],
			"mvp": names[i % 3] if r != "draw" else "", "takedowns": 3 if r == "win" else i % 2,
			"damage": 240 + 13 * i, "badges": (["flawless"] if i == 0 else ([] as Array)) if not fresh else ["first_sortie"],
		})
	var acc := {
		"stats": { "played": 1 if fresh else 47, "wins": 1 if fresh else 29, "best_streak": 1 if fresh else 6,
			"takedowns": 3 if fresh else 104 },
		"wins": 1 if fresh else 18, "best_trophies": 820 if not fresh else 30,
		"move_counts": { "Asteroid": 90, "Kogetsu": 61, "Egret": 40, "Shield": 33, "Bagworm": 12, "Spider": 9,
			"Lead Bullet": 5, "Ibis": 3 } if not fresh else { "Asteroid": 4 },
	}
	var have := {}
	for id in Achievements.newly_earned(acc, {}):
		have[id] = now - 86400.0 * 3
	if not fresh:
		have["flawless"] = now - 3600.0
	var chars: Array = []
	var plays := [47, 31, 16] if not fresh else [1, 1, 1]
	for i in units.size():
		chars.append({ "name": names[i], "played": plays[i], "wins": plays[i] * 3 / 5, "win_rate": 0.6,
			"takedowns": [51, 33, 20][i], "damage": [5120, 3480, 2210][i], "hits": 140 - 30 * i,
			"survived": plays[i] / 2, "mvp": [19, 9, 4][i], "unit": PlanCodec.encode_unit(units[i]) })
	var played := int(acc["stats"]["played"])
	var wins := int(acc["stats"]["wins"])
	return {
		"player_id": "p1", "name": "Osamu", "email": "osamu@example.com", "email_verified": null,
		"guest": false, "created_at": now - 86400.0 * 60, "season": 2,
		"rank": { "trophies": 820, "arena": Ladder.arena_name(820), "best_trophies": 910,
			"best_arena": Ladder.arena_name(910), "rating": 1288, "best_rating": 1342, "position": 14, "players": 312 },
		"stats": {
			"played": played, "wins": wins, "losses": played - wins - 3, "draws": 3,
			"win_rate": float(wins) / played, "streak": 2, "best_streak": int(acc["stats"]["best_streak"]),
			"ranked": { "wins": 18, "losses": 9, "draws": 1 },
			"favorite_move": "Asteroid",
			"top_moves": [{ "card": "Asteroid", "count": 90 }, { "card": "Kogetsu", "count": 61 },
				{ "card": "Egret", "count": 40 }, { "card": "Shield", "count": 33 }, { "card": "Bagworm", "count": 12 }],
			"takedowns": int(acc["stats"]["takedowns"]), "damage": 10810, "hits": 330,
			"favorite_character": chars[0], "characters": chars,
		},
		"history": history,
		"recent": { "played": history.size(), "wins": 6 if not fresh else 1, "losses": 3 if not fresh else 0,
			"draws": 1 if not fresh else 0, "win_rate": 0.6 if not fresh else 1.0 },
		"badges": Achievements.board(acc, have),
	}
