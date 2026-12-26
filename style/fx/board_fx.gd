class_name BoardFx
extends Node3D
## One-shot 3D combat effects in the pixel style (DosStyle palette, flat
## unshaded colors, motion stepped at ~12-15 frames per second like sprite
## animation). CombatPresenter picks the recipe per card (DosStyle.ART fx):
##
##   charge / volley  Trion cubes: a grid of cubes forms at the shooter, then
##                    flies straight (Asteroid), on curves (Viper), up and
##                    diving (Hound) or as one heavy block (Lead Bullet)
##   glint / beam     sniper beams (Egret thin, Ibis thick with shock rings)
##   slash_arc        blade smears; spike: Scorpion's blade from the ground;
##                    bash: Raygust's wide guard swing
##   drill            Gimlet: one block boring through a row of rings
##   throw_blade      Raygust Throw: the blade itself, spinning
##   whip             Mantis: a chain of blades snaking to the target
##   weight_drop      Lead Bullet's weight landing on the target
##   pixel_burst, trion_leak, ring, shield_flash, cloak, bail_out
##
## Every effect is its own node freed by its own tween, so they are fire and
## forget, and freeing this node cancels them. Never touches match state.

const CUBE_SPEED := 20.0
const HEAVY_SPEED := 11.0
## Cube edge in metres: at least two art pixels at the arena's zoom.
const CUBE_SIZE := 0.24
const HEAVY_CUBE_SIZE := 0.5
const STEP_FPS := 15.0

var _shield_shader: Shader


# --- Trion cubes --------------------------------------------------------------

## Anticipation: a cube splits into a `grid` x `grid` formation at `at`.
func charge(at: Vector3, core: Color, edge: Color, grid: int = 3, time: float = 0.2) -> void:
	var root := Node3D.new()
	root.position = at
	add_child(root)
	var gap := 0.3
	for i in grid:
		for j in grid:
			var cube := _box(Vector3.ONE * 0.22, core if (i + j) % 2 == 0 else edge)
			cube.position = Vector3((i - (grid - 1) * 0.5) * gap, (j - (grid - 1) * 0.5) * gap, 0.0)
			root.add_child(cube)
	root.scale = Vector3.ONE * 0.2
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		root.look_at(root.global_position + cam.global_transform.basis.z, Vector3.UP)
	var tw := root.create_tween()
	tw.tween_method(_stepper(func(k: float) -> void: root.scale = Vector3.ONE * lerpf(0.2, 1.15, k)), 0.0, 1.0, time * 0.5)
	tw.tween_method(_stepper(func(k: float) -> void: root.rotation.z = k * PI * 0.5), 0.0, 1.0, time * 0.5)
	tw.tween_callback(root.queue_free)


## Fires `count` cubes from `from` to `to`. mode: "straight", "curve",
## "homing" or "heavy". A miss flies past. Returns the last arrival time.
func volley(from: Vector3, to: Vector3, core: Color, edge: Color, count: int, mode: String, missed: bool) -> float:
	var dist := from.distance_to(to)
	if dist < 0.05:
		return 0.0
	var heavy := mode == "heavy"
	var speed := HEAVY_SPEED if heavy else CUBE_SPEED
	var dir := (to - from).normalized()
	var side := dir.cross(Vector3.UP).normalized()
	if side.length() < 0.01:
		side = Vector3.RIGHT
	var last := 0.0
	for n in count:
		var spread := (n - (count - 1) * 0.5)
		var start := from + side * spread * 0.3 + Vector3.UP * float(n % 2) * 0.22
		var end := to + side * spread * 0.06
		if missed:
			end = to + side * (0.8 + 0.2 * spread) + dir * 2.0 + Vector3.UP * 0.3
		var mid := (start + end) * 0.5
		match mode:
			"curve":
				var bend := (1.0 + 0.5 * float(n % 3)) * (1.0 if n % 2 == 0 else -1.0)
				mid += side * bend * clampf(dist * 0.25, 0.8, 3.0) + Vector3.UP * 0.6
			"homing":
				mid = start + Vector3.UP * (2.0 + 0.4 * n) + side * spread * 0.9 - dir * 0.6
			_:
				pass
		var flight := clampf(dist / speed, 0.08, 0.5) * (1.25 if mode == "homing" else 1.0)
		var delay := n * (0.05 if mode == "homing" else 0.035)
		_fly_cube(start, mid, end, flight, delay, core, edge, HEAVY_CUBE_SIZE if heavy else CUBE_SIZE, not missed)
		last = maxf(last, delay + flight)
	return last


func _fly_cube(a: Vector3, b: Vector3, c: Vector3, flight: float, delay: float, core: Color, edge: Color, size: float, burst: bool) -> void:
	var cube := _box(Vector3.ONE * size, core)
	cube.visible = false
	cube.position = a
	add_child(cube)
	var last_dot := [a]
	var move := func(t: float) -> void:
		cube.visible = true
		var p := _bezier(a, b, c, t)
		cube.position = p
		cube.rotation = Vector3(t * 9.0, t * 7.0, 0.0)
		if p.distance_to(last_dot[0]) > 0.35:
			last_dot[0] = p
			_trail_dot(p, edge, size * 0.6)
	var tw := cube.create_tween()
	tw.tween_interval(delay)
	tw.tween_method(move, 0.0, 1.0, flight)
	if burst:
		tw.tween_callback(func() -> void: pixel_burst(c, core, edge, 6, 2.4))
	tw.tween_callback(cube.queue_free)


func _trail_dot(at: Vector3, color: Color, size: float) -> void:
	var dot := _box(Vector3.ONE * size, color)
	dot.position = at
	add_child(dot)
	var tw := dot.create_tween()
	tw.tween_method(_stepper(func(k: float) -> void: dot.scale = Vector3.ONE * (1.0 - k)), 0.0, 1.0, 0.18)
	tw.tween_callback(dot.queue_free)


# --- Beams --------------------------------------------------------------------

## An instant beam from `from` to `to`: an `edge` sheath around a `core`,
## collapsing in steps. Heavy beams are thick and throw shock rings.
func beam(from: Vector3, to: Vector3, core: Color, edge: Color, heavy: bool, missed: bool) -> float:
	var end := to
	if missed:
		var dir := (to - from).normalized()
		end = to + dir.cross(Vector3.UP).normalized() * 0.7 + dir * 3.0
	var dist := from.distance_to(end)
	if dist < 0.05:
		return 0.0
	var w := 0.34 if heavy else 0.13
	var root := Node3D.new()
	add_child(root)
	root.look_at_from_position((from + end) * 0.5, end, _safe_up(end - from))
	var sheath := _box(Vector3(w, w, dist), edge)
	var inner := _box(Vector3(w * 0.45, w * 0.45, dist + 0.02), core)
	root.add_child(sheath)
	root.add_child(inner)
	var tw := root.create_tween()
	tw.tween_interval(0.06 if heavy else 0.04)
	for k in [0.6, 0.3, 0.1]:
		tw.tween_callback(func() -> void: root.scale = Vector3(k, k, 1.0))
		tw.tween_interval(1.0 / STEP_FPS)
	tw.tween_callback(root.queue_free)
	ring(from + (end - from).normalized() * 0.3, core, 0.5 if heavy else 0.3, false, end - from)
	if heavy:
		for f in [0.3, 0.6]:
			ring(from.lerp(end, f), edge, 0.55, false, end - from)
	if not missed:
		pixel_burst(end, core, edge, 14 if heavy else 8, 4.0 if heavy else 3.0)
	return 0.02


# --- Blades -------------------------------------------------------------------

## A blade smear across `at`, swung along `dir`: three stepped frames of a
## growing crescent (core inside an edge rim). `tilt` rotates the cut.
func slash_arc(at: Vector3, dir: Vector3, core: Color, edge: Color, radius: float, tilt_deg: float, delay: float = 0.0) -> void:
	var flat := Vector3(dir.x, 0.0, dir.z)
	if flat.length() < 0.001:
		flat = Vector3.FORWARD
	flat = flat.normalized()
	var root := Node3D.new()
	add_child(root)
	root.look_at_from_position(at, at + flat, Vector3.UP)
	root.rotate_object_local(Vector3.FORWARD, deg_to_rad(tilt_deg))
	var rim := MeshInstance3D.new()
	rim.mesh = _crescent_mesh(radius, radius * 0.42, 2.3)
	rim.material_override = _mat(edge)
	var blade := MeshInstance3D.new()
	blade.mesh = _crescent_mesh(radius * 0.98, radius * 0.2, 2.1)
	blade.material_override = _mat(core)
	blade.position.y = 0.01
	for m in [rim, blade]:
		(m as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(m)
	root.visible = false
	var tw := root.create_tween()
	tw.tween_interval(delay)
	tw.tween_callback(func() -> void: root.visible = true)
	# Smear frames: the arc sweeps in three hard steps, then thins and is gone.
	for f in 3:
		tw.tween_callback(func() -> void:
			root.rotation_degrees.y += -26.0
			root.scale = Vector3.ONE * (0.7 + 0.2 * f))
		tw.tween_interval(1.0 / STEP_FPS)
	tw.tween_callback(func() -> void: blade.visible = false)
	tw.tween_interval(1.0 / STEP_FPS)
	tw.tween_callback(func() -> void: root.scale = Vector3(1.15, 1.0, 0.6))
	tw.tween_interval(1.0 / STEP_FPS)
	tw.tween_callback(root.queue_free)


## Scorpion: a blade bursting out of the ground under the target.
func spike(at: Vector3, core: Color, edge: Color) -> void:
	var root := Node3D.new()
	root.position = Vector3(at.x, at.y - 0.9, at.z)
	add_child(root)
	var cone := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.0
	cyl.bottom_radius = 0.12
	cyl.height = 1.3
	cyl.radial_segments = 4
	cyl.rings = 1
	cone.mesh = cyl
	cone.material_override = _mat(core)
	cone.position.y = 0.65
	cone.rotation.z = 0.25
	cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(cone)
	root.scale = Vector3(1, 0.1, 1)
	var tw := root.create_tween()
	tw.tween_method(_stepper(func(k: float) -> void: root.scale = Vector3(1, lerpf(0.1, 1.0, k), 1)), 0.0, 1.0, 0.08)
	tw.tween_interval(0.12)
	tw.tween_method(_stepper(func(k: float) -> void: root.scale = Vector3(1, lerpf(1.0, 0.05, k), 1)), 0.0, 1.0, 0.12)
	tw.tween_callback(root.queue_free)
	pixel_burst(Vector3(at.x, at.y - 0.85, at.z), edge, core, 8, 2.0)


## Raygust: a wide flat guard swing plus a hex flare in front of the user.
func bash(user: Vector3, at: Vector3, core: Color, edge: Color) -> void:
	slash_arc(at, at - user, core, edge, 0.75, -6.0)
	shield_flash(user.lerp(at, 0.35), at - user, edge)


## Gimlet: a block that bores through a row of rings on its way.
func drill(from: Vector3, to: Vector3, core: Color, edge: Color) -> float:
	var t := volley(from, to, core, edge, 1, "heavy", false)
	var n := clampi(roundi(from.distance_to(to) / 1.2), 2, 8)
	for k in n:
		var at := from.lerp(to, (k + 0.5) / n)
		var tw := create_tween()
		tw.tween_interval(t * (k + 0.5) / n)
		tw.tween_callback(func() -> void: ring(at, edge if k % 2 == 0 else core, 0.35 + 0.05 * k, false, to - from))
	return t


## Raygust Throw: a broad blade spinning from hand to target.
func throw_blade(from: Vector3, to: Vector3, core: Color, edge: Color) -> float:
	var time := clampf(from.distance_to(to) * 0.05, 0.12, 0.3)
	var blade := _box(Vector3(1.1, 0.08, 0.42), core)
	var rim := _box(Vector3(1.2, 0.05, 0.16), edge)
	blade.add_child(rim)
	blade.position = from
	add_child(blade)
	var tw := blade.create_tween()
	tw.tween_method(_stepper(func(k: float) -> void:
		blade.position = from.lerp(to, k)
		blade.rotation.y = k * TAU * 2.0
		_trail_dot(blade.position, edge, 0.14)), 0.0, 1.0, time)
	tw.tween_callback(func() -> void: ring(to, core, 0.9, false, to - from))
	tw.tween_callback(blade.queue_free)
	return time


## Mantis: blades joined into a whip that snakes out to the target.
func whip(from: Vector3, to: Vector3, core: Color, edge: Color) -> float:
	var side := (to - from).cross(Vector3.UP).normalized()
	var n := 7
	for k in range(1, n + 1):
		var f := float(k) / n
		var piece := _box(Vector3(0.2, 0.2, 0.62), core if k % 2 == 1 else edge)
		piece.position = from.lerp(to, f) + side * sin(f * PI * 1.6) * 0.9
		piece.visible = false
		add_child(piece)
		piece.look_at(piece.position + (to - from) + side * cos(f * PI * 1.6) * 2.6, _safe_up(to - from))
		var tw := piece.create_tween()
		tw.tween_interval(0.02 * k)
		tw.tween_callback(func() -> void: piece.visible = true)
		tw.tween_interval(0.26 - 0.01 * k)
		tw.tween_callback(piece.queue_free)
	return 0.15


# --- Hits ---------------------------------------------------------------------

## Lead Bullet: a weight block drops onto the target and sinks into it.
func weight_drop(at: Vector3, color: Color, edge: Color) -> void:
	var block := _box(Vector3(0.8, 0.5, 0.8), color)
	var rim := _box(Vector3(0.9, 0.12, 0.9), edge)
	rim.position.y = -0.15
	block.add_child(rim)
	block.position = at + Vector3(0, 2.6, 0)
	add_child(block)
	var tw := block.create_tween()
	tw.tween_property(block, "position", at + Vector3(0, 0.75, 0), 0.12).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	tw.tween_callback(func() -> void:
		block.scale = Vector3(1.3, 0.6, 1.3)
		ring(at - Vector3(0, 0.85, 0), edge, 1.0, true))
	tw.tween_interval(1.0 / STEP_FPS)
	tw.tween_callback(func() -> void: block.scale = Vector3.ONE)
	tw.tween_interval(0.45)
	for k in [0.7, 0.4]:
		tw.tween_callback(func() -> void: block.scale = Vector3(k, k, k))
		tw.tween_interval(1.0 / STEP_FPS)
	tw.tween_callback(block.queue_free)


## Square pixel debris in two palette colors.
func pixel_burst(at: Vector3, a: Color, b: Color, amount: int, speed: float) -> void:
	for col in [a, b]:
		_particles(at, col, maxi(2, amount / 2), speed, 0.35, Vector3.UP, 160.0, -9.0, 0.09)


## Trion leaking out of a damaged body: magenta cubes drifting up.
func trion_leak(at: Vector3, amount: int = 10) -> void:
	_particles(at, DosStyle.TRION, amount, 1.4, 0.8, Vector3.UP, 70.0, 1.2, 0.08)
	_particles(at, DosStyle.TRION_DARK, maxi(2, amount / 2), 1.0, 0.9, Vector3.UP, 90.0, 0.8, 0.06)


## A ring that grows in stepped frames. `flat` lays it on the ground;
## otherwise it faces along `axis`.
func ring(at: Vector3, color: Color, size: float, flat: bool, axis: Vector3 = Vector3.UP) -> void:
	var r := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.4
	torus.outer_radius = 0.5
	torus.rings = 12
	torus.ring_segments = 4
	r.mesh = torus
	r.material_override = _mat(color)
	r.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(r)
	if flat:
		r.position = at + Vector3(0, 0.05, 0)
	else:
		var ax := axis.normalized() if axis.length() > 0.001 else Vector3.UP
		r.look_at_from_position(at, at + ax, _safe_up(ax))
		r.rotate_object_local(Vector3.RIGHT, PI * 0.5)
	var tw := r.create_tween()
	for k in [0.35, 0.7, 1.0, 1.2]:
		tw.tween_callback(func() -> void: r.scale = Vector3(size * k, 0.4 if flat else 1.0, size * k))
		tw.tween_interval(1.0 / STEP_FPS)
	tw.tween_callback(r.queue_free)


## A hexagon-patterned barrier flaring in front of a defender. `toward` is
## where the hit came from; ZERO (or `full`) draws Full Guard all round.
func shield_flash(at: Vector3, toward: Vector3, color: Color, full: bool = false) -> void:
	if _shield_shader == null:
		_shield_shader = load("res://levels/board/shield.gdshader")
	var dome := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.62
	sphere.height = 1.24
	sphere.radial_segments = 12
	sphere.rings = 6
	dome.mesh = sphere
	var mat := ShaderMaterial.new()
	mat.shader = _shield_shader
	mat.set_shader_parameter("color", color)
	var flat := Vector3(toward.x, 0.0, toward.z)
	var all_round := full or flat.length() < 0.001
	mat.set_shader_parameter("facing", Vector3.ZERO if all_round else flat.normalized())
	mat.set_shader_parameter("strength", 1.0)
	dome.material_override = mat
	dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	dome.position = at
	dome.scale = Vector3.ONE * 1.1
	add_child(dome)
	var tw := dome.create_tween()
	for k in [1.0, 0.0, 1.0, 0.6, 0.0]:
		tw.tween_callback(func() -> void: mat.set_shader_parameter("strength", k))
		tw.tween_interval(1.0 / STEP_FPS)
	tw.tween_callback(dome.queue_free)


## Meteora / Tomahawk: an explosion of Trion cubes at `at` — a flash of
## debris, a ring rolling out along the ground and one standing up.
func explosion(at: Vector3, core: Color, edge: Color, size: float = 1.0) -> void:
	pixel_burst(at, core, edge, roundi(18 * size), 4.2 * size)
	_particles(at, DosStyle.c(DosStyle.YELLOW), roundi(10 * size), 3.0 * size, 0.3, Vector3.UP, 180.0, -6.0, 0.12)
	ring(at - Vector3(0, 0.85, 0), core, 2.4 * size, true)
	ring(at, edge, 1.6 * size, false, Vector3.UP)


## Teleporter: a column of pixels collapsing where the character was.
func blink(at: Vector3, core: Color, edge: Color) -> void:
	_particles(at, core, 14, 0.6, 0.45, Vector3.UP, 20.0, 3.0, 0.1)
	_particles(at, edge, 8, 1.6, 0.35, Vector3.UP, 120.0, 0.0, 0.08)
	ring(at - Vector3(0, 0.85, 0), core, 1.1, true)


## Thruster: an exhaust kick behind a dashing character.
func thrust(at: Vector3, core: Color, edge: Color) -> void:
	_particles(at - Vector3(0, 0.6, 0), core, 10, 2.4, 0.3, Vector3.UP, 140.0, -2.0, 0.09)
	_particles(at - Vector3(0, 0.6, 0), edge, 6, 1.4, 0.4, Vector3.UP, 160.0, -1.0, 0.07)
	ground_pulse(at - Vector3(0, 0.9, 0), core, 0.7)


## Bagworm: the body dissolves into rising checker pixels.
func cloak(at: Vector3, color: Color) -> void:
	_particles(at, color, 12, 1.2, 0.6, Vector3.UP, 50.0, 1.5, 0.1)
	_particles(at, DosStyle.INK, 8, 1.0, 0.6, Vector3.UP, 50.0, 1.5, 0.1)
	ring(at - Vector3(0, 0.85, 0), color, 0.9, true)


## Bail-out: a column of light shooting skyward, Trion pouring out, rings.
func bail_out(at: Vector3, color: Color) -> void:
	var root := Node3D.new()
	add_child(root)
	var outer := _box(Vector3(0.7, 1.0, 0.7), color)
	var inner := _box(Vector3(0.32, 1.02, 0.32), DosStyle.TEXT)
	root.add_child(outer)
	root.add_child(inner)
	var height := 16.0
	var grow := func(k: float) -> void:
		root.scale = Vector3(1.0, height * k, 1.0)
		root.position = at + Vector3(0, height * k * 0.5, 0)
	var tw := root.create_tween()
	tw.tween_method(_stepper(grow), 0.05, 1.0, 0.2)
	tw.tween_interval(0.18)
	for k in [0.6, 0.3, 0.1]:
		tw.tween_callback(func() -> void:
			root.scale.x = k
			root.scale.z = k)
		tw.tween_interval(1.0 / STEP_FPS)
	tw.tween_callback(root.queue_free)
	trion_leak(at + Vector3(0, 0.6, 0), 24)
	ring(at + Vector3(0, 0.05, 0), color, 1.6, true)
	ring(at + Vector3(0, 0.05, 0), DosStyle.TEXT, 1.0, true)


## A ring along the ground (stealth toggles, landings, wires).
func ground_pulse(at: Vector3, color: Color, size: float = 0.9) -> void:
	ring(at, color, size * 1.6, true)


# --- Helpers ------------------------------------------------------------------

## Wraps `f(k)` so k advances in STEP_FPS steps (sprite-like motion).
func _stepper(f: Callable) -> Callable:
	return func(k: float) -> void:
		f.call(floorf(k * 6.0 + 0.0001) / 6.0)


func _particles(at: Vector3, color: Color, amount: int, speed: float, life: float, direction: Vector3, spread: float, gravity_y: float, size: float) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 0.95
	p.amount = maxi(1, amount)
	p.lifetime = life
	p.direction = direction
	p.spread = spread
	p.initial_velocity_min = speed * 0.4
	p.initial_velocity_max = speed
	p.gravity = Vector3(0, gravity_y, 0)
	p.damping_min = 1.0
	p.damping_max = 2.0
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, 1.0))
	curve.add_point(Vector2(0.7, 1.0))
	curve.add_point(Vector2(0.71, 0.5))
	curve.add_point(Vector2(1.0, 0.5))
	p.scale_amount_curve = curve
	var mesh := BoxMesh.new()
	mesh.size = Vector3.ONE * size
	mesh.material = _mat(color)
	p.mesh = mesh
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.position = at
	add_child(p)
	p.emitting = true
	var tw := p.create_tween()
	tw.tween_interval(life + 0.15)
	tw.tween_callback(p.queue_free)


func _box(size: Vector3, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mi.mesh = box
	mi.material_override = _mat(color)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## Flat, unlit palette color, drawn over the world so effects stay readable
## (the palette pass then snaps them exactly).
func _mat(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	mat.disable_receive_shadows = true
	mat.no_depth_test = true
	mat.render_priority = 6
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	mat.alpha_scissor_threshold = 0.5
	return mat


func _bezier(a: Vector3, b: Vector3, c: Vector3, t: float) -> Vector3:
	return a.lerp(b, t).lerp(b.lerp(c, t), t)


## An up vector that is never parallel to `dir` (look_at needs one).
func _safe_up(dir: Vector3) -> Vector3:
	return Vector3.RIGHT if absf(dir.normalized().dot(Vector3.UP)) > 0.98 else Vector3.UP


## A flat crescent in the XZ plane (bulging toward -Z), thick in the middle
## and tapering to points, spanning `sweep` radians.
func _crescent_mesh(radius: float, thickness: float, sweep: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segments := 10
	var prev_in := Vector3.ZERO
	var prev_out := Vector3.ZERO
	for i in segments + 1:
		var t := float(i) / segments
		var a := -sweep * 0.5 + sweep * t
		var w := thickness * sin(t * PI)
		var dir := Vector3(sin(a), 0.0, -cos(a))
		var p_out := dir * (radius + w * 0.5)
		var p_in := dir * (radius - w * 0.5)
		if i > 0:
			st.set_normal(Vector3.UP)
			for v in [prev_in, prev_out, p_out, prev_in, p_out, p_in]:
				st.add_vertex(v)
		prev_in = p_in
		prev_out = p_out
	var mesh := st.commit()
	return mesh
