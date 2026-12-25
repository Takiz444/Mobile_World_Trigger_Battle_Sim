class_name SpriteStage
extends CanvasLayer
## Draws the board's sprite fighters (FighterSprite) over the 3D world and its
## palette pass, at the window's full resolution, in the sheet's own colours.
##
## The fighters live in a small world of their own: a SubViewport whose camera
## copies the board camera, with stand-ins for everything in the group
## OCCLUDERS that write depth and no colour (they share the city's meshes, so
## a collapsed building or a moved boat needs no copying). A fighter behind a
## building is cut out exactly where the building is, and the board shows
## through. No lights, sky or screen effects are drawn twice.
##
## Every copy is made just before a frame is drawn, after all tweens and
## timers: a fighter never shows a frame later than its marker.

## Geometry that hides fighters. A node may carry the depth-only material to
## use in meta OCCLUDER_MATERIAL (TokyoCity's buildings: the cutaway).
const OCCLUDERS := &"sprite_occluder"
const OCCLUDER_MATERIAL := &"occluder_material"
const OCCLUDER_SHADER := preload("res://style/sprites/sprite_occluder.gdshader")

## Called with the board camera before each drawn frame: the owner places its
## fighters. Returns whether any is to be seen.
var before_draw: Callable

var _view: SubViewport
var _camera: Camera3D
var _picture: TextureRect
var _depth: ShaderMaterial
var _stand_ins := {}        # occluder's instance id -> GeometryInstance3D


func _init() -> void:
	name = "SpriteStage"
	layer = PixelToon.SPRITE_LAYER
	_view = SubViewport.new()
	_view.own_world_3d = true
	_view.transparent_bg = true
	_view.msaa_3d = Viewport.MSAA_DISABLED
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_view.gui_disable_input = true
	add_child(_view)
	_camera = Camera3D.new()
	_view.add_child(_camera)
	_picture = TextureRect.new()
	_picture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_picture.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.set_meta(&"pixel_style", true)
	_picture.visible = false
	add_child(_picture)
	_depth = occluder_material()


func _ready() -> void:
	_picture.texture = _view.get_texture()
	RenderingServer.frame_pre_draw.connect(sync)


func add_fighter(f: FighterSprite) -> void:
	_view.add_child(f)


static func occluder_material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = OCCLUDER_SHADER
	m.render_priority = FighterSprite.PRIORITY_OCCLUDER
	return m


## Whether fighters are drawn as sprites through `cam`: the overview is
## orthographic; from a character's eyes (perspective) they are 3D figures.
static func draws(cam: Camera3D) -> bool:
	return cam != null and cam.projection == Camera3D.PROJECTION_ORTHOGONAL


## Brings the stage up to date with the board.
func sync() -> void:
	if not is_inside_tree():
		return
	var cam := get_viewport().get_camera_3d()
	var shown: bool = before_draw.is_valid() and before_draw.call(cam) and draws(cam)
	_picture.visible = shown
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS if shown else SubViewport.UPDATE_DISABLED
	if not shown:
		return
	_view.size = screen_size()
	_camera.projection = cam.projection
	_camera.size = cam.size
	_camera.keep_aspect = cam.keep_aspect
	_camera.near = cam.near
	_camera.far = cam.far
	_camera.h_offset = cam.h_offset
	_camera.v_offset = cam.v_offset
	_camera.global_transform = cam.global_transform
	_camera.force_update_transform()
	_sync_occluders()


## The board viewport's size in real pixels (its canvas may be scaled).
func screen_size() -> Vector2i:
	var vp := get_viewport()
	if vp is Window:
		return (vp as Window).size.max(Vector2i.ONE)
	return (vp as SubViewport).size.max(Vector2i.ONE)


func _sync_occluders() -> void:
	var live := {}
	for node in get_tree().get_nodes_in_group(OCCLUDERS):
		var from := node as GeometryInstance3D
		if from == null or from.is_queued_for_deletion() or from.get_viewport() != get_viewport():
			continue
		var id := from.get_instance_id()
		live[id] = true
		var to: GeometryInstance3D = _stand_ins.get(id)
		if to == null:
			to = _stand_in(from)
			_stand_ins[id] = to
			_view.add_child(to)
		to.visible = from.is_visible_in_tree()
		if to.global_transform != from.global_transform:
			to.global_transform = from.global_transform
			to.force_update_transform()
	for id in _stand_ins.keys():
		if not live.has(id):
			(_stand_ins[id] as Node).queue_free()
			_stand_ins.erase(id)


func _stand_in(from: GeometryInstance3D) -> GeometryInstance3D:
	var to: GeometryInstance3D
	if from is MultiMeshInstance3D:
		to = MultiMeshInstance3D.new()
		(to as MultiMeshInstance3D).multimesh = (from as MultiMeshInstance3D).multimesh
	else:
		to = MeshInstance3D.new()
		(to as MeshInstance3D).mesh = (from as MeshInstance3D).mesh
	to.material_override = from.get_meta(OCCLUDER_MATERIAL, _depth)
	to.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return to
