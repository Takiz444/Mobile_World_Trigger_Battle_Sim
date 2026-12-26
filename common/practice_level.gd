class_name PracticeLevel
extends RefCounted
## The bot level for practice on this device: the one the player picked, or
## "auto", which starts easy and follows the results (BotLadder). Kept like
## SquadStore keeps the squad: static, user:// file, localStorage on Web.

const AUTO := "auto"
const PATH := "user://practice_level.json"
const WEB_KEY := "trion_tactics_practice"

## Tests set this false so they never read or write the player's save.
static var persist := true
static var _pick := AUTO
static var _ladder := {}
static var _loaded := false


## What the player chose: AUTO or a BotLevels id.
static func pick() -> String:
	_ensure()
	return _pick


static func choose(id: String) -> void:
	_ensure()
	_pick = id if BotLevels.is_level(id) else AUTO
	_save()


## The level AUTO is at now.
static func auto_level() -> String:
	_ensure()
	return str(_ladder["level"])


## The level the next practice match is played at.
static func current() -> String:
	_ensure()
	return _pick if _pick != AUTO else auto_level()


## Counts a finished practice match. Returns what to tell the player about
## the next one ("" = nothing changes).
static func record(played: String, result: String) -> String:
	_ensure()
	var before := auto_level()
	_ladder = BotLadder.after(_ladder, played, result)
	_save()
	var now := auto_level()
	if now == before or _pick != AUTO:
		return ""
	return "Next rival: %s bot" % BotLevels.name_of(now)


static func reset_for_test() -> void:
	_pick = AUTO
	_ladder = BotLadder.fresh()
	_loaded = true


static func _ensure() -> void:
	if _loaded:
		return
	_loaded = true
	_ladder = BotLadder.fresh()
	if not persist:
		return
	var text := ""
	if OS.has_feature("web"):
		var res: Variant = JavaScriptBridge.eval(
			"(function(){ try { return window.localStorage.getItem(%s) || ''; } catch (e) { return ''; } })()" % JSON.stringify(WEB_KEY),
			true)
		text = res if res is String else ""
	if text == "" and FileAccess.file_exists(PATH):
		text = FileAccess.get_file_as_string(PATH)
	var d: Variant = JSON.parse_string(text) if text != "" else null
	if d is Dictionary:
		_pick = str(d.get("pick")) if BotLevels.is_level(d.get("pick")) else AUTO
		_ladder = BotLadder.clean(d.get("ladder"))


static func _save() -> void:
	if not persist:
		return
	var text := JSON.stringify({ "pick": _pick, "ladder": _ladder })
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(text)
	if OS.has_feature("web"):
		JavaScriptBridge.eval(
			"(function(){ try { window.localStorage.setItem(%s, %s); } catch (e) {} })()" % [JSON.stringify(WEB_KEY), JSON.stringify(text)],
			true)
