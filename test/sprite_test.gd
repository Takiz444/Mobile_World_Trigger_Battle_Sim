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
	_billboard()
	_on_the_board()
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


# --- On the board --------------------------------------------------------------

func _billboard() -> void:
	var sheet := SpriteSheet.open("res://style/sprites/nagi.json")
	var f := FighterSprite.new()
	f.setup(sheet, 1)
	add_child(f)
	# The mesh is one cell in sheet pixels, folded along the pivot's row.
	var corners: PackedVector3Array = (f.mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var rows := {}
	for v in corners:
		rows[int(v.y)] = true
	_check(rows.keys().size() == 3 and rows.has(0) and rows.has(sheet.pivot.y) and rows.has(sheet.cell.y), "the cell folds at the feet: %s" % [rows.keys()])
	_check(f._mat.get_shader_parameter("pivot") == Vector2(sheet.pivot), "the shader stands it on the pivot")
	_check(is_equal_approx(f.texel().y, 1.0 / 40.0), "40 sheet pixels a metre at size 1")
	f.size = 1.5
	f.place(Vector3(3, 0, 4))
	_check(f.position == Vector3(3, 0, 4) and is_equal_approx((f._mat.get_shader_parameter("texel") as Vector2).x, 1.5 / 40.0), "it stands where it is put, at its size")
	var region := func() -> Rect2i: return sheet.region(f.playback.clip, f.playback.frame, f.playback.direction)
	f.playback.facing_yaw = PI / 2
	f.walk(0.0, false, 0.0)
	_check(f.playback.clip == "idle" and f.playback.direction == 2, "standing, seen from its side")
	f.walk(4.0, true, 0.2)
	_check(f.playback.clip == "run" and f._mat.get_shader_parameter("origin") == Vector2((region.call() as Rect2i).position)
		and f._xray.get_shader_parameter("origin") == f._mat.get_shader_parameter("origin"), "the shader shows the clip's frame and side")
	f.wind_up()
	f.walk(0.0, false, 0.5)
	_check(f.playback.clip == "slash" and f.playback.frame == 1, "the raised blade waits (%s %d)" % [f.playback.clip, f.playback.frame])
	f.strike()
	_check(f.playback.frame == 2, "a strike starts at the release")
	f.hit()
	_check(f.playback.clip == "hit", "a hit cuts in")
	f.walk(0.0, false, 1.0)
	_check(f.playback.clip == "idle", "and ends standing")
	f.wind_up()
	f.walk(0.0, false, FighterSprite.WIND_UP_MAX + 0.1)
	_check(f.playback.clip == "idle", "a blade nothing follows comes down")
	var tones := FighterSprite.tones(1)
	_check(tones.size() == 9 and tones.slice(0, 4) == RigTones.TEAM_TONES[1] and tones.slice(4) == FighterSprite.COAT_KEY + FighterSprite.HAIR_KEY,
		"team tones first; its own clothes without a skin")
	for id in ShopCatalog.SKINS:
		_check(FighterSprite.tones(0, id).slice(0, 4) == RigTones.TEAM_TONES[0] and FighterSprite.tones(0, id) != FighterSprite.tones(0), "%s recolours clothes, never the team" % id)
	f.free()


## BoardUnits with a sword fighter on each side and a shooter.
func _on_the_board() -> void:
	var c := TriggerLibrary.sample_cards()
	var sword := TriggerLibrary._make_unit("Sword", [c["Kogetsu"]], [c["Shield"]])
	var gun := TriggerLibrary._make_unit("Gun", [c["Asteroid"]], [c["Shield"]])
	var us := UnitState.new(sword, 0, Vector2(4, 10))
	var foe := UnitState.new(sword.duplicate(true), 1, Vector2(6, 10))
	var shooter := UnitState.new(gun, 0, Vector2(2, 10))
	foe.fog = Visibility.State.HIDDEN
	var units: Array[UnitState] = [us, foe, shooter]
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 20.0
	cam.position = Vector3(4, 20, 30)
	cam.rotation = Vector3(deg_to_rad(-45), 0, 0)
	add_child(cam)
	cam.make_current()
	var view := BoardUnits.new()
	add_child(view)
	view.setup(units, 1.0)
	view.refresh()
	view.set_process(false)
	_check(view._sprites.has(us) and view._sprites.has(foe) and not view._sprites.has(shooter), "sword fighters are sprites, others 3D figures")
	_check(view._stage.layer > PixelToon.PALETTE_LAYER and view._stage.layer < 0, "sprites draw over the palette pass and under the HUD")
	var mine: FighterSprite = view._sprites[us]
	var theirs: FighterSprite = view._sprites[foe]
	_check(view._place_sprites(cam) and mine.visible, "in sight, it shows")
	var px := cam.size / float(view._stage.screen_size().y)
	var root: Node3D = view._markers[us]
	_check(mine.position.distance_to(root.global_position) <= px, "its feet are on its marker")
	_check(mine.playback.direction == 2, "it faces the way the rules say, +X (%d)" % mine.playback.direction)
	cam.rotation.y = PI
	view._place_sprites(cam)
	_check(mine.playback.direction == 6, "seen from the other side it faces the other way (%d)" % mine.playback.direction)
	cam.rotation.y = 0.0

	# Fog of war: nothing about a hidden fighter is drawn or acted out.
	var asleep := func(what: String) -> void:
		view._animate_sprite(foe, 1.0, 0.2)
		view._place_sprites(cam)
		_check(not theirs.visible and theirs.playback.clip == "idle" and theirs.playback.frame == 0, "hidden, %s shows nothing" % what)
	asleep.call("standing")
	view.play_windup(foe, Vector3(0, 0, 10), true, 0.2)
	asleep.call("a wind-up")
	view.play_attack(foe, Vector3(0, 0, 10), true)
	asleep.call("a swing")
	view.flash_hit(foe)
	asleep.call("a hit")
	foe.fog = Visibility.State.RADAR
	view.apply_fog()
	asleep.call("a radar signal")
	foe.fog = Visibility.State.SIGHT
	view.apply_fog()
	view.play_attack(foe, Vector3(0, 0, 10), true)
	view._place_sprites(cam)
	_check(theirs.visible and theirs.playback.clip == "slash", "in sight again, it swings")
	foe.fog = Visibility.State.HIDDEN
	view.apply_fog()
	view._place_sprites(cam)
	_check(not theirs.visible, "gone from sight, gone from the very next frame")
	asleep.call("a swing cut short")

	# Stealth, first person, and the figure behind the sprite.
	us.stealth_active = true
	view._apply_body_style(us)
	_check(is_equal_approx(mine._mat.get_shader_parameter("solid"), 0.5), "Bagworm thins it out")
	var body: GeometryInstance3D = null
	for n in (view._figures[us] as Node3D).find_children("*", "GeometryInstance3D", true, false):
		if n.name != &"FacingChevron":
			body = n
			break
	_check(body.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY, "the 3D figure only casts the shadow")
	cam.projection = Camera3D.PROJECTION_PERSPECTIVE
	_check(not view._place_sprites(cam) and not mine.visible and body.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON,
		"from a character's eyes it is the 3D figure")
	view.free()
	cam.free()
