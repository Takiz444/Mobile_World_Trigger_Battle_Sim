extends Control
## Every clip of a baked character from all 8 sides, in both team colours:
##   godot --path . res://test/sprite_gallery.tscn
## Options after `--`: a sheet id (default nagi); `--film=/folder` writes one
## picture per 1/12 s, 48 in all (a seamless loop), and quits. Needs a renderer.

const BACK := Color("#6e7078")
const CLIPS := ["idle", "run", "slash", "hit"]
const TICKS := 48
const PIXEL := 2
## One-shot clips start again after this many ticks and rest in idle between.
const REPEAT := 16

var _players: Array[SpritePlayer] = []
var _ticks := 0.0


func _ready() -> void:
	var id := "nagi"
	var film := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--film="):
			film = a.trim_prefix("--film=")
		elif not a.begins_with("--"):
			id = a
	var sheet := SpriteSheet.open("res://style/sprites/%s.json" % id)
	var step := sheet.cell * PIXEL
	var back := ColorRect.new()
	back.color = BACK
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(back)
	var size_px := Vector2i(step.x * 8, step.y * CLIPS.size() * 2)
	var stage := Node2D.new()
	if film == "":
		# Scroll to see it all in a small window.
		var scroll := ScrollContainer.new()
		scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
		add_child(scroll)
		var room := Control.new()
		room.custom_minimum_size = size_px
		scroll.add_child(room)
		room.add_child(stage)
	else:
		var view := SubViewport.new()
		view.size = size_px
		view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		add_child(view)
		var fill := ColorRect.new()
		fill.color = BACK
		fill.size = size_px
		view.add_child(fill)
		view.add_child(stage)
	for team in 2:
		for c in CLIPS.size():
			for d in 8:
				var p := SpritePlayer.new()
				p.pixel = PIXEL
				p.setup(sheet, team)
				p.facing_yaw = d * TAU / 8.0
				p.advance(0.0)
				p.position = Vector2(d, c + team * CLIPS.size()) * Vector2(step) + Vector2(sheet.pivot * PIXEL)
				p.set_meta(&"clip", CLIPS[c])
				p.play(CLIPS[c], "idle")
				stage.add_child(p)
				p.set_process(film == "")
				_players.append(p)
	if film != "":
		_film.call_deferred(film, stage.get_viewport())


func _process(delta: float) -> void:
	_tick(delta * 12.0)


func _tick(ticks: float) -> void:
	var before := int(_ticks / REPEAT + 0.0001)
	_ticks += ticks
	if int(_ticks / REPEAT + 0.0001) > before:
		for p in _players:
			p.play(p.get_meta(&"clip"), "idle")


func _film(folder: String, view: Viewport) -> void:
	set_process(false)
	DirAccess.make_dir_recursive_absolute(folder)
	for i in TICKS:
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		view.get_texture().get_image().save_png("%s/%03d.png" % [folder, i])
		for p in _players:
			p.advance(1.0 / 12.0)
		_tick(1.0)
	print("FILM %d frames in %s" % [TICKS, folder])
	get_tree().quit()
