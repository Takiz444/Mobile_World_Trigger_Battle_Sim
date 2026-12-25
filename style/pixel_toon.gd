class_name PixelToon
extends Node
## Art direction owner for the board: 3D pixel art + toon shading + ink outlines.
##
## - Pixel art: the window's 3D renders at 1/PIXEL_SIZE resolution and is upscaled with nearest
##   filtering (Viewport.SCALING_3D_MODE_NEAREST). 2D UI, labels and tap picking stay at full
##   resolution, so nothing that projects through the camera has to change.
## - Toon: every BaseMaterial3D that enters the tree gets toon diffuse/specular (built-in modes);
##   the Tokyo city shaders band their own light in tokyo_common.gdshaderinc (toon_light_add).
## - Outlines: pixel_outline.gdshader on a full-screen quad, Forward+/Mobile only (WebGL has no
##   normal-roughness buffer; GfxLite builds skip it).
##
## Part of the pixel look (GameStyle). GameStyle.apply_world adds one to a
## scene before its world is built (main.gd does this); the classic look adds none.

const PIXEL_SIZE := 3 # screen pixels per art pixel
const OUTLINE_SHADER := preload("res://style/pixel_outline.gdshader")
const PALETTE_SHADER := preload("res://style/dos_palette.gdshader")
## The world snaps to DosStyle's 16 DOS colors and 16 mid-tones
## (dos_palette.gdshader).
const DOS_PALETTE := true
## Flat steps between tones: dots all over the ground compete with fighters.
const DITHER := 0.0
## The world is painted in palette tones already; a slight push keeps shaded
## faces from greying out.
const SATURATE := 1.12
## Canvas layer of the palette pass: above the 3D view, under the sprite
## fighters, ScreenFx (0) and the HUD (1).
const PALETTE_LAYER := -2
## Canvas layer of the sprite fighters (SpriteStage): over the palette pass,
## which must not touch their colours.
const SPRITE_LAYER := -1


## Snaps everything drawn so far (the 3D world and its effects) to the DOS
## palette. Call once; UI on higher canvas layers keeps its exact colors.
func add_palette() -> void:
	if not DOS_PALETTE:
		return
	GameStyle.add_palette(self, PALETTE_LAYER, float(PIXEL_SIZE), DITHER, true, SATURATE)


func _enter_tree() -> void:
	var vp := get_viewport()
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_NEAREST
	vp.scaling_3d_scale = 1.0 / PIXEL_SIZE
	# Crisp pixels: no smoothing of edges before or after the upscale.
	vp.msaa_3d = Viewport.MSAA_DISABLED
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	vp.use_taa = false
	get_tree().node_added.connect(_on_node_added)


func _exit_tree() -> void:
	var vp := get_viewport()
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	vp.scaling_3d_scale = 1.0
	if get_tree().node_added.is_connected(_on_node_added):
		get_tree().node_added.disconnect(_on_node_added)


## Attaches the outline quad to the board camera (call once the camera exists).
func add_outlines(camera: Camera3D) -> void:
	if GfxLite.enabled():
		return
	var quad := MeshInstance3D.new()
	quad.name = "PixelOutline"
	var mesh := QuadMesh.new()
	mesh.size = Vector2(2.0, 2.0)
	quad.mesh = mesh
	var mat := ShaderMaterial.new()
	mat.shader = OUTLINE_SHADER
	quad.material_override = mat
	quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	quad.extra_cull_margin = 16384.0 # the vertex shader places it on screen; never frustum-cull it
	camera.add_child(quad)


func _on_node_added(node: Node) -> void:
	if node is GeometryInstance3D:
		# Deferred: board code often add_child()s a mesh first and assigns its material after.
		_toon_later.call_deferred(node)


## Untyped: the node may be freed before this deferred call runs, and a freed
## object can't convert to a typed Node argument.
func _toon_later(node) -> void:
	if is_instance_valid(node) and node is GeometryInstance3D:
		_toon_geometry(node as GeometryInstance3D)


static func _toon_geometry(g: GeometryInstance3D) -> void:
	_toon(g.material_override)
	if g is MeshInstance3D:
		var mi := g as MeshInstance3D
		for i in mi.get_surface_override_material_count():
			_toon(mi.get_surface_override_material(i))
		if mi.mesh != null:
			for i in mi.mesh.get_surface_count():
				_toon(mi.mesh.surface_get_material(i))
	elif g is MultiMeshInstance3D:
		var mm := (g as MultiMeshInstance3D).multimesh
		if mm != null and mm.mesh != null:
			for i in mm.mesh.get_surface_count():
				_toon(mm.mesh.surface_get_material(i))


static func _toon(mat: Material) -> void:
	var m := mat as BaseMaterial3D
	if m == null or m.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED:
		return
	m.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED if GfxLite.enabled() else BaseMaterial3D.SPECULAR_TOON
	m.roughness = maxf(m.roughness, 0.6) # broad, flat toon highlights rather than tiny glints
