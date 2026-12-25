extends Node3D
## Root scene for the board/diorama prototype (GDD Phase 1, step 1).
## Builds the hologram tabletop board, lighting, environment, and camera.

const HEX_SIZE := 1.0

var _board: CityBoard
var _timeline: TimelineUI
var _event_log: EventLogUI
var _ui_layer: CanvasLayer
var _camera: BoardCamera


var _pixel_toon: PixelToon


func _ready() -> void:
	UiTheme.install(get_tree())
	# Before anything 3D is built, so every material that enters the tree gets
	# the look (null in the classic look).
	_pixel_toon = GameStyle.apply_world(self)
	_setup_environment()
	_setup_lights()
	_setup_board()
	_setup_ui()
	_setup_match()


## Dusk over the city: a gradient sky that also lights the scene, filmic
## tone mapping, glow so lit windows and street lamps bloom, ambient
## occlusion to seat buildings on the ground, and a light blue haze.
func _setup_environment() -> void:
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.09, 0.12, 0.25)
	sky_mat.sky_horizon_color = Color(0.85, 0.5, 0.36)
	sky_mat.ground_horizon_color = Color(0.3, 0.22, 0.24)
	sky_mat.ground_bottom_color = Color(0.04, 0.05, 0.08)
	sky_mat.sun_angle_max = 25.0
	var sky := Sky.new()
	sky.sky_material = sky_mat

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.7
	# Part of the ambient is a neutral blue-grey, not the pink sky: the city
	# keeps its colors.
	env.ambient_light_sky_contribution = 0.6
	env.ambient_light_color = Color(0.46, 0.5, 0.6)
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.12
	env.glow_enabled = true
	env.glow_intensity = 0.55
	# Only lights bloom (windows, lamps, neon): no veil over the whole frame.
	env.glow_bloom = 0.0
	env.glow_hdr_threshold = 1.0
	# Off for the pixel-art look: at 1/PixelToon.PIXEL_SIZE resolution SSAO noise becomes speckles.
	env.ssao_enabled = not GameStyle.pixel()
	env.ssao_radius = 1.2
	env.ssao_intensity = 1.6
	env.fog_enabled = true
	env.fog_light_color = Color(0.36, 0.42, 0.58)
	# Light: an orthographic camera sees everything at about the same
	# distance, so fog is a uniform veil rather than depth.
	env.fog_density = 0.0016
	env.fog_sky_affect = 0.3
	GameStyle.grade_environment(env)

	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)


## A low, warm setting sun casting long soft shadows down the streets, plus
## a cool fill from the opposite sky.
func _setup_lights() -> void:
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-32.0, -58.0, 0.0)
	sun.light_color = Color(1.0, 0.8, 0.62)
	sun.light_energy = 1.5
	sun.shadow_enabled = true
	sun.shadow_blur = 0.0 # hard toon shadows; soft PCF dithers into noise at pixel-art resolution
	sun.directional_shadow_max_distance = 100.0
	# The camera stretches the shadow range as it zooms out (BoardCamera).
	sun.add_to_group(BoardCamera.SUN_GROUP)
	if GfxLite.enabled():
		# One shadow map instead of four splits: much less shader code to
		# compile on WebGL (see GfxLite).
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	add_child(sun)

	var fill := DirectionalLight3D.new()
	fill.name = "SkyFill"
	fill.rotation_degrees = Vector3(-50.0, 125.0, 0.0)
	fill.light_color = Color(0.55, 0.65, 1.0)
	fill.light_energy = 0.35
	GameStyle.grade_lights(sun, fill)
	add_child(fill)


func _setup_board() -> void:
	var board := CityBoard.new()
	board.name = "CityBoard"
	board.hex_size = HEX_SIZE
	add_child(board)
	_board = board

	var cam := BoardCamera.new()
	cam.name = "BoardCamera"
	cam.target = Vector3.ZERO
	cam.start_size = 24.0
	# True isometric (45° yaw, arctan(1/√2) pitch): the pixel-art diorama view.
	cam.yaw = deg_to_rad(45.0)
	cam.pitch = deg_to_rad(35.264)
	# Center the board in the area left free by the UI: the combat log covers
	# ~380 px on the right, the top bar 44 px, the timeline ~250 px at the bottom.
	cam.screen_offset_px = Vector2(-190.0, -(TimelineUI.panel_height() - TimelineUI.TOP_BAR_HEIGHT) / 2.0)
	add_child(cam)
	_camera = cam
	if _pixel_toon != null:
		_pixel_toon.add_outlines(cam)


func _setup_ui() -> void:
	var layer := CanvasLayer.new()
	layer.name = "UILayer"
	add_child(layer)
	_ui_layer = layer
	# Every HUD Control (timeline, log, tutorial, banners, result) in the look.
	GameStyle.apply_ui(layer)

	var timeline := TimelineUI.new()
	timeline.name = "TimelineUI"
	layer.add_child(timeline)
	timeline.setup(SquadStore.get_squad())
	_timeline = timeline

	var event_log := EventLogUI.new()
	event_log.name = "EventLogUI"
	layer.add_child(event_log)
	event_log.set_turn(1)
	_event_log = event_log


func _setup_match() -> void:
	var controller := MatchController.new()
	controller.name = "MatchController"
	add_child(controller)
	controller.setup(_board, _timeline, _event_log, _ui_layer, _camera)
