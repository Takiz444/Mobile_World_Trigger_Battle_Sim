extends "res://levels/board/main.gd"
## Portrait arena root: the board scene's world (environment, lights, pixel
## toon look from main.gd) in a 9:19.5 window, with ArenaHUD and
## ArenaController instead of the desktop timeline UI.
##
##   godot --path . res://levels/arena/arena.tscn

var _hud: ArenaHUD


func _ready() -> void:
	_portrait_window()
	super._ready()


## A phone-shaped window on desktop; the UI is laid out at 390 x 844.
func _portrait_window() -> void:
	get_tree().root.content_scale_size = Vector2i(ArenaHUD.DESIGN)
	if DisplayServer.get_name() == "headless" or OS.has_feature("mobile") or OS.has_feature("web"):
		return
	# Movie Maker records at the --resolution the window started with.
	if Engine.get_write_movie_path() != "":
		return
	var screen := DisplayServer.window_get_current_screen()
	var usable := DisplayServer.screen_get_usable_rect(screen)
	var h := int(minf(usable.size.y * 0.94, 1000.0))
	var w := int(h * 9.0 / 19.5)
	DisplayServer.window_set_size(Vector2i(w, h))
	DisplayServer.window_set_position(usable.position + (usable.size - Vector2i(w, h)) / 2)


func _setup_board() -> void:
	var board := CityBoard.new()
	board.name = "CityBoard"
	board.hex_size = HEX_SIZE
	# Large figures and drawn paths need a wider see-through hole.
	board.cutaway_radius = 5.0
	board.overlays_on_top = true
	add_child(board)
	_board = board

	var cam := BoardCamera.new()
	cam.name = "BoardCamera"
	cam.start_size = ArenaController.CAMERA_SIZE
	cam.min_size = 16.0
	cam.max_size = 70.0
	cam.yaw = deg_to_rad(45.0)
	cam.pitch = deg_to_rad(35.264)
	cam.user_control = false
	# Centre the focus between the top bar and the bottom panel.
	cam.screen_offset_px = Vector2(0.0, -(ArenaHUD.BOTTOM_H - ArenaHUD.TOP_H) / 2.0)
	add_child(cam)
	_camera = cam
	if _pixel_toon != null:
		_pixel_toon.add_outlines(cam)


func _setup_ui() -> void:
	var layer := CanvasLayer.new()
	layer.name = "UILayer"
	add_child(layer)
	_ui_layer = layer
	_hud = ArenaHUD.new()
	_hud.name = "ArenaHUD"
	layer.add_child(_hud)


func _setup_match() -> void:
	var controller := ArenaController.new()
	controller.name = "ArenaController"
	add_child(controller)
	controller.setup(_board, _hud, _camera)
