class_name SpritePlayback
extends RefCounted
## Which picture of a baked character (SpriteSheet) shows now: the clip, its
## frame and the side. Draws nothing; SpritePlayer (2D) and FighterSprite (the
## board) show what it says.

## A clip reached a frame with a marker on it.
signal event(marker: String, clip: String)
## A clip that doesn't loop has shown its last frame.
signal finished(clip: String)
## Another picture is due.
signal changed

var sheet: SpriteSheet
var facing_yaw := 0.0
var camera_yaw := 0.0
## Playback rate: a run matches the ground at metres per second / clip speed.
var rate := 1.0
var clip := ""
var frame := 0
var direction := 0
## The clip waits on this frame (a wind-up) until it is -1 again.
var hold := -1

var _time := 0.0        # seconds into the clip
var _next := ""
var _done := false


## Plays `clip_name` from its start; a looping clip already playing goes on.
## `then`: the clip to play when this one ends.
func play(clip_name: String, then := "") -> void:
	if not sheet.clips.has(clip_name) or (clip_name == clip and sheet.clips[clip]["loop"]):
		return
	clip = clip_name
	hold = -1
	_next = then
	_time = 0.0
	_done = false
	_show(0)


## Jumps to `to`, reporting no marker on the way (but the one on `to`).
func seek(to: int) -> void:
	_time = to / float(sheet.clips[clip]["fps"])
	_done = false
	_show(to)


## The first frame of `clip_name` with marker `marker`, or 0.
func marker_frame(clip_name: String, marker: String) -> int:
	for e in sheet.clips[clip_name]["events"]:
		if str(e["name"]) == marker:
			return int(e["frame"])
	return 0


## Whether the clip has a picture of its own to show: it doesn't loop and
## hasn't ended.
func busy() -> bool:
	return clip != "" and not sheet.clips[clip]["loop"] and not _done


## Moves the clip on by `delta` seconds. Every marker passed is reported, also
## when a slow frame skips pictures.
func advance(delta: float) -> void:
	if sheet == null:
		return
	var d := SpriteSheet.direction(facing_yaw, camera_yaw, direction)
	if d != direction:
		direction = d
		changed.emit()
	if _done:
		return
	var c: Dictionary = sheet.clips[clip]
	var length := int(c["frames"])
	var before := int(_time * float(c["fps"]) + 0.0001)
	_time += delta * rate
	if hold >= 0:
		_time = minf(_time, hold / float(c["fps"]))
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
	changed.emit()
	for e in sheet.clips[clip]["events"]:
		if int(e["frame"]) == i:
			event.emit(str(e["name"]), clip)
