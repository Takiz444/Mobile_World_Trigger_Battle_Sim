extends SpriteBaker
## Bakes style/rig/*.rig.json to style/sprites/<id>.png and <id>.json. Needs a
## renderer, so not --headless; any one will do, software included:
##   xvfb-run -a godot --path . --rendering-method gl_compatibility \
##       --rendering-driver opengl3 res://tools/sprites/bake.tscn
## `-- nagi` bakes one character; `-- --out=/some/folder` writes elsewhere.

const RIGS := "res://style/rig/"


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("bake.tscn draws: run it without --headless (xvfb-run is fine)")
		get_tree().quit(2)
		return
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var out := "res://style/sprites/"
	var only: PackedStringArray = []
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=") + "/"
		else:
			only.append(a)
	var failed := false
	for file in DirAccess.get_files_at(RIGS):
		var id := file.trim_suffix(".rig.json")
		if id == file or not (only.is_empty() or only.has(id)):
			continue
		var t0 := Time.get_ticks_msec()
		var baked := await bake(RIGS + file)
		if baked.is_empty():
			failed = true
			continue
		var atlas: Image = baked["atlas"]
		atlas.save_png(out + id + ".png")
		FileAccess.open(out + id + ".json", FileAccess.WRITE).store_string(
			JSON.stringify(baked["manifest"], "\t", false) + "\n")
		print("BAKED %s%s.png %dx%d in %.1f s" % [out, id, atlas.get_width(), atlas.get_height(), (Time.get_ticks_msec() - t0) / 1000.0])
	get_tree().quit(1 if failed else 0)
