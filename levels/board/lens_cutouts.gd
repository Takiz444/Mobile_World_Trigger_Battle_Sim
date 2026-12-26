class_name LensCutouts
extends Node3D
## The see-through holes in front of hidden fighters. When a fighter the
## player is shown has a building or a tree between it and the board camera,
## a round lens opens in whatever is in front of it (lens_cutout.gdshaderinc),
## and closes again when the view is clear. A picture only: rules, taps and
## sight lines never see it, and a fighter fog of war hides never gets one.
##
## CityBoard owns one. Each frame it asks BoardUnits who is drawn where
## (BoardUnits.lens_subjects), and `cover` how much of each is hidden.

## LENS_MAX in the shader.
const MAX := 6
## What a lens may cut (LENS_FRONT and LENS_CLEAR in the shader): so much in
## front of the upright plane the fighter stands in, and above its feet.
const FRONT := 0.2
const CLEAR := 0.12
## Share of a fighter's sample points that must be hidden for its lens to
## open, and the share it closes at; between them it stays as it is.
const OPEN_AT := 0.35
const CLOSE_AT := 0.13
## How long the view must be clear before it closes, and the time the hole
## takes to open and to close (seconds ## takes to open and to close (seconds of real time).
const HOLD := 0.3
const OPEN_TIME := 0.22
const CLOSE_TIME := 0.16
## Seconds between looks at who is hidden.
const LOOK_EVERY := 0.08
## Lens size of anyone but the selected character, as a share of `radius`.
const OTHERS := 0.78
## Screen pixels per step of the edge and its ring.
const STEP_PX := float(PixelToon.PIXEL_SIZE)

## Radius (metres on screen) of the selected character's lens. 0: no lenses.
var radius := 2.6
## Materials that carry the lens uniforms (the city's, and its depth copy's).
var materials: Array[ShaderMaterial] = []
## Called with a point and the direction to the camera: the first thing in
## the way (its position), or Vector3.INF.
var cover: Callable

## Who has a lens: UnitState -> { feet, height, color, main, hidden (bool),
## clear (seconds), open (0..1) }.
var _lenses := {}
var _units: BoardUnits
var _look := 0.0
var _pushed: Array = []
var _rings: MultiMesh
var _ring_mat: ShaderMaterial


func _init() -> void:
	name = "LensCutouts"
	# Always drawn (with nothing in it while no lens is open), so the Web build
	# compiles its shader behind the loading curtain.
	_rings = MultiMesh.new()
	_rings.transform_format = MultiMesh.TRANSFORM_3D
	_rings.use_colors = true
	var quad := QuadMesh.new()
	quad.size = Vector2(2, 2)
	_rings.mesh = quad
	_rings.instance_count = MAX
	_rings.custom_aabb = AABB(Vector3.ONE * -5000.0, Vector3.ONE * 10000.0)
	for i in MAX:
		_rings.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * 0.0001), Vector3.ZERO))
	_ring_mat = ShaderMaterial.new()
	_ring_mat.shader = preload("res://levels/board/lens_rim.gdshader")
	_ring_mat.render_priority = 100
	var node := MultiMeshInstance3D.new()
	node.name = "LensRings"
	node.multimesh = _rings
	node.material_override = _ring_mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)


func _ready() -> void:
	RenderingServer.frame_pre_draw.connect(_before_draw)


func _exit_tree() -> void:
	if RenderingServer.frame_pre_draw.is_connected(_before_draw):
		RenderingServer.frame_pre_draw.disconnect(_before_draw)
	_push([], null)


func _process(delta: float) -> void:
	var dt := delta / maxf(Engine.time_scale, 0.001)
	var units := _find_units()
	var cam := get_viewport().get_camera_3d()
	if units == null or cam == null or radius <= 0.0 or cam.projection != Camera3D.PROJECTION_ORTHOGONAL:
		_lenses.clear()
		return
	step(units.lens_subjects(), cam.global_basis, dt)


## The board's fighters (it gets them after it is built).
func _find_units() -> BoardUnits:
	if _units == null or not is_instance_valid(_units) or _units.is_queued_for_deletion():
		_units = null
		for c in get_parent().get_children():
			if c is BoardUnits and not c.is_queued_for_deletion():
				_units = c
				break
	return _units


## One frame for the fighters the player is shown now: `subjects` as
## BoardUnits.lens_subjects gives them, `view` the camera's axes.
func step(subjects: Array, view: Basis, dt: float) -> void:
	_look -= dt
	var look := _look <= 0.0
	if look:
		_look = LOOK_EVERY
	var shown := {}
	for s in subjects:
		var key: Variant = s["unit"]
		shown[key] = true
		var lens: Dictionary = _lenses.get(key, {})
		var fresh := lens.is_empty()
		if fresh:
			lens = { "hidden": false, "clear": 0.0, "open": 0.0 }
			_lenses[key] = lens
		lens.merge(s, true)
		if look or fresh:
			var share := hidden_share(s["feet"], s["height"], view)
			if share >= OPEN_AT:
				lens["hidden"] = true
				lens["clear"] = 0.0
			elif share > CLOSE_AT:
				lens["clear"] = 0.0
			else:
				lens["clear"] += LOOK_EVERY
				if lens["clear"] >= HOLD:
					lens["hidden"] = false
	# Out of sight, bailed out or freed: gone at once, no closing hole to
	# show where someone went.
	for key in _lenses.keys():
		if not shown.has(key):
			_lenses.erase(key)
	var wanted := _wanted()
	for key in _lenses:
		var lens: Dictionary = _lenses[key]
		var on := wanted.has(key)
		lens["open"] = move_toward(lens["open"], 1.0 if on else 0.0, dt / (OPEN_TIME if on else CLOSE_TIME))


## The hidden fighters that get a lens: at most MAX, the selected one first,
## then those that have one already.
func _wanted() -> Dictionary:
	var keys: Array = _lenses.keys().filter(func(k: Variant) -> bool: return _lenses[k]["hidden"])
	if keys.size() > MAX:
		var rank := func(k: Variant) -> float: return (2.0 if _lenses[k]["main"] else 0.0) + _lenses[k]["open"]
		keys.sort_custom(func(a: Variant, b: Variant) -> bool: return rank.call(a) > rank.call(b))
		keys.resize(MAX)
	var out := {}
	for k in keys:
		out[k] = true
	return out


## Whether a lens for a fighter standing at `feet` may cut the point `p`, for
## a camera in direction `back`: never the ground or roof under it, nor what
## is behind it. The shader's own test.
static func in_front(p: Vector3, feet: Vector3, back: Vector3) -> bool:
	var level := Vector2(back.x, back.z).normalized()
	return p.y >= feet.y + CLEAR and Vector2(p.x - feet.x, p.z - feet.z).dot(level) >= FRONT


## How much of a fighter standing at `feet` something in front hides: rays
## from points over its body to the camera (0 none, 1 all of it).
func hidden_share(feet: Vector3, height: float, view: Basis) -> float:
	if not cover.is_valid():
		return 0.0
	var side := view.x * height * 0.17
	var points: Array[Vector3] = []
	for y in [0.12, 0.38, 0.62, 0.9]:
		points.append(feet + Vector3(0, y * height, 0))
	for y in [0.3, 0.7]:
		points.append(points[0] + Vector3(0, (y - 0.12) * height, 0) + side)
		points.append(points[0] + Vector3(0, (y - 0.12) * height, 0) - side)
	var hits := 0
	for p in points:
		var hit: Vector3 = cover.call(p, view.z)
		hits += int(hit != Vector3.INF and in_front(hit, feet, view.z))
	return float(hits) / points.size()


## The open lenses, for the shaders: [{ at: Vector4 (centre, radius), floor,
## color }], for a camera with axes `view` at `eye` and edges of `px` metres a
## step.
func open_lenses(view: Basis, eye: Vector3, px: float) -> Array:
	var out: Array = []
	for key in _lenses:
		var lens: Dictionary = _lenses[key]
		if lens["open"] <= 0.0:
			continue
		out.append(lens)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["open"] > b["open"])
	var made: Array = []
	for lens in out.slice(0, MAX):
		var feet: Vector3 = lens["feet"]
		var k: float = lens["open"]
		var size := radius * (1.0 if lens["main"] else OTHERS) * (1.0 - pow(1.0 - k, 3.0))
		# On the picture's pixel grid: the rim steps with the fighter, it
		# never shimmers.
		var mid := feet + Vector3(0, float(lens["height"]) * 0.5, 0)
		var x := (mid - eye).dot(view.x)
		var y := (mid - eye).dot(view.y)
		mid += view.x * (roundf(x / px) * px - x) + view.y * (roundf(y / px) * px - y)
		made.append({ "at": Vector4(mid.x, mid.y, mid.z, size), "floor": feet.y, "color": lens["color"] })
	return made


## Just before a frame is drawn, after everything has moved: the holes sit
## where the fighters and the camera are in this very frame.
func _before_draw() -> void:
	if not is_inside_tree():
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null or _lenses.is_empty():
		_push([], null)
		return
	var vp := get_viewport()
	var h: int = (vp as Window).size.y if vp is Window else (vp as SubViewport).size.y
	var units := _find_units()
	for key in _lenses:
		var now := units.lens_subject(key) if units != null else {}
		if now.is_empty():
			_lenses[key]["open"] = 0.0
		else:
			(_lenses[key] as Dictionary).merge(now, true)
	# The view's origin includes h_offset / v_offset, as INV_VIEW_MATRIX does.
	_push(open_lenses(cam.global_basis, cam.get_camera_transform().origin, _step_size(cam, h)), cam)


static func _step_size(cam: Camera3D, screen_h: int) -> float:
	return cam.size / maxf(1.0, float(screen_h)) * STEP_PX


func _push(open: Array, cam: Camera3D) -> void:
	var eye := Vector3.ZERO
	var back := Vector2.ZERO
	var px := 0.1
	if cam != null and not open.is_empty():
		eye = cam.get_camera_transform().origin
		back = Vector2(cam.global_basis.z.x, cam.global_basis.z.z).normalized()
		var vp := get_viewport()
		px = _step_size(cam, (vp as Window).size.y if vp is Window else (vp as SubViewport).size.y)
	var state := [open, eye, back, px, materials]
	if state == _pushed:
		return
	_pushed = [open, eye, back, px, materials.duplicate()]
	var at := PackedVector4Array()
	var floors := PackedFloat32Array()
	for l in open:
		at.append(l["at"])
		floors.append(l["floor"])
	at.resize(MAX)
	floors.resize(MAX)
	for i in MAX:
		var ring := Transform3D(Basis.from_scale(Vector3.ONE * 0.0001), Vector3.ZERO)
		if i < open.size():
			var c := at[i]
			ring = Transform3D(cam.global_basis * Basis.from_scale(Vector3.ONE * (c.w + 3.0 * px)), Vector3(c.x, c.y, c.z))
			_rings.set_instance_color(i, open[i]["color"])
		_rings.set_instance_transform(i, ring)
	for m: ShaderMaterial in materials + [_ring_mat]:
		if m == null:
			continue
		m.set_shader_parameter("lens_n", open.size())
		if open.is_empty():
			continue
		m.set_shader_parameter("lens_at", at)
		m.set_shader_parameter("lens_floor", floors)
		m.set_shader_parameter("lens_back", back)
		m.set_shader_parameter("lens_step", px)
		m.set_shader_parameter("lens_camera", eye)
