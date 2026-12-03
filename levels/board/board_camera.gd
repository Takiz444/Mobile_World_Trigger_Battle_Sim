class_name BoardCamera
extends Camera3D
## Orthographic orbit/pan/zoom camera for the hologram tabletop diorama.
##
## Desktop controls (PC-secondary per GDD 2.1):
##   scroll wheel = zoom, middle-drag = pan, right-drag = orbit (yaw/pitch).
## Touch controls (mobile-first per GDD 2.1):
##   one-finger drag = pan, pinch = zoom, two-finger twist = rotate.
## Trackpad magnify / pan gestures are handled too.
##
## First-person view (enter_first_person): the camera zooms in on a
## character, then drops into its eyes (a perspective camera at eye height,
## looking where the character faces) and follows it through the replay.
## Drag (mouse or one finger) looks around, the wheel / pinch zooms the field
## of view, Esc (or exit_first_person) goes back to the overview exactly as
## it was.

## The view switched between the overview and a character's eyes.
signal view_changed(first_person: bool)

@export var target: Vector3 = Vector3.ZERO
@export var start_size := 16.0
@export var min_size := 4.0
@export var max_size := 80.0
@export var pitch := deg_to_rad(35.264)   # isometric pitch
@export var yaw := deg_to_rad(45.0)
@export var pan_sensitivity := 0.0012     # fraction of ortho size per pixel
@export var rotate_sensitivity := 0.01    # radians per pixel
@export var orbit_distance := 60.0        # camera-to-target distance (fixed)
## Where the orbit target should appear relative to the viewport center, in
## pixels (negative = left / up). Lets the board center sit in the area not
## covered by UI panels.
@export var screen_offset_px := Vector2.ZERO
## False: the player can't pan, orbit or pinch (the portrait arena frames the
## board itself and uses one-finger drags to draw paths); the wheel still zooms.
@export var user_control := true

const ZOOM_STEP := 0.1
## Directional lights in this group get their shadow range fitted to the
## view: an orthographic view zoomed out past the range lost every shadow
## (the whole city went dark).
const SUN_GROUP := &"board_sun"
## Finger travel (px) before a one-finger touch counts as a pan, not a tap.
const TOUCH_PAN_THRESHOLD := 12.0

## First-person field of view (degrees), its zoom range, and how far the view
## can be turned from where the character faces.
const FP_FOV := 72.0
const FP_FOV_MIN := 35.0
const FP_FOV_MAX := 95.0
const FP_LOOK_YAW := deg_to_rad(150.0)
const FP_PITCH_MIN := deg_to_rad(-70.0)
const FP_PITCH_MAX := deg_to_rad(55.0)
## Resting pitch: a little down, so the street ahead and the HUD both read.
const FP_PITCH_REST := deg_to_rad(-8.0)
## Seconds: the overview zooms onto the character, then the view drops from
## behind its shoulder into its eyes.
const FP_ZOOM_SEC := 0.3
const FP_DROP_SEC := 0.45

## True while looking through a character's eyes.
var first_person := false
## () -> {pos: Vector3 eye, yaw: float figure yaw (local +Z forward)}, or {}
## when the character can't be looked through (bailed out).
var _fp_eye: Callable
var _fp_look := Vector2(0.0, FP_PITCH_REST)   # x: yaw offset, y: pitch
var _fp_blend := 1.0      # 0 = the chase start pose, 1 = in the eyes
var _fp_from := Transform3D()
var _fp_tween: Tween
var _fp_drag := false
var _fp_pos := Vector3.INF  # smoothed eye position
## The overview to return to: {yaw, pitch, size, target}.
var _overview := {}

var _panning := false
var _orbiting := false
var _bounds := AABB()
var _has_bounds := false
var _shake := 0.0
var _focus_tween: Tween
var _shake_phase := 0.0
var _touches: Dictionary = {}     # finger index -> current position
var _touch_travel := 0.0          # accumulated one-finger drag distance
var _pinch_dist := 0.0
var _pinch_angle := 0.0


func _ready() -> void:
	projection = Camera3D.PROJECTION_ORTHOGONAL
	size = start_size
	current = true
	if not get_viewport().size_changed.is_connected(_update_transform):
		get_viewport().size_changed.connect(_update_transform)
	_update_transform()


func _unhandled_input(event: InputEvent) -> void:
	if first_person:
		_fp_input(event)
		return
	if not user_control:
		# The arena drives the camera itself; only the wheel zooms.
		if event is InputEventMouseButton and event.pressed:
			if event.button_index == MOUSE_BUTTON_WHEEL_UP:
				_zoom(1)
			elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_zoom(-1)
		return
	if event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				if event.pressed:
					_zoom(1)
			MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed:
					_zoom(-1)
			MOUSE_BUTTON_MIDDLE:
				_panning = event.pressed
			MOUSE_BUTTON_RIGHT:
				_orbiting = event.pressed
	elif event is InputEventMouseMotion:
		if _panning:
			_pan_pixels(event.relative)
		elif _orbiting:
			_orbit(event.relative)
	elif event is InputEventScreenTouch:
		_on_touch(event)
	elif event is InputEventScreenDrag:
		_on_drag(event)
	elif event is InputEventMagnifyGesture:
		_zoom_by(1.0 / maxf(0.01, event.factor))
	elif event is InputEventPanGesture:
		_pan_pixels(-event.delta * 8.0)


# --- Touch ------------------------------------------------------------------

func _on_touch(event: InputEventScreenTouch) -> void:
	if event.pressed:
		_touches[event.index] = event.position
		_touch_travel = 0.0
	else:
		_touches.erase(event.index)
	if _touches.size() == 2:
		_begin_pinch()


func _on_drag(event: InputEventScreenDrag) -> void:
	_touches[event.index] = event.position
	if _touches.size() == 1:
		# One finger: pan once it has moved far enough to not be a tap.
		_touch_travel += event.relative.length()
		if _touch_travel >= TOUCH_PAN_THRESHOLD:
			_pan_pixels(event.relative)
	elif _touches.size() == 2:
		# Two fingers: pinch to zoom, twist to rotate.
		var pts: Array = _touches.values()
		var a: Vector2 = pts[0]
		var b: Vector2 = pts[1]
		var dist := a.distance_to(b)
		var angle := (b - a).angle()
		if _pinch_dist > 0.0 and dist > 0.0:
			_zoom_by(_pinch_dist / dist)
		yaw -= wrapf(angle - _pinch_angle, -PI, PI)
		_pinch_dist = dist
		_pinch_angle = angle
		_update_transform()


func _begin_pinch() -> void:
	var pts: Array = _touches.values()
	_pinch_dist = (pts[0] as Vector2).distance_to(pts[1])
	_pinch_angle = ((pts[1] as Vector2) - (pts[0] as Vector2)).angle()


## Glides to look at `pos` and (when `zoom_size` > 0) zooms to that ortho
## size. Any manual pan / zoom / rotate cancels the glide. Ignored in the
## first-person view (it follows its character).
func focus_on(pos: Vector3, zoom_size: float = -1.0, duration: float = 0.4) -> void:
	if first_person:
		return
	_stop_focus()
	var from_target := target
	var from_size := size
	var to_target := Vector3(pos.x, 0.0, pos.z)
	var to_size := clampf(zoom_size, min_size, max_size) if zoom_size > 0.0 else size
	if not is_inside_tree() or duration <= 0.0:
		target = to_target
		size = to_size
		_update_transform()
		return
	_focus_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_focus_tween.tween_method(func(k: float) -> void:
		target = from_target.lerp(to_target, k)
		size = lerpf(from_size, to_size, k)
		_update_transform(), 0.0, 1.0, duration)


func _stop_focus() -> void:
	if _focus_tween != null and _focus_tween.is_valid():
		_focus_tween.kill()
	_focus_tween = null


## Multiplies the ortho size (factor > 1 zooms out).
func _zoom_by(factor: float) -> void:
	_stop_focus()
	size = clampf(size * factor, min_size, max_size)
	_update_transform()


## direction +1 = zoom in (smaller ortho size), -1 = zoom out.
func _zoom(direction: int) -> void:
	_stop_focus()
	size = clampf(size * pow(1.0 + ZOOM_STEP, -direction), min_size, max_size)
	_update_transform()


## Keeps the orbit target inside the board so the camera can't drift off
## the map.
func set_bounds(bounds: AABB) -> void:
	_bounds = bounds
	_has_bounds = true
	_update_transform()


func _pan_pixels(rel: Vector2) -> void:
	_pan_world(rel * size * pan_sensitivity)


func _pan_world(move: Vector2) -> void:
	_stop_focus()
	var right := global_transform.basis.x
	var up := global_transform.basis.y
	target -= right * move.x
	target += up * move.y
	_update_transform()


func _orbit(rel: Vector2) -> void:
	_stop_focus()
	yaw -= rel.x * rotate_sensitivity
	pitch = clampf(pitch + rel.y * rotate_sensitivity, deg_to_rad(5.0), deg_to_rad(85.0))
	_update_transform()


## Brief screen jolt for heavy hits; `strength` 0..1. Screen-space only (it
## never moves the camera target, so input and framing are unaffected).
func shake(strength: float) -> void:
	_shake = maxf(_shake, clampf(strength, 0.0, 1.0))
	set_process(true)


func _process(delta: float) -> void:
	if _shake > 0.0:
		_shake = maxf(0.0, _shake - delta * 3.2)
		_shake_phase += delta * 55.0
	if first_person:
		_fp_update(delta)
		return
	if _shake <= 0.0:
		set_process(false)
		return
	_update_transform()


func _update_transform() -> void:
	if first_person:
		return
	if _has_bounds:
		target.x = clampf(target.x, _bounds.position.x, _bounds.end.x)
		target.z = clampf(target.z, _bounds.position.z, _bounds.end.z)
	if is_inside_tree():
		var vs: Vector2 = get_viewport().get_visible_rect().size
		# Narrow/portrait viewports (mobile web) have no right-side panel
		# covering the board: keep the focused unit centered instead of
		# pushing it off the left edge with the desktop -190 px shift.
		var offset_x := screen_offset_px.x
		if vs.x < 840.0 or vs.x < vs.y:
			offset_x = 0.0
		var world_per_px := size / maxf(1.0, vs.y)
		h_offset = -offset_x * world_per_px
		v_offset = screen_offset_px.y * world_per_px
		if _shake > 0.0:
			var amp := size * 0.006 * _shake * _shake
			h_offset += sin(_shake_phase * 1.3) * amp
			v_offset += cos(_shake_phase) * amp
	var dir := Vector3(
		sin(yaw) * cos(pitch),
		sin(pitch),
		cos(yaw) * cos(pitch)
	)
	global_position = target + dir * orbit_distance
	look_at(target, Vector3.UP)
	if is_inside_tree():
		for l in get_tree().get_nodes_in_group(SUN_GROUP):
			(l as DirectionalLight3D).directional_shadow_max_distance = orbit_distance + size * 1.7


## Re-centers the orbit target onto a world position (used when the player
## selects a unit).
func recenter(pos: Vector3) -> void:
	if first_person:
		return
	target = Vector3(pos.x, 0.0, pos.z)
	_update_transform()


# --- First person ---------------------------------------------------------------

## Zooms in on a character and enters its eyes. `eye`: () -> {pos, yaw} (see
## _fp_eye). Already in first person: switches to the new character with a
## short glide.
func enter_first_person(eye: Callable) -> void:
	var at: Dictionary = eye.call()
	if at.is_empty():
		return
	_stop_focus()
	_kill_fp_tween()
	_fp_eye = eye
	_fp_look = Vector2(0.0, FP_PITCH_REST)
	if first_person:
		_fp_from = global_transform
		_fp_pos = at["pos"]
		_fp_blend = 0.0
		_fp_tween = create_tween()
		_fp_tween.tween_property(self, "_fp_blend", 1.0, FP_DROP_SEC * 0.7) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
		return
	_overview = { "yaw": yaw, "pitch": pitch, "size": size, "target": target }
	# 1. The overview glides and zooms onto the character.
	var p: Vector3 = at["pos"]
	focus_on(Vector3(p.x, 0.0, p.z), min_size, FP_ZOOM_SEC)
	_fp_tween = create_tween()
	_fp_tween.tween_interval(FP_ZOOM_SEC)
	_fp_tween.tween_callback(_begin_drop)


## 2. Perspective from just behind and above the character's shoulder, then
## down into its eyes.
func _begin_drop() -> void:
	var at: Dictionary = _fp_eye.call() if _fp_eye.is_valid() else {}
	if at.is_empty():
		return
	_stop_focus()
	first_person = true
	h_offset = 0.0
	v_offset = 0.0
	projection = Camera3D.PROJECTION_PERSPECTIVE
	fov = FP_FOV
	near = 0.05
	var eye_pos: Vector3 = at["pos"]
	var fwd := Vector3(sin(float(at["yaw"])), 0.0, cos(float(at["yaw"])))
	var start := eye_pos - fwd * 3.2 + Vector3(0.0, 2.4, 0.0)
	_fp_from = Transform3D(Basis(), start).looking_at(eye_pos + fwd * 4.0, Vector3.UP)
	_fp_pos = eye_pos
	_fp_blend = 0.0
	global_transform = _fp_from
	_fp_tween = create_tween()
	_fp_tween.tween_property(self, "_fp_blend", 1.0, FP_DROP_SEC) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	set_process(true)
	view_changed.emit(true)


## Back to the overview the way it was before entering, centred on where the
## character is now.
func exit_first_person() -> void:
	_kill_fp_tween()
	var was := first_person
	var at: Dictionary = _fp_eye.call() if _fp_eye.is_valid() else {}
	first_person = false
	_fp_eye = Callable()
	_fp_drag = false
	if not was:
		# Cancelled during the zoom-in: back out of the zoom.
		if not _overview.is_empty():
			focus_on(_overview["target"], float(_overview["size"]), FP_ZOOM_SEC)
			_overview = {}
		return
	projection = Camera3D.PROJECTION_ORTHOGONAL
	near = 0.05
	yaw = float(_overview.get("yaw", yaw))
	pitch = float(_overview.get("pitch", pitch))
	size = min_size
	var back: Vector3 = _overview.get("target", target)
	if not at.is_empty():
		var p: Vector3 = at["pos"]
		back = Vector3(p.x, 0.0, p.z)
	target = back
	_update_transform()
	focus_on(back, float(_overview.get("size", start_size)), FP_DROP_SEC)
	_overview = {}
	view_changed.emit(false)


func _kill_fp_tween() -> void:
	if _fp_tween != null and _fp_tween.is_valid():
		_fp_tween.kill()
	_fp_tween = null


func _fp_update(delta: float) -> void:
	var at: Dictionary = _fp_eye.call() if _fp_eye.is_valid() else {}
	if at.is_empty():
		exit_first_person()
		return
	var eye_pos: Vector3 = at["pos"]
	# Smoothed: steps and hops in the replay don't jolt the view.
	_fp_pos = eye_pos if _fp_pos == Vector3.INF else _fp_pos.lerp(eye_pos, clampf(delta * 14.0, 0.0, 1.0))
	# The figure's +Z is forward; a camera looks down its -Z.
	var basis := Basis.from_euler(Vector3(_fp_look.y, float(at["yaw"]) + PI + _fp_look.x, 0.0))
	var eye_xf := Transform3D(basis, _fp_pos)
	if _shake > 0.0:
		var amp := 0.05 * _shake * _shake
		eye_xf.origin += basis.x * sin(_shake_phase * 1.3) * amp + basis.y * cos(_shake_phase) * amp
	if _fp_blend >= 1.0:
		global_transform = eye_xf
	else:
		var k := _fp_blend
		global_transform = Transform3D(_fp_from.basis.get_rotation_quaternion().slerp(
			eye_xf.basis.get_rotation_quaternion(), k), _fp_from.origin.lerp(eye_xf.origin, k))
	if is_inside_tree():
		for l in get_tree().get_nodes_in_group(SUN_GROUP):
			(l as DirectionalLight3D).directional_shadow_max_distance = 60.0


func _fp_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		exit_first_person()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				if event.pressed:
					fov = clampf(fov - 4.0, FP_FOV_MIN, FP_FOV_MAX)
			MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed:
					fov = clampf(fov + 4.0, FP_FOV_MIN, FP_FOV_MAX)
			MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE:
				_fp_drag = event.pressed
				_touch_travel = 0.0
	elif event is InputEventMouseMotion and _fp_drag:
		_touch_travel += event.relative.length()
		if _touch_travel >= TOUCH_PAN_THRESHOLD:
			_fp_turn(event.relative)
	elif event is InputEventScreenTouch:
		_on_touch(event)
	elif event is InputEventScreenDrag:
		_touches[event.index] = event.position
		if _touches.size() == 1:
			_touch_travel += event.relative.length()
			if _touch_travel >= TOUCH_PAN_THRESHOLD:
				_fp_turn(event.relative)
		elif _touches.size() == 2:
			var pts: Array = _touches.values()
			var dist := (pts[0] as Vector2).distance_to(pts[1])
			if _pinch_dist > 0.0 and dist > 0.0:
				fov = clampf(fov * _pinch_dist / dist, FP_FOV_MIN, FP_FOV_MAX)
			_pinch_dist = dist
	elif event is InputEventMagnifyGesture:
		fov = clampf(fov / maxf(0.01, event.factor), FP_FOV_MIN, FP_FOV_MAX)


## Turns the first-person view by a drag of `rel` pixels (drag right: look right).
func _fp_turn(rel: Vector2) -> void:
	var k := rotate_sensitivity * 0.5 * fov / FP_FOV
	_fp_look.x = clampf(_fp_look.x - rel.x * k, -FP_LOOK_YAW, FP_LOOK_YAW)
	_fp_look.y = clampf(_fp_look.y - rel.y * k, FP_PITCH_MIN, FP_PITCH_MAX)
