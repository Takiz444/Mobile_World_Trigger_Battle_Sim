class_name SpritePlayer
extends Node2D
## Shows a baked character (SpriteSheet) and plays its clips. The node's
## position is the ground between the feet, snapped to whole screen pixels;
## one sprite pixel is `pixel` screen pixels.
##
##   var p := SpritePlayer.new()
##   p.setup(SpriteSheet.open("res://style/sprites/nagi.json"), team)
##   p.event.connect(_on_event)          # "release", "impact", "footstep"
##   p.play("slash", "idle")             # back to idle when it ends
##   p.facing_yaw = figure.rotation.y; p.camera_yaw = camera.yaw

## A clip reached a frame with a marker on it.
signal event(marker: String, clip: String)
## A clip that doesn't loop has shown its last frame.
signal finished(clip: String)

## Screen pixels per sprite pixel; whole numbers only.
@export_range(1, 12) var pixel := PixelToon.PIXEL_SIZE:
	set(v):
		pixel = maxi(1, v)
		queue_redraw()
var facing_yaw := 0.0
var camera_yaw := 0.0
## Playback rate: a run matches the ground at metres per second / clip speed.
var rate := 1.0
var sheet: SpriteSheet
var clip := ""
var frame := 0
var direction := 0

var _time := 0.0        # seconds into the clip
var _next := ""
var _done := false


func setup(from: SpriteSheet, team := 0) -> void:
	sheet = from
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var m := ShaderMaterial.new()
	m.shader = preload("res://style/sprites/team_swap.gdshader")
	m.set_shader_parameter("key", _rgb(RigTones.TEAM_KEY))
	material = m
	set_team(team)
	play("idle")


func set_team(team: int) -> void:
	set_tones(RigTones.TEAM_TONES[clampi(team, 0, 1)])


## Recolours the team slot: [light, base, shade, line].
func set_tones(tones: Array) -> void:
	(material as ShaderMaterial).set_shader_parameter("tone", _rgb(tones))


## Plays `clip_name` from its start; a looping clip already playing goes on.
## `then`: the clip to play when this one ends.
func play(clip_name: String, then := "") -> void:
	if not sheet.clips.has(clip_name) or (clip_name == clip and sheet.clips[clip]["loop"]):
		return
	clip = clip_name
	_next = then
	_time = 0.0
	_done = false
	_show(0)


func _process(delta: float) -> void:
	advance(delta)


## Moves the clip on by `delta` seconds. Every marker passed is reported, also
## when a slow frame skips pictures.
func advance(delta: float) -> void:
	if sheet == null:
		return
	var d := SpriteSheet.direction(facing_yaw, camera_yaw, direction)
	if d != direction:
		direction = d
		queue_redraw()
	if _done:
		return
	var c: Dictionary = sheet.clips[clip]
	var length := int(c["frames"])
	var before := int(_time * float(c["fps"]) + 0.0001)
	_time += delta * rate
	var now := int(_time * float(c["fps"]) + 0.0001)
	var playing := clip
	for i in range(before + 1, now + 1):
		if i >= length and not c["loop"]:
			_done = true
			finished.emit(playing)
			if clip == playing and _next != "":
				play(_next)
			return
		_show(i % length)
		if clip != playing:      # a listener started something else
			return


func _show(i: int) -> void:
	frame = i
	queue_redraw()
	for e in sheet.clips[clip]["events"]:
		if int(e["frame"]) == i:
			event.emit(str(e["name"]), clip)


func _draw() -> void:
	if sheet == null:
		return
	var snap := global_position.round() - global_position
	draw_texture_rect_region(sheet.atlas, Rect2(snap - Vector2(sheet.pivot * pixel), Vector2(sheet.cell * pixel)),
		Rect2(sheet.region(clip, frame, direction)))


static func _rgb(colors: Array) -> PackedVector3Array:
	var out := PackedVector3Array()
	for c: Color in colors:
		out.append(Vector3(c.r, c.g, c.b))
	return out
