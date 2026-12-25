class_name SpritePlayer
extends Node2D
## Shows a baked character (SpriteSheet) and plays its clips. The node's
## position is the ground between the feet, snapped to whole screen pixels;
## one sprite pixel is `pixel` screen pixels. (On the board: FighterSprite.)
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
## See SpritePlayback, which decides the picture.
var playback := SpritePlayback.new()
var facing_yaw: float:
	get: return playback.facing_yaw
	set(v): playback.facing_yaw = v
var camera_yaw: float:
	get: return playback.camera_yaw
	set(v): playback.camera_yaw = v
var rate: float:
	get: return playback.rate
	set(v): playback.rate = v
var sheet: SpriteSheet:
	get: return playback.sheet
var clip: String:
	get: return playback.clip
var frame: int:
	get: return playback.frame
var direction: int:
	get: return playback.direction


func _init() -> void:
	playback.changed.connect(queue_redraw)
	playback.event.connect(func(marker: String, c: String) -> void: event.emit(marker, c))
	playback.finished.connect(func(c: String) -> void: finished.emit(c))


func setup(from: SpriteSheet, team := 0) -> void:
	playback.sheet = from
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var m := ShaderMaterial.new()
	m.shader = preload("res://style/sprites/team_swap.gdshader")
	m.set_shader_parameter("key", rgb(RigTones.TEAM_KEY))
	material = m
	set_team(team)
	play("idle")


func set_team(team: int) -> void:
	set_tones(RigTones.TEAM_TONES[clampi(team, 0, 1)])


## Recolours the team slot: [light, base, shade, line].
func set_tones(tones: Array) -> void:
	(material as ShaderMaterial).set_shader_parameter("tone", rgb(tones))


## See SpritePlayback.play.
func play(clip_name: String, then := "") -> void:
	playback.play(clip_name, then)


func _process(delta: float) -> void:
	advance(delta)


func advance(delta: float) -> void:
	playback.advance(delta)


func _draw() -> void:
	if sheet == null:
		return
	var snap := global_position.round() - global_position
	draw_texture_rect_region(sheet.atlas, Rect2(snap - Vector2(sheet.pivot * pixel), Vector2(sheet.cell * pixel)),
		Rect2(sheet.region(clip, frame, direction)))


## Colours as a shader uniform array.
static func rgb(colors: Array) -> PackedVector3Array:
	var out := PackedVector3Array()
	for c: Color in colors:
		out.append(Vector3(c.r, c.g, c.b))
	return out
