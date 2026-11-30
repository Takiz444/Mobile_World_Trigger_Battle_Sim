class_name SquadStore
extends RefCounted
## The player's squad (static, survives scene changes without an Autoload).
## Saved to user://squad.json whenever the Hangar changes it, so loadouts and
## talent points survive restarts. A saved squad that no longer passes the
## server's rules (e.g. after a balance update) is replaced by the defaults.

const PATH := "user://squad.json"
## Browser localStorage key for web builds (synchronous; IDBFS needs no flush).
const WEB_KEY := "trion_tactics_squad"
const TUTORIAL_PROGRESS_PATH := "user://tutorial_progress.json"
## Browser localStorage key for tutorial completion on web builds.
const TUTORIAL_WEB_KEY := "trion_tactics_tutorial"

## Tests set this false so they never read or write the player's save.
static var persist := true
static var squad: Array[UnitData] = []
static var _tutorial_completed := false
static var _tutorial_loaded := false


static func get_squad() -> Array[UnitData]:
	if squad.is_empty():
		if not _load():
			reset_to_defaults()
	return squad


static func reset_to_defaults() -> void:
	squad = TriggerLibrary.sample_units()
	for u in squad:
		u.ensure_slot_arrays()
	save()


static func save() -> void:
	if not persist or squad.is_empty():
		return
	var text := JSON.stringify({ "squad": PlanCodec.encode_squad(squad) })
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(text)
	_web_save(text)


static func _load() -> bool:
	if not persist:
		return false
	var web_text := _web_load()
	if web_text != "" and _decode(web_text):
		return true
	if not FileAccess.file_exists(PATH):
		return false
	return _decode(FileAccess.get_file_as_string(PATH))


static func _decode(text: String) -> bool:
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary) or not (parsed.get("squad") is Array):
		return false
	var data: Array = parsed["squad"]
	if PlanCodec.validate_squad(data) != "":
		return false
	squad = PlanCodec.decode_squad(data)
	for u in squad:
		u.ensure_slot_arrays()
	if migrate_names(squad):
		save()
	return true


## No-op off web or when persist is false; desktop/server behavior unchanged.
static func _web_save(text: String) -> void:
	if not persist or not OS.has_feature("web"):
		return
	var key := JSON.stringify(WEB_KEY)
	var payload := JSON.stringify(text)
	JavaScriptBridge.eval(
		"(function(){ try { window.localStorage.setItem(%s, %s); } catch (e) {} })()" % [key, payload],
		true
	)


## Returns "" off web, when persist is false, or when nothing is stored.
static func _web_load() -> String:
	if not persist or not OS.has_feature("web"):
		return ""
	var key := JSON.stringify(WEB_KEY)
	var res: Variant = JavaScriptBridge.eval(
		"(function(){ try { return window.localStorage.getItem(%s) || ''; } catch (e) { return ''; } })()" % key,
		true
	)
	return res if res is String else ""


## Whether the player finished the tutorial. Lazy-loads once (web
## localStorage first, then TUTORIAL_PROGRESS_PATH); silent when unavailable.
static func is_tutorial_completed() -> bool:
	if not _tutorial_loaded:
		_tutorial_loaded = true
		if persist:
			_tutorial_completed = _read_tutorial_progress()
	return _tutorial_completed


static func _read_tutorial_progress() -> bool:
	if OS.has_feature("web"):
		var key := JSON.stringify(TUTORIAL_WEB_KEY)
		var res: Variant = JavaScriptBridge.eval(
			"(function(){ try { return window.localStorage.getItem(%s) || ''; } catch (e) { return ''; } })()" % key,
			true
		)
		if res is String and res != "":
			var web_parsed: Variant = JSON.parse_string(res)
			if web_parsed is Dictionary:
				return bool(web_parsed.get("completed", false))
	if not FileAccess.file_exists(TUTORIAL_PROGRESS_PATH):
		return false
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(TUTORIAL_PROGRESS_PATH))
	return parsed is Dictionary and bool(parsed.get("completed", false))


## Records tutorial completion (disk + web localStorage when persisting).
static func mark_tutorial_completed() -> void:
	_tutorial_completed = true
	_tutorial_loaded = true
	if not persist:
		return
	var text := JSON.stringify({ "completed": true })
	var f := FileAccess.open(TUTORIAL_PROGRESS_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(text)
	if OS.has_feature("web"):
		var key := JSON.stringify(TUTORIAL_WEB_KEY)
		var payload := JSON.stringify(text)
		JavaScriptBridge.eval(
			"(function(){ try { window.localStorage.setItem(%s, %s); } catch (e) {} })()" % [key, payload],
			true
		)


## Forgets cached tutorial progress in memory only (never touches storage).
static func reset_tutorial_progress_for_test() -> void:
	_tutorial_completed = false
	_tutorial_loaded = false


## Characters no longer have fixed roles: a squad still named after the old
## roster (Assassin / Sniper / Scout) gets the default names. Names the
## player picked are kept. True if anything changed.
static func migrate_names(units: Array[UnitData]) -> bool:
	var changed := false
	for i in units.size():
		if units[i].unit_name in TriggerLibrary.LEGACY_NAMES or units[i].unit_name.strip_edges() == "":
			units[i].unit_name = TriggerLibrary.default_unit_name(i)
			changed = true
	return changed


## Whether `name_text` can name character `index` of `units`: "" if fine,
## else why not (shown to the player). Same rules the server applies.
static func check_unit_name(units: Array[UnitData], index: int, name_text: String) -> String:
	var n := name_text.strip_edges()
	if n == "":
		return "Give your character a name."
	if not NameRules.is_clean(n, NameRules.UNIT_NAME_MAX):
		return "Use 1-%d characters, without brackets or slashes." % NameRules.UNIT_NAME_MAX
	if not NameRules.is_allowed(n):
		return "That name isn't allowed."
	for i in units.size():
		if i != index and units[i].unit_name.strip_edges().to_lower() == n.to_lower():
			return "Another character is already called %s." % n
	return ""
