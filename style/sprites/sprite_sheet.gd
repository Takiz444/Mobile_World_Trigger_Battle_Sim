class_name SpriteSheet
extends RefCounted
## A baked character (style/sprites/<id>.json and .png, written by
## tools/sprites/bake.tscn): which part of the atlas shows a clip's frame from
## a side. Rows are clip x direction, columns are frames.

const SCHEMA := "trion-sprites.v1"

var id := ""
var atlas: Texture2D
var cell := Vector2i.ZERO
## The ground between the character's feet, in cell pixels.
var pivot := Vector2i.ZERO
var pixels_per_metre := 40.0
var directions: Array = []
## clip name -> { row, frames, fps, loop, events, speed? }
var clips := {}


static func open(path: String) -> SpriteSheet:
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not d is Dictionary or d.get("schema") != SCHEMA:
		push_error("%s is not a sprite sheet" % path)
		return null
	var s := SpriteSheet.new()
	s.id = d["id"]
	s.atlas = load(path.get_base_dir().path_join(d["atlas"]))
	s.cell = Vector2i(int(d["cell"][0]), int(d["cell"][1]))
	s.pivot = Vector2i(int(d["pivot"][0]), int(d["pivot"][1]))
	s.pixels_per_metre = float(d["pixels_per_metre"])
	s.directions = d["directions"]
	s.clips = d["clips"]
	return s


func region(clip: String, frame: int, direction: int) -> Rect2i:
	return Rect2i(Vector2i(frame, int(clips[clip]["row"]) + direction) * cell, cell)


## The row that shows a character facing `facing_yaw` (a figure's rotation.y)
## to a camera at `camera_yaw` (BoardCamera.yaw). Radians. `current`: the row
## shown now; it is kept a few degrees past the edge, so a character turning
## slowly doesn't flicker between two.
static func direction(facing_yaw: float, camera_yaw: float, current := -1) -> int:
	var turn := rad_to_deg(wrapf(facing_yaw - camera_yaw, 0.0, TAU)) / 45.0
	if current >= 0 and absf(wrapf(turn - current, -4.0, 4.0)) < 0.6:
		return current
	return posmod(roundi(turn), 8)
