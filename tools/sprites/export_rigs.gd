extends SceneTree
## Writes every character in tools/sprites/characters/ to style/rig/<id>.rig.json:
##   godot --headless --path . --script res://tools/sprites/export_rigs.gd

const SOURCES := "res://tools/sprites/characters/"
const OUT := "res://style/rig/"


func _initialize() -> void:
	var failed := false
	for file in DirAccess.get_files_at(SOURCES):
		if not file.ends_with(".gd"):
			continue
		var a: RigAuthor = load(SOURCES + file).build()
		var text := a.to_json()
		for w in a.warnings:
			print("  reach: ", w)
		var problems := CharacterRig.validate(JSON.parse_string(text))
		for p in problems:
			printerr("  ", p)
			failed = true
		var path := OUT + a.id + ".rig.json"
		FileAccess.open(path, FileAccess.WRITE).store_string(text)
		print("RIG %s: %d bones, %d parts, clips %s" % [path, a.bones.size(), a.parts.size(), ", ".join(a.clips.keys())])
	quit(1 if failed else 0)
