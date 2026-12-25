extends Node
## Headless checks for the character rigs (style/rig/), their baked sprite
## sheets (style/sprites/) and the sprite player:
##   godot --headless --path . res://test/sprite_test.tscn
## Baking itself needs a renderer (tools/sprites/bake.tscn); this checks what
## it wrote.

const RIGS := "res://style/rig/"
const SOURCES := "res://tools/sprites/characters/"
const CLIPS := { "idle": 6, "run": 8, "slash": 8, "hit": 5 }

var _failures := 0


func _ready() -> void:
	_schema_catches_mistakes()
	var seen := 0
	for file in DirAccess.get_files_at(SOURCES):
		if file.ends_with(".gd"):
			_character(file)
			seen += 1
	_check(seen > 0, "there is a character")
	_directions()
	_player()
	print("SPRITE TEST %s (%d failures)" % ["PASS" if _failures == 0 else "FAIL", _failures])
	get_tree().quit(1 if _failures > 0 else 0)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures += 1
		printerr("  FAIL: ", what)


# --- Rig -----------------------------------------------------------------------

func _character(file: String) -> void:
	var source: RigAuthor = load(SOURCES + file).build()
	var path := RIGS + source.id + ".rig.json"
	var text := FileAccess.get_file_as_string(path)
	_check(text == source.to_json(), "%s matches its source (run export_rigs.gd)" % path)
	_check(source.warnings.is_empty(), "every hand and foot reaches its target: %s" % [source.warnings])
	var data := CharacterRig.read(path)
	var problems := CharacterRig.validate(data)
	_check(problems.is_empty(), "%s is a valid rig: %s" % [path, "; ".join(problems)])
	if not problems.is_empty():
		return
	for c in CLIPS:
		_check(data["clips"].has(c) and data["clips"][c]["frames"].size() == CLIPS[c], "%s has %d frames" % [c, CLIPS[c]])
	var rig := CharacterRig.open(path)
	add_child(rig)
	_feet(rig)
	rig.set_team(DosStyle.team(1))
	_check((rig.materials["team"] as StandardMaterial3D).albedo_color == DosStyle.team(1), "the team slot takes the team colour")
	rig.queue_free()
	_sheet("res://style/sprites/%s.json" % source.id, data)


## Planted feet stay planted: still in idle, moving back at the run's speed in
## a run's ground frames.
func _feet(rig: CharacterRig) -> void:
	var foot := func(clip: String, i: int, side: String) -> Vector3:
		rig.pose(clip, i)
		return rig.to_local((rig.bones["foot" + side] as Node3D).global_position)
	for side in ["L", "R"]:
		for i in rig.frame_count("idle"):
			_check((foot.call("idle", i, side) as Vector3).distance_to(foot.call("idle", 0, side)) < 0.002, "idle foot %s holds in frame %d" % [side, i])
	var stride := float(rig.data["clips"]["run"]["speed"]) / float(rig.data["fps"])
	for i in 2:
		var moved: float = foot.call("run", i, "R").z - foot.call("run", i + 1, "R").z
		_check(absf(moved - stride) < 0.012, "run foot moves with the ground (%.3f m, want %.3f)" % [moved, stride])


func _schema_catches_mistakes() -> void:
	_check(not CharacterRig.validate(null).is_empty(), "no file is not a rig")
	var good := CharacterRig.read(RIGS + "nagi.rig.json")
	var breaks := {
		"an unknown bone in a frame": func(d: Dictionary) -> void: d["clips"]["idle"]["frames"][0]["rot"]["tail"] = [0, 0, 0, 1],
		"a part on a missing slot": func(d: Dictionary) -> void: d["parts"][0]["slot"] = "nope",
		"a missing required bone": func(d: Dictionary) -> void: d["bones"][0]["name"] = "base",
		"an event past the end": func(d: Dictionary) -> void: d["clips"]["hit"]["events"][0]["frame"] = 99,
		"a rotation that is not a unit quaternion": func(d: Dictionary) -> void: d["bones"][1]["rot"] = [0, 0, 0, 2],
	}
	for what in breaks:
		var d := good.duplicate(true)
		(breaks[what] as Callable).call(d)
		_check(not CharacterRig.validate(d).is_empty(), "validate finds %s" % what)


# --- Sheet ---------------------------------------------------------------------

func _sheet(path: String, rig: Dictionary) -> void:
	var m: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	_check(m is Dictionary and m["schema"] == SpriteSheet.SCHEMA, "%s is a manifest" % path)
	if not m is Dictionary:
		return
	var img := Image.load_from_file(ProjectSettings.globalize_path(path.get_base_dir().path_join(m["atlas"])))
	img.convert(Image.FORMAT_RGBA8)
	var cell := int(m["cell"][0])
	var columns := 0
	var rows := 0
	for c in m["clips"]:
		var e: Dictionary = m["clips"][c]
		columns = maxi(columns, int(e["frames"]))
		rows += 8
		_check(rig["clips"].has(c) and rig["clips"][c]["frames"].size() == int(e["frames"]) and rig["clips"][c]["loop"] == e["loop"]
			and rig["clips"][c]["events"].size() == e["events"].size(), "manifest clip %s follows the rig" % c)
	_check(m["clips"].size() == rig["clips"].size() and m["directions"].size() == 8, "every clip, 8 directions")
	_check(img.get_size() == Vector2i(columns, rows) * cell, "atlas is %s, manifest says %s" % [img.get_size(), Vector2i(columns, rows) * cell])
	_palette(img)
	for c in m["clips"]:
		var e: Dictionary = m["clips"][c]
		var pictures := {}
		for f in int(e["frames"]):
			var sides := {}
			for d in 8:
				var pic := img.get_region(Rect2i(Vector2i(f, int(e["row"]) + d) * cell, Vector2i(cell, cell)))
				var label := "%s %d %s" % [c, f, m["directions"][d]]
				var used := pic.get_used_rect()
				_check(used.size.y > 34 and used.size.x > 15, "%s shows a figure (%s)" % [label, used])
				_check(used.position.x > 0 and used.position.y > 0 and used.end.x < cell and used.end.y < cell, "%s stays inside its cell (%s)" % [label, used])
				var h := hash(pic.get_data())
				_check(not sides.has(h), "%s differs from the other sides" % label)
				sides[h] = true
				_check(not pictures.has("%d %d" % [d, h]), "%s differs from the clip's other frames" % label)
				pictures["%d %d" % [d, h]] = true


func _palette(img: Image) -> void:
	var allowed := { 0: true }
	for c in RigTones.allowed():
		allowed[c.to_rgba32()] = true
	var strays := {}
	var team := false
	var key := RigTones.TEAM_KEY[1].to_rgba32()
	var bytes := img.get_data()
	for i in range(0, bytes.size(), 4):
		if bytes[i + 3] == 0:
			continue
		var rgba := bytes[i] << 24 | bytes[i + 1] << 16 | bytes[i + 2] << 8 | bytes[i + 3]
		if not allowed.has(rgba):
			strays[Color.hex(rgba).to_html()] = true
		team = team or rgba == key
	_check(strays.is_empty(), "only palette colours, opaque or empty: %s" % [strays.keys()])
	_check(team, "the sheet has team-colour pixels")


# --- Player --------------------------------------------------------------------

func _directions() -> void:
	# The camera stands at (sin yaw, cos yaw); a figure at the same yaw looks at it.
	_check(SpriteSheet.direction(0.3, 0.3) == 0, "facing the camera is S")
	_check(SpriteSheet.direction(PI / 2, 0.0) == 2, "facing +X is E for a camera at +Z")
	_check(SpriteSheet.direction(deg_to_rad(45), deg_to_rad(225)) == 4, "facing away is N")
	_check(SpriteSheet.direction(-PI / 2 + TAU * 3, 0.0) == 6, "extra turns don't matter")
	for d in 8:
		_check(SpriteSheet.direction(deg_to_rad(d * 45 + 20), 0.0) == d and SpriteSheet.direction(deg_to_rad(d * 45 - 20), 0.0) == d, "sector %d" % d)
	_check(SpriteSheet.direction(deg_to_rad(24), 0.0) == 1 and SpriteSheet.direction(deg_to_rad(24), 0.0, 0) == 0
		and SpriteSheet.direction(deg_to_rad(-24), 0.0, 0) == 0 and SpriteSheet.direction(deg_to_rad(28), 0.0, 0) == 1, "the shown side holds a few degrees past its edge")


func _player() -> void:
	var sheet := SpriteSheet.open("res://style/sprites/nagi.json")
	_check(sheet != null and sheet.atlas != null, "the sheet opens")
	if sheet == null:
		return
	var p := SpritePlayer.new()
	p.setup(sheet, 1)
	add_child(p)
	p.set_process(false)
	var log: Array[String] = []
	p.event.connect(func(marker: String, clip: String) -> void: log.append("%s %s %d" % [clip, marker, p.frame]))
	p.finished.connect(func(clip: String) -> void: log.append("%s end" % clip))
	_check(p.texture_filter == CanvasItem.TEXTURE_FILTER_NEAREST, "nearest filtering")
	p.play("slash", "idle")
	for i in 7:
		p.advance(1.0 / 12.0)
	_check(p.clip == "slash" and p.frame == 7, "one frame each 1/12 s")
	p.advance(1.0 / 12.0)
	_check(p.clip == "idle" and p.frame == 0, "slash ends in idle")
	_check(", ".join(log) == "slash release 2, slash footstep 3, slash impact 3, slash end", "slash markers: %s" % [log])
	log.clear()
	p.play("slash", "idle")
	p.advance(0.5)
	_check(log.has("slash impact 3") and p.frame == 6, "a slow frame loses no marker")
	p.play("run")
	p.advance(9.0 / 12.0)
	_check(p.clip == "run" and p.frame == 1, "run loops")
	p.play("run")
	_check(p.frame == 1, "asking for the loop already playing doesn't restart it")
	p.facing_yaw = PI
	p.advance(0.0)
	_check(p.direction == 4 and sheet.region("run", 1, p.direction) == Rect2i(96, (8 + 4) * 96, 96, 96), "the picture follows the facing")
	p.free()
