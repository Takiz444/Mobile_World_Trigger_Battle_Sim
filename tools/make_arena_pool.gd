extends SceneTree
## Writes the battlefields of common/map/arena_pool.gd. Finding one takes up
## to a second or two (TokyoMap.arena_section), too long for a server that
## runs other matches meanwhile, so they are found ahead of time. Run again
## after the city data or the section rules change:
##
##   godot --headless --path . -s res://tools/make_arena_pool.gd -- count=300

const OUT := "res://common/map/arena_pool.gd"


func _init() -> void:
	var count := 300
	for a in OS.get_cmdline_user_args():
		if a.begins_with("count="):
			count = a.trim_prefix("count=").to_int()
	var rows: Array[String] = []
	var seen := {}
	var seed := 0
	while rows.size() < count and seed < count * 4:
		seed += 1
		var s := TokyoMap.arena_section(seed)
		if s.is_empty() or TokyoMap.open_share(s) < TokyoMap.ARENA_OPEN_SHARE:
			continue
		var r: Rect2i = s["rect"]
		var key := "%s %d %d" % [s["district"], r.position.x / 4, r.position.y / 4]
		if seen.has(key):
			continue
		seen[key] = true
		rows.append("\t[\"%s\", %d, %d]," % [s["district"], r.position.x, r.position.y])
	var f := FileAccess.open(OUT, FileAccess.WRITE)
	f.store_string("""class_name ArenaPool
extends RefCounted
## Compact square battlefields for live matches and the portrait arena, found
## ahead of time by tools/make_arena_pool.gd (do not edit by hand).

const SIDE := %d
## [district, x, z]
const SPOTS: Array[Array] = [
%s
]


## A battlefield section for `seed`; {} if the city data no longer has it.
static func pick(seed: int) -> Dictionary:
	var at: Array = SPOTS[absi(hash([seed, \"arena pool\"])) %% SPOTS.size()]
	var s := { \"district\": str(at[0]), \"rect\": Rect2i(int(at[1]), int(at[2]), SIDE, SIDE) }
	return s if TokyoMap.valid_section(s) else {}
""" % [TokyoMap.SECTION_MIN_SIDE + 2, "\n".join(rows)])
	f.close()
	print("%d battlefields from %d seeds" % [rows.size(), seed])
	quit()
