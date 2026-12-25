class_name MapPreview
extends SubViewportContainer
## A slowly orbiting 3D view of a Tokyo battle zone, drawn by the same
## TokyoCity renderer as the battle board, in its own little world (a
## SubViewport): the queue screen's "where you might fight" while searching
## and the real battlefield once a match is found, the match-found splash,
## and a hosted room's "waiting for your friend".
##
## Building a zone takes a few hundred milliseconds (more on the Web), so
## show_section waits two frames first (the screen that holds the preview
## is already drawn when the build stalls) and nothing rebuilds on a timer.
##
## It looks like the battle board: the board's isometric orthographic camera
## (slowly turning, framed to fit the zone) and, in the pixel look, the
## board's own PixelToon inside this world (toon light and the 16-color
## palette pass at the board's pixel size).

## Shown under the view: "Shibuya — Scramble Crossing".
signal place_changed(place: String)
## A zone started building (`place`: its name).
signal loading(place: String)

## Degrees per second the camera circles the zone.
const ORBIT_DEG_SEC := 4.0
## Camera pitch (down from the horizon): the board's isometric angle.
const PITCH_DEG := 35.264
## Seconds of fade when the zone changes.
const FADE_SEC := 0.35
## The view is redrawn every this many frames (a slow orbit looks the same
## at 20 fps, and it is a whole city: the queue screen stays light on
## weaker GPUs).
const DRAW_EVERY := 3

var _vp: SubViewport
var _world: Node3D
var _city: TokyoCity
var _cam: Camera3D
var _center := Vector3.ZERO
var _radius := 20.0
var _yaw := 0.0
var _section: Dictionary = {}
var _busy := false
var _tick := 0


func _init() -> void:
	stretch = true
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vp = SubViewport.new()
	_vp.own_world_3d = true
	_vp.transparent_bg = false
	_vp.msaa_3d = Viewport.MSAA_DISABLED if GameStyle.pixel() else Viewport.MSAA_2X
	# Drawn on demand (_process), never while hidden.
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_vp)
	_world = Node3D.new()
	_world.name = "PreviewWorld"
	_vp.add_child(_world)
	# The pixel look's world pass, before anything 3D is built (as main.gd).
	var toon: PixelToon = null
	if GameStyle.pixel():
		toon = PixelToon.new()
		_vp.add_child(toon)
		toon.add_palette()
	_setup_environment()
	_cam = Camera3D.new()
	_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	_cam.far = 600.0
	_cam.current = true
	_world.add_child(_cam)
	# No ink outlines here: at a preview's scale the depth-edge pass speckles
	# every roof with outline dots.
	visibility_changed.connect(func() -> void: set_process(is_visible_in_tree()))


## The zone being shown ({} before the first one).
func section() -> Dictionary:
	return _section


## Shows Tokyo battle zone `s` (a TokyoMap section). Sheet sections and
## unknown districts show nothing. Fades between zones.
func show_section(s: Dictionary) -> void:
	if s.is_empty() or TokyoMap.is_sheet(s) or str(s) == str(_section) or _busy:
		return
	var lay := TokyoMap.layout(s)
	if lay == null:
		return
	_busy = true
	loading.emit(TokyoMap.place_name(s))
	if is_inside_tree():
		await get_tree().process_frame
		await get_tree().process_frame
		if not is_inside_tree():
			_busy = false
			return
	if _city != null and is_inside_tree():
		var out := create_tween()
		out.tween_property(self, "modulate:a", 0.0, FADE_SEC)
		await out.finished
		if not is_inside_tree():
			_busy = false
			return
	_section = s.duplicate()
	if _city == null:
		_city = TokyoCity.new()
		_world.add_child(_city)
	_city.build(lay)
	_frame(lay.bounds)
	place_changed.emit(TokyoMap.place_name(s))
	if is_inside_tree():
		var into := create_tween()
		into.tween_property(self, "modulate:a", 1.0, FADE_SEC)
	else:
		modulate.a = 1.0
	_busy = false


## Shows a random zone (`seed`), as a teaser while searching.
func show_random(seed: int) -> void:
	show_section(TokyoMap.random_section(seed))


func _process(delta: float) -> void:
	if _city == null:
		return
	_yaw += deg_to_rad(ORBIT_DEG_SEC) * delta
	_tick += 1
	if _tick % DRAW_EVERY == 0 or _busy:
		_place_camera()
		_vp.render_target_update_mode = SubViewport.UPDATE_ONCE


func _frame(play: Rect2) -> void:
	_center = Vector3(play.get_center().x, HexCoord.GROUND_Y, play.get_center().y)
	_radius = maxf(8.0, play.size.length() * 0.5)
	_yaw = deg_to_rad(45.0)
	_place_camera()


func _place_camera() -> void:
	# Orthographic, like the board: the zone (radius _radius) fits both the
	# height (foreshortened by the pitch) and the width of the view.
	var pitch := deg_to_rad(PITCH_DEG)
	var vs := Vector2(_vp.size)
	var aspect := vs.x / maxf(1.0, vs.y) if vs.y > 0 else 1.6
	_cam.size = maxf(2.0 * _radius * sin(pitch) + 6.0, 2.0 * _radius / aspect) * 1.08
	var dir := Vector3(sin(_yaw) * cos(pitch), sin(pitch), cos(_yaw) * cos(pitch))
	_cam.position = _center + dir * 80.0
	_cam.look_at(_center, Vector3.UP)


## The board's dusk light, simplified: sky, a low warm sun, a cool fill.
func _setup_environment() -> void:
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.09, 0.12, 0.25)
	sky_mat.sky_horizon_color = Color(0.85, 0.5, 0.36)
	sky_mat.ground_horizon_color = Color(0.3, 0.22, 0.24)
	sky_mat.ground_bottom_color = Color(0.04, 0.05, 0.08)
	var sky := Sky.new()
	sky.sky_material = sky_mat
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.7
	env.ambient_light_sky_contribution = 0.6
	env.ambient_light_color = Color(0.46, 0.5, 0.6)
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.12
	env.glow_enabled = true
	env.glow_intensity = 0.5
	env.glow_bloom = 0.0
	env.glow_hdr_threshold = 1.0
	env.fog_enabled = true
	env.fog_light_color = Color(0.36, 0.42, 0.58)
	env.fog_density = 0.004
	GameStyle.grade_environment(env)
	var we := WorldEnvironment.new()
	we.environment = env
	_world.add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-32.0, -58.0, 0.0)
	sun.light_color = Color(1.0, 0.8, 0.62)
	sun.light_energy = 1.5
	# No shadow map: rendering the whole city's shadows is most of the cost
	# of a preview, and at this size they barely read.
	sun.shadow_enabled = false
	_world.add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-50.0, 125.0, 0.0)
	fill.light_color = Color(0.55, 0.65, 1.0)
	fill.light_energy = 0.35
	GameStyle.grade_lights(sun, fill)
	_world.add_child(fill)
