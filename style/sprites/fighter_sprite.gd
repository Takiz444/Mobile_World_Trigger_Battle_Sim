class_name FighterSprite
extends MeshInstance3D
## A baked character (SpriteSheet) standing on the board, drawn by a
## SpriteStage. The node's position is the ground between the feet; `size`
## scales the figure (1 = as authored, SpriteSheet.pixels_per_metre).
##
## BoardUnits drives it: `walk` picks idle or run from the ground speed, and
## wind_up / strike / hit play the one-shot clips over it.

const SHADER := preload("res://style/sprites/fighter_sprite.gdshader")
const XRAY_SHADER := preload("res://style/sprites/fighter_xray.gdshader")
## Draw order in the stage: the city's depth, hidden parts, then fighters.
const PRIORITY_OCCLUDER := -10
const PRIORITY_XRAY := -5
## The clothes and hair a skin recolours: the sheet's tones of those slots.
const COAT_KEY: Array[Color] = [Color("#5555ff"), Color("#0000aa"), Color("#000055")]
const HAIR_KEY: Array[Color] = [Color("#ffff55"), Color("#ffaa00")]
## A raised blade that no strike follows comes down after this long.
const WIND_UP_MAX := 0.7
## Playback rates a run may take, however fast the figure moves.
const RUN_RATE := Vector2(0.7, 1.7)

var playback := SpritePlayback.new()
var size := 1.0
## Squash and stretch on top of `size` (the bail-out streak).
var stretch := Vector2.ONE
var _mat: ShaderMaterial
var _xray: ShaderMaterial
var _raised := 0.0


func setup(sheet: SpriteSheet, team: int, skin := "") -> void:
	playback.sheet = sheet
	playback.changed.connect(_show)
	mesh = _cell_mesh(sheet)
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	extra_cull_margin = 16.0   # the shader places the corners
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	_xray = ShaderMaterial.new()
	_xray.shader = XRAY_SHADER
	_xray.render_priority = PRIORITY_XRAY
	_mat.next_pass = _xray
	for m in [_mat, _xray]:
		m.set_shader_parameter("atlas", sheet.atlas)
		m.set_shader_parameter("cell", Vector2(sheet.cell))
		m.set_shader_parameter("pivot", Vector2(sheet.pivot))
	_xray.set_shader_parameter("color", DosStyle.team(team))
	_mat.set_shader_parameter("key", SpritePlayer.rgb(RigTones.TEAM_KEY + COAT_KEY + HAIR_KEY))
	_mat.set_shader_parameter("tone", SpritePlayer.rgb(tones(team, skin)))
	material_override = _mat
	playback.play("idle")


## What the key colours become: the team's tones, then the coat and hair of
## shop skin `skin` (ShopArt; "" = the character's own).
static func tones(team: int, skin := "") -> Array[Color]:
	var out: Array[Color] = []
	out.append_array(RigTones.TEAM_TONES[clampi(team, 0, 1)])
	var coat := COAT_KEY.duplicate()
	var hair := HAIR_KEY.duplicate()
	var look := ShopArt.skin_look(skin)
	if not look.is_empty():
		var light := DosStyle.c(int(look["suit"][0]))
		var dark := DosStyle.c(int(look["suit"][1]))
		coat = [light, dark, dark.darkened(0.5)]
		if int(look["hair"][0]) >= 0:
			hair = [DosStyle.c(int(look["hair"][1])), DosStyle.c(int(look["hair"][0]))]
	out.append_array(coat)
	out.append_array(hair)
	return out


## One cell in sheet pixels, folded at the feet (see the shader).
static func _cell_mesh(sheet: SpriteSheet) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var w := float(sheet.cell.x)
	for part in [Vector2(0, sheet.pivot.y), Vector2(sheet.pivot.y, sheet.cell.y)]:
		for p in [Vector2(0, part.x), Vector2(w, part.x), Vector2(w, part.y), Vector2(0, part.x), Vector2(w, part.y), Vector2(0, part.y)]:
			st.add_vertex(Vector3(p.x, p.y, 0.0))
	return st.commit()


## Metres one sheet pixel covers.
func texel() -> Vector2:
	return stretch * size / playback.sheet.pixels_per_metre


# --- Animation ------------------------------------------------------------------

## One frame of time: `speed` is the ground speed in metres per second.
func walk(speed: float, moving: bool, delta: float) -> void:
	if _raised > 0.0:
		_raised -= delta
		if _raised <= 0.0:
			playback.play("idle")
	if not playback.busy() or playback.clip == "idle" or playback.clip == "run":
		playback.play("run" if moving else "idle")
	playback.rate = 1.0
	if playback.clip == "run":
		playback.rate = clampf(speed / maxf(0.1, float(playback.sheet.clips["run"]["speed"]) * size), RUN_RATE.x, RUN_RATE.y)
	playback.advance(delta)


## Raises the blade and waits for `strike`.
func wind_up() -> void:
	playback.play("slash", "idle")
	playback.hold = maxi(0, playback.marker_frame("slash", "release") - 1)
	_raised = WIND_UP_MAX


## Swings: straight to the clip's release frame.
func strike() -> void:
	playback.play("slash", "idle")
	playback.hold = -1
	_raised = 0.0
	playback.seek(playback.marker_frame("slash", "release"))


func hit() -> void:
	_raised = 0.0
	playback.play("hit", "idle")


## Back to standing still, whatever was playing.
func rest() -> void:
	_raised = 0.0
	flash(Color(0, 0, 0, 0))
	if playback.clip != "idle":
		playback.play("idle")


## Covers the figure in a colour (alpha 0: its own colours).
func flash(color: Color) -> void:
	_mat.set_shader_parameter("flash", color)


## Share of its pixels drawn (stealth thins it out).
func set_solid(share: float) -> void:
	_mat.set_shader_parameter("solid", share)


func _show() -> void:
	var at := Vector2(playback.sheet.region(playback.clip, playback.frame, playback.direction).position)
	_mat.set_shader_parameter("origin", at)
	_xray.set_shader_parameter("origin", at)


## Stands the figure at `feet`: called by BoardUnits just before a frame is
## drawn (SpriteStage.before_draw).
func place(feet: Vector3) -> void:
	position = feet
	_mat.set_shader_parameter("texel", texel())
	_xray.set_shader_parameter("texel", texel())
