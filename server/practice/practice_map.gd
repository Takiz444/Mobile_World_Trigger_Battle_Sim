class_name PracticeMap
extends RefCounted
## A battlefield sent along with a practice match, so that a page can have the
## match fought in the place it draws. It is a plain town of boxes:
##
##   { "name": "Harbour", "area": "Pier 3", "credit": "",
##     "size": [120, 120],                 the whole town, in metres
##     "field": [40, 40, 30, 30],          the play area: x, z, width, depth
##     "buildings": [[x, z, half_x, half_z, angle, floors], ...] }
##
## A floor is one metre high. Everything is checked here: the numbers, and
## that the play area has enough open, connected street.

const MAX_SIZE := 1000.0
const MAX_BUILDINGS := 400
const MAX_TEXT := 40


## { "section": ... } to play on, or { "error": why not }.
static func open(v: Variant) -> Dictionary:
	if not (v is Dictionary):
		return { "error": "malformed map" }
	var size := _numbers(v.get("size"), 2, 1.0, MAX_SIZE)
	var field := _numbers(v.get("field"), 4, 0.0, MAX_SIZE)
	var rows: Variant = v.get("buildings")
	if size.is_empty() or field.is_empty() or not (rows is Array) or (rows as Array).size() > MAX_BUILDINGS:
		return { "error": "malformed map" }
	var buildings: Array = []
	for row in rows:
		var n := _numbers(row, 6, -MAX_SIZE, MAX_SIZE)
		if n.is_empty() or n[2] <= 0.0 or n[3] <= 0.0 or n[5] < 1.0 or n[5] > PlanCodec.MAX_TARGET_FLOOR or n[5] != floorf(n[5]):
			return { "error": "malformed map building" }
		buildings.append([n[0], n[1], n[2], n[3], n[4], int(n[5]), 0, buildings.size()])
	var id := TokyoMap.add_guest({
		"name": _text(v.get("name"), "Practice"), "area": _text(v.get("area"), "Town"), "attribution": _text(v.get("credit"), ""),
		"size": Array(size), "meters_per_unit": 1.0, "buildings": buildings,
	})
	var section := { "district": id, "rect": Rect2i(int(field[0]), int(field[1]), int(field[2]), int(field[3])) }
	if not TokyoMap.valid_section(section):
		return { "error": "the map's field must lie in the town, %d to %d metres a side" % [TokyoMap.SECTION_MIN_SIDE, TokyoMap.SECTION_MAX_SIDE] }
	if not TokyoMap.playable(section):
		return { "error": "the map's field has too little open street" }
	return { "section": section }


static func _numbers(v: Variant, count: int, low: float, high: float) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	if not (v is Array) or (v as Array).size() != count:
		return out
	for n in v:
		if not PlanCodec._finite_number(n) or float(n) < low or float(n) > high:
			return PackedFloat64Array()
		out.append(float(n))
	return out


static func _text(v: Variant, otherwise: String) -> String:
	return (v as String).left(MAX_TEXT) if v is String and v != "" else otherwise
