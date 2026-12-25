class_name CharacterRig
extends Node3D
## A character built from a trion-rig.v1 JSON file (style/rig/*.rig.json,
## written by tools/sprites/export_rigs.gd): rigid parts on bones, posed one
## held frame at a time. The sprite baker photographs it; it can also stand in
## a 3D scene as is.
##
##   var rig := CharacterRig.open("res://style/rig/nagi.rig.json")
##   add_child(rig)
##   rig.pose("run", 3)
##   rig.set_team(DosStyle.team(1))
##
## +Z is forward and the right hand is at -X, like the board's figures.

const SCHEMA := "trion-rig.v1"
const SHAPES := ["box", "capsule", "sphere", "cylinder", "cone", "hex"]
const BONES := ["root", "hips", "torso", "neck", "upperArmL", "upperArmR", "foreArmL", "foreArmR", "handL", "handR",
	"thighL", "thighR", "shinL", "shinR", "footL", "footR"]
const EVENTS := ["release", "impact", "footstep"]
## Segments of a blade trail.
const TRAIL_STEPS := 20
## How far back toward the previous pose a trail reaches (all the way leaves
## a hair-thin tail).
const TRAIL_REACH := 0.78

var data := {}
## bone name -> Node3D, slot name -> Material
var bones := {}
var materials := {}

var _rest := {}     # bone name -> Transform3D
var _trail: MeshInstance3D


static func read(path: String) -> Dictionary:
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return d if d is Dictionary else {}


## `material_for`: optional (slot name, palette entry) -> Material; the
## default is a plain toon-ready StandardMaterial3D in the slot's colour.
static func open(path: String, material_for := Callable()) -> CharacterRig:
	var d := read(path)
	var problems := validate(d)
	if not problems.is_empty():
		push_error("%s: %s" % [path, "; ".join(problems)])
		return null
	var rig := CharacterRig.new()
	rig.name = str(d["name"])
	rig._build(d, material_for)
	return rig


func clip_names() -> Array:
	return data["clips"].keys()


func frame_count(clip: String) -> int:
	return data["clips"][clip]["frames"].size()


## Shows frame `index` of `clip`. Bones a frame doesn't name are at rest.
func pose(clip: String, index: int) -> void:
	var frame: Dictionary = data["clips"][clip]["frames"][index]
	for b in bones:
		(bones[b] as Node3D).transform = _local(b, frame)
	_draw_trail(clip, index)


func set_team(color: Color) -> void:
	var m := materials.get("team") as BaseMaterial3D
	if m != null:
		m.albedo_color = color


## A socket's place, relative to the rig.
func socket(socket_name: String) -> Transform3D:
	return _socket(socket_name, func(b: String) -> Transform3D: return (bones[b] as Node3D).transform)


# --- Building --------------------------------------------------------------------

func _build(d: Dictionary, material_for: Callable) -> void:
	data = d
	for slot in d["palette"]:
		var entry: Dictionary = d["palette"][slot]
		materials[slot] = material_for.call(slot, entry) if material_for.is_valid() else _plain(entry)
	for b in d["bones"]:
		var n := Node3D.new()
		n.name = str(b["name"])
		n.transform = Transform3D(Basis(quat(b["rot"])), vec(b["pos"]))
		_rest[b["name"]] = n.transform
		bones[b["name"]] = n
		(self if b["parent"] == null else bones[b["parent"]] as Node3D).add_child(n)
	for p in d["parts"]:
		var mi := MeshInstance3D.new()
		var size := vec(p["size"])
		mi.mesh = _mesh(str(p["shape"]), size)
		var grow := Vector3(1, 1, size.z / size.x) if p["shape"] == "capsule" else size
		mi.transform = Transform3D(Basis(quat(p["rot"])) * Basis.from_scale(grow), vec(p["pos"]))
		mi.material_override = materials[p["slot"]]
		(bones[p["bone"]] as Node3D).add_child(mi)


## Unit meshes, scaled to the part's size (a capsule keeps its round ends, so
## it is made at size). A cone's point and a hex's axis are +Y.
static func _mesh(shape: String, size: Vector3) -> Mesh:
	match shape:
		"box":
			return BoxMesh.new()
		"sphere":
			var s := SphereMesh.new()
			s.radius = 0.5
			s.height = 1.0
			s.radial_segments = 20
			s.rings = 10
			return s
		"capsule":
			var c := CapsuleMesh.new()
			c.radius = size.x * 0.5
			c.height = maxf(size.y, size.x)
			c.radial_segments = 14
			c.rings = 4
			return c
	var m := CylinderMesh.new()
	m.height = 1.0
	m.bottom_radius = 0.5
	m.top_radius = 0.0 if shape == "cone" else 0.5
	m.radial_segments = 6 if shape == "hex" else 14
	m.rings = 1
	return m


static func _plain(entry: Dictionary) -> Material:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(str(entry["hex"]))
	m.roughness = 0.9
	if entry.get("emissive", false):
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m


# --- Poses -----------------------------------------------------------------------

func _local(b: String, frame: Dictionary) -> Transform3D:
	var t: Transform3D = _rest[b]
	if frame["rot"].has(b):
		t.basis = Basis(quat(frame["rot"][b]))
	if frame["pos"].has(b):
		t.origin = vec(frame["pos"][b])
	return t


func _socket(socket_name: String, local: Callable) -> Transform3D:
	var s: Dictionary = data["sockets"][socket_name]
	var t := Transform3D(Basis(quat(s["rot"])), vec(s["pos"]))
	var node: Node3D = bones[s["bone"]]
	while node != self:
		t = (local.call(str(node.name)) as Transform3D) * t
		node = node.get_parent()
	return t


# --- Blade trails ------------------------------------------------------------------

## A clip's "trails" (RIG.md): the ribbon a line between two sockets sweeps
## from the previous frame to this one, thinning toward its tail. The points
## swing around the character's vertical axis, so a wide cut leaves a round
## arc. UV: x from 0 at the blade to 1 at the tail, y from 0 at the inner edge
## to 1 at the tip.
func _draw_trail(clip: String, index: int) -> void:
	if _trail != null:
		_trail.visible = false
	for t in data["clips"][clip].get("trails", []):
		if int(t["frame"]) != index:
			continue
		if _trail == null:
			_trail = MeshInstance3D.new()
			_trail.name = "Trail"
			_trail.material_override = materials.get("trail", materials.get("team"))
			add_child(_trail)
		_trail.mesh = _trail_mesh(clip, index, str(t["from"]), str(t["to"]))
		_trail.visible = true


func _trail_mesh(clip: String, index: int, from: String, to: String) -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in TRAIL_STEPS + 1:
		var age := float(i) / TRAIL_STEPS
		var back := age * TRAIL_REACH
		var tip := _swing(clip, index, to, back)
		st.set_normal(Vector3.UP)
		st.set_uv(Vector2(age, 0))
		st.add_vertex(_swing(clip, index, from, back).lerp(tip, 0.3 + 0.7 * age))
		st.set_uv(Vector2(age, 1))
		st.add_vertex(tip)
	return st.commit()


## Socket `s` between frame `index` (age 0) and the frame before (age 1):
## angle, radius and height about the character's axis change evenly.
func _swing(clip: String, index: int, s: String, age: float) -> Vector3:
	var frames: Array = data["clips"][clip]["frames"]
	var now := _socket(s, _local.bind(frames[index])).origin
	var was := _socket(s, _local.bind(frames[index - 1])).origin
	var flat := Vector2(now.x, now.z).rotated(Vector2(now.x, now.z).angle_to(Vector2(was.x, was.z)) * age)
	flat = flat.normalized() * lerpf(Vector2(now.x, now.z).length(), Vector2(was.x, was.z).length(), age)
	return Vector3(flat.x, lerpf(now.y, was.y, age), flat.y)


# --- The file ----------------------------------------------------------------------

static func vec(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])


static func quat(a: Array) -> Quaternion:
	return Quaternion(a[0], a[1], a[2], a[3]).normalized()


## What is wrong with rig `d`; empty when it is a valid trion-rig.v1.
static func validate(d: Variant) -> PackedStringArray:
	var out: PackedStringArray = []
	if not d is Dictionary:
		return ["not a JSON object"]
	for key in ["schema", "id", "name", "fps", "palette", "bones", "parts", "sockets", "clips"]:
		if not d.has(key):
			out.append("missing '%s'" % key)
	if not out.is_empty():
		return out
	if d["schema"] != SCHEMA:
		out.append("schema is '%s'" % d["schema"])
	for slot in d["palette"]:
		if not str(d["palette"][slot].get("hex", "")).is_valid_html_color():
			out.append("palette '%s' has no colour" % slot)
	if not d["palette"].has("team"):
		out.append("no 'team' slot")
	var known := {}
	for b in d["bones"]:
		if b["parent"] != null and not known.has(b["parent"]):
			out.append("bone '%s' comes before its parent" % b["name"])
		if known.has(b["name"]):
			out.append("bone '%s' twice" % b["name"])
		if not (_numbers(b["pos"], 3) and _unit(b["rot"])):
			out.append("bone '%s' rest pose" % b["name"])
		known[b["name"]] = true
	for b in BONES:
		if not known.has(b):
			out.append("no bone '%s'" % b)
	for i in d["parts"].size():
		var p: Dictionary = d["parts"][i]
		if not (known.has(p["bone"]) and SHAPES.has(p["shape"]) and d["palette"].has(p["slot"])
				and _numbers(p["size"], 3) and _numbers(p["pos"], 3) and _unit(p["rot"])):
			out.append("part %d (%s on %s)" % [i, p["shape"], p["bone"]])
	for s in d["sockets"]:
		var so: Dictionary = d["sockets"][s]
		if not (known.has(so["bone"]) and _numbers(so["pos"], 3) and _unit(so["rot"])):
			out.append("socket '%s'" % s)
	for c in d["clips"]:
		var cl: Dictionary = d["clips"][c]
		var n: int = cl["frames"].size()
		if n == 0:
			out.append("clip '%s' is empty" % c)
		for i in n:
			var f: Dictionary = cl["frames"][i]
			for b in f["rot"]:
				if not (known.has(b) and _unit(f["rot"][b])):
					out.append("%s %d rot '%s'" % [c, i, b])
			for b in f["pos"]:
				if not (known.has(b) and _numbers(f["pos"][b], 3)):
					out.append("%s %d pos '%s'" % [c, i, b])
		for e in cl["events"]:
			if not EVENTS.has(e["name"]) or int(e["frame"]) < 0 or int(e["frame"]) >= n:
				out.append("%s event %s" % [c, e])
		for t in cl.get("trails", []):
			if int(t["frame"]) < 1 or int(t["frame"]) >= n or not d["sockets"].has(t["from"]) or not d["sockets"].has(t["to"]):
				out.append("%s trail %s" % [c, t])
	return out


static func _numbers(a: Variant, n: int) -> bool:
	if not a is Array or a.size() != n:
		return false
	return a.all(func(x: Variant) -> bool: return x is float or x is int)


static func _unit(a: Variant) -> bool:
	return _numbers(a, 4) and absf(Quaternion(a[0], a[1], a[2], a[3]).length() - 1.0) < 0.001
