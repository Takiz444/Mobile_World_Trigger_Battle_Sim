class_name PresetStore
extends RefCounted
## Saved squads (the Presets page): whole-squad snapshots of loadouts and
## talents, kept in user://presets.json. A preset is applied by replacing the
## squad in SquadStore, so it always passes the same rules a squad does
## (PlanCodec.validate_squad); presets that stop passing them after a balance
## update are dropped when loaded. "Standard" (the default squad) is built in.

const PATH := "user://presets.json"
const MAX_PRESETS := 10
const NAME_MAX := 20

## Tests set this false so they never read or write the player's save.
static var persist := true
static var _saved: Array = []   # [{ "name": String, "squad": Array (encoded) }]
static var _loaded := false


## Every preset, the built-in one first: [{name, squad, builtin}].
static func list() -> Array:
	_ensure_loaded()
	var standard := TriggerLibrary.sample_units()
	for u in standard:
		u.ensure_slot_arrays()   # the same padded shape a live squad has
	var out: Array = [{ "name": "Standard", "builtin": true, "squad": PlanCodec.encode_squad(standard) }]
	for p in _saved:
		out.append({ "name": p["name"], "builtin": false, "squad": p["squad"] })
	return out


static func saved_count() -> int:
	_ensure_loaded()
	return _saved.size()


## Saves `units` as a new preset; "" on success, else why not.
static func save_squad(preset_name: String, units: Array[UnitData]) -> String:
	_ensure_loaded()
	preset_name = preset_name.strip_edges().left(NAME_MAX)
	if preset_name == "":
		preset_name = "Squad %d" % (_saved.size() + 1)
	if _saved.size() >= MAX_PRESETS:
		return "All %d preset slots are full. Delete one first." % MAX_PRESETS
	var encoded := PlanCodec.encode_squad(units)
	var err := PlanCodec.validate_squad(encoded)
	if err != "":
		return "This squad can't be saved: %s" % err
	_saved.append({ "name": preset_name, "squad": encoded })
	_write()
	return ""


## Removes saved preset `index` (an index into list(), so 1 = first saved).
static func delete(index: int) -> void:
	_ensure_loaded()
	var i := index - 1
	if i >= 0 and i < _saved.size():
		_saved.remove_at(i)
		_write()


## The squad a preset holds (fresh UnitData), or [] if it no longer passes.
static func units_of(preset: Dictionary) -> Array[UnitData]:
	var data: Array = preset.get("squad", [])
	if PlanCodec.validate_squad(data) != "":
		return []
	var units := PlanCodec.decode_squad(data)
	for u in units:
		u.ensure_slot_arrays()
	SquadStore.migrate_names(units)
	return units


## Whether `units` is exactly this preset (shown as "In use").
static func matches(preset: Dictionary, units: Array[UnitData]) -> bool:
	# Re-encoded on both sides: a preset read back from JSON holds floats.
	var mine := units_of(preset)
	return not mine.is_empty() \
		and JSON.stringify(PlanCodec.encode_squad(mine)) == JSON.stringify(PlanCodec.encode_squad(units))


static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	_saved.clear()
	if not persist or not FileAccess.file_exists(PATH):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	if not (parsed is Dictionary) or not (parsed.get("presets") is Array):
		return
	for p in parsed["presets"]:
		if p is Dictionary and p.get("name") is String and p.get("squad") is Array \
				and PlanCodec.validate_squad(p["squad"]) == "":
			_saved.append({ "name": str(p["name"]).left(NAME_MAX), "squad": p["squad"] })
		if _saved.size() >= MAX_PRESETS:
			break


static func _write() -> void:
	if not persist:
		return
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({ "presets": _saved }))
