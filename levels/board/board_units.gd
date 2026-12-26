class_name BoardUnits
extends Node3D
## Visualizes UnitState markers on the hex board: team-colored emissive
## humanoid "Trion body" figures, a facing indicator, a selection ring, and
## name/HP labels. Bailed units are hidden. Units stand on the tile surface
## (HexCoord.GROUND_Y) and are raised by floor * HexCoord.FLOOR_HEIGHT inside or
## on top of buildings.
##
## Fog of war: each unit's `fog` state decides how it is drawn — exact
## (SIGHT), as a pulsing radar ping at `ping_pos` (RADAR), or not at all
## (HIDDEN). Provides tween helpers for the replay controller.
##
## Each figure is the same character the menus draw (PixelAgent, the Squad
## and Home pages) built in 3D: the suit in the unit's type color
## (UiTheme.unit_color: three Attackers read as three Attacker-red suits,
## friend or foe), the squad position's hair (PixelAgent.HAIR), the main
## trigger in the right hand and the sub trigger in the left (PixelAgent's
## hand rules), and the rest of the loadout worn the same way: blades
## sheathed at the hip, rifles slung on the back, Trion cubes orbiting the
## head, a Shield hex on the forearm, Bagworm as a cape, Grasshopper as
## glowing ankle bands, Spider as a spool on the belt. Team identity is the
## ring at the feet, the facing chevron, the glowing shoulder seams and the
## jacket hem, belt and cuffs.
##
## Each figure is jointed (Rig): legs and arms swing on hip and shoulder
## pivots, the head turns. Walking is driven by how fast the figure is
## actually moving on screen (any tween, any frame rate), so the stride
## always matches the ground covered; attacks raise and swing the
## main-hand arm, hits snap the head back.
##
## In the pixel look a sword fighter (sprite_id) is drawn as an animated
## sprite (FighterSprite on a SpriteStage) wherever the camera is the
## orthographic overview. Its 3D figure stays, casting the shadow, and is
## what first person shows. The sprite only ever follows its marker: a
## character the view hides has no sprite, and nothing plays on it.
##
## First person (set_viewer / eye_of): the character the camera looks
## through has its body, HP bar and tag hidden so they never block the view.


var _hex_size: float = 1.0
var _markers: Dictionary = {}        # UnitState -> Node3D
var _hp_labels: Dictionary = {}      # UnitState -> Label3D
var _figures: Dictionary = {}        # UnitState -> Node3D (rotates to facing)
var _body_materials: Dictionary = {} # UnitState -> Array[StandardMaterial3D]
var _base_colors: Dictionary = {}    # StandardMaterial3D -> Color (opaque)
var _rings: Dictionary = {}          # UnitState -> MeshInstance3D
var _move_tweens: Dictionary = {}    # UnitState -> Tween
var _face_tweens: Dictionary = {}    # UnitState -> Tween
var _ghost: Node3D = null            # translucent movement-destination preview
var _ghost_body: MeshInstance3D = null
var _pings: Dictionary = {}          # UnitState -> Node3D (radar ghost)
var _vision: Node3D = null           # selected character's vision shape
var _squad_vision: Node3D = null     # faint vision of the rest of the squad
var _squad_vision_key := ""
## The selected character's vision outline in world space (for the spotlight).
var _vision_outline := PackedVector3Array()
## World distance over which a vision area fades out at its edge.
const EDGE_FADE := 1.4
var _vision_center := Vector3.ZERO
var _map_bounds := Rect2()           # board extent (XZ) — sight ends at the edge
var _poses: Dictionary = {}          # UnitState -> Node3D (squash / lunge / hop pivot)
var _pose_tweens: Dictionary = {}    # UnitState -> Tween
var _hp_bars: Dictionary = {}        # UnitState -> MeshInstance3D (hp_bar.gdshader)
var _hp_shown: Dictionary = {}       # UnitState -> HP fraction the bar shows
var _selected: UnitState = null
var _time := 0.0
var _hp_material: ShaderMaterial

## One-shot combat effects (tracers, slashes, popups); rebuilt by setup().
var fx: BoardFx
## Visual size of every figure, its rings and labels (the portrait arena draws
## large units). Cosmetic only: picking and rules use UnitState positions.
## Set before setup().
var unit_scale := 1.0
## Per-unit emphasis (set_focus_unit): the figure eases toward this factor.
var _emphasis: Dictionary = {}       # UnitState -> target factor
var _emphasis_now: Dictionary = {}   # UnitState -> current factor
var _rigs: Dictionary = {}           # UnitState -> Rig (limb pivots and their state)
var _variants: Dictionary = {}       # UnitState -> squad position (PixelAgent hair)
## The character the first-person camera looks through (hidden), or null.
var _viewer: UnitState = null

## Metres covered by one full walk cycle (two steps).
const STRIDE_M := 1.1
## Ground speed (m/s) at which the walk reaches its full swing.
const FULL_STRIDE_SPEED := 1.8
## Weapon-arm angles (rotation about the shoulder's x axis; negative swings
## forward): raised over the head for a melee wind-up, the follow-through
## past the hip, and held level to aim a shot.
const ARM_RAISED := -2.5
const ARM_FOLLOW := 0.45
const ARM_AIM := -1.45


## A figure's joints and their animation state.
class Rig:
	var legs: Array[Node3D] = []
	## [main / right hand arm (-x side: the figure faces +z), sub / left arm].
	var arms: Array[Node3D] = []
	var head: Node3D
	## The rifle (held at the chest; raised to the eye while aiming), or null.
	var gun: Node3D
	var gun_rest := Vector3.ZERO
	## Two-handed weapon: the off arm follows the weapon arm when aiming.
	var two_hands := false
	var phase := 0.0
	var stride := 0.0
	var last := Vector3.INF
	## 0..1: how far the weapon arm follows `act_angle` instead of the walk.
	var act := 0.0
	var act_angle := 0.0
	## 1 on a hit, easing back to 0 (the head snaps back).
	var flinch := 0.0
	var tween: Tween

	func kill() -> void:
		if tween != null and tween.is_valid():
			tween.kill()
		tween = null

## Sprite fighters: UnitState -> FighterSprite, and the stage they stand on
## (null when nobody is one).
var _sprites: Dictionary = {}
var _stage: SpriteStage = null
## Whether the 3D figures of sprite fighters are down to their shadows.
var _sprites_on := {}                # UnitState -> bool
var _ground_speed: Dictionary = {}   # UnitState -> metres per second

const TEAM_COLORS: Array[Color] = DosStyle.TEAM
## The x-ray silhouette pass (see unit_xray.gdshader).
const XRAY_SHADER := preload("res://levels/board/unit_xray.gdshader")
const SELECT_COLOR := DosStyle.ACTIVE
const HIT_COLOR := DosStyle.DAMAGE
## Seconds per frame of stepped (sprite-like) hit animation.
const HIT_FRAME := 1.0 / 15.0
## Canvas layer of the 2D name/Trion tags (pixel_tags): over the palette
## pass, under the HUD.
const TAG_LAYER := 0

## Draw names, Trion and its bar as 2D pixel-font tags (DosStyle) instead of in
## 3D: 3D text can't stay crisp at the pixel-art render resolution, and 2D tags
## can make room for each other (lay_out_tags).
var pixel_tags := false:
	set(v):
		pixel_tags = v
		_ensure_tags()
## The part of the canvas tags must stay inside (empty: all of it).
var tag_area := Rect2()
var _tag_view: Control = null
var _tag_shift: Dictionary = {}      # UnitState -> how far its tag stood aside last frame
var _name_labels: Dictionary = {}    # UnitState -> Label3D (hidden with pixel_tags)


func _ready() -> void:
	# The pixel look draws every scene's tags in the pixel font (GameStyle).
	if GameStyle.pixel() and not pixel_tags:
		pixel_tags = true


## Team identity color (DosStyle: light cyan vs light red). The team ring's
## shape (circle vs diamond) and the facing chevron back it up.
static func team_color(team: int) -> Color:
	return TEAM_COLORS[side(team)]


## The team drawn as "ours" (cyan, round ring). The portrait arena sets it, so
## each player sees their own squad in the same colour.
static var own_team := 0


## 0 for the team drawn as ours, 1 for the rival.
static func side(team: int) -> int:
	return 0 if team == own_team else 1


## Takes in what the server now tells of the rivals (`squad`, encoded units:
## the real loadout once one was in sight) and rebuilds the figures if any
## changed. Returns whether it did.
func learn_rivals(rivals: Array[UnitState], squad: Array, all: Array[UnitState]) -> bool:
	var changed := false
	for i in mini(rivals.size(), squad.size()):
		if squad[i] is Dictionary and JSON.stringify(PlanCodec.encode_unit(rivals[i].unit_data)) \
				!= JSON.stringify(PlanCodec.encode_unit(PlanCodec.decode_unit(squad[i]))):
			rivals[i].unit_data = PlanCodec.decode_unit(squad[i])
			changed = true
	if changed:
		setup(all, _hex_size)
		refresh()
	return changed


## Clears existing markers and spawns one per unit.
func setup(units: Array[UnitState], hex_size: float) -> void:
	_hex_size = hex_size
	for c in get_children():
		c.queue_free()
	_tag_view = null   # freed with the other children; rebuilt below
	_name_labels.clear()
	_tag_shift.clear()
	_markers.clear()
	_hp_labels.clear()
	_figures.clear()
	_body_materials.clear()
	_base_colors.clear()
	_rings.clear()
	_pings.clear()
	_vision = null
	_squad_vision = null
	_squad_vision_key = ""
	_move_tweens.clear()
	_face_tweens.clear()
	_ghost = null
	_ghost_body = null
	_poses.clear()
	_pose_tweens.clear()
	_hp_bars.clear()
	_hp_shown.clear()
	_emphasis.clear()
	_emphasis_now.clear()
	_rigs.clear()
	_sprites.clear()
	_sprites_on.clear()
	_ground_speed.clear()
	_stage = null
	_viewer = null
	_selected = null
	fx = BoardFx.new()
	fx.name = "Fx"
	add_child(fx)
	_variants.clear()
	var per_team := {}
	for u in units:
		_variants[u] = int(per_team.get(u.team, 0))
		per_team[u.team] = _variants[u] + 1
	for u in units:
		_spawn_marker(u)
	for u in units:
		_spawn_sprite(u)
	_ensure_tags()


## Idle life: figures breathe and bob slightly out of phase, and the selected
## unit's ring pulses. Cosmetic only (touches the figure node, never the
## marker root that the replay tweens).
func _process(delta: float) -> void:
	_time += delta
	var i := 0
	for u in _figures:
		var fig: Node3D = _figures[u]
		if not is_instance_valid(fig):
			continue
		var e := lerpf(float(_emphasis_now.get(u, 1.0)), float(_emphasis.get(u, 1.0)), clampf(delta * 12.0, 0.0, 1.0))
		_emphasis_now[u] = e
		var rig: Rig = _rigs.get(u)
		var stride := _animate_rig(u, rig, delta, i) if rig != null else 0.0
		_animate_sprite(u, stride, delta)
		if fig.is_visible_in_tree():
			var t := _time * 2.1 + i * 1.7
			var s := 1.15 * unit_scale * e
			# Breathing at rest; a bounce on every step while walking.
			var step_bob := absf(sin(rig.phase)) * 0.045 * stride if rig != null else 0.0
			fig.position.y = 0.012 + sin(t) * 0.012 * (1.0 - stride) + step_bob
			fig.scale = Vector3(s, s * (1.0 + sin(t + 0.6) * 0.012), s)
		i += 1
	if _selected != null and _rings.has(_selected):
		var ring: MeshInstance3D = _rings[_selected]
		var k := (1.0 + 0.07 * sin(_time * 4.0)) * unit_scale * float(_emphasis_now.get(_selected, 1.0))
		ring.scale = Vector3(k, 1.0, k)
		ring.rotation.y = _time * 0.6


## One frame of a figure's limbs: the walk from its real ground speed, idle
## sway, the weapon arm's attack pose, the head. Returns the walk amount 0..1.
func _animate_rig(u: UnitState, rig: Rig, delta: float, i: int) -> float:
	var root: Node3D = _markers.get(u)
	if root == null or not is_instance_valid(root) or not root.is_inside_tree():
		return 0.0
	var p := root.global_position
	var speed := 0.0
	if rig.last != Vector3.INF and delta > 0.0:
		var d := Vector2(p.x - rig.last.x, p.z - rig.last.z).length()
		# A teleport (refresh, fog reveal) is not a walk.
		speed = d / delta if d < 2.0 else 0.0
	rig.last = p
	_ground_speed[u] = speed
	rig.stride = lerpf(rig.stride, clampf(speed / FULL_STRIDE_SPEED, 0.0, 1.0), clampf(delta * 10.0, 0.0, 1.0))
	if rig.stride < 0.01:
		rig.stride = 0.0
	rig.phase = fmod(rig.phase + speed * delta * TAU / STRIDE_M, TAU)
	rig.flinch = move_toward(rig.flinch, 0.0, delta * 3.5)
	var sw := sin(rig.phase) * rig.stride
	var idle := sin(_time * 1.6 + i * 2.3) * 0.06 * (1.0 - rig.stride)
	if rig.legs.size() == 2:
		rig.legs[0].rotation.x = sw * 0.75
		rig.legs[1].rotation.x = -sw * 0.75
		# The back leg bends a touch at the knee-less hip: lift it slightly.
		rig.legs[0].position.y = rig.legs[0].get_meta(&"y0", 0.6) + maxf(0.0, -sw) * 0.04
		rig.legs[1].position.y = rig.legs[1].get_meta(&"y0", 0.6) + maxf(0.0, sw) * 0.04
	if rig.arms.size() == 2:
		var walk_arm := -sw * 0.6 + idle
		rig.arms[0].rotation.x = lerpf(walk_arm, rig.act_angle, rig.act)
		var off := sw * 0.6 - idle
		rig.arms[1].rotation.x = lerpf(off, rig.act_angle * 0.92, rig.act) if rig.two_hands else off
		# Arms swing out a little when raised, so they clear the body.
		rig.arms[0].rotation.z = -(0.12 + 0.25 * rig.act)
	if rig.head != null:
		rig.head.rotation.x = -rig.flinch * 0.55
		rig.head.rotation.y = sin(_time * 0.7 + i) * 0.18 * (1.0 - rig.stride) * (1.0 - rig.act)
	if rig.gun != null:
		rig.gun.position = rig.gun_rest + Vector3(0.0, 0.2, 0.08) * rig.act
	return rig.stride


## Eases the weapon arm toward `angle` (act 0 -> `weight`) over `time`.
func _arm_to(u: UnitState, angle: float, weight: float, time: float) -> Tween:
	var rig: Rig = _rigs.get(u)
	var root: Node3D = _markers.get(u)
	if rig == null or root == null:
		return null
	rig.kill()
	var from_angle := rig.act_angle if rig.act > 0.01 else angle
	var from_act := rig.act
	var tw := root.create_tween()
	tw.tween_method(func(k: float) -> void:
		rig.act_angle = lerpf(from_angle, angle, k)
		rig.act = lerpf(from_act, weight, k), 0.0, 1.0, maxf(0.01, time)) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	rig.tween = tw
	return tw


## Drops the weapon arm back to the walk (after an attack, on refresh).
func _arm_rest(u: UnitState, time: float = 0.0) -> void:
	var rig: Rig = _rigs.get(u)
	if rig == null:
		return
	if time <= 0.0:
		rig.kill()
		rig.act = 0.0
		return
	_arm_to(u, rig.act_angle, 0.0, time)


# --- First person -------------------------------------------------------------

## Hides `u`'s body, HP bar and tag (the first-person camera is in its head);
## null shows everyone again.
func set_viewer(u: UnitState) -> void:
	if _viewer != null and _viewer != u:
		_show_body(_viewer, true)
	_viewer = u
	if u != null:
		_show_body(u, false)


func viewer() -> UnitState:
	return _viewer


func _show_body(u: UnitState, show: bool) -> void:
	var pose: Node3D = _poses.get(u)   # a sprite fighter follows it
	if pose != null and is_instance_valid(pose):
		pose.visible = show
	# The 3D labels only show in the classic look (pixel_tags draws 2D).
	for n in [_name_labels.get(u), _hp_labels.get(u), _hp_bars.get(u)]:
		if n != null and is_instance_valid(n):
			(n as Node3D).visible = show and not pixel_tags


## Where `u`'s eyes are right now (mid-step, mid-hop and mid-lunge included)
## and which way the figure faces: {pos: Vector3, yaw: float (the figure's
## local +Z is forward)}. {} when it can't be looked through (bailed out,
## not drawn).
func eye_of(u: UnitState) -> Dictionary:
	if u == null or u.is_bailed or not _markers.has(u):
		return {}
	var root: Node3D = _markers[u]
	var fig: Node3D = _figures.get(u)
	var pose: Node3D = _poses.get(u)
	if not is_instance_valid(root) or not root.is_inside_tree() or fig == null:
		return {}
	var yaw := fig.rotation.y
	var fwd := Vector3(sin(yaw), 0.0, cos(yaw))
	var lift := pose.position if pose != null else Vector3.ZERO
	return { "pos": root.global_position + lift + Vector3(0.0, 1.5 * unit_scale, 0.0) + fwd * 0.2, "yaw": yaw }


## Updates HP labels, fog visibility, and stealth alpha without moving markers.
func update_labels() -> void:
	for u in _markers:
		var label: Label3D = _hp_labels[u]
		label.text = str(u.trion_hp)
		_set_hp_bar(u, true)
		if not u.is_bailed:
			_markers[u].visible = u.fog == Visibility.State.SIGHT
		_apply_body_style(u)
	apply_fog()


## Shows/hides markers and radar pings from each unit's fog state.
func apply_fog() -> void:
	for u in _markers:
		var state: int = u.fog
		if not u.is_bailed:
			_markers[u].visible = state == Visibility.State.SIGHT
		var show_ping: bool = state == Visibility.State.RADAR and not u.is_bailed
		var ping: Node3D = _pings.get(u)
		if show_ping:
			if ping == null:
				ping = _build_ping(u)
				_pings[u] = ping
			var p := Vector3(u.ping_pos.x, HexCoord.GROUND_Y, u.ping_pos.y)
			ping.position = p
			ping.visible = true
		elif ping != null:
			ping.visible = false


## Hard-syncs every marker to the unit's current hex/facing/HP. Kills tweens.
func refresh() -> void:
	for u in _markers:
		_kill_tween(_move_tweens, u)
		_kill_tween(_face_tweens, u)
		_kill_tween(_pose_tweens, u)
		_reset_pose(u)
		_arm_rest(u)
		var root: Node3D = _markers[u]
		root.scale = Vector3.ONE
		root.position = _world_pos(u)
		root.visible = not u.is_bailed and u.fog == Visibility.State.SIGHT
		var label: Label3D = _hp_labels[u]
		label.text = str(u.trion_hp)
		_set_hp_bar(u, false)
		(_figures[u] as Node3D).rotation.y = _facing_yaw(u.facing)
	# Radar pings follow the fog state as well: without this they only ever
	# appeared mid-replay, and planning had no blips at all.
	apply_fog()


## Places one marker at its unit's position/facing immediately (no tween).
func snap(u: UnitState) -> void:
	var root: Node3D = _markers.get(u)
	if root == null:
		return
	_kill_tween(_move_tweens, u)
	_kill_tween(_face_tweens, u)
	_kill_tween(_pose_tweens, u)
	_reset_pose(u)
	root.position = _world_pos(u)
	(_figures[u] as Node3D).rotation.y = _facing_yaw(u.facing)


## Shows the selection ring under `u` (or clears it when null).
func set_selected(u: UnitState) -> void:
	_selected = u
	for key in _rings:
		var ring: MeshInstance3D = _rings[key]
		ring.visible = key == u


## Hidden-in-plain-sight meshes with materials the board only uses later
## (a Bagworm-stealthed body is a translucent lit material), so ShaderWarmup
## compiles them now rather than mid-match. Tiny and inside a torso; the
## caller frees them once warmed up.
func add_warmup_extras() -> Array[Node3D]:
	var out: Array[Node3D] = []
	for u in _figures:
		var mats: Array = _body_materials.get(u, [])
		if mats.is_empty() or not (_figures[u] as Node3D).is_visible_in_tree():
			continue
		var stealth := (mats[0] as StandardMaterial3D).duplicate() as StandardMaterial3D
		stealth.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		var mi := _part(BoxMesh.new(), Vector3(0.02, 0.02, 0.02), Vector3(0, 0.9, 0), stealth)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		(_figures[u] as Node3D).add_child(mi)
		out.append(mi)
		break
	return out


## Makes `u` the character being planned: it grows, the rest of its squad
## shrinks a little (enemies keep their size). null resets everyone.
func set_focus_unit(u: UnitState) -> void:
	for key in _figures:
		var other: UnitState = key
		if u == null or other.team != u.team:
			_emphasis[other] = 1.0
		else:
			_emphasis[other] = 1.3 if other == u else 0.82


## World position of a unit's chest (where shots leave from and land).
func chest_pos(u: UnitState) -> Vector3:
	return _world_pos(u) + Vector3(0, 0.95 * unit_scale, 0)


## World position just above a unit's head (damage numbers).
func head_pos(u: UnitState) -> Vector3:
	return _world_pos(u) + Vector3(0, 1.75 * unit_scale, 0)


## Everyone the player is shown right now, for LensCutouts: one lens_subject
## each. Whoever fog of war hides, and whoever bailed out, is not in it.
func lens_subjects() -> Array:
	var out: Array = []
	for u in _markers:
		var s := lens_subject(u)
		if not s.is_empty():
			out.append(s)
	return out


## Where `u` is drawn (mid-step included): { unit, feet, height, color, main
## (it is the selected one) }, or {} when the player doesn't see it.
func lens_subject(u: UnitState) -> Dictionary:
	var root: Node3D = _markers.get(u)
	var pose: Node3D = _poses.get(u)
	if root == null or pose == null or u.is_bailed or u.fog != Visibility.State.SIGHT or not pose.is_visible_in_tree():
		return {}
	return { "unit": u, "feet": pose.global_position, "color": team_color(u.team), "main": u == _selected,
		"height": 1.95 * unit_scale * float(_emphasis_now.get(u, 1.0)) }


func has_marker(u: UnitState) -> bool:
	return _markers.has(u)


# --- Tween Helpers ----------------------------------------------------------

## Moves a marker from its current position to `world` with a little
## character: a quick crouch (anticipation), a stretched hop along the way,
## and a squash on landing. Total time is `duration`, same as before.
func tween_to(u: UnitState, world: Vector3, duration: float = 0.35) -> void:
	var root: Node3D = _markers.get(u)
	if root == null:
		return
	_kill_tween(_move_tweens, u)
	var windup := duration * 0.16
	var travel := duration - windup
	var tw := root.create_tween()
	tw.tween_interval(windup)
	tw.tween_property(root, "position", world, travel) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_move_tweens[u] = tw

	var pose: Node3D = _poses.get(u)
	if pose == null:
		return
	_kill_tween(_pose_tweens, u)
	var climb := absf(world.y - root.position.y) > 0.1
	var hop := 0.3 if climb else 0.12
	var ptw := pose.create_tween()
	ptw.tween_property(pose, "scale", Vector3(1.1, 0.86, 1.1), windup).set_ease(Tween.EASE_OUT)
	ptw.tween_property(pose, "scale", Vector3(0.93, 1.1, 0.93), travel * 0.45).set_ease(Tween.EASE_OUT)
	ptw.parallel().tween_property(pose, "position:y", hop, travel * 0.45) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	ptw.tween_property(pose, "position:y", 0.0, travel * 0.4) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	ptw.parallel().tween_property(pose, "scale", Vector3.ONE, travel * 0.4)
	ptw.tween_property(pose, "scale", Vector3(1.1, 0.9, 1.1), travel * 0.07)
	ptw.tween_property(pose, "scale", Vector3.ONE, travel * 0.08)
	ptw.tween_callback(_reset_pose.bind(u))
	_pose_tweens[u] = ptw


## Smooth, even motion to `world` over `duration` (replay frames), turning
## to `facing` on the way. A gentle stride bob plays while it moves.
func glide_to(u: UnitState, world: Vector3, facing: float, duration: float) -> void:
	var root: Node3D = _markers.get(u)
	if root == null:
		return
	_kill_tween(_move_tweens, u)
	var moving := root.position.distance_to(world) > 0.01
	if moving:
		var tw := root.create_tween()
		tw.tween_property(root, "position", world, duration)
		_move_tweens[u] = tw
		var pose: Node3D = _poses.get(u)
		if pose != null and not _pose_tweens.has(u):
			var ptw := pose.create_tween()
			ptw.tween_property(pose, "position:y", 0.06, duration * 0.5).set_trans(Tween.TRANS_SINE)
			ptw.tween_property(pose, "position:y", 0.0, duration * 0.5).set_trans(Tween.TRANS_SINE)
	tween_facing(u, facing, minf(duration, 0.2))


## Turns the figure toward a new facing (shortest way round).
func tween_facing(u: UnitState, facing: float, duration: float = 0.35) -> void:
	var fig: Node3D = _figures.get(u)
	if fig == null:
		return
	_kill_tween(_face_tweens, u)
	var target := fig.rotation.y + wrapf(_facing_yaw(facing) - fig.rotation.y, -PI, PI)
	var tw := fig.create_tween()
	tw.tween_property(fig, "rotation:y", target, duration) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_face_tweens[u] = tw


## Attack motion: a melee lunge toward `toward` (world position), or a short
## recoil away from it for ranged shots.
func play_attack(u: UnitState, toward: Vector3, melee: bool) -> void:
	var pose: Node3D = _poses.get(u)
	var root: Node3D = _markers.get(u)
	if pose == null or root == null:
		return
	var dir := toward - root.position
	dir.y = 0.0
	if dir.length() < 0.001:
		return
	dir = dir.normalized()
	_kill_tween(_pose_tweens, u)
	if _sprite_seen(u):
		(_sprites[u] as FighterSprite).strike()
	# The weapon arm: a melee chop down through the target, or a level shot
	# with a kick of recoil; then back to the walk.
	var arm := _arm_to(u, ARM_FOLLOW if melee else ARM_AIM - 0.35, 1.0, HIT_FRAME * (1.5 if melee else 1.0))
	if arm != null:
		arm.tween_interval(HIT_FRAME * 3.0)
		arm.tween_callback(_arm_rest.bind(u, 0.3))
	# Release from the wind-up pose (play_windup): a snap, a held frame, return.
	var tw := pose.create_tween()
	if melee:
		tw.tween_callback(func() -> void:
			pose.position = dir * 0.55
			pose.scale = Vector3(0.86, 1.14, 0.86))
		tw.tween_interval(HIT_FRAME * 2.0)
		tw.tween_callback(func() -> void:
			pose.position = dir * 0.42
			pose.scale = Vector3(1.06, 0.94, 1.06))
		tw.tween_interval(HIT_FRAME)
		tw.tween_property(pose, "position", Vector3.ZERO, 0.18).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(pose, "scale", Vector3.ONE, 0.18)
	else:
		tw.tween_callback(func() -> void:
			pose.position = -dir * 0.2
			pose.scale = Vector3(1.1, 0.9, 1.1))
		tw.tween_interval(HIT_FRAME)
		tw.tween_property(pose, "position", Vector3.ZERO, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(pose, "scale", Vector3.ONE, 0.2)
	tw.tween_callback(_reset_pose.bind(u))
	_pose_tweens[u] = tw


## Anticipation before an attack: over `time` the character pulls back from
## `toward` and crouches (deeper for melee), and holds until play_attack.
func play_windup(u: UnitState, toward: Vector3, melee: bool, time: float) -> void:
	var pose: Node3D = _poses.get(u)
	var root: Node3D = _markers.get(u)
	if pose == null or root == null:
		return
	var dir := toward - root.position
	dir.y = 0.0
	if dir.length() < 0.001:
		return
	dir = dir.normalized()
	_kill_tween(_pose_tweens, u)
	_reset_pose(u)
	if _sprite_seen(u):
		(_sprites[u] as FighterSprite).wind_up()
	# Weapon raised over the head (melee) or levelled at the target (shots).
	_arm_to(u, ARM_RAISED if melee else ARM_AIM, 1.0, time * 0.6)
	var back := -dir * (0.18 if melee else 0.08)
	var squash := Vector3(1.14, 0.84, 1.14) if melee else Vector3(1.06, 0.94, 1.06)
	var tw := pose.create_tween()
	tw.tween_property(pose, "position", back, time * 0.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(pose, "scale", squash, time * 0.6)
	# A shiver while holding the pose.
	tw.tween_callback(func() -> void: pose.position = back + dir.cross(Vector3.UP) * 0.03)
	tw.tween_interval(HIT_FRAME * 0.5)
	tw.tween_callback(func() -> void: pose.position = back)
	_pose_tweens[u] = tw


## A unit taking damage: a white pop, then red fading back to its colors,
## with a squash-and-knockback away from `from_dir` (the attacker's side).
func flash_hit(u: UnitState, from_dir: Vector3 = Vector3.ZERO, heavy: bool = false) -> void:
	var root: Node3D = _markers.get(u)
	var mats: Array = _body_materials.get(u, [])
	if root == null or mats.is_empty():
		return
	# Stepped blink like a sprite hit: white, red, white, red, back.
	var tw := root.create_tween()
	var frames: Array = [Color.WHITE, HIT_COLOR, Color.WHITE, HIT_COLOR] if heavy else [Color.WHITE, HIT_COLOR, Color.WHITE]
	for col in frames:
		tw.tween_callback(func() -> void:
			for m in mats:
				var mat: StandardMaterial3D = m
				mat.albedo_color = Color(col, mat.albedo_color.a)
			if _sprites.has(u):
				(_sprites[u] as FighterSprite).flash(col))
		tw.tween_interval(HIT_FRAME)
	tw.tween_callback(_apply_body_style.bind(u))
	if _sprite_seen(u):
		(_sprites[u] as FighterSprite).hit()
	var rig: Rig = _rigs.get(u)
	if rig != null:
		rig.flinch = 1.0 if heavy else 0.7
		_arm_rest(u, 0.15)

	var pose: Node3D = _poses.get(u)
	if pose == null:
		return
	_kill_tween(_pose_tweens, u)
	_reset_pose(u)
	var push := Vector3(from_dir.x, 0.0, from_dir.z)
	push = -push.normalized() * (0.42 if heavy else 0.22) if push.length() > 0.001 else Vector3.ZERO
	var ptw := pose.create_tween()
	# A held squash frame reads as a beat of hit-stop before the rebound.
	ptw.tween_callback(func() -> void:
		pose.scale = Vector3(1.26, 0.76, 1.26)
		pose.position = push)
	ptw.tween_interval(HIT_FRAME * (2.0 if heavy else 1.0))
	ptw.tween_property(pose, "scale", Vector3.ONE, 0.3).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	ptw.parallel().tween_property(pose, "position", Vector3.ZERO, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	ptw.tween_callback(_reset_pose.bind(u))
	_pose_tweens[u] = ptw


## Bail-out: the body flashes white, stretches into a streak of light, and is
## gone, with a beam shooting skyward.
func play_bail(u: UnitState) -> void:
	var root: Node3D = _markers.get(u)
	if root == null:
		return
	_kill_tween(_move_tweens, u)
	_kill_tween(_face_tweens, u)
	_kill_tween(_pose_tweens, u)
	_reset_pose(u)
	if fx != null and root.visible:
		fx.bail_out(root.position, BoardUnits.team_color(u.team))
	for m in _body_materials.get(u, []):
		(m as StandardMaterial3D).albedo_color = Color(1.8, 1.8, 1.8)
	if _sprites.has(u):
		(_sprites[u] as FighterSprite).flash(Color.WHITE)
	var tw := root.create_tween()
	tw.tween_property(root, "scale", Vector3(1.15, 0.85, 1.15), 0.07)
	tw.tween_property(root, "scale", Vector3(0.04, 2.6, 0.04), 0.24) \
		.set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_IN)
	tw.tween_callback(func() -> void: root.visible = false)


# --- Sprite fighters --------------------------------------------------------

## The baked character that plays `u` in the pixel look, or "" for its 3D
## figure: so far only the sword fighters have one.
static func sprite_id(u: UnitState) -> String:
	if not GameStyle.pixel() or u == null or u.unit_data == null:
		return ""
	return "nagi" if UiTheme.unit_categories(u.unit_data) == ["attacker"] else ""


func _spawn_sprite(u: UnitState) -> void:
	var id := sprite_id(u)
	if id == "":
		return
	var sheet := SpriteSheet.open("res://style/sprites/%s.json" % id)
	if sheet == null or sheet.atlas == null:
		return
	if _stage == null:
		_stage = SpriteStage.new()
		_stage.before_draw = _place_sprites
		add_child(_stage)
	var sprite := FighterSprite.new()
	sprite.name = "Sprite_" + u.display_name()
	sprite.setup(sheet, side(u.team), u.unit_data.skin)
	sprite.visible = false
	_stage.add_fighter(sprite)
	_sprites[u] = sprite


## Whether `u` is a sprite fighter the player can see right now. Anything it
## should act out is dropped otherwise (fog of war).
func _sprite_seen(u: UnitState) -> bool:
	var root: Node3D = _markers.get(u)
	var pose: Node3D = _poses.get(u)
	return _sprites.has(u) and root != null and root.is_visible_in_tree() and pose.visible


func _animate_sprite(u: UnitState, stride: float, delta: float) -> void:
	var sprite: FighterSprite = _sprites.get(u)
	if sprite == null:
		return
	if not _sprite_seen(u):
		sprite.rest()
		return
	sprite.walk(float(_ground_speed.get(u, 0.0)), stride > 0.2, delta)


## Stands every sprite where its marker is drawn, for board camera `cam` (see
## SpriteStage.before_draw). Returns whether any shows.
func _place_sprites(cam: Camera3D) -> bool:
	var on := SpriteStage.draws(cam)
	var any := false
	var px := cam.size / float(_stage.screen_size().y) if on else 1.0
	for u in _sprites:
		var sprite: FighterSprite = _sprites[u]
		_show_figure(u, not on)
		sprite.visible = on and _sprite_seen(u)
		if not sprite.visible:
			continue
		any = true
		var fig: Node3D = _figures[u]
		var root: Node3D = _markers[u]
		var back := cam.global_basis.z
		sprite.playback.facing_yaw = fig.rotation.y
		sprite.playback.camera_yaw = atan2(back.x, back.z)
		sprite.playback.advance(0.0)
		sprite.size = 1.15 * unit_scale * float(_emphasis_now.get(u, 1.0))
		sprite.stretch = Vector2(root.scale.x, root.scale.y)
		sprite.place(snap_to_pixels((_poses[u] as Node3D).global_position, cam, px))
	return any


## `at` moved within the view plane to a corner between screen pixels, `px`
## metres each: a figure standing still never shimmers.
static func snap_to_pixels(at: Vector3, cam: Camera3D, px: float) -> Vector3:
	var b := cam.global_basis
	var o := cam.get_camera_transform().origin
	var x := (at - o).dot(b.x)
	var y := (at - o).dot(b.y)
	return at + b.x * (roundf(x / px) * px - x) + b.y * (roundf(y / px) * px - y)


## The 3D figure of a sprite fighter in full (first person), or only its
## shadow and the chevron at its feet.
func _show_figure(u: UnitState, full: bool) -> void:
	if _sprites_on.get(u) == not full:
		return
	_sprites_on[u] = not full
	for n in (_figures[u] as Node3D).find_children("*", "GeometryInstance3D", true, false):
		var g := n as GeometryInstance3D
		if g.name == &"FacingChevron":
			continue
		g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if full else GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY


# --- Ghost Preview ----------------------------------------------------------

## Shows a translucent "ghost" of `u` at `hex` (movement destination preview).
func show_ghost(u: UnitState, pos: Vector2, level: int = 0, facing: float = INF) -> void:
	if _ghost == null:
		_ghost = _build_ghost()
	var team_color := BoardUnits.team_color(u.team)
	var mat: StandardMaterial3D = _ghost_body.material_override
	mat.albedo_color = Color(team_color.r, team_color.g, team_color.b, 0.35)
	mat.emission = team_color
	_ghost.position = Vector3(pos.x, HexCoord.GROUND_Y + level * HexCoord.FLOOR_HEIGHT, pos.y)
	_ghost.scale = Vector3.ONE * unit_scale
	if is_finite(facing):
		_ghost.rotation.y = _facing_yaw(facing)
	_ghost.visible = true


# --- Vision Cones --------------------------------------------------------------

## Draws the selected character's vision at (hex, floor) facing `facing`:
## one shape combining the all-round detection radius and the long sight cone
## (Visibility.profile), occluded by the city in 3D. Every edge comes from a
## physics raycast fired from the character's eye height against the
## building solids, so the shape is exactly what the character can see.
## Inside a building it sees out only within WINDOW_REACH of the outer wall
## (`own_rect` is the building it stands in, if any). Shadow-casting lights
## at eye height light the same area (buildings throw real shadows).
## Planning shows it at the unit's projected position and facing.
func show_vision(u: UnitState, pos: Vector2, level: int, facing: float, own_rect: Dictionary = {}) -> void:
	clear_vision()
	_vision = _build_vision(u, pos, level, facing, own_rect, true)
	_vision.name = "SelectedVision"
	add_child(_vision)


## Faint vision shapes for the rest of the squad, so you can always tell
## where every character is looking. `entries`: [{unit, hex, floor, facing,
## own_rect}]. Rebuilt only when something in it changed.
func show_squad_vision(entries: Array) -> void:
	var key := ""
	for e in entries:
		key += "%s|%.2f,%.2f|%d|%.3f;" % [str(e["unit"].get_instance_id()), (e["pos"] as Vector2).x, (e["pos"] as Vector2).y, int(e["level"]), float(e["facing"])]
	if _squad_vision != null and key == _squad_vision_key:
		_squad_vision.visible = true
		return
	clear_squad_vision()
	_squad_vision_key = key
	_squad_vision = Node3D.new()
	_squad_vision.name = "SquadVision"
	add_child(_squad_vision)
	for e in entries:
		_squad_vision.add_child(_build_vision(e["unit"], e["pos"], int(e["level"]), float(e["facing"]), e.get("own_rect", {}), false))


func clear_squad_vision() -> void:
	if _squad_vision != null:
		_squad_vision.queue_free()
		_squad_vision = null
	_squad_vision_key = ""


func hide_squad_vision() -> void:
	if _squad_vision != null:
		_squad_vision.visible = false


## One character's combined vision shape; `lit` adds the eye lights and a
## brighter fill (the selected character).
func _build_vision(u: UnitState, pos: Vector2, level: int, facing: float, own_rect: Dictionary, lit: bool) -> Node3D:
	var team_color := BoardUnits.team_color(u.team)
	var saved := [u.pos, u.level, u.facing]
	u.pos = pos
	u.level = level
	u.facing = facing
	var p := Visibility.profile(u)
	u.pos = saved[0]
	u.level = saved[1]
	u.facing = saved[2]

	var fwd := _facing_vector(facing)
	var origin := Vector3(pos.x, HexCoord.GROUND_Y + level * HexCoord.FLOOR_HEIGHT, pos.y)
	var eye := origin + Vector3(0, Visibility.EYE_HEIGHT * HexCoord.FLOOR_HEIGHT, 0)
	var sight_r := float(p["sight_range"]) * _hex_size
	var detect_r := float(p["detect"]) * _hex_size
	var half := float(p["sight_half"])

	var root := Node3D.new()
	root.position = origin + Vector3(0, 0.04 if lit else 0.03, 0)
	# The selected character's area is lit by the spotlight, so its fill
	# stays light; the rest of the squad gets a faint tint.
	var fill := Color(team_color.lerp(Color.WHITE, 0.25), 0.16 if lit else 0.12)
	var pts := _keyhole_points(eye, fwd, detect_r, sight_r, half, own_rect)
	root.add_child(_keyhole_mesh(pts, fill))
	if not lit:
		return root
	_vision_center = root.position
	_vision_outline = PackedVector3Array()
	for p_local in pts:
		_vision_outline.append(root.position + p_local)

	# Light ray casting: real shadowed lights from the eye. Beams start just
	# in front of the figure so its own body doesn't shadow them.
	var tint := team_color.lerp(Color.WHITE, 0.55)
	var lens := eye - root.position + fwd * 0.45 * _hex_size
	root.add_child(_eye_light(lens, fwd, half, sight_r, tint, 2.2))
	var glow := OmniLight3D.new()
	glow.position = eye - root.position + Vector3(0, 1.0, 0)
	glow.omni_range = detect_r
	glow.light_color = tint
	glow.light_energy = 0.8
	glow.shadow_enabled = true
	root.add_child(glow)
	return root


## Outline of the combined vision shape (relative to the character): a
## circle of `detect_r` all round with the sight cone (`half_deg` either side
## of `fwd`) reaching out to `sight_r`. Every point is a raycast, so walls cut
## it. Points never sit exactly on the center, so each keeps its direction.
func _keyhole_points(eye: Vector3, fwd: Vector3, detect_r: float, sight_r: float, half_deg: float,
		own_rect: Dictionary) -> Array[Vector3]:
	var rays: Array = []   # [angle_deg, radius]
	var a := -180.0
	while a < -half_deg:
		rays.append([a, detect_r])
		a += 4.0
	rays.append([-half_deg, detect_r])
	a = -half_deg
	while a <= half_deg:
		rays.append([a, sight_r])
		a += 1.5
	rays.append([half_deg, sight_r])
	rays.append([half_deg, detect_r])
	a = half_deg + 4.0
	while a < 180.0:
		rays.append([a, detect_r])
		a += 4.0
	rays.append([180.0, detect_r])

	var space := get_world_3d().direct_space_state
	var pts: Array[Vector3] = []
	for r in rays:
		var dir := fwd.rotated(Vector3.UP, deg_to_rad(float(r[0])))
		pts.append(dir * maxf(0.05, _ray_reach(space, eye, dir, float(r[1]), own_rect)))
	return pts


## The vision shape as a translucent tint that fades out toward its edge.
func _keyhole_mesh(pts: Array[Vector3], fill: Color) -> Node3D:
	# No hard outline: the tint is strongest around the character and fades
	# to nothing over the last stretch before the edge, so the vision area
	# blends into the shadow outside it.
	var clear := Color(fill, 0.0)
	var core := Color(fill, fill.a * 0.55)
	var fade := EDGE_FADE * _hex_size
	var inner: Array[Vector3] = []
	for p in pts:
		var reach := p.length()
		inner.append(p * maxf(0.0, (reach - minf(fade, reach * 0.6)) / maxf(reach, 0.001)))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(1, pts.size()):
		st.set_normal(Vector3.UP)
		# Center to the start of the fade: a gentle rise in strength.
		st.set_color(core)
		st.add_vertex(Vector3.ZERO)
		st.set_color(fill)
		st.add_vertex(inner[i - 1])
		st.add_vertex(inner[i])
		# The fade band: full strength to transparent at the edge.
		st.set_color(fill)
		st.add_vertex(inner[i - 1])
		st.set_color(clear)
		st.add_vertex(pts[i - 1])
		st.add_vertex(pts[i])
		st.set_color(fill)
		st.add_vertex(inner[i - 1])
		st.set_color(clear)
		st.add_vertex(pts[i])
		st.set_color(fill)
		st.add_vertex(inner[i])
	var body := MeshInstance3D.new()
	body.mesh = st.commit()
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := _flat_material(Color.WHITE)
	mat.vertex_color_use_as_albedo = true
	body.material_override = mat
	var node := Node3D.new()
	node.add_child(body)
	return node


func _flat_material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.no_depth_test = false
	mat.albedo_color = color
	return mat


## World-space direction `u`'s figure faces (for screen markers).
func facing_vector(u: UnitState) -> Vector3:
	return _facing_vector(u.facing)


## Board extent in XZ (vision rays stop at the edge of the map).
func set_map_bounds(bounds: Rect2) -> void:
	_map_bounds = bounds


func clear_vision() -> void:
	if _vision != null:
		_vision.queue_free()
		_vision = null
	_vision_outline = PackedVector3Array()


## World-space outline of what the selected character can see (empty when no
## vision is shown), and the point it is seen from.
func vision_outline() -> PackedVector3Array:
	return _vision_outline


func vision_center() -> Vector3:
	return _vision_center


## Spotlight from the eye along `fwd` (tilted slightly down so the street
## catches the beam); buildings cast its shadows.
func _eye_light(local_eye: Vector3, fwd: Vector3, half_deg: float, radius: float, color: Color, energy: float) -> SpotLight3D:
	var light := SpotLight3D.new()
	light.position = local_eye
	light.spot_range = radius
	light.spot_angle = clampf(half_deg, 1.0, 89.0)
	light.spot_attenuation = 0.6
	light.light_color = color
	light.light_energy = energy
	light.shadow_enabled = true
	var aim := (fwd + Vector3(0, -0.22, 0)).normalized()
	light.basis = Basis.looking_at(aim, Vector3.UP)
	return light


## Distance a sight ray from `eye` along horizontal `dir` travels before a
## wall stops it (physics raycast against the building solids). Inside a
## building, the ray may only leave through the outer wall within
## Visibility.WINDOW_REACH of the character.
func _ray_reach(space: PhysicsDirectSpaceState3D, eye: Vector3, dir: Vector3, radius: float, own_rect: Dictionary) -> float:
	var start := eye
	var limit := radius
	if _map_bounds.has_area():
		limit = minf(limit, _box_exit_2d(Vector2(eye.x, eye.z), Vector2(dir.x, dir.z), _map_bounds))
	if not own_rect.is_empty():
		var exit := CityBox.exit_distance(own_rect, Vector2(eye.x, eye.z), Vector2(dir.x, dir.z))
		if exit > Visibility.WINDOW_REACH * _hex_size:
			return exit  # vision stops at the inside of the wall
		start = eye + dir * exit  # leave through the window
	var q := PhysicsRayQueryParameters3D.create(start, eye + dir * limit, CityBuildings.COLLISION_LAYER)
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return limit
	var hp: Vector3 = hit["position"]
	return Vector2(hp.x - eye.x, hp.z - eye.z).length()


## Distance from `p` (inside `b`) along `d` to where it exits the rectangle.
func _box_exit_2d(p: Vector2, d: Vector2, b: Rect2) -> float:
	var t := INF
	if d.x > 1e-6:
		t = minf(t, (b.end.x - p.x) / d.x)
	elif d.x < -1e-6:
		t = minf(t, (b.position.x - p.x) / d.x)
	if d.y > 1e-6:
		t = minf(t, (b.end.y - p.y) / d.y)
	elif d.y < -1e-6:
		t = minf(t, (b.position.y - p.y) / d.y)
	return maxf(0.0, t)


func clear_ghost() -> void:
	if _ghost != null:
		_ghost.visible = false


func _build_ghost() -> Node3D:
	var root := Node3D.new()
	root.name = "GhostPreview"

	var ring := MeshInstance3D.new()
	ring.name = "GhostRing"
	var ring_cyl := CylinderMesh.new()
	ring_cyl.top_radius = 0.56
	ring_cyl.bottom_radius = 0.56
	ring_cyl.height = 0.06
	ring.mesh = ring_cyl
	ring.material_override = _make_emissive(Color(1.0, 0.9, 0.3), 1.2)
	ring.position = Vector3(0, 0.03, 0)
	root.add_child(ring)

	var body := MeshInstance3D.new()
	body.name = "GhostBody"
	var silhouette := CapsuleMesh.new()  # matches the agent figure's height
	silhouette.radius = 0.22
	silhouette.height = 1.4
	body.mesh = silhouette
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(1, 1, 1, 0.35)
	mat.metallic = 0.0
	mat.roughness = 0.35
	mat.emission_enabled = true
	mat.emission = Color(1, 1, 1)
	mat.emission_energy_multiplier = 1.1
	GfxLite.glow(mat, Color(1, 1, 1), 1.1)
	body.material_override = mat
	body.position = Vector3(0, 0.7, 0)
	root.add_child(body)
	_ghost_body = body

	add_child(root)
	root.visible = false
	return root


# --- Construction -----------------------------------------------------------

func _spawn_marker(u: UnitState) -> void:
	var root := Node3D.new()
	root.name = "Unit_" + u.display_name()
	root.position = _world_pos(u)

	var team_color := BoardUnits.team_color(u.team)

	# Selection ring (hidden until this unit is selected): a bright dashed
	# ring that pulses and slowly turns (see _process).
	var ring := MeshInstance3D.new()
	ring.name = "SelectionRing"
	ring.mesh = _dashed_ring_mesh(0.5, 0.6, 8)
	ring.material_override = _make_emissive(SELECT_COLOR, 3.0)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.position = Vector3(0, 0.035, 0)
	ring.visible = false
	root.add_child(ring)

	# Team base ring: always-on team identity at the unit's feet. Shape backs
	# up the color: team 0 is a circle, team 1 a diamond.
	var base := MeshInstance3D.new()
	base.name = "TeamRing"
	var torus := TorusMesh.new()
	torus.inner_radius = 0.28
	torus.outer_radius = 0.41
	torus.rings = 32 if side(u.team) == 0 else 4
	torus.ring_segments = 6
	base.mesh = torus
	base.material_override = _make_emissive(team_color, 1.8)
	base.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	base.position.y = 0.03
	if side(u.team) != 0:
		base.scale = Vector3(1.18, 1.0, 1.18)
	base.scale *= Vector3(unit_scale, 1.0, unit_scale)
	root.add_child(base)
	# Labels sit above the tallest (emphasised) figure.
	var lift := unit_scale * (1.12 if unit_scale > 1.0 else 1.0)
	var text_k := 1.0 + (unit_scale - 1.0) * 0.6

	# Pose pivot: squash / stretch / lunge / hop happen here, so they never
	# fight the replay's position tween on the root or the facing on the figure.
	var pose := Node3D.new()
	pose.name = "Pose"
	root.add_child(pose)

	var figure := _build_figure(u, team_color)
	figure.scale = Vector3.ONE * 1.15 * unit_scale
	figure.rotation.y = _facing_yaw(u.facing)
	pose.add_child(figure)

	# Name + HP (always face the camera). Depth-tested so they are hidden
	# behind solid geometry instead of floating on top of it.
	var name_label := Label3D.new()
	name_label.text = u.unit_data.unit_name
	name_label.position = Vector3(0, 2.3 * lift, 0)
	name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	name_label.font_size = 40
	name_label.pixel_size = 0.0115 * text_k
	name_label.outline_size = 12
	name_label.modulate = team_color.lerp(Color.WHITE, 0.25)
	name_label.outline_modulate = Color(0.02, 0.03, 0.06, 0.9)
	name_label.visible = not pixel_tags
	root.add_child(name_label)
	_name_labels[u] = name_label

	var bar := MeshInstance3D.new()
	bar.name = "HpBar"
	var quad := QuadMesh.new()
	quad.size = Vector2(1.04, 0.13) * text_k
	bar.mesh = quad
	bar.material_override = _hp_bar_material()
	bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bar.position = Vector3(0, 1.98 * lift, 0)
	bar.set_instance_shader_parameter("team_color", team_color)
	bar.visible = not pixel_tags
	root.add_child(bar)

	var label := Label3D.new()
	label.text = str(u.trion_hp)
	label.position = Vector3(0, 1.74 * lift, 0)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 40
	label.pixel_size = 0.0105 * text_k
	label.outline_size = 12
	label.outline_modulate = Color(0.02, 0.03, 0.06, 0.9)
	label.visible = not pixel_tags
	root.add_child(label)

	add_child(root)
	_markers[u] = root
	_hp_labels[u] = label
	_hp_bars[u] = bar
	_figures[u] = figure
	_poses[u] = pose
	_rings[u] = ring
	_set_hp_bar(u, false)


func _hp_bar_material() -> ShaderMaterial:
	if _hp_material == null:
		_hp_material = ShaderMaterial.new()
		_hp_material.shader = load("res://levels/board/hp_bar.gdshader")
	return _hp_material


## Updates a unit's HP bar. With `animate`, the lost segment lingers white
## for a moment and then drains, so damage is readable at a glance.
func _set_hp_bar(u: UnitState, animate: bool) -> void:
	var bar: MeshInstance3D = _hp_bars.get(u)
	if bar == null:
		return
	var frac := clampf(float(u.trion_hp) / maxf(1.0, float(u.unit_data.base_trion_hp)), 0.0, 1.0)
	var shown: float = _hp_shown.get(u, frac)
	_hp_shown[u] = frac
	bar.set_instance_shader_parameter("fill", frac)
	if not animate or shown <= frac:
		bar.set_instance_shader_parameter("chip", frac)
		return
	var set_chip := func(v: float) -> void: bar.set_instance_shader_parameter("chip", v)
	set_chip.call(shown)
	var tw := bar.create_tween()
	tw.tween_interval(0.3)
	tw.tween_method(set_chip, shown, frac, 0.35).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _reset_pose(u: UnitState) -> void:
	var pose: Node3D = _poses.get(u)
	if pose != null:
		pose.position = Vector3.ZERO
		pose.scale = Vector3.ONE


## A flat ring of `dashes` arc segments in the XZ plane.
func _dashed_ring_mesh(inner: float, outer: float, dashes: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var steps := 6
	for d in dashes:
		var a0 := TAU * d / dashes
		var span := TAU / dashes * 0.68
		for i in steps:
			var a := a0 + span * i / steps
			var b := a0 + span * (i + 1) / steps
			var ai := Vector3(cos(a) * inner, 0, sin(a) * inner)
			var ao := Vector3(cos(a) * outer, 0, sin(a) * outer)
			var bi := Vector3(cos(b) * inner, 0, sin(b) * inner)
			var bo := Vector3(cos(b) * outer, 0, sin(b) * outer)
			st.set_normal(Vector3.UP)
			st.add_vertex(ai)
			st.add_vertex(bo)
			st.add_vertex(ao)
			st.add_vertex(ai)
			st.add_vertex(bi)
			st.add_vertex(bo)
	return st.commit()


## The character in 3D, as the menus draw it (see the class notes): its own
## suit, hair and loadout, team-colored seams. Jointed (Rig): legs hang from
## hip pivots, arms from shoulder pivots, the head from a neck pivot. Local
## +Z is forward (the node rotates to the unit's facing), so the character's
## right (main) hand is on -X.
func _build_figure(u: UnitState, team_color: Color) -> Node3D:
	var fig := Node3D.new()
	fig.name = "Figure"
	var rig := Rig.new()
	var xray := _make_xray(team_color)
	var tone := DosStyle.tones(DosStyle.nearest(type_color(u)))
	# A shop skin dresses the figure as PixelAgent.compose does the menus'
	# character; the team colour keeps its places on it.
	var dress := ShopArt.skin_look(u.unit_data.skin if u.unit_data != null else "")
	if not dress.is_empty():
		tone = Vector2i(int(dress["suit"][0]), int(dress["suit"][1]))
	var suit := _part_material(u, DosStyle.c(tone.x), xray)
	var suit_dark := _part_material(u, DosStyle.c(tone.y), xray)
	var boots := _part_material(u, DosStyle.c(DosStyle.DGRAY), xray)
	var ink := _part_material(u, Color(0.06, 0.06, 0.08), xray)
	var skin := _part_material(u, Color(0.96, 0.94, 0.91), xray)
	# Hem, belt and cuffs in the team color: the suit itself shows the type, so
	# without them both sides' Attackers look the same.
	var trim := _part_material(u, team_color, xray)
	var variant := posmod(int(_variants.get(u, 0)), PixelAgent.HAIR.size())
	var hair_tones: Vector2i = PixelAgent.HAIR[variant]
	if not dress.is_empty() and int(dress["hair"][0]) >= 0:
		hair_tones = Vector2i(int(dress["hair"][0]), int(dress["hair"][1]))
	var hair := _part_material(u, DosStyle.c(hair_tones.x), xray)
	var hair_hi := _part_material(u, DosStyle.c(hair_tones.y), xray)
	var seam := _make_emissive(_brighter(team_color, 0.3), 2.2)

	for side in [-1.0, 1.0]:
		# Leg: hip pivot; trouser leg in the dark suit tone, a knee pad in
		# the suit color, the boot below.
		var hip := Node3D.new()
		hip.name = "Hip%s" % ("R" if side < 0.0 else "L")
		hip.position = Vector3(0.1 * side, 0.6, 0.0)
		hip.set_meta(&"y0", 0.6)
		hip.add_child(_capsule(0.065, 0.5, Vector3(0, -0.26, 0), suit_dark))
		hip.add_child(_part(BoxMesh.new(), Vector3(0.1, 0.08, 0.05), Vector3(0, -0.3, 0.055), suit))
		hip.add_child(_part(BoxMesh.new(), Vector3(0.12, 0.09, 0.2), Vector3(0, -0.555, 0.03), boots))
		fig.add_child(hip)
		rig.legs.append(hip)
	for side in [-1.0, 1.0]:
		# Arm: shoulder pivot, sleeve, white cuff and hand (main arm first).
		var shoulder := Node3D.new()
		shoulder.name = "Shoulder%s" % ("R" if side < 0.0 else "L")
		shoulder.position = Vector3(0.24 * side, 1.06, 0.01)
		shoulder.rotation.z = 0.12 * side
		shoulder.add_child(_capsule(0.055, 0.46, Vector3(0, -0.22, 0), suit))
		shoulder.add_child(_part(BoxMesh.new(), Vector3(0.12, 0.035, 0.12), Vector3(0, -0.4, 0), trim))
		shoulder.add_child(_part(SphereMesh.new(), Vector3(0.1, 0.1, 0.1), Vector3(0.0, -0.48, 0.02), skin))
		fig.add_child(shoulder)
		rig.arms.append(shoulder)
		# Shoulder seams in the team color.
		fig.add_child(_part(BoxMesh.new(), Vector3(0.12, 0.04, 0.2), Vector3(0.19 * side, 1.07, 0), seam))
	fig.add_child(_part(BoxMesh.new(), Vector3(0.3, 0.14, 0.18), Vector3(0, 0.62, 0), suit_dark))
	var torso := _capsule(0.17, 0.56, Vector3(0, 0.88, 0), suit)
	torso.scale = Vector3(1.0, 1.0, 0.72)
	fig.add_child(torso)
	fig.add_child(_part(BoxMesh.new(), Vector3(0.37, 0.035, 0.25), Vector3(0, 0.71, 0), trim))     # jacket hem
	fig.add_child(_part(BoxMesh.new(), Vector3(0.38, 0.07, 0.26), Vector3(0, 0.66, 0), trim))     # belt
	fig.add_child(_part(BoxMesh.new(), Vector3(0.06, 0.05, 0.02), Vector3(0, 0.66, 0.125),
		_part_material(u, DosStyle.c(DosStyle.YELLOW), xray)))                                    # buckle
	fig.add_child(_part(BoxMesh.new(), Vector3(0.09, 0.09, 0.02), Vector3(0.06, 0.96, 0.125), ink))  # emblem
	fig.add_child(_part(BoxMesh.new(), Vector3(0.03, 0.03, 0.01), Vector3(0.06, 0.96, 0.137),
		_make_emissive(DosStyle.c(DosStyle.LCYAN), 1.8)))
	# Head on a neck pivot: face, light-blue eyes, the squad position's hair.
	var neck := Node3D.new()
	neck.name = "Neck"
	neck.position = Vector3(0, 1.14, 0)
	neck.add_child(_part(SphereMesh.new(), Vector3(0.25, 0.27, 0.25), Vector3(0, 0.13, 0), skin))
	var eye := _part_material(u, DosStyle.c(DosStyle.LBLUE), xray)
	for side in [-1.0, 1.0]:
		neck.add_child(_part(BoxMesh.new(), Vector3(0.04, 0.035, 0.02), Vector3(0.055 * side, 0.15, 0.118), eye))
	neck.add_child(_part(SphereMesh.new(), Vector3(0.27, 0.2, 0.28), Vector3(0, 0.2, -0.02), hair))
	_add_hair(neck, variant, hair, hair_hi)
	if not dress.is_empty():
		var accent := _part_material(u, DosStyle.c(int(dress["accent"])), xray)
		_add_accessory(neck, str(dress["accessory"]), accent)
		# Lapels and knee pads in the skin's trim colour.
		var lapel := _part_material(u, DosStyle.c(int(dress["trim"])), xray)
		for side in [-1.0, 1.0]:
			fig.add_child(_part(BoxMesh.new(), Vector3(0.045, 0.26, 0.03), Vector3(0.05 * side, 0.93, 0.12), lapel, Vector3(0, 0, 0.18 * side)))
			(rig.legs[0 if side < 0.0 else 1]).add_child(_part(BoxMesh.new(), Vector3(0.12, 0.09, 0.06), Vector3(0, -0.3, 0.06), lapel))
	fig.add_child(neck)
	rig.head = neck

	# Facing chevron on the ground in front of the feet.
	var chevron := MeshInstance3D.new()
	chevron.name = "FacingChevron"
	chevron.mesh = _chevron_mesh()
	chevron.material_override = _make_emissive(_brighter(team_color, 0.2), 2.0)
	chevron.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	chevron.position = Vector3(0, 0.02, 0.42)
	fig.add_child(chevron)

	_add_loadout(fig, u, rig, xray)
	_body_materials[u] = [suit, suit_dark, boots, skin, hair]
	_rigs[u] = rig
	return fig


## PixelAgent's three hair styles: spiky, side-swept, long.
func _add_hair(neck: Node3D, variant: int, hair: Material, hi: Material) -> void:
	match variant:
		0:  # spiky: a crown of short spikes
			for k in 5:
				var a := -0.9 + k * 0.45
				var spike := _part(CylinderMesh.new(), Vector3(0.07, 0.12, 0.07), Vector3(sin(a) * 0.08, 0.31, cos(a) * 0.02 - 0.03),
					hair, Vector3(-0.3, 0.0, -a * 0.45))
				(spike.mesh as CylinderMesh).top_radius = 0.0
				neck.add_child(spike)
			neck.add_child(_part(BoxMesh.new(), Vector3(0.06, 0.02, 0.05), Vector3(-0.04, 0.29, 0.06), hi))
		1:  # side-swept: a fringe across the forehead
			neck.add_child(_part(BoxMesh.new(), Vector3(0.24, 0.06, 0.06), Vector3(0.03, 0.24, 0.1), hair, Vector3(0, 0, 0.25)))
			neck.add_child(_part(BoxMesh.new(), Vector3(0.08, 0.02, 0.05), Vector3(-0.03, 0.3, 0.05), hi))
		_:  # long: bangs, and locks down to the shoulders behind
			neck.add_child(_part(BoxMesh.new(), Vector3(0.26, 0.36, 0.08), Vector3(0, 0.06, -0.1), hair))
			for side in [-1.0, 1.0]:
				neck.add_child(_part(BoxMesh.new(), Vector3(0.05, 0.3, 0.1), Vector3(0.13 * side, 0.06, 0.0), hair))
			neck.add_child(_part(BoxMesh.new(), Vector3(0.08, 0.02, 0.05), Vector3(0.0, 0.3, 0.06), hi))


## A skin's headgear or neckwear (ShopArt.SKIN_LOOKS accessory), larger than
## life so it reads at the size of a figure on the board.
func _add_accessory(neck: Node3D, kind: String, mat: Material) -> void:
	match kind:
		"visor":
			neck.add_child(_part(BoxMesh.new(), Vector3(0.27, 0.07, 0.08), Vector3(0, 0.155, 0.1), mat))
		"scarf":
			neck.add_child(_part(CylinderMesh.new(), Vector3(0.27, 0.1, 0.27), Vector3(0, 0.0, 0.0), mat))
			neck.add_child(_part(BoxMesh.new(), Vector3(0.1, 0.42, 0.04), Vector3(0.09, -0.2, -0.17), mat, Vector3(0.25, 0, 0.12)))
		"headband":
			neck.add_child(_part(CylinderMesh.new(), Vector3(0.29, 0.06, 0.29), Vector3(0, 0.2, 0.0), mat))
			neck.add_child(_part(BoxMesh.new(), Vector3(0.05, 0.22, 0.03), Vector3(0.05, 0.1, -0.17), mat, Vector3(0.3, 0, 0.25)))
		"headset":
			neck.add_child(_part(BoxMesh.new(), Vector3(0.31, 0.04, 0.06), Vector3(0, 0.29, -0.01), mat))
			for side in [-1.0, 1.0]:
				neck.add_child(_part(BoxMesh.new(), Vector3(0.06, 0.12, 0.11), Vector3(0.145 * side, 0.15, 0.0), mat))
			neck.add_child(_part(BoxMesh.new(), Vector3(0.03, 0.03, 0.13), Vector3(0.13, 0.08, 0.09), mat))
		"flower":
			for k in 5:
				var a := TAU * k / 5.0
				neck.add_child(_part(SphereMesh.new(), Vector3(0.075, 0.075, 0.075), Vector3(0.12 + cos(a) * 0.05, 0.27 + sin(a) * 0.05, 0.08), mat))
		"horns":
			for side in [-1.0, 1.0]:
				var horn := _part(CylinderMesh.new(), Vector3(0.08, 0.2, 0.08), Vector3(0.1 * side, 0.36, 0.0), mat, Vector3(0, 0, -0.35 * side))
				(horn.mesh as CylinderMesh).top_radius = 0.0
				neck.add_child(horn)
		"crown":
			neck.add_child(_part(CylinderMesh.new(), Vector3(0.25, 0.06, 0.25), Vector3(0, 0.31, 0.0), mat))
			for k in 5:
				var a := TAU * k / 5.0
				neck.add_child(_part(BoxMesh.new(), Vector3(0.05, 0.09, 0.05), Vector3(sin(a) * 0.1, 0.37, cos(a) * 0.1), mat))


## The unit's type color (its most-held trigger category, UiTheme), the same
## color its badge has in every menu. Team color when nothing is equipped.
static func type_color(u: UnitState) -> Color:
	if u == null or u.unit_data == null:
		return Color.WHITE
	var cats := UiTheme.unit_categories(u.unit_data)
	return UiTheme.unit_color(u.unit_data) if not cats.is_empty() else team_color(u.team)


## The loadout, held and worn as PixelAgent.compose places it: one trigger
## in each hand (PixelAgent.hand_index), the rest worn.
func _add_loadout(fig: Node3D, u: UnitState, rig: Rig, xray: Material) -> void:
	if u.unit_data == null:
		return
	var sides: Array = [u.unit_data.main_trigger_slots, u.unit_data.sub_trigger_slots]
	var held: Array = [null, null]
	var sheath: Array = [null, null]
	var forearm := [false, false]
	var slung: Array[TriggerCard] = []
	var orbit: Array[TriggerCard] = []
	var cloak := false
	var jump := false
	var wire := false
	for side in 2:
		var slots: Array = sides[side]
		var hand := PixelAgent.hand_index(slots)
		for i in slots.size():
			var card := slots[i] as TriggerCard
			var kind := PixelAgent.kind_of(card)
			if kind == PixelAgent.Kind.NONE:
				continue
			if i == hand:
				held[side] = card
				continue
			match kind:
				PixelAgent.Kind.BLADE, PixelAgent.Kind.BLADE_SHORT, PixelAgent.Kind.BLADE_BROAD:
					if sheath[side] == null:
						sheath[side] = card
				PixelAgent.Kind.RIFLE, PixelAgent.Kind.RIFLE_HEAVY:
					if slung.size() < 2:
						slung.append(card)
				PixelAgent.Kind.CUBE:
					if orbit.size() < 4:
						orbit.append(card)
				PixelAgent.Kind.SHIELD:
					forearm[side] = true
				PixelAgent.Kind.CLOAK:
					cloak = true
				PixelAgent.Kind.JUMP:
					jump = true
				PixelAgent.Kind.WIRE:
					wire = true
	var metal := _part_material(u, DosStyle.c(DosStyle.DGRAY), xray)
	var light := _part_material(u, DosStyle.c(DosStyle.LGRAY), xray)
	var hex_mat := _make_emissive(DosStyle.c(DosStyle.LCYAN), 1.6)
	hex_mat.albedo_color.a = 0.6
	# Held: main in the right hand (arms[0]), sub in the left (arms[1]).
	for side in 2:
		var card := held[side] as TriggerCard
		if card == null:
			continue
		var arm: Node3D = rig.arms[side]
		var core := _make_emissive(DosStyle.core_color(card), 2.0)
		match PixelAgent.kind_of(card):
			PixelAgent.Kind.BLADE:
				var blade := _part(BoxMesh.new(), Vector3(0.035, 0.012, 0.72), Vector3(0.0, -0.46, 0.36), core)
				blade.rotation.x = 0.45
				arm.add_child(blade)
				arm.add_child(_part(BoxMesh.new(), Vector3(0.12, 0.025, 0.03), Vector3(0.0, -0.47, 0.06),
					_part_material(u, DosStyle.c(DosStyle.YELLOW), xray)))
			PixelAgent.Kind.BLADE_SHORT:
				var b1 := _part(BoxMesh.new(), Vector3(0.03, 0.012, 0.3), Vector3(0.0, -0.49, 0.18), core)
				b1.rotation.x = 0.25
				arm.add_child(b1)
				var b2 := _part(BoxMesh.new(), Vector3(0.03, 0.012, 0.18), Vector3(0.0, -0.44, 0.38), core)
				b2.rotation.x = -0.35
				arm.add_child(b2)
			PixelAgent.Kind.BLADE_BROAD:
				var broad := _part(BoxMesh.new(), Vector3(0.11, 0.02, 0.6), Vector3(0.0, -0.47, 0.32), core)
				broad.rotation.x = 0.4
				arm.add_child(broad)
			PixelAgent.Kind.CUBE:
				var cube := _part(BoxMesh.new(), Vector3(0.13, 0.13, 0.13), Vector3(0.0, -0.42, 0.16), core)
				arm.add_child(cube)
				var spin := cube.create_tween().set_loops()
				spin.tween_property(cube, "rotation:y", TAU, 2.0).from(0.0)
			PixelAgent.Kind.RIFLE, PixelAgent.Kind.RIFLE_HEAVY:
				var heavy := PixelAgent.kind_of(card) == PixelAgent.Kind.RIFLE_HEAVY
				var gun := Node3D.new()
				gun.name = "Rifle"
				gun.position = Vector3(-0.12 if side == 0 else 0.12, 0.8, 0.28)
				var body := _part(BoxMesh.new(), Vector3(0.08 if heavy else 0.06, 0.08, 0.95), Vector3.ZERO, metal)
				body.rotation.x = -0.12
				gun.add_child(body)
				gun.add_child(_part(CylinderMesh.new(), Vector3(0.05, 0.16, 0.05), Vector3(0, 0.08, -0.08), light, Vector3(PI / 2, 0, 0)))
				gun.add_child(_part(BoxMesh.new(), Vector3(0.09, 0.025, 0.1), Vector3(0, 0.03, 0.2), _make_emissive(DosStyle.edge_color(card), 2.0)))
				gun.add_child(_part(BoxMesh.new(), Vector3(0.04, 0.04, 0.04), Vector3(0, 0.0, 0.5), core))
				fig.add_child(gun)
				if rig.gun == null:
					rig.gun = gun
					rig.gun_rest = gun.position
					rig.two_hands = true
			PixelAgent.Kind.SHIELD:
				var hex := _part(CylinderMesh.new(), Vector3(0.36, 0.02, 0.36), Vector3(0.0, -0.4, 0.2), hex_mat, Vector3(PI / 2, 0, 0))
				(hex.mesh as CylinderMesh).radial_segments = 6
				arm.add_child(hex)
	# Worn.
	for side in 2:
		var sx := -1.0 if side == 0 else 1.0
		if sheath[side] != null:
			var scab := _part(BoxMesh.new(), Vector3(0.04, 0.05, 0.55), Vector3(0.2 * sx, 0.55, -0.05), metal, Vector3(-1.1, 0, 0))
			fig.add_child(scab)
			fig.add_child(_part(BoxMesh.new(), Vector3(0.03, 0.03, 0.14), Vector3(0.2 * sx, 0.7, 0.08),
				_part_material(u, DosStyle.c(DosStyle.BROWN), xray), Vector3(-1.1, 0, 0)))
		if forearm[side]:
			var hex2 := _part(CylinderMesh.new(), Vector3(0.14, 0.02, 0.14), Vector3(0.05 * sx, -0.3, 0.0), hex_mat, Vector3(0, 0, PI / 2))
			(hex2.mesh as CylinderMesh).radial_segments = 6
			(rig.arms[side] as Node3D).add_child(hex2)
	for k in slung.size():
		var r := _part(BoxMesh.new(), Vector3(0.05, 0.05, 0.9), Vector3(0.0, 0.9, -0.17), metal,
			Vector3(0.0, 0.0, 0.0))
		r.rotation = Vector3(PI / 2 - 0.15, 0.0, 0.7 if k == 0 else -0.7)
		fig.add_child(r)
	if not orbit.is_empty():
		var ring := Node3D.new()
		ring.name = "OrbitCubes"
		ring.position = Vector3(0, 1.38, 0)
		fig.add_child(ring)
		for k in orbit.size():
			var a := TAU * k / orbit.size()
			ring.add_child(_part(BoxMesh.new(), Vector3(0.07, 0.07, 0.07), Vector3(cos(a) * 0.3, 0.0, sin(a) * 0.3),
				_make_emissive(DosStyle.core_color(orbit[k]), 2.2)))
		var spin := ring.create_tween().set_loops()
		spin.tween_property(ring, "rotation:y", TAU, 3.2).from(0.0)
	if cloak:
		var cape := _part(BoxMesh.new(), Vector3(0.42, 0.75, 0.03), Vector3(0, 0.68, -0.15), metal, Vector3(-0.12, 0, 0))
		fig.add_child(cape)
	if jump:
		var band := _make_emissive(DosStyle.c(DosStyle.LGREEN), 2.0)
		for leg in rig.legs:
			(leg as Node3D).add_child(_part(CylinderMesh.new(), Vector3(0.16, 0.035, 0.16), Vector3(0, -0.48, 0), band))
	if wire:
		fig.add_child(_part(CylinderMesh.new(), Vector3(0.1, 0.06, 0.1), Vector3(-0.15, 0.62, 0.1),
			_part_material(u, DosStyle.c(DosStyle.YELLOW), xray), Vector3(PI / 2, 0, 0)))


## A "V" pointing along +Z, flat on the ground.
func _chevron_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tip := Vector3(0, 0, 0.12)
	var notch := Vector3(0, 0, 0.05)
	var quads := [
		[Vector3(-0.14, 0, -0.05), Vector3(-0.14, 0, 0.02), tip, notch],
		[Vector3(0.14, 0, 0.02), Vector3(0.14, 0, -0.05), notch, tip],
	]
	for q in quads:
		st.set_normal(Vector3.UP)
		for i in [0, 1, 2, 0, 2, 3]:
			st.add_vertex(q[i])
	return st.commit()


## Body part material: matte with a soft toon-like rim so figures separate
## from the street and facades behind them, plus the x-ray pass.
func _part_material(_u: UnitState, color: Color, xray: Material) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.7
	if not GfxLite.enabled():
		mat.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
		mat.rim_enabled = true
		mat.rim = 0.55
		mat.rim_tint = 0.35
	if GameStyle.pixel():
		# Lit from within a little: the figure's colours stay the bright ones
		# of the palette on a dusk street, in shade too.
		mat.emission_enabled = true
		mat.emission = color
		mat.emission_energy_multiplier = 0.5 if GfxLite.enabled() else 0.8
	GfxLite.lit(mat)
	mat.next_pass = xray
	_base_colors[mat] = color
	return mat


func _part(mesh: PrimitiveMesh, size: Vector3, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	if mesh is BoxMesh:
		(mesh as BoxMesh).size = size
	elif mesh is SphereMesh:
		(mesh as SphereMesh).radius = size.x * 0.5
		(mesh as SphereMesh).height = size.y
	elif mesh is CylinderMesh:
		(mesh as CylinderMesh).top_radius = size.x * 0.5
		(mesh as CylinderMesh).bottom_radius = size.x * 0.5
		(mesh as CylinderMesh).height = size.y
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	return mi


func _capsule(radius: float, height: float, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var cap := CapsuleMesh.new()
	cap.radius = radius
	cap.height = height
	cap.radial_segments = 12
	cap.rings = 4
	var mi := MeshInstance3D.new()
	mi.mesh = cap
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	return mi


## World position of a unit standing on the tile surface / its floor.
func _world_pos(u: UnitState) -> Vector3:
	return Vector3(u.pos.x, HexCoord.GROUND_Y + u.level * HexCoord.FLOOR_HEIGHT, u.pos.y)


## Opaque body normally; translucent only while Bagworm or Chameleon is
## active (opaque bodies avoid sorting artifacts against tiles and buildings).
func _apply_body_style(u: UnitState) -> void:
	for m in _body_materials.get(u, []):
		var mat: StandardMaterial3D = m
		mat.albedo_color = _shade(u, mat)
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA if (u.stealth_active or u.cloaked) else BaseMaterial3D.TRANSPARENCY_DISABLED
	if _sprites.has(u):
		var sprite: FighterSprite = _sprites[u]
		sprite.flash(Color(0, 0, 0, 0))
		sprite.set_solid(0.25 if u.cloaked else (0.5 if u.stealth_active else 1.0))


## Radar Signal marker: a pulsing team-colored ring with a "?" — presence
## only, no identity or HP (GDD 4.3).
func _build_ping(u: UnitState) -> Node3D:
	var color := BoardUnits.team_color(u.team)
	var root := Node3D.new()
	root.name = "RadarPing"

	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.42
	torus.outer_radius = 0.55
	ring.mesh = torus
	var mat := _make_emissive(color, 2.0)
	mat.albedo_color = Color(color.r, color.g, color.b, 0.75)
	ring.material_override = mat
	ring.position.y = 0.06
	root.add_child(ring)

	# The radar's error range: the enemy is somewhere inside this ring.
	var spread := MeshInstance3D.new()
	var band := TorusMesh.new()
	band.inner_radius = Visibility.PING_MAX * 0.94
	band.outer_radius = Visibility.PING_MAX
	spread.mesh = band
	var spread_mat := _make_emissive(color, 0.7)
	spread_mat.albedo_color = Color(color.r, color.g, color.b, 0.22)
	spread.material_override = spread_mat
	spread.position.y = 0.04
	root.add_child(spread)

	var q := Label3D.new()
	q.text = "?"
	q.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	q.pixel_size = 0.02
	q.outline_size = 8
	q.modulate = color
	q.position.y = 0.6
	root.add_child(q)

	add_child(root)
	# One echo per radar beat (PING_SECONDS): a quick flash, then a slow fall
	# back to rest, so the blip shows on the same 0.5 s rhythm the position
	# is re-rolled on.
	var tw := ring.create_tween().set_loops()
	tw.tween_property(ring, "scale", Vector3(1.45, 1.0, 1.45), Visibility.PING_SECONDS * 0.3)
	tw.tween_property(ring, "scale", Vector3.ONE, Visibility.PING_SECONDS * 0.7)
	return root


## Yaw (radians) that points the figure's local +Z along `facing`.
func _facing_yaw(facing: float) -> float:
	var fwd := _facing_vector(facing)
	return atan2(fwd.x, fwd.z)


## A part's color with stealth applied (semi-transparent under Bagworm,
## a faint shimmer under Chameleon).
func _shade(u: UnitState, mat: StandardMaterial3D) -> Color:
	var base: Color = _base_colors.get(mat, Color(1, 1, 1))
	var alpha := 0.18 if u.cloaked else (0.35 if u.stealth_active else 1.0)
	return Color(base.r, base.g, base.b, alpha)


func _kill_tween(dict: Dictionary, key: Variant) -> void:
	var tw: Tween = dict.get(key)
	if tw != null:
		tw.kill()
	dict.erase(key)


## World direction of a facing angle (radians in the ground plane).
func _facing_vector(facing: float) -> Vector3:
	var d := Vector2.from_angle(facing)
	return Vector3(d.x, 0.0, d.y)


func _make_material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = color
	mat.metallic = 0.0
	mat.roughness = 0.5
	GfxLite.lit(mat)
	return mat


## X-ray pass: draws a flat team-colored silhouette only where the unit is
## hidden behind something (inverted depth test), so units inside buildings
## or behind towers stay trackable.
func _make_xray(color: Color) -> Material:
	var mat := ShaderMaterial.new()
	mat.shader = XRAY_SHADER
	mat.set_shader_parameter("color", Color(color, 0.45))
	return mat


## A glow's hotter core. The pixel look keeps the palette colour itself (a
## lighter red would snap to skin).
static func _brighter(color: Color, amount: float) -> Color:
	return color if GameStyle.pixel() else color.lightened(amount)


func _make_emissive(color: Color, energy: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = color
	if GameStyle.pixel():
		# No bloom in this look: light is its own palette colour, at any hour.
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		return mat
	mat.metallic = 0.0
	mat.roughness = 0.35
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = energy
	GfxLite.glow(mat, color, energy)
	return mat


# --- Pixel tags ---------------------------------------------------------------

func _ensure_tags() -> void:
	for u in _name_labels:
		(_name_labels[u] as Label3D).visible = not pixel_tags
	for u in _hp_labels:
		(_hp_labels[u] as Label3D).visible = not pixel_tags
	for u in _hp_bars:
		(_hp_bars[u] as MeshInstance3D).visible = not pixel_tags
	if pixel_tags and _tag_view == null:
		var layer := CanvasLayer.new()
		layer.name = "UnitTags"
		layer.layer = TAG_LAYER
		add_child(layer)
		var view := TagView.new()
		view.units = self
		layer.add_child(view)
		_tag_view = view
	if _tag_view != null:
		_tag_view.visible = pixel_tags


## Name, Trion and its bar over every standing character in sight, in the
## pixel font, none covering another.
func _draw_tags(ci: Control) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	# 1x on the 390-wide portrait canvas, 2x on the 1280-wide landscape one.
	var view := ci.get_viewport_rect()
	var s := 2 if view.size.x > 800.0 else 1
	var area := (tag_area if tag_area.has_area() else view).grow(-TAG_MARGIN * s)
	var shown: Array[UnitState] = []
	var wants: Array[Rect2] = []
	var before := PackedVector2Array()
	for u in _markers:
		var root: Node3D = _markers[u]
		var unit: UnitState = u
		if not root.is_visible_in_tree() or unit.is_bailed or unit == _viewer:
			continue
		var head := head_pos(unit) + Vector3(0, 0.5 * unit_scale, 0)
		# Someone outside the picture keeps no tag at its edge.
		if cam.is_position_behind(head) or not area.grow(24.0 * s).has_point(cam.unproject_position(chest_pos(unit))):
			continue
		var size := Vector2(maxi(DosStyle.text_width(unit.unit_data.unit_name, s), TAG_BAR.x * s) + 2 * s, TAG_HEIGHT * s)
		shown.append(unit)
		wants.append(Rect2((cam.unproject_position(head) - Vector2(size.x * 0.5, size.y)).round(), size))
		before.append(_tag_shift.get(unit, Vector2.ZERO))
	var at := lay_out_tags(wants, area, before)
	for i in shown.size():
		_tag_shift[shown[i]] = at[i].position - wants[i].position
		_draw_tag(ci, shown[i], at[i], s)


## A tag's parts in 1x pixels: the space kept to the edge of the picture, the
## whole height, the Trion bar.
const TAG_MARGIN := 2.0
const TAG_HEIGHT := 23.0
const TAG_BAR := Vector2i(30, 4)


func _draw_tag(ci: Control, u: UnitState, r: Rect2, s: int) -> void:
	var name_text := u.unit_data.unit_name.to_upper()
	var mid := r.position.x + r.size.x * 0.5
	var col := SELECT_COLOR if u == _selected else team_color(u.team)
	DosStyle.draw_text(ci, Vector2(roundf(mid - DosStyle.text_width(name_text, s) * 0.5), r.position.y + 8 * s), name_text, s, col)
	var hp_text := str(u.trion_hp)
	DosStyle.draw_text(ci, Vector2(roundf(mid - DosStyle.text_width(hp_text, s) * 0.5), r.position.y + 17 * s), hp_text, s, DosStyle.TEXT)
	# The bar: what is left in the team colour, what a hit just took in white.
	var bar: MeshInstance3D = _hp_bars[u]
	var fill := float(bar.get_instance_shader_parameter("fill"))
	var chip := float(bar.get_instance_shader_parameter("chip"))
	var size := Vector2(TAG_BAR * s)
	var box := Rect2(Vector2(roundf(mid - size.x * 0.5), r.end.y - size.y), size)
	ci.draw_rect(box, DosStyle.INK)
	var inner := box.grow(-s)
	ci.draw_rect(Rect2(inner.position, Vector2(roundf(inner.size.x * maxf(fill, chip)), inner.size.y)), DosStyle.TEXT)
	ci.draw_rect(Rect2(inner.position, Vector2(roundf(inner.size.x * fill), inner.size.y)),
		team_color(u.team) if fill > 0.4 else (DosStyle.ACTIVE if fill > 0.2 else DosStyle.DAMAGE))


## Places tags that want to be at `wants` so that none covers another and all
## stay inside `area`: each moves to the nearest free spot beside the ones
## placed before it, the lowest on screen (nearest the camera) first. `before`
## is how far each stood aside last time: a tag prefers to stay on that side.
static func lay_out_tags(wants: Array[Rect2], area: Rect2, before := PackedVector2Array()) -> Array[Rect2]:
	var out: Array[Rect2] = wants.duplicate()
	var order := range(wants.size())
	order.sort_custom(func(a: int, b: int) -> bool:
		return wants[a].position.y > wants[b].position.y if wants[a].position.y != wants[b].position.y else a < b)
	var placed: Array[Rect2] = []
	for i in order:
		var want: Rect2 = wants[i]
		var size := want.size
		var lo := area.position
		var hi := (area.end - size).max(lo)
		var home := want.position.clamp(lo, hi)
		var last := (home + before[i]).clamp(lo, hi) if i < before.size() else home
		var xs := [home.x, lo.x, hi.x]
		var ys := [home.y, lo.y, hi.y]
		for p in placed:
			xs.append_array([p.position.x - size.x, p.end.x])
			ys.append_array([p.position.y - size.y, p.end.y])
		var best := home
		var best_cost := INF
		for x in xs:
			for y in ys:
				var at := Vector2(x, y)
				if at.clamp(lo, hi) != at:
					continue
				var spot := Rect2(at, size)
				if placed.any(func(p: Rect2) -> bool: return p.intersects(spot)):
					continue
				var cost := home.distance_to(at) + 0.3 * last.distance_to(at)
				if cost < best_cost:
					best_cost = cost
					best = at
		out[i] = Rect2(best, size)
		placed.append(out[i])
	return out


class TagView extends Control:
	var units: BoardUnits

	func _ready() -> void:
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	func _process(_delta: float) -> void:
		queue_redraw()

	func _draw() -> void:
		if units != null:
			units._draw_tags(self)
