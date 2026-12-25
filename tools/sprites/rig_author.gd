class_name RigAuthor
extends RefCounted
## Turns readable poses into trion-rig.v1 JSON (style/rig/). A character file
## (tools/sprites/characters/*.gd) lists bones and parts, then writes each
## frame as a Dictionary: the body in euler degrees, hands and feet as
## targets in metres, the blade as a direction. This class solves the limbs
## (two-bone IK) and writes the local quaternions, so a planted foot stays
## planted whatever the hips do.
##
## Space: +Y up, +Z forward, the character's right hand at -X. Bones rest
## unrotated; limbs hang along -Y. In euler degrees [x, y, z]:
##   +x leans forward (a hanging limb swings back)
##   +y turns to the character's left (right shoulder comes forward)
##   +z tips to the character's right
##
## Pose keys, all optional:
##   hips    [x, y, z] position          hips_r, torso   euler, local
##   head    euler in character space (the gaze does not follow the chest)
##   footL/R [x, y, z, pitch, yaw]: x z of the ankle, y the height of the
##           lowest point of the sole, so a pitched foot never sinks
##   handL/R [x, y, z] wrist, character space
##   elbowL/R [x, y, z] direction the elbow points
##   blade   [x, y, z] direction of the blade, character space
##   any other bone name: its euler, local

const ANKLE := 0.06      # ankle height over a flat sole
const TOE := 0.13        # sole reaches this far in front of the ankle ...
const HEEL := 0.06       # ... and behind it
const POSE_KEYS := ["hips", "hips_r", "head", "footL", "footR", "handL", "handR", "elbowL", "elbowR", "blade"]

var id := ""
var display_name := ""
var palette := {}
var bones: Array[Dictionary] = []
var parts: Array[Dictionary] = []
var sockets := {}
var clips := {}
## Targets no limb could reach (the limb points at them, straight).
var warnings: PackedStringArray = []

var _rest := {}     # bone -> Vector3
var _parent := {}   # bone -> name or null


func slot(slot_name: String, hex: String, emissive := false) -> void:
	palette[slot_name] = { "hex": hex, "emissive": emissive }


func bone(bone_name: String, parent: Variant, pos: Vector3) -> void:
	bones.append({ "name": bone_name, "parent": parent, "pos": _v(pos), "rot": _q(Quaternion.IDENTITY) })
	_rest[bone_name] = pos
	_parent[bone_name] = parent


## `size` is the full extent, long axis Y. `deg`: euler degrees.
func part(on: String, shape: String, size: Vector3, pos: Vector3, slot_name: String, deg := Vector3.ZERO) -> void:
	parts.append({ "bone": on, "shape": shape, "size": _v(size), "pos": _v(pos), "rot": _q(_euler(deg)), "slot": slot_name })


## The same part on both sides: `on` is the bone name without L / R.
func pair(on: String, shape: String, size: Vector3, pos: Vector3, slot_name: String, deg := Vector3.ZERO) -> void:
	part(on + "L", shape, size, pos, slot_name, deg)
	part(on + "R", shape, size, Vector3(-pos.x, pos.y, pos.z), slot_name, Vector3(deg.x, -deg.y, -deg.z))


func socket(socket_name: String, on: String, pos: Vector3, deg := Vector3.ZERO) -> void:
	sockets[socket_name] = { "bone": on, "pos": _v(pos), "rot": _q(_euler(deg)) }


## `extra`: optional clip keys (hold, speed, trails; see RIG.md).
func clip(clip_name: String, loop: bool, poses: Array, events: Array = [], extra := {}) -> void:
	var frames: Array[Dictionary] = []
	for i in poses.size():
		frames.append(_solve(poses[i], "%s %d" % [clip_name, i]))
	var c := { "loop": loop, "frames": frames, "events": events }
	c.merge(extra)
	clips[clip_name] = c


## One bone, part or frame a line: readable in a diff.
func to_json() -> String:
	var clip_text: PackedStringArray = []
	for c in clips:
		var body: Dictionary = clips[c].duplicate()
		body.erase("frames")
		clip_text.append("\t\t%s: {%s,\n\t\t\t\"frames\": %s}" % [JSON.stringify(c),
			JSON.stringify(body, "", false).trim_prefix("{").trim_suffix("}"), _lines(clips[c]["frames"], "\t\t\t")])
	return "{\n\t\"schema\": \"trion-rig.v1\",\n\t\"id\": %s, \"name\": %s, \"fps\": 12,\n\t\"palette\": %s,\n\t\"bones\": %s,\n\t\"parts\": %s,\n\t\"sockets\": %s,\n\t\"clips\": {\n%s\n\t}\n}\n" % [
		JSON.stringify(id), JSON.stringify(display_name), JSON.stringify(palette, "", false), _lines(bones, "\t"),
		_lines(parts, "\t"), JSON.stringify(sockets, "", false), ",\n".join(clip_text)]


static func _lines(items: Array, indent: String) -> String:
	var rows: PackedStringArray = []
	for it in items:
		rows.append(indent + "\t" + JSON.stringify(it, "", false))
	return "[\n%s\n%s]" % [",\n".join(rows), indent]


# --- Solving -------------------------------------------------------------------

func _solve(p: Dictionary, label: String) -> Dictionary:
	var rot := {}
	var pos := {}
	var world := {}     # bone -> Transform3D
	for key in p:
		if not POSE_KEYS.has(key):
			assert(_rest.has(key), "%s: no bone or pose key '%s'" % [label, key])
			rot[key] = _euler(_vec(p[key]))
	if p.has("hips"):
		pos["hips"] = _vec(p["hips"])
	if p.has("hips_r"):
		rot["hips"] = _euler(_vec(p["hips_r"]))
	for b in ["root", "hips", "torso"]:
		_place(b, rot, pos, world)
	if p.has("head"):
		rot["neck"] = _local("neck", Basis(_euler(_vec(p["head"]))), world)
	for side in ["L", "R"]:
		if p.has("foot" + side):
			_leg(side, p["foot" + side], rot, world, label)
		if p.has("hand" + side):
			var out := 1.0 if side == "L" else -1.0
			var elbow := _vec(p.get("elbow" + side, [0.45 * out, -0.4, -1.0]))
			_arm(side, _vec(p["hand" + side]), elbow, rot, world, label)
	if p.has("blade"):
		for b in ["upperArmR", "foreArmR"]:
			_place(b, rot, pos, world)
		# The blade is the hand's +Z; its edge (hand -Y) leads toward the ground.
		var z := _vec(p["blade"]).normalized()
		var x := Vector3.UP.cross(z).normalized()
		rot["handR"] = _local("handR", Basis(x, z.cross(x), z), world)
	var frame := { "rot": {}, "pos": {} }
	for b in bones:     # rest order, so the file is stable
		var n: String = b["name"]
		if rot.has(n):
			frame["rot"][n] = _q(rot[n])
		if pos.has(n):
			frame["pos"][n] = _v(pos[n])
	return frame


func _place(b: String, rot: Dictionary, pos: Dictionary, world: Dictionary) -> void:
	var local := Transform3D(Basis(rot.get(b, Quaternion.IDENTITY)), pos.get(b, _rest[b]))
	var up: Variant = _parent[b]
	world[b] = local if up == null else (world[up] as Transform3D) * local


func _local(b: String, want: Basis, world: Dictionary) -> Quaternion:
	return ((world[_parent[b]] as Transform3D).basis.inverse() * want).get_rotation_quaternion()


func _leg(side: String, t: Array, rot: Dictionary, world: Dictionary, label: String) -> void:
	var yaw := deg_to_rad(t[4] if t.size() > 4 else 0.0)
	var pitch := deg_to_rad(t[3] if t.size() > 3 else 0.0)
	var foot := Basis.from_euler(Vector3(pitch, yaw, 0))
	var low := minf((foot * Vector3(0, -ANKLE, TOE)).y, (foot * Vector3(0, -ANKLE, -HEEL)).y)
	var ankle := Vector3(t[0], t[1] - low, t[2])
	_limb("thigh" + side, "shin" + side, "foot" + side, ankle, Vector3(sin(yaw), 0, cos(yaw)), 1.0, rot, world, label)
	_place("shin" + side, rot, {}, world)
	rot["foot" + side] = _local("foot" + side, foot, world)


func _arm(side: String, wrist: Vector3, elbow: Vector3, rot: Dictionary, world: Dictionary, label: String) -> void:
	_limb("upperArm" + side, "foreArm" + side, "hand" + side, wrist, elbow, -1.0, rot, world, label)


## Two-bone IK. `pole`: where the joint points; `bend` +1 when the joint
## points along the bones' +Z (a knee), -1 along -Z (an elbow).
func _limb(a: String, b: String, end: String, target: Vector3, pole: Vector3, bend: float,
		rot: Dictionary, world: Dictionary, label: String) -> void:
	var from: Vector3 = (world[_parent[a]] as Transform3D) * (_rest[a] as Vector3)
	var la: float = (_rest[b] as Vector3).length()
	var lb: float = (_rest[end] as Vector3).length()
	var to := target - from
	var d := to.length()
	if d > (la + lb) * 1.005:
		warnings.append("%s: %s is %.0f mm short" % [label, end, (d - la - lb) * 1000.0])
	d = clampf(d, absf(la - lb) + 0.01, (la + lb) * 0.998)
	var dir := to.normalized()
	var side := (pole - dir * pole.dot(dir)).normalized()
	var ca := (la * la + d * d - lb * lb) / (2.0 * la * d)
	var joint := from + dir * (la * ca) + side * (la * sqrt(maxf(0.0, 1.0 - ca * ca)))
	var tip := from + dir * d
	var ya := (from - joint).normalized()
	var x := ya.cross(side * bend).normalized()
	var yb := (joint - tip).normalized()
	rot[a] = _local(a, Basis(x, ya, x.cross(ya)), world)
	_place(a, rot, {}, world)
	rot[b] = _local(b, Basis(x, yb, x.cross(yb)), world)


# --- Numbers -------------------------------------------------------------------

static func _euler(deg: Vector3) -> Quaternion:
	return Quaternion.from_euler(Vector3(deg_to_rad(deg.x), deg_to_rad(deg.y), deg_to_rad(deg.z)))


static func _vec(a: Variant) -> Vector3:
	return a if a is Vector3 else Vector3(a[0], a[1], a[2])


static func _v(v: Vector3) -> Array:
	return [snappedf(v.x, 0.0001), snappedf(v.y, 0.0001), snappedf(v.z, 0.0001)]


static func _q(q: Quaternion) -> Array:
	var n := q.normalized()
	if n.w < 0.0:
		n = -n
	return [snappedf(n.x, 0.00001), snappedf(n.y, 0.00001), snappedf(n.z, 0.00001), snappedf(n.w, 0.00001)]
