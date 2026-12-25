class_name SpriteBaker
extends Node
## Photographs a CharacterRig into a pixel-art sprite sheet: every frame of
## every clip, from 8 sides, with the board camera's pitch.
##
## Two passes: the rig in a SubViewport with pixel_code.gdshader (flat toon
## light, written as slot / tone / depth numbers), then pixel_compose.gdshader
## (one palette colour per pixel, ink outline). The result only depends on the
## rig file, so baking twice writes the same bytes. Needs a renderer (any; not
## --headless). tools/sprites/bake.tscn runs it.

const SCHEMA := "trion-sprites.v1"
## One sprite pixel is one art pixel (PixelToon.PIXEL_SIZE screen pixels).
const CELL := 96
## The character's origin (the ground between its feet), in cell pixels. It is
## the same in every cell, so a sprite never jitters.
const PIVOT := Vector2i(48, 71)
const PIXELS_PER_METRE := 40.0
## Code samples per sprite pixel, each way. The samples vote for one colour;
## they are never averaged.
const OVER := 4
const PITCH := 0.61547          # BoardCamera.pitch, 35.264 degrees
const DISTANCE := 10.0
const STEP_DEG := 45
## The way the character faces on screen; S looks at the camera. Row order.
const DIRECTIONS := ["S", "SE", "E", "NE", "N", "NW", "W", "SW"]
## Thin or small parts win a pixel with less of it: [votes, share needed].
const SLOT_VOTE := { "ink": [2.0, 0.4], "eye": [2.0, 0.4], "blade": [1.6, 0.25], "team": [1.15, 0.35] }

var _code_view: SubViewport
var _final_view: SubViewport
var _compose: ShaderMaterial
var _encoded := true


## Returns { "atlas": Image, "manifest": Dictionary }, or {} on a bad rig.
func bake(rig_path: String) -> Dictionary:
	_make_views()
	_encoded = await _writes_srgb()
	var slots: Array[String] = []
	var tones: Array = []
	var materials := func(slot: String, entry: Dictionary) -> Material:
		slots.append(slot)
		tones.append_array(RigTones.of(slot, entry))
		return _code_material(slots.size() - 1)
	var rig := CharacterRig.open(rig_path, materials)
	if rig == null:
		return {}
	# The blade trail: a white edge fading through the team colour.
	rig.materials["trail"] = _code_material(slots.size(), true)
	tones.append_array([Color.WHITE, RigTones.TEAM_KEY[1], RigTones.TEAM_KEY[2], RigTones.TEAM_KEY[2]])
	_set_compose(slots, tones)
	_code_view.add_child(rig)

	var clips := {}
	var row := 0
	var columns := 0
	for c in rig.clip_names():
		columns = maxi(columns, rig.frame_count(c))
		clips[c] = _clip_entry(rig.data["clips"][c], row, int(rig.data["fps"]))
		row += DIRECTIONS.size()
	var atlas := Image.create_empty(columns * CELL, row * CELL, false, Image.FORMAT_RGBA8)
	for c in clips:
		for f in int(clips[c]["frames"]):
			rig.pose(c, f)
			for d in DIRECTIONS.size():
				rig.rotation_degrees.y = d * STEP_DEG
				var cell := await _shoot()
				atlas.blit_rect(cell, Rect2i(0, 0, CELL, CELL), Vector2i(f, int(clips[c]["row"]) + d) * CELL)
	var manifest := {
		"schema": SCHEMA, "id": rig.data["id"], "name": rig.data["name"], "atlas": "%s.png" % rig.data["id"],
		"cell": [CELL, CELL], "pivot": [PIVOT.x, PIVOT.y], "pixels_per_metre": PIXELS_PER_METRE,
		"camera_pitch_deg": snappedf(rad_to_deg(PITCH), 0.001), "direction_step_deg": STEP_DEG, "directions": DIRECTIONS,
		"team_key": RigTones.TEAM_KEY.map(func(k: Color) -> String: return "#" + k.to_html(false)),
		"clips": clips,
	}
	rig.queue_free()
	return { "atlas": atlas, "manifest": manifest }


static func _clip_entry(clip: Dictionary, row: int, fps: int) -> Dictionary:
	var e := { "row": row, "frames": clip["frames"].size(), "fps": float(fps) / float(clip.get("hold", 1)), "loop": clip["loop"],
		"events": clip["events"].map(func(x: Dictionary) -> Dictionary: return { "frame": int(x["frame"]), "name": x["name"] }) }
	if clip.has("speed"):
		e["speed"] = clip["speed"]
	return e


## Whether this renderer converts linear colour to sRGB on output: a half-grey
## plate comes back as 188 if it does, as 128 if it does not.
func _writes_srgb() -> bool:
	var plate := MeshInstance3D.new()
	plate.mesh = BoxMesh.new()
	var probe := Shader.new()
	probe.code = "shader_type spatial; render_mode unshaded; void fragment() { ALBEDO = vec3(0.5); }"
	var m := ShaderMaterial.new()
	m.shader = probe
	plate.material_override = m
	_code_view.add_child(plate)
	_code_view.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var img := _code_view.get_texture().get_image()
	plate.free()
	return img.get_pixel(img.get_width() / 2, PIVOT.y * OVER).r > 0.62


func _shoot() -> Image:
	# The second view reads the first one's picture: draw it a frame later.
	_code_view.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	_final_view.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var img := _final_view.get_texture().get_image()
	img.convert(Image.FORMAT_RGBA8)
	return img


func _make_views() -> void:
	_code_view = SubViewport.new()
	_code_view.size = Vector2i(CELL, CELL) * OVER
	_code_view.own_world_3d = true
	_code_view.transparent_bg = true
	_code_view.msaa_3d = Viewport.MSAA_DISABLED
	_code_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_code_view)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = CELL / PIXELS_PER_METRE
	cam.near = 0.1
	cam.far = DISTANCE * 2.0
	var tilt := Basis.from_euler(Vector3(-PITCH, 0, 0))
	# Slide the frame so the origin lands on the pivot.
	var up := (PIVOT.y - CELL * 0.5) / PIXELS_PER_METRE
	cam.transform = Transform3D(tilt, tilt.z * DISTANCE + tilt.y * up)
	_code_view.add_child(cam)
	cam.current = true
	_final_view = SubViewport.new()
	_final_view.size = Vector2i(CELL, CELL)
	_final_view.disable_3d = true
	_final_view.transparent_bg = true
	_final_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_final_view)
	var sheet := ColorRect.new()
	sheet.size = Vector2(CELL, CELL)
	_compose = ShaderMaterial.new()
	_compose.shader = preload("res://tools/sprites/pixel_compose.gdshader")
	sheet.material = _compose
	_final_view.add_child(sheet)


func _code_material(slot: int, trail := false) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = preload("res://style/rig/pixel_code.gdshader")
	m.set_shader_parameter("slot", float(slot))
	m.set_shader_parameter("feet_distance", DISTANCE)
	m.set_shader_parameter("trail", trail)
	m.set_shader_parameter("encoded", _encoded)
	return m


func _set_compose(slots: Array[String], tones: Array) -> void:
	var rgb := PackedVector3Array()
	for t: Color in tones:
		rgb.append(Vector3(t.r, t.g, t.b))
	rgb.resize(96)
	var weight := PackedFloat32Array()
	var cover := PackedFloat32Array()
	for i in 24:
		var v: Array = SLOT_VOTE.get(slots[i], [1.0, 0.45]) if i < slots.size() else [0.8, 0.55]
		weight.append(v[0])
		cover.append(v[1])
	_compose.set_shader_parameter("code", _code_view.get_texture())
	_compose.set_shader_parameter("over", OVER)
	_compose.set_shader_parameter("tones", rgb)
	_compose.set_shader_parameter("weight", weight)
	_compose.set_shader_parameter("cover", cover)
	_compose.set_shader_parameter("trail_slot", slots.size())
