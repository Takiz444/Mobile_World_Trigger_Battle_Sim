extends Node
## Map testbench: an independent, self-contained check of every Tokyo
## district's battle zones, roads, crossroads, the outside-zone shading, and
## real game mechanics played on sampled zones.
##
## It uses only the game's own classes (TokyoMap, TokyoDistrict, TokyoCity,
## MatchRunner, CityGeometry, Visibility, PlanCodec ...) and keeps its own
## geometry helpers, thresholds and report, so it does not depend on any
## other test. Every district and every zone is examined; mechanics run on a
## deterministic sample of zones per district.
##
## Stages
##   A  data       districts load; roads, markings and zones are well formed
##   B  zoning     per zone: valid simple polygon, no spikes / step notches /
##                 pinches, border not inside buildings, border never runs
##                 down a carriageway, crosses roads squarely
##   C  roads      no road stops just short of another (rendering gaps),
##                 markings lie on a carriageway and follow its direction,
##                 zebra crossings stay out of junction boxes, level
##                 crossings sit on a road and a railway
##   D  shading    the city shaders' outside-zone shading (emulated on the
##                 CPU from tokyo_common.gdshaderinc, whose constants are read
##                 from the file) agrees with the rules' zone; fog never
##                 reaches the zone; every theme keeps the outside darker
##   E  render     (needs a GPU: skipped with --headless) renders zones
##                 under every lighting theme and compares mirrored pixel
##                 pairs across the border, plus the red boundary line
##   F  mechanics  matches on sampled zones: spawns, random plans resolved
##                 for several turns with invariants after every turn,
##                 determinism (and the network plan codec), adversarial
##                 plans, routes, line-of-sight symmetry, jumps
##
## Run (all stages but E):
##   godot --headless --path . res://test/map_testbench.tscn
## With the render stage (opens a window):
##   godot --path . res://test/map_testbench.tscn
## Options after `--`:
##   district=<id>        only this district (repeatable: district=a,b)
##   zones=<n>            mechanics zones per district (default 3; all = every zone)
##   turns=<n>            turns per mechanics match (default 4)
##   render=<n>           zones rendered per district (default 2)
##   report=<path>        JSON report path (default user://map_testbench_report.json)
##   shots=<dir>          save every render-stage image there (worst pair ringed in yellow)
##   quick                1 mechanics zone, 1 rendered zone per district
##   strict               WARN-level findings also fail the run
##
## Exit code 0 when no FAIL finding (and no WARN with `strict`), else 1.

# --- Thresholds ----------------------------------------------------------------------
# Zoning
const MIN_EDGE := 0.25            # shorter border edges are degenerate
const SPIKE_DEG := 35.0           # convex corners sharper than this are spikes
const JOG_LEN := 2.2              # a short edge between two parallel edges is a step notch
const JOG_PARALLEL := 0.94        # |cos| between the neighbours for a step
const MAX_JOGS_PER_100 := 3.0     # step notches allowed per 100 units of border
const PINCH_GAP := 2.0            # border parts closer than this ...
const PINCH_ALONG := 10.0         # ... but this far apart along the border: a notch / neck
const MAX_BORDER_IN_BUILDING := 0.04
const MAX_BUILDING_RUN := 2.0     # contiguous border length inside a building
const CURB_TOL := 0.35            # how far inside a curb the border may lie
const MAX_MID_ROAD_RUN := 2.0     # border running along a carriageway (units)
const OBLIQUE_COS := 0.5          # crossing a road at less than 60 degrees ...
const PARALLEL_COS := 0.85        # ... (above this it counts as running along)
const MAX_OBLIQUE_RUN := 1.5
const BORDER_STEP := 0.25
# Roads
const GAP_MAX := 1.2              # a road ending this close to another without touching
const MARK_TOL := 0.2             # markings may overhang the carriageway this much
const MARK_ANGLE_DEG := 15.0
const MAX_MARK_OFF_ROAD := 0.01   # share of markings not on a carriageway
const MAX_MARK_MISALIGNED := 0.01
const JUNCTION_COS := 0.82        # another road this oblique makes a junction box
# Shading
const SHADE_TOL := 0.12           # shader zone may differ from the rules' zone this much
const FOG_NOISE := 4.5            # the shader's worst-case fog billow (units)
# Render
const RENDER_PX := 640
const PAIR_OFFSET := 1.6
const MIN_PAIRS := 20             # mirrored pairs needed to judge a render
const MAX_PAIR_MEDIAN := 0.93     # median just-outside / just-inside luminance (shader gives ~0.8)
const MIN_PAIR_DARKER := 0.8      # share of mirrored pairs whose outside is darker (WARN)
const FAR_OFFSET := 25.0          # "far outside" sample distance (shade_reach is 30)
const MIN_FAR_RATIO := 0.7        # far outside / inside luminance, at most (shader design ~0.45)
const MIN_RED_SHARE := 0.55       # border samples showing the red boundary
# Mechanics
const NAV_PAIRS := 24
# Road lookup grid
const ROAD_CELL := 4.0
const ROAD_PAD := 0.6
const LOS_PAIRS := 40

## Lighting themes probed by the render stage and the shading maths. The
## game ships the dusk rig (levels/board/main.gd); day and night are the
## other looks the art drafts plan, so they are checked before they land.
const THEMES := {
	"dusk": { "shipped": true, "sun": Color(1.0, 0.8, 0.62), "energy": 1.5, "ambient": Color(0.38, 0.4, 0.5), "amb_energy": 0.8,
		"albedo_scale": 1.0 },
	"day": { "sun": Color(1.0, 0.98, 0.92), "energy": 2.2, "ambient": Color(0.62, 0.68, 0.78), "amb_energy": 1.1,
		"albedo_scale": 1.15 },
	"night": { "sun": Color(0.55, 0.62, 0.9), "energy": 0.45, "ambient": Color(0.16, 0.18, 0.3), "amb_energy": 0.6,
		"albedo_scale": 0.55 },
}

var _fails := 0
var _warns := 0
var _findings: Array = []
var _stage_counts := {}
var _opts := {}
var _districts: PackedStringArray = []
var _road_index := {}     # district id -> {cells: {Vector2i: [[r, s], ...]}}
var _shader := {}         # parsed tokyo_common.gdshaderinc constants
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_parse_args()
	var t0 := Time.get_ticks_msec()
	print("MAP TESTBENCH: %d district(s)%s" % [_districts.size(), "  (render stage on)" if _can_render() else ""])
	_stage("0", "self-test (the detectors fire on planted defects, and only on them)", _stage_selftest)
	_stage("A", "data", _stage_data)
	_stage("B", "zoning", _stage_zoning)
	_stage("C", "roads", _stage_roads)
	_stage("D", "shading", _stage_shading)
	if _can_render():
		await _stage_render()
	else:
		print("\n[E] render: SKIP (headless; run without --headless to render)")
	await _stage_mechanics()
	_write_report(Time.get_ticks_msec() - t0)
	var failed := _fails > 0 or (_opts.has("strict") and _warns > 0)
	print("\n  %d FAIL, %d WARN in %.1f s" % [_fails, _warns, (Time.get_ticks_msec() - t0) / 1000.0])
	print("MAP TESTBENCH %s" % ("FAIL" if failed else "PASS"))
	get_tree().quit(1 if failed else 0)


func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		_opts[kv[0]] = kv[1] if kv.size() > 1 else "1"
	var wanted: PackedStringArray = []
	if _opts.has("district"):
		wanted = str(_opts["district"]).split(",", false)
	for id in TokyoMap.district_ids():
		if wanted.is_empty() or id in wanted:
			_districts.append(id)
	_rng.seed = 20261129


func _can_render() -> bool:
	return DisplayServer.get_name() != "headless"


func _stage(letter: String, title: String, fn: Callable) -> void:
	print("\n[%s] %s" % [letter, title])
	var before := _fails + _warns
	var t0 := Time.get_ticks_msec()
	fn.call()
	_stage_counts[title] = _fails + _warns - before
	print("       (%.1f s)" % ((Time.get_ticks_msec() - t0) / 1000.0))


# --- Findings --------------------------------------------------------------------------

## Records a finding. `where` = {district, zone, pos} (any may be missing).
func _finding(severity: String, check: String, msg: String, where: Dictionary = {}) -> void:
	if severity == "FAIL":
		_fails += 1
	else:
		_warns += 1
	var f := { "severity": severity, "check": check, "msg": msg }
	for k in where:
		var v: Variant = where[k]
		f[k] = [snappedf(v.x, 0.01), snappedf(v.y, 0.01)] if v is Vector2 else v
	_findings.append(f)


## One check's outcome: prints ok / FAIL / WARN with up to 5 example findings.
func _report(check: String, bad: Array, label: String, severity := "FAIL") -> void:
	if bad.is_empty():
		print("  ok   %s" % label)
		return
	print("  %s %s  (%d)" % ["FAIL" if severity == "FAIL" else "WARN", label, bad.size()])
	for i in bad.size():
		var b: Dictionary = bad[i]
		_finding(severity, check, str(b.get("msg", "")), b)
		if i < 5:
			print("         - %s%s" % [_where_text(b), str(b.get("msg", ""))])
	if bad.size() > 5:
		print("         ... %d more in the report" % (bad.size() - 5))


static func _where_text(b: Dictionary) -> String:
	var parts: Array[String] = []
	if b.has("district"):
		parts.append(str(b["district"]))
	if b.has("zone"):
		parts.append("zone %d" % int(b["zone"]))
	if b.has("pos"):
		var p: Vector2 = b["pos"]
		parts.append("(%.1f, %.1f)" % [p.x, p.y])
	return "" if parts.is_empty() else "[%s] " % " ".join(parts)


func _write_report(ms: int) -> void:
	var path := str(_opts.get("report", "user://map_testbench_report.json"))
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify({ "districts": _districts, "fails": _fails, "warns": _warns,
		"seconds": ms / 1000.0, "stages": _stage_counts, "findings": _findings }, "  "))
	print("\n  report: %s" % ProjectSettings.globalize_path(path))


# --- Stage 0: self-test ------------------------------------------------------------------

## Proves each detector on synthetic fixtures: it must flag a planted
## defect and pass a clean case. A failure here means the later stages
## can't be trusted, so it is reported as a FAIL of its own.
func _stage_selftest() -> void:
	var bad: Array = []
	var expect := func(name: String, got: bool, want: bool) -> void:
		if got != want:
			bad.append({ "msg": "%s: detector %s" % [name, "missed the planted defect" if want else "flagged a clean fixture"] })
	# Outward normals (Godot: positive area -> orthogonal() points out).
	var sq := PackedVector2Array([Vector2(0, 0), Vector2(40, 0), Vector2(40, 40), Vector2(0, 40)])
	var nrm := (sq[1] - sq[0]).normalized().orthogonal() * (1.0 if _area(sq) > 0.0 else -1.0)
	expect.call("outward normal", not Geometry2D.is_point_in_polygon((sq[0] + sq[1]) * 0.5 + nrm, sq), true)
	# Shape detectors.
	var tag := { "district": "selftest", "zone": 0 }
	var shapes := {
		"clean rectangle": [sq, false, false, false],
		"step notches": [PackedVector2Array([Vector2(0, 0), Vector2(5, 0), Vector2(5, 1.5), Vector2(10, 1.5), Vector2(10, 0),
			Vector2(15, 0), Vector2(15, 1.5), Vector2(20, 1.5), Vector2(20, 0), Vector2(25, 0), Vector2(25, 1.5),
			Vector2(30, 1.5), Vector2(30, 0), Vector2(40, 0), Vector2(40, 40), Vector2(0, 40)]), true, false, false],
		"narrow inlet": [PackedVector2Array([Vector2(0, 0), Vector2(19, 0), Vector2(19, 20), Vector2(20.5, 20), Vector2(20.5, 0),
			Vector2(40, 0), Vector2(40, 40), Vector2(0, 40)]), false, true, false],
		"spike": [PackedVector2Array([Vector2(0, 0), Vector2(40, 0), Vector2(40, 40), Vector2(20, 41), Vector2(19, 70),
			Vector2(18, 41), Vector2(0, 40)]), false, true, true],
	}
	for name in shapes:
		var f: Array = shapes[name]
		var spikes: Array = []
		var shorts: Array = []
		var jogs: Array = []
		var pinches: Array = []
		_check_shape(f[0], tag, spikes, shorts, jogs, pinches)
		expect.call(name + " / jogs", not jogs.is_empty(), f[1])
		expect.call(name + " / pinch", not pinches.is_empty(), f[2])
		expect.call(name + " / spike", not spikes.is_empty(), f[3])
	# Border vs road: a 3-wide street along z = 0.
	var d := TokyoDistrict.new()
	d.id = "selftest"
	d.size = Vector2(200, 200)
	d.roads = [{ "cls": TokyoDistrict.RoadClass.MINOR, "w": 3.0, "bridge": false,
		"pts": PackedVector2Array([Vector2(-50, 50), Vector2(150, 50)]) }]
	var cases := {
		"border on the centreline": [PackedVector2Array([Vector2(0, 50), Vector2(40, 50), Vector2(40, 90), Vector2(0, 90)]), true, false],
		"border past the far curb": [PackedVector2Array([Vector2(0, 48.2), Vector2(40, 48.2), Vector2(40, 90), Vector2(0, 90)]), false, false],
		"border crossing squarely": [PackedVector2Array([Vector2(0, 30), Vector2(40, 30), Vector2(40, 70), Vector2(0, 70)]), false, false],
		"border crossing diagonally": [PackedVector2Array([Vector2(0, 30), Vector2(40, 30), Vector2(70, 70), Vector2(0, 70)]), false, true],
	}
	for name in cases:
		var c: Array = cases[name]
		_road_index.erase("selftest")
		var mid: Array = []
		var obl: Array = []
		_check_border_roads(d, c[0], tag, mid, obl)
		expect.call(name + " / mid-road", not mid.is_empty(), c[1])
		expect.call(name + " / oblique", not obl.is_empty(), c[2])
	# Road gaps: a side street stopping 0.8 short of the main street, and one meeting it.
	d.roads.append({ "cls": TokyoDistrict.RoadClass.MINOR, "w": 2.0, "bridge": false,
		"pts": PackedVector2Array([Vector2(60, 100), Vector2(60, 52.3)]) })
	_road_index.erase("selftest")
	expect.call("street stopping short", not _road_gaps(d, "selftest").is_empty(), true)
	d.roads[1]["pts"] = PackedVector2Array([Vector2(60, 100), Vector2(60, 50)])
	_road_index.erase("selftest")
	expect.call("street meeting its junction", not _road_gaps(d, "selftest").is_empty(), false)
	_road_index.erase("selftest")
	# The shader emulation agrees with the renderer's own zone raster.
	_parse_shader()
	var concave := PackedVector2Array([Vector2(0, 0), Vector2(30, 0), Vector2(30, 30), Vector2(18, 30), Vector2(18, 12),
		Vector2(12, 12), Vector2(12, 30), Vector2(0, 30)])
	var area := Rect2(-5, -5, 40, 40)
	var ppu := 2.0
	var img := TokyoCity.zone_mask(concave, area, ppu).get_image()
	var disagree := 0
	for y in img.get_height():
		for x in img.get_width():
			var p := area.position + (Vector2(x, y) + Vector2(0.5, 0.5)) / ppu
			if _dist_ring(p, concave) < 0.3:
				continue
			if (img.get_pixel(x, y).r > 0.5) != (_outside_amount(p, concave) < 0.5):
				disagree += 1
	expect.call("shader emulation vs TokyoCity.zone_mask (%d px differ)" % disagree, disagree > 0, false)
	_report("selftest", bad, "every detector fires on its planted defect and passes the clean fixtures")


# --- Stage A: data -------------------------------------------------------------------

func _stage_data() -> void:
	var bad_load: Array = []
	var bad_roads: Array = []
	var bad_zones: Array = []
	var bad_marks: Array = []
	for id in _districts:
		var d := TokyoMap.district(id)
		if d == null or d.size.x < 50 or d.size.y < 50 or d.roads.is_empty() or d.zones.is_empty():
			bad_load.append({ "district": id, "msg": "district data missing or empty" })
			continue
		for ri in d.roads.size():
			var r: Dictionary = d.roads[ri]
			var pts: PackedVector2Array = r["pts"]
			var w := float(r["w"])
			var problem := ""
			if pts.size() < 2:
				problem = "road %d has %d point(s)" % [ri, pts.size()]
			elif not (w > 0.3 and w < 40.0):
				problem = "road %d width %.2f out of range" % [ri, w]
			else:
				for k in pts.size():
					if not (is_finite(pts[k].x) and is_finite(pts[k].y)):
						problem = "road %d has a non-finite point" % ri
						break
					if k > 0 and pts[k].distance_to(pts[k - 1]) < 1e-4:
						problem = "road %d repeats a point" % ri
						break
			if problem != "":
				bad_roads.append({ "district": id, "pos": pts[0] if pts.size() > 0 else Vector2.ZERO, "msg": problem })
		for zi in d.zones.size():
			var z: PackedVector2Array = d.zones[zi]
			var problem := _polygon_problem(z)
			if problem == "":
				for p in z:
					if p.x < 0 or p.y < 0 or p.x > d.size.x or p.y > d.size.y:
						problem = "zone leaves the district"
						break
			if problem != "":
				bad_zones.append({ "district": id, "zone": zi, "pos": z[0] if z.size() > 0 else Vector2.ZERO, "msg": problem })
		for m in d.markings:
			var arr: Array = m
			if arr.size() != 6 or float(arr[2]) <= 0.0 or float(arr[3]) <= 0.0:
				bad_marks.append({ "district": id, "msg": "malformed marking %s" % str(arr) })
	_report("data.load", bad_load, "every district loads with roads and zones")
	_report("data.roads", bad_roads, "road polylines are well formed (2+ points, finite, no repeats, sane width)")
	_report("data.zones", bad_zones, "zones are simple polygons inside their district")
	_report("data.markings", bad_marks, "markings are well formed")


## "" for a usable zone ring, else what's wrong with it.
static func _polygon_problem(z: PackedVector2Array) -> String:
	if z.size() < 3:
		return "fewer than 3 points"
	if absf(_area(z)) < 1.0:
		return "no area"
	for k in z.size():
		if z[k].distance_to(z[(k + 1) % z.size()]) < 1e-4:
			return "repeated point %d" % k
	if _self_intersects(z):
		return "self-intersecting border"
	return ""


# --- Stage B: zoning -------------------------------------------------------------------

func _stage_zoning() -> void:
	var spikes: Array = []
	var shorts: Array = []
	var jogs: Array = []
	var pinches: Array = []
	var in_buildings: Array = []
	var mid_road: Array = []
	var oblique: Array = []
	var unplayable: Array = []
	var per_district := {}
	for id in _districts:
		var d := TokyoMap.district(id)
		var worst_mid := 0.0
		var worst_jogs := 0.0
		var zone_fail := 0
		for zi in d.zones.size():
			var z: PackedVector2Array = d.zones[zi]
			if _polygon_problem(z) != "":
				continue
			var tag := { "district": id, "zone": zi }
			var before := spikes.size() + jogs.size() + pinches.size() + in_buildings.size() + mid_road.size() + oblique.size()
			worst_jogs = maxf(worst_jogs, _check_shape(z, tag, spikes, shorts, jogs, pinches))
			_check_border_buildings(d, z, tag, in_buildings)
			worst_mid = maxf(worst_mid, _check_border_roads(d, z, tag, mid_road, oblique))
			if not TokyoMap.playable({ "district": id, "zone": zi }):
				unplayable.append(_with(tag, z[0], "zone fails TokyoMap.playable (too little connected street)"))
			if spikes.size() + jogs.size() + pinches.size() + in_buildings.size() + mid_road.size() + oblique.size() > before:
				zone_fail += 1
		per_district[id] = "%d/%d zones flagged, longest mid-road run %.1f, most step notches %.1f/100u" % [zone_fail, d.zones.size(), worst_mid, worst_jogs]
	for id in per_district:
		print("       %-14s %s" % [id, per_district[id]])
	_report("zoning.short_edge", shorts, "no degenerate border edges (< %.2f units)" % MIN_EDGE, "WARN")
	_report("zoning.spike", spikes, "no border spikes (corners sharper than %.0f°)" % SPIKE_DEG)
	_report("zoning.jogs", jogs, "borders are even: at most %.0f step notches per 100 units" % MAX_JOGS_PER_100)
	_report("zoning.pinch", pinches, "no notches or necks (border parts < %.1f apart, > %.0f along)" % [PINCH_GAP, PINCH_ALONG])
	_report("zoning.in_building", in_buildings, "borders keep out of buildings (≤ %.0f%%, runs ≤ %.1f units)" % [MAX_BORDER_IN_BUILDING * 100.0, MAX_BUILDING_RUN])
	_report("zoning.mid_road", mid_road, "borders never run down a carriageway (runs ≤ %.1f units)" % MAX_MID_ROAD_RUN)
	_report("zoning.oblique_cut", oblique, "borders cross roads squarely (≥ 60°, oblique runs ≤ %.1f units)" % MAX_OBLIQUE_RUN)
	_report("zoning.playable", unplayable, "every zone is playable", "WARN")


static func _with(tag: Dictionary, p: Vector2, msg: String) -> Dictionary:
	var out := tag.duplicate()
	out["pos"] = p
	out["msg"] = msg
	return out


func _check_shape(z: PackedVector2Array, tag: Dictionary, spikes: Array, shorts: Array, jogs: Array, pinches: Array) -> float:
	var n := z.size()
	var ccw := _area(z) > 0.0
	var perim := 0.0
	var jog_pts: Array[Vector2] = []
	for k in n:
		var a := z[(k - 1 + n) % n]
		var p := z[k]
		var b := z[(k + 1) % n]
		var e := p.distance_to(b)
		perim += e
		if e < MIN_EDGE:
			shorts.append(_with(tag, p, "edge of %.2f units" % e))
		var u := (a - p).normalized()
		var v := (b - p).normalized()
		var ang := rad_to_deg(acos(clampf(u.dot(v), -1.0, 1.0)))
		var convex := ((p - a).cross(b - p) > 0.0) == ccw
		if convex and ang < SPIKE_DEG:
			spikes.append(_with(tag, p, "spike of %.0f°" % ang))
		# Step notch: a short edge p->b between edges a->p and b->c that run
		# parallel (the border steps sideways and carries on).
		var c := z[(k + 2) % n]
		if e < JOG_LEN and e > 1e-3:
			var d0 := (p - a).normalized()
			var d1 := (c - b).normalized()
			if d0.dot(d1) > JOG_PARALLEL and absf(d0.dot((b - p).normalized())) < 0.7:
				jog_pts.append((p + b) * 0.5)
	var per100 := jog_pts.size() * 100.0 / maxf(perim, 1.0)
	if per100 > MAX_JOGS_PER_100:
		jogs.append(_with(tag, jog_pts[0], "%d step notches (%.1f per 100 units) e.g. at %s" % [jog_pts.size(), per100,
			", ".join(jog_pts.slice(0, 4).map(func(q: Vector2) -> String: return "(%.0f, %.0f)" % [q.x, q.y]))]))
	# Pinches: sample the border; two samples far apart along it but close in space.
	var samples := _resample(z, 0.5)
	var along := PackedFloat32Array()
	var acc := 0.0
	for i in samples.size():
		if i > 0:
			acc += samples[i].distance_to(samples[i - 1])
		along.append(acc)
	var total := acc + samples[samples.size() - 1].distance_to(samples[0])
	var grid := {}
	for i in samples.size():
		var key := Vector2i(int(floor(samples[i].x / PINCH_GAP)), int(floor(samples[i].y / PINCH_GAP)))
		if not grid.has(key):
			grid[key] = []
		grid[key].append(i)
	var worst := INF
	var at := Vector2.ZERO
	for i in samples.size():
		var key := Vector2i(int(floor(samples[i].x / PINCH_GAP)), int(floor(samples[i].y / PINCH_GAP)))
		for dz in [-1, 0, 1]:
			for dx in [-1, 0, 1]:
				for j in grid.get(key + Vector2i(dx, dz), []):
					if j <= i:
						continue
					var sep := minf(along[j] - along[i], total - (along[j] - along[i]))
					if sep < PINCH_ALONG:
						continue
					var dd := samples[i].distance_to(samples[j])
					if dd < worst:
						worst = dd
						at = (samples[i] + samples[j]) * 0.5
	if worst < PINCH_GAP:
		pinches.append(_with(tag, at, "border folds back to %.2f units of itself" % worst))
	return per100


func _check_border_buildings(d: TokyoDistrict, z: PackedVector2Array, tag: Dictionary, out: Array) -> void:
	var samples := _resample(z, BORDER_STEP)
	var hits := 0
	var run := 0.0
	var worst_run := 0.0
	var worst_at := Vector2.ZERO
	for p in samples:
		if d.built_at(p, 0.4):
			hits += 1
			run += BORDER_STEP
			if run > worst_run:
				worst_run = run
				worst_at = p
		else:
			run = 0.0
	var share := float(hits) / maxf(1.0, samples.size())
	if share > MAX_BORDER_IN_BUILDING or worst_run > MAX_BUILDING_RUN:
		out.append(_with(tag, worst_at, "%.1f%% of the border inside buildings, longest run %.1f units" % [share * 100.0, worst_run]))


## Walks the border; reports runs along a carriageway's interior and oblique
## cuts across one. Returns the zone's longest mid-road run.
func _check_border_roads(d: TokyoDistrict, z: PackedVector2Array, tag: Dictionary, mid: Array, oblique: Array) -> float:
	var n := z.size()
	var run_mid := 0.0
	var run_obl := 0.0
	var worst_mid := 0.0
	var worst_obl := 0.0
	var at_mid := Vector2.ZERO
	var at_obl := Vector2.ZERO
	var run_depth := 0.0
	var worst_depth := 0.0
	var worst_w := 0.0
	var road_w := 0.0
	for k in n:
		var a := z[k]
		var b := z[(k + 1) % n]
		var dir := (b - a).normalized()
		var steps := maxi(1, int(a.distance_to(b) / BORDER_STEP))
		for s in steps:
			var p := a.lerp(b, (s + 0.5) / steps)
			var best_cos := -1.0
			var inside_any := false
			var depth := 0.0
			for hit in _roads_at(d, p, -CURB_TOL):
				if int(hit["cls"]) == TokyoDistrict.RoadClass.PEDESTRIAN:
					continue
				inside_any = true
				best_cos = maxf(best_cos, absf(dir.dot(hit["dir"])))
				# 0 at the curb, 1 on the centreline.
				depth = maxf(depth, 1.0 - float(hit["dist"]) / float(hit["half"]))
				road_w = float(hit["half"]) * 2.0
			var step_len := a.distance_to(b) / steps
			if inside_any and best_cos >= PARALLEL_COS:
				run_mid += step_len
				run_depth += depth * step_len
				if run_mid > worst_mid:
					worst_mid = run_mid
					at_mid = p
					worst_depth = run_depth / run_mid
					worst_w = road_w
			else:
				run_mid = 0.0
				run_depth = 0.0
			if inside_any and best_cos > OBLIQUE_COS and best_cos < PARALLEL_COS:
				run_obl += step_len
				if run_obl > worst_obl:
					worst_obl = run_obl
					at_obl = p
			else:
				run_obl = 0.0
	if worst_mid > MAX_MID_ROAD_RUN:
		mid.append(_with(tag, at_mid, "border runs %.1f units along inside a %.1f-wide carriageway (%.0f%% of the way to its centreline)" % [worst_mid, worst_w, worst_depth * 100.0]))
	if worst_obl > MAX_OBLIQUE_RUN:
		oblique.append(_with(tag, at_obl, "border cuts diagonally across a road for %.1f units" % worst_obl))
	return worst_mid


# --- Stage C: roads and crossroads -----------------------------------------------------

## Street ends (major to minor class, not bridges) that stop just short of
## another street without touching it: a hole where a junction should be.
func _road_gaps(d: TokyoDistrict, id: String) -> Array:
	var out: Array = []
	for ri in d.roads.size():
		var r: Dictionary = d.roads[ri]
		if int(r["cls"]) > TokyoDistrict.RoadClass.MINOR or r["bridge"]:
			continue
		var pts: PackedVector2Array = r["pts"]
		for end_p in [pts[0], pts[pts.size() - 1]]:
			var e: Vector2 = end_p
			if e.x < 2 or e.y < 2 or e.x > d.size.x - 2 or e.y > d.size.y - 2:
				continue
			var touching := false
			var nearest := INF
			for hit in _roads_at(d, e, GAP_MAX):
				if int(hit["r"]) == ri:
					continue
				var surface := float(hit["dist"]) - float(hit["half"])
				if surface <= 0.05:
					touching = true
					break
				nearest = minf(nearest, surface)
			if not touching and nearest < GAP_MAX:
				out.append({ "district": id, "pos": e, "msg": "road %d ends %.2f units short of another road" % [ri, nearest] })
	return out


func _stage_roads() -> void:
	var gaps: Array = []
	var off_road: Array = []
	var misaligned: Array = []
	var junction_zebra: Array = []
	var bad_crossings: Array = []
	for id in _districts:
		var d := TokyoMap.district(id)
		gaps.append_array(_road_gaps(d, id))
		# Markings.
		var n_marks := 0
		var district_off: Array = []
		var district_mis: Array = []
		for m in d.markings:
			var c := Vector2(float(m[0]), float(m[1]))
			if c.x < 1 or c.y < 1 or c.x > d.size.x - 1 or c.y > d.size.y - 1:
				continue
			n_marks += 1
			var hx := float(m[2])
			var hz := float(m[3])
			var ang := float(m[4])
			var axis := Vector2.from_angle(ang)
			var across := axis.orthogonal()
			var on_road := true
			for s in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				var q: Vector2 = c + axis * hx * s.x + across * hz * s.y
				if _roads_at(d, q, MARK_TOL).is_empty():
					on_road = false
					break
			if not on_road:
				district_off.append({ "district": id, "pos": c, "msg": "marking off the carriageway" })
				continue
			if hz >= 1.0:
				continue   # scramble diagonals run across the junction on purpose
			var hits := _roads_at(d, c, 0.0)
			var best := -1.0
			for hit in hits:
				best = maxf(best, absf(axis.dot(hit["dir"])))
			if not hits.is_empty() and best < cos(deg_to_rad(MARK_ANGLE_DEG)):
				district_mis.append({ "district": id, "pos": c, "msg": "marking at %.0f° to its road" % rad_to_deg(acos(clampf(best, 0, 1))) })
			# Zebra stripes (hz 0.11) inside another road crossing at an angle:
			# the crossing is painted inside the junction box.
			if is_equal_approx(hz, 0.11) and hits.size() >= 2:
				var along_road := false
				var cross_road := false
				for hit in hits:
					var cs := absf(axis.dot(hit["dir"]))
					along_road = along_road or cs >= cos(deg_to_rad(MARK_ANGLE_DEG))
					cross_road = cross_road or (cs < JUNCTION_COS and float(hit["dist"]) < float(hit["half"]) - 0.5)
				if along_road and cross_road:
					junction_zebra.append({ "district": id, "pos": c, "msg": "zebra stripe inside a junction box" })
		if float(district_off.size()) / maxf(1.0, n_marks) > MAX_MARK_OFF_ROAD:
			off_road.append_array(district_off)
		if float(district_mis.size()) / maxf(1.0, n_marks) > MAX_MARK_MISALIGNED:
			misaligned.append_array(district_mis)
		print("       %-14s %d road ends checked, %d markings (%d off road, %d misaligned)" % [id, d.roads.size() * 2, n_marks, district_off.size(), district_mis.size()])
		# Level crossings: on a railway and a road.
		for c3 in d.crossings:
			var p := Vector2(c3.x, c3.y)
			var on_rail := false
			for t in d.rail:
				on_rail = on_rail or _dist_polyline(p, t["pts"]) <= float(t["w"]) * 0.5 + 0.3
			if not on_rail or _roads_at(d, p, 0.3).is_empty():
				bad_crossings.append({ "district": id, "pos": p, "msg": "level crossing not on %s" % ("a railway" if not on_rail else "a road") })
	_report("roads.gap", gaps, "streets meet their junctions (no ends stopping < %.1f units short)" % GAP_MAX)
	_report("roads.marking_off_road", off_road, "markings lie on a carriageway (≤ %.0f%% off per district)" % (MAX_MARK_OFF_ROAD * 100.0))
	_report("roads.marking_angle", misaligned, "markings follow their road (≤ %.0f°)" % MARK_ANGLE_DEG)
	_report("roads.junction_zebra", junction_zebra, "zebra crossings stay out of junction boxes", "WARN")
	_report("roads.level_crossing", bad_crossings, "level crossings sit on a railway and a road")


# --- Stage D: outside-zone shading -------------------------------------------------------

func _stage_shading() -> void:
	_parse_shader()
	var consts_ok: Array = []
	if int(_shader.get("ZONE_MAX", -1)) != TokyoCity.ZONE_MAX:
		consts_ok.append({ "msg": "shader ZONE_MAX %d != TokyoCity.ZONE_MAX %d" % [int(_shader.get("ZONE_MAX", -1)), TokyoCity.ZONE_MAX] })
	_report("shading.constants", consts_ok, "the shader's zone size matches the renderer (ZONE_MAX %d)" % TokyoCity.ZONE_MAX)
	var too_many: Array = []
	var drift: Array = []
	var mismatch: Array = []
	var fogged: Array = []
	var buildings_wrong: Array = []
	for id in _districts:
		var d := TokyoMap.district(id)
		for zi in d.zones.size():
			var z: PackedVector2Array = d.zones[zi]
			if _polygon_problem(z) != "":
				continue
			var tag := { "district": id, "zone": zi }
			var sp := TokyoCity.shader_polygon(z)
			if sp.size() > TokyoCity.ZONE_MAX:
				too_many.append(_with(tag, z[0], "shader polygon has %d points" % sp.size()))
			# The shader's polygon against the real one (both ways).
			var dev := 0.0
			var dev_at := Vector2.ZERO
			for p in z:
				var dd := _dist_ring(p, sp)
				if dd > dev:
					dev = dd
					dev_at = p
			for p in sp:
				var dd := _dist_ring(p, z)
				if dd > dev:
					dev = dd
					dev_at = p
			if dev > SHADE_TOL:
				drift.append(_with(tag, dev_at, "shading edge is %.2f units off the zone border (%d -> %d points)" % [dev, z.size(), sp.size()]))
			# Band either side of every edge: shaded-out iff outside the zone.
			var wrong := 0
			var wrong_at := Vector2.ZERO
			var ccw := _area(z) > 0.0
			for k in z.size():
				var a := z[k]
				var b := z[(k + 1) % z.size()]
				var nrm := (b - a).normalized().orthogonal() * (1.0 if ccw else -1.0)   # outward
				var steps := maxi(1, int(a.distance_to(b)))
				for s in steps:
					var base := a.lerp(b, (s + 0.5) / steps)
					for off in [-2.0, -0.5, 0.5, 2.0]:
						var p: Vector2 = base + nrm * off
						var truth := Geometry2D.is_point_in_polygon(p, z)
						if absf(_dist_ring(p, z)) < SHADE_TOL:
							continue
						var shaded_out := _outside_amount(p, sp) > 0.5
						if shaded_out == truth:
							wrong += 1
							wrong_at = p
			if wrong > 0:
				mismatch.append(_with(tag, wrong_at, "%d border samples shaded on the wrong side" % wrong))
			# Fog never reaches the zone, nor the top of a building in it.
			var fog_in := float(_shader.get("fog_in", 20.0))
			var worst := INF
			var worst_at := Vector2.ZERO
			for p in _resample(z, 2.0):
				var inside := minf(minf(p.x, p.y), minf(d.size.x - p.x, d.size.y - p.y)) - FOG_NOISE
				if inside < worst:
					worst = inside
					worst_at = p
			var bb := _bbox(z)
			for b in d.boxes_in(bb)[0]:
				var c: Vector2 = b["c"]
				if not Geometry2D.is_point_in_polygon(c, z):
					continue
				var h := float(b["y1"])
				var inside := minf(minf(c.x, c.y), minf(d.size.x - c.x, d.size.y - c.y)) - FOG_NOISE - h * 0.25
				if inside < worst:
					worst = inside
					worst_at = c
			if worst < fog_in:
				fogged.append(_with(tag, worst_at, "fog reaches into the zone (%.1f units of clear data, needs %.0f)" % [worst, fog_in]))
			# Buildings: wholly inside -> drawn in full; wholly outside -> grey.
			for b in d.boxes_in(bb.grow(6.0))[0]:
				var corners := CityBox.corners(b)
				var n_in := 0
				for q in corners:
					n_in += 1 if Geometry2D.is_point_in_polygon(q, z) and _dist_ring(q, z) > SHADE_TOL else 0
				var n_out := 0
				for q in corners:
					n_out += 1 if not Geometry2D.is_point_in_polygon(q, z) and _dist_ring(q, z) > SHADE_TOL else 0
				var c: Vector2 = b["c"]
				var amount := _outside_amount(c, sp)
				if n_in == 4 and amount > 0.01:
					buildings_wrong.append(_with(tag, c, "building inside the zone drawn grey (outside %.2f)" % amount))
				elif n_out == 4 and amount < 0.99:
					buildings_wrong.append(_with(tag, c, "building outside the zone drawn in full (outside %.2f)" % amount))
	_report("shading.points", too_many, "shader zone polygons fit the shader (≤ %d points)" % TokyoCity.ZONE_MAX)
	_report("shading.drift", drift, "the shading edge follows the zone border (≤ %.2f units)" % SHADE_TOL)
	_report("shading.side", mismatch, "inside is drawn in full and outside shaded out along every border")
	_report("shading.buildings", buildings_wrong, "buildings are drawn in full inside the zone and grey outside")
	_report("shading.fog", fogged, "the edge-of-data fog never reaches a zone")
	_check_theme_maths()


## Reads the shading constants and uniform defaults from the shader include,
## so the emulation follows the shader if someone retunes it.
func _parse_shader() -> void:
	var src := FileAccess.get_file_as_string("res://levels/board/tokyo_common.gdshaderinc")
	_shader = { "ZONE_MAX": -1, "fog_in": 20.0, "fog_full": 3.0, "shade_reach": 30.0,
		"outside_tone": Vector3(0.08, 0.09, 0.15) }
	var re := RegEx.new()
	re.compile("const int ZONE_MAX = (\\d+);")
	var m := re.search(src)
	if m:
		_shader["ZONE_MAX"] = int(m.get_string(1))
	for key in ["fog_in", "fog_full", "shade_reach"]:
		re.compile("uniform float %s = ([0-9.]+);" % key)
		m = re.search(src)
		if m:
			_shader[key] = float(m.get_string(1))
	re.compile("uniform vec3 outside_tone = vec3\\(([0-9.]+), ([0-9.]+), ([0-9.]+)\\);")
	m = re.search(src)
	if m:
		_shader["outside_tone"] = Vector3(float(m.get_string(1)), float(m.get_string(2)), float(m.get_string(3)))
	# The emulation below mirrors zone_distance / outside_amount / outside_shade.
	for fn in ["float zone_distance(vec2 p)", "float outside_amount(vec3 wpos)", "vec3 outside_shade(vec3 srgb, vec3 wpos)",
			"smoothstep(-0.03, 0.03, zone_distance(wpos.xz))", "mix(0.85, 0.4, g)", "mix(vec3(grey), outside_tone, 0.15)"]:
		if not src.contains(fn):
			_finding("FAIL", "shading.emulation", "tokyo_common.gdshaderinc changed (%s): update the testbench's emulation" % fn)
			print("  FAIL shader emulation out of date: '%s' not found" % fn)


## zone_distance() from the shader: signed distance (> 0 outside), with the
## shader's own crossing rule.
static func _zone_distance(p: Vector2, pts: PackedVector2Array) -> float:
	var n := pts.size()
	if n < 3:
		return -1.0
	var d := 1e9
	var inside := false
	var a := pts[n - 1]
	for i in n:
		var b := pts[i]
		var e := b - a
		var w := p - a
		var t := clampf(w.dot(e) / maxf(e.dot(e), 1e-6), 0.0, 1.0)
		d = minf(d, (w - e * t).length())
		if (a.y > p.y) != (b.y > p.y) and p.x < a.x + (p.y - a.y) / (b.y - a.y) * e.x:
			inside = not inside
		a = b
	return -d if inside else d


static func _smoothstep(e0: float, e1: float, x: float) -> float:
	var t := clampf((x - e0) / (e1 - e0), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


static func _outside_amount(p: Vector2, pts: PackedVector2Array) -> float:
	return _smoothstep(-0.03, 0.03, _zone_distance(p, pts))


## outside_shade() from the shader, for an sRGB color at signed distance `dist`.
func _outside_shade(srgb: Color, dist: float) -> Color:
	var o := _smoothstep(-0.03, 0.03, dist)
	var g := _smoothstep(0.0, float(_shader["shade_reach"]), dist)
	var grey := srgb.r * 0.3 + srgb.g * 0.59 + srgb.b * 0.11
	var tone: Vector3 = _shader["outside_tone"]
	var k := lerpf(0.85, 0.4, g)
	var dim := Color(lerpf(grey, tone.x, 0.15) * k, lerpf(grey, tone.y, 0.15) * k, lerpf(grey, tone.z, 0.15) * k)
	return srgb.lerp(dim, o)


static func _lum(c: Color) -> float:
	return c.r * 0.2126 + c.g * 0.7152 + c.b * 0.0722


## Every theme: the palettes the city is drawn with keep their color inside
## the zone, darken just outside, darken further away, and the edge reads.
func _check_theme_maths() -> void:
	var colors: Array[Color] = []
	for k in TokyoCity.PALETTES:
		for c in TokyoCity.PALETTES[k]:
			colors.append(c)
	for c in TokyoGround.ROAD_COLORS:
		colors.append(c)
	colors.append_array([TokyoGround.COL_LAND, TokyoGround.COL_SIDEWALK, TokyoGround.COL_GREEN, TokyoGround.COL_WATER,
		TokyoGround.COL_PATH, TokyoGround.COL_CURB, TokyoGround.COL_BALLAST])
	var bad: Array = []
	var reach := float(_shader["shade_reach"])
	for theme in THEMES:
		var scale := float(THEMES[theme]["albedo_scale"])
		for base in colors:
			var c := Color(base.r * scale, base.g * scale, base.b * scale)
			var inside := _outside_shade(c, -1.0)
			var edge := _outside_shade(c, 0.5)
			var far := _outside_shade(c, reach)
			if not inside.is_equal_approx(c):
				bad.append({ "msg": "%s: %s altered inside the zone" % [theme, c.to_html(false)] })
			elif _lum(edge) > _lum(c) * 0.98 and _lum(c) > 0.06:
				bad.append({ "msg": "%s: %s not darker just outside (%.3f -> %.3f)" % [theme, c.to_html(false), _lum(c), _lum(edge)] })
			elif _lum(far) > _lum(edge) + 1e-4:
				bad.append({ "msg": "%s: %s gets lighter farther out" % [theme, c.to_html(false)] })
			elif _lum(edge) > _lum(c) + 0.01:
				bad.append({ "msg": "%s: %s brightened outside the zone (%.3f -> %.3f)" % [theme, c.to_html(false), _lum(c), _lum(edge)] })
	_report("shading.themes", bad, "every theme keeps palettes intact inside and darker outside (%d colors × %d themes)" % [colors.size(), THEMES.size()])


# --- Stage E: render (GPU) -----------------------------------------------------------------

func _stage_render() -> void:
	print("\n[E] render")
	var before := _fails + _warns
	var per := 1 if _opts.has("quick") else int(_opts.get("render", "2"))
	# The shipped look fails the run; planned themes only warn until they ship.
	var lists := {}
	for kind in ["pairs", "far", "red"]:
		for shipped in [true, false]:
			lists[kind + str(shipped)] = []
	lists["share"] = []
	for id in _districts:
		var d := TokyoMap.district(id)
		for zi in _pick_zones(d.zones.size(), per, 77):
			var sec := { "district": id, "zone": zi }
			var layout := TokyoMap.layout(sec)
			if layout == null:
				continue
			var tag := { "district": id, "zone": zi }
			for theme in THEMES:
				var img := await _render(layout, THEMES[theme])
				if img == null:
					continue
				var res := _measure(d, layout.zone, img)
				if _opts.has("shots"):
					var dir := str(_opts["shots"])
					DirAccess.make_dir_recursive_absolute(dir)
					var shot := img.duplicate() as Image
					_mark(shot, res["worst_at"])
					shot.save_png("%s/%s_z%d_%s.png" % [dir, id, zi, theme])
				var far_txt := "%.2f" % res["far_ratio"] if res["far_n"] > 0 else " n/a"
				print("       %-14s zone %-3d %-6s pairs: median out/in %.2f, %3.0f%% darker (%d)  far/in %s  red %3.0f%%" % [
					id, zi, theme, res["pair_median"], res["pair_share"] * 100.0, res["pairs"], far_txt, res["red_share"] * 100.0])
				var t2 := tag.duplicate()
				t2["theme"] = theme
				var sh := str(bool(THEMES[theme].get("shipped", false)))
				# Judged on the median ratio (robust to lamp pools, markings and
				# props on one side of a pair); a low share of darker pairs warns.
				if res["pairs"] >= MIN_PAIRS and res["pair_median"] > MAX_PAIR_MEDIAN:
					lists["pairs" + sh].append(_with(t2, res["worst_at"], "%s: just outside is %.2f× as bright as just inside (median of %d pairs)" % [theme, res["pair_median"], res["pairs"]]))
				elif res["pairs"] >= MIN_PAIRS and res["pair_share"] < MIN_PAIR_DARKER:
					lists["share"].append(_with(t2, res["worst_at"], "%s: only %.0f%% of %d mirrored pairs darker outside (lit spots outside the zone?)" % [theme, res["pair_share"] * 100.0, res["pairs"]]))
				if res["far_n"] >= 10 and res["far_ratio"] > MIN_FAR_RATIO:
					lists["far" + sh].append(_with(t2, layout.zone[0], "%s: far outside is %.2f× as bright as inside" % [theme, res["far_ratio"]]))
				if res["red_n"] >= 20 and res["red_share"] < MIN_RED_SHARE:
					lists["red" + sh].append(_with(t2, layout.zone[0], "%s: red boundary visible at %.0f%% of the border" % [theme, res["red_share"] * 100.0]))
	for shipped in [true, false]:
		var sev := "FAIL" if shipped else "WARN"
		var which := "shipped theme" if shipped else "planned themes"
		_report("render.pairs", lists["pairs" + str(shipped)], "rendered (%s): just outside the border is darker than just inside (≥ %.0f%% of pairs)" % [which, MIN_PAIR_DARKER * 100.0], sev)
		_report("render.far", lists["far" + str(shipped)], "rendered (%s): far outside is shaded down (≤ %.2f× inside)" % [which, MIN_FAR_RATIO], sev)
		_report("render.boundary", lists["red" + str(shipped)], "rendered (%s): the red boundary is visible along the border (≥ %.0f%%)" % [which, MIN_RED_SHARE * 100.0], sev)
	_report("render.pair_share", lists["share"], "rendered: nearly every mirrored pair is darker outside (≥ %.0f%%)" % (MIN_PAIR_DARKER * 100.0), "WARN")
	_stage_counts["render"] = _fails + _warns - before


## Top-down orthographic render of a layout under `theme`. Screen up is
## north (-Z): pixel = ((x, z) - centre) / extent * RENDER_PX + RENDER_PX / 2.
var _view_center := Vector2.ZERO
var _view_extent := 1.0


func _render(layout: CityLayout, theme: Dictionary) -> Image:
	var vp := SubViewport.new()
	vp.size = Vector2i(RENDER_PX, RENDER_PX)
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.05, 0.06, 0.1)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = theme["ambient"]
	env.ambient_light_energy = float(theme["amb_energy"])
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-60.0, -40.0, 0.0)
	sun.light_color = theme["sun"]
	sun.light_energy = float(theme["energy"])
	sun.shadow_enabled = false   # zone shading is under test, not sun shadows
	vp.add_child(sun)
	var city := TokyoCity.new()
	vp.add_child(city)
	city.build(layout)
	var bb := _bbox(layout.zone).grow(FAR_OFFSET + 4.0)
	_view_extent = maxf(bb.size.x, bb.size.y)
	_view_center = bb.get_center()
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = _view_extent
	cam.near = 0.1
	cam.far = 400.0
	cam.position = Vector3(_view_center.x, 150.0, _view_center.y)
	cam.rotation = Vector3(-PI / 2.0, 0.0, 0.0)
	vp.add_child(cam)
	cam.current = true
	for _i in 8:
		await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	vp.queue_free()
	await get_tree().process_frame
	return img


## Draws a yellow ring at `p` on a saved render (the worst mirrored pair).
func _mark(img: Image, p: Vector2) -> void:
	var c := _px(p)
	for k in 64:
		var q := c + Vector2i(Vector2.from_angle(TAU * k / 64.0) * 9.0)
		if q.x >= 0 and q.y >= 0 and q.x < img.get_width() and q.y < img.get_height():
			img.set_pixelv(q, Color(1, 0.9, 0.1))


func _px(p: Vector2) -> Vector2i:
	var q := (p - _view_center) / _view_extent * RENDER_PX + Vector2.ONE * RENDER_PX * 0.5
	return Vector2i(int(q.x), int(q.y))


func _pixel(img: Image, p: Vector2) -> Color:
	var q := _px(p)
	if q.x < 1 or q.y < 1 or q.x >= img.get_width() - 1 or q.y >= img.get_height() - 1:
		return Color(-1, -1, -1)
	# 3x3 average: robust to a stray marking or prop pixel.
	var acc := Color(0, 0, 0)
	for dz in [-1, 0, 1]:
		for dx in [-1, 0, 1]:
			acc += img.get_pixel(q.x + dx, q.y + dz)
	return acc / 9.0


## Open ground at `p` (no building, solid, deck, or water above it).
func _bare(d: TokyoDistrict, p: Vector2) -> bool:
	if d.built_at(p, -0.6) or not d.water_at(p).is_empty():
		return false
	for b in d.boxes_in(Rect2(p - Vector2.ONE, Vector2(2, 2)))[2]:
		if CityBox.has_point(b, p, 0.4):
			return false
	return true


## What a ground point is (so mirrored pairs compare like with like).
func _surface(d: TokyoDistrict, p: Vector2) -> int:
	var hits := _roads_at(d, p, 0.0)
	if not hits.is_empty():
		return 10 + int(hits[0]["cls"])
	return 0 if _roads_at(d, p, 1.4).is_empty() else 1


func _measure(d: TokyoDistrict, z: PackedVector2Array, img: Image) -> Dictionary:
	var ccw := _area(z) > 0.0
	var pairs := 0
	var darker := 0
	var worst_at := z[0]
	var worst_gap := -INF
	var red_n := 0
	var red_ok := 0
	var ratios: Array[float] = []
	var far_l: Array[float] = []
	# The edge-of-data fog (intended, brighter than shaded ground) starts
	# fog_in from the data edge and billows FOG_NOISE further in.
	var fog_clear := float(_shader.get("fog_in", 20.0)) + FOG_NOISE + 1.0
	var no_fog := func(p: Vector2) -> bool:
		return minf(minf(p.x, p.y), minf(d.size.x - p.x, d.size.y - p.y)) > fog_clear
	for k in z.size():
		var a := z[k]
		var b := z[(k + 1) % z.size()]
		var nrm := (b - a).normalized().orthogonal() * (1.0 if ccw else -1.0)
		var steps := maxi(1, int(a.distance_to(b) / 0.5))
		for s in steps:
			var base := a.lerp(b, (s + 0.5) / steps)
			# The boundary line (painted just inside the edge).
			var line_p := base - nrm * 0.08
			if _bare(d, line_p):
				var c := _pixel(img, line_p)
				if c.r >= 0.0:
					red_n += 1
					red_ok += 1 if c.r > c.g * 1.35 and c.r > c.b * 1.35 else 0
			var pin := base - nrm * PAIR_OFFSET
			var pout := base + nrm * PAIR_OFFSET
			if not (Geometry2D.is_point_in_polygon(pin, z) and not Geometry2D.is_point_in_polygon(pout, z)):
				continue
			if absf(_dist_ring(pin, z)) < PAIR_OFFSET * 0.8 or absf(_dist_ring(pout, z)) < PAIR_OFFSET * 0.8:
				continue
			if not (_bare(d, pin) and _bare(d, pout)) or _surface(d, pin) != _surface(d, pout):
				continue
			var ci := _pixel(img, pin)
			var co := _pixel(img, pout)
			if ci.r < 0.0 or co.r < 0.0:
				continue
			if not (no_fog.call(pin) and no_fog.call(pout)):
				continue
			pairs += 1
			var li := _lum(ci)
			var lo := _lum(co)
			ratios.append(lo / maxf(li, 1e-3))
			if lo < li * 0.97:
				darker += 1
			elif lo - li > worst_gap:
				worst_gap = lo - li
				worst_at = base
			var pfar := base + nrm * FAR_OFFSET
			if not Geometry2D.is_point_in_polygon(pfar, z) and _dist_ring(pfar, z) > FAR_OFFSET - 3.0 and _bare(d, pfar) \
					and no_fog.call(pfar) and _surface(d, pfar) == _surface(d, pin):
				var cf := _pixel(img, pfar)
				if cf.r >= 0.0:
					far_l.append(_lum(cf) / maxf(li, 1e-3))
	far_l.sort()
	ratios.sort()
	return { "pairs": pairs, "pair_share": float(darker) / maxf(1.0, pairs), "worst_at": worst_at,
		"pair_median": ratios[ratios.size() / 2] if not ratios.is_empty() else 0.0,
		"far_n": far_l.size(), "far_ratio": far_l[far_l.size() / 2] if not far_l.is_empty() else 0.0,
		"red_n": red_n, "red_share": float(red_ok) / maxf(1.0, red_n) }


# --- Stage F: mechanics ---------------------------------------------------------------------

func _stage_mechanics() -> void:
	print("\n[F] mechanics")
	var before := _fails + _warns
	var per := 1 if _opts.has("quick") else (999 if str(_opts.get("zones", "")) == "all" else int(_opts.get("zones", "3")))
	var turns := int(_opts.get("turns", "4"))
	var spawn_bad: Array = []
	var invariant_bad: Array = []
	var determinism_bad: Array = []
	var adversarial_bad: Array = []
	var nav_bad: Array = []
	var nav_graze: Array = []
	var los_bad: Array = []
	var jump_bad: Array = []
	var rules_bad: Array = []
	var played := 0
	for id in _districts:
		var d := TokyoMap.district(id)
		for zi in _pick_zones(d.zones.size(), per, 11):
			var sec := { "district": id, "zone": zi }
			var tag := { "district": id, "zone": zi }
			var seed := hash(id) % 100000 + zi * 101
			var squads := [TriggerLibrary.sample_units(), TriggerLibrary.sample_units()]
			var ms := MatchRunner.build_match(squads[0], squads[1], seed, sec)
			var twin := MatchRunner.build_match(squads[0], squads[1], seed, sec)
			if ms.layout == null:
				spawn_bad.append(_with(tag, d.zones[zi][0], "no layout for the zone"))
				continue
			played += 1
			var geo := ms.geometry()
			var z := ms.layout.zone
			_check_rules_zone(ms, tag, rules_bad)
			# Spawns.
			for u in ms.all_units():
				if not geo.ground_ok(u.pos) or not Geometry2D.is_point_in_polygon(u.pos, z):
					spawn_bad.append(_with(tag, u.pos, "%s spawned off the open street or outside the zone" % u.display_name()))
			var units := ms.all_units()
			for i in range(1, units.size()):
				if geo.nav_path(units[0].pos, units[i].pos).is_empty():
					spawn_bad.append(_with(tag, units[i].pos, "%s can't be reached from %s" % [units[i].display_name(), units[0].display_name()]))
			# Turns with random plans, invariants each turn, twin replay via the codec.
			var rng := RandomNumberGenerator.new()
			rng.seed = seed
			for t in turns:
				var plans: Array = []
				var wire: Array = []
				for team in 2:
					var plan := _random_plan(ms, team, squads[team], rng)
					plans.append(plan)
					wire.append(PlanCodec.decode_plan(PlanCodec.encode_plan(plan), squads[team]))
				MatchRunner.resolve_turn(ms, plans[0], plans[1])
				MatchRunner.resolve_turn(twin, wire[0], wire[1])
				_check_invariants(ms, tag, t, invariant_bad)
				var diff := _state_diff(ms, twin)
				if diff != "":
					determinism_bad.append(_with(tag, z[0], "turn %d: %s" % [t + 1, diff]))
					break
				if MatchRunner.winner(ms) >= 0:
					break
			_check_adversarial(ms, squads[0], tag, adversarial_bad)
			_check_nav(ms, tag, rng, nav_bad, nav_graze)
			_check_los(ms, tag, rng, los_bad)
			_check_jumps(ms, tag, rng, jump_bad)
			await get_tree().process_frame
		print("       %-14s mechanics on %d zone(s)" % [id, mini(per, d.zones.size())])
	_report("mechanics.rules_zone", rules_bad, "the rules' zone is the zone polygon (in / out, 'outside' reason)")
	_report("mechanics.spawn", spawn_bad, "spawns are on open street in the zone and reach each other")
	_report("mechanics.invariants", invariant_bad, "after every turn: in the zone, on a valid spot, finite, HP in range, no overlap")
	_report("mechanics.determinism", determinism_bad, "turns resolve identically from the network plan codec")
	_report("mechanics.adversarial", adversarial_bad, "bad plans (outside, NaN, far, in walls, in water) are refused and harmless")
	_report("mechanics.nav", nav_bad, "routes never pass through walls, water, or the zone edge")
	_report("mechanics.nav_graze", nav_graze, "route legs keep a character's width from obstacles", "WARN")
	_report("mechanics.los", los_bad, "line of sight is symmetric")
	_report("mechanics.jump", jump_bad, "jumps land on valid spots in the zone")
	print("       %d match(es) played" % played)
	_stage_counts["mechanics"] = _fails + _warns - before


## A deterministic spread of `count` zone indices out of `total`.
func _pick_zones(total: int, count: int, salt: int) -> Array[int]:
	var out: Array[int] = []
	if total <= 0:
		return out
	if count >= total:
		for i in total:
			out.append(i)
		return out
	var r := RandomNumberGenerator.new()
	r.seed = total * 7919 + salt
	var start := r.randi_range(0, total - 1)
	for i in count:
		out.append((start + i * total / count) % total)
	return out


## Random but legal-looking orders: walks, a jump, an auto attack, a shield.
func _random_plan(ms: MatchState, team: int, squad: Array[UnitData], rng: RandomNumberGenerator) -> TurnPlan:
	var plan := TurnPlan.new(squad)
	var geo := ms.geometry()
	var states: Array = ms.teams[team]
	for i in squad.size():
		var us: UnitState = states[i]
		if us.is_bailed:
			continue
		var at := us.pos
		for _m in rng.randi_range(1, 2):
			var target: Dictionary = geo.settle(at + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(2.0, 9.0), 0)
			var mv := PlanAction.new(TriggerLibrary.get_move_card())
			mv.set_point(target["pos"], int(target["level"]))
			plan.add(i, mv)
			at = target["pos"]
		for card in plan.get_available_actions(i):
			if card.jump and rng.randf() < 0.4:
				var roof := _roof_near(ms, at, rng)
				if roof != Vector3.INF:
					var j := PlanAction.new(card)
					j.set_point(Vector2(roof.x, roof.y), int(roof.z))
					plan.add(i, j)
			elif card.card_type in [TriggerCard.CardType.MELEE, TriggerCard.CardType.RANGED] and rng.randf() < 0.6:
				var atk := PlanAction.new(card)
				atk.target_unit = -1
				plan.add(i, atk)
			elif card.card_type == TriggerCard.CardType.SHIELD and rng.randf() < 0.3:
				plan.add(i, PlanAction.new(card))
	plan.sanitize(ms, states)
	return plan


## A roof within jump range of `p` inside the zone: Vector3(x, z, level) or INF.
func _roof_near(ms: MatchState, p: Vector2, rng: RandomNumberGenerator) -> Vector3:
	var geo := ms.geometry()
	for _k in 12:
		var q := p + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(1.0, CityGeometry.JUMP_RANGE)
		var f := geo.floors_at(q)
		if f > 0 and geo.level_ok(q, f) and Geometry2D.is_point_in_polygon(q, ms.layout.zone):
			return Vector3(q.x, q.y, f)
	return Vector3.INF


func _check_rules_zone(ms: MatchState, tag: Dictionary, out: Array) -> void:
	var geo := ms.geometry()
	var z := ms.layout.zone
	var bb := ms.bounds()
	var r := RandomNumberGenerator.new()
	r.seed = 4
	var wrong := 0
	var at := Vector2.ZERO
	for _i in 1500:
		var p := Vector2(r.randf_range(bb.position.x, bb.end.x), r.randf_range(bb.position.y, bb.end.y))
		if absf(_dist_ring(p, z)) < 0.6:
			continue
		var inside := Geometry2D.is_point_in_polygon(p, z)
		var rules_in := ms.layout.blocked == null or ms.layout.blocked.in_zone(p)
		var reachable := geo.ground_ok(p) or geo.level_ok(p, maxi(1, geo.floors_at(p)))
		if inside != rules_in or (not inside and (reachable or geo.why_not(p, 0) != "outside")):
			wrong += 1
			at = p
	if wrong > 0:
		out.append(_with(tag, at, "%d spots where the rules disagree with the zone polygon" % wrong))


func _check_invariants(ms: MatchState, tag: Dictionary, turn: int, out: Array) -> void:
	var geo := ms.geometry()
	var units := ms.all_units()
	for u in units:
		if u.is_bailed:
			continue
		var where := "turn %d, %s" % [turn + 1, u.display_name()]
		if not (is_finite(u.pos.x) and is_finite(u.pos.y) and is_finite(u.facing)):
			out.append(_with(tag, Vector2.ZERO, "%s: non-finite position or facing" % where))
			continue
		if not Geometry2D.is_point_in_polygon(u.pos, ms.layout.zone) and _dist_ring(u.pos, ms.layout.zone) > 0.05:
			out.append(_with(tag, u.pos, "%s: left the zone" % where))
		var ok := geo.ground_ok(u.pos) if u.level == 0 else geo.level_ok(u.pos, u.level)
		if not ok:
			out.append(_with(tag, u.pos, "%s: stands on an invalid spot (level %d, %s)" % [where, u.level, geo.why_not(u.pos, u.level)]))
		if u.trion_hp > u.unit_data.base_trion_hp:
			out.append(_with(tag, u.pos, "%s: HP %d above max %d" % [where, u.trion_hp, u.unit_data.base_trion_hp]))
	for i in units.size():
		for j in range(i + 1, units.size()):
			var a := units[i]
			var b := units[j]
			if a.is_bailed or b.is_bailed or a.level != b.level:
				continue
			if a.pos.distance_to(b.pos) < CityGeometry.UNIT_RADIUS * 2.0 - 0.05:
				out.append(_with(tag, a.pos, "turn %d: %s and %s overlap (%.2f apart)" % [turn + 1, a.display_name(), b.display_name(), a.pos.distance_to(b.pos)]))


static func _state_diff(a: MatchState, b: MatchState) -> String:
	var ua := a.all_units()
	var ub := b.all_units()
	for i in ua.size():
		if ua[i].pos.distance_to(ub[i].pos) > 1e-5 or ua[i].level != ub[i].level:
			return "%s at %s vs %s" % [ua[i].display_name(), str(ua[i].pos), str(ub[i].pos)]
		if ua[i].trion_hp != ub[i].trion_hp or ua[i].is_bailed != ub[i].is_bailed:
			return "%s HP %d vs %d" % [ua[i].display_name(), ua[i].trion_hp, ub[i].trion_hp]
	return ""


func _check_adversarial(ms: MatchState, squad: Array[UnitData], tag: Dictionary, out: Array) -> void:
	var geo := ms.geometry()
	var z := ms.layout.zone
	var us: UnitState = ms.teams[0][0]
	if us.is_bailed:
		return
	var ccw := _area(z) > 0.0
	var a := z[0]
	var b := z[1]
	var outward := (b - a).normalized().orthogonal() * (1.0 if ccw else -1.0)
	var outside_p := (a + b) * 0.5 + outward * 3.0
	# A concave zone may fold back: walk out until it really is outside.
	var tries := 0
	while (Geometry2D.is_point_in_polygon(outside_p, z) or _dist_ring(outside_p, z) < 1.0) and tries < 8:
		outside_p += outward * 1.5
		tries += 1
	var targets := {
		"outside the zone": outside_p,
		"far away": Vector2(1e6, 1e6),
		"NaN": Vector2(NAN, NAN),
	}
	var wall := Vector2.INF
	for bx in ms.layout.buildings:
		if Geometry2D.is_point_in_polygon(bx["c"], z) and int(bx["floors"]) > 0:
			wall = bx["c"]
			break
	if wall != Vector2.INF:
		targets["inside a wall (street level)"] = wall
	for name in targets:
		var plan := TurnPlan.new(squad)
		var mv := PlanAction.new(TriggerLibrary.get_move_card())
		mv.set_point(targets[name], 0)
		plan.add(0, mv)
		var err := plan.unit_error(ms, us, 0)
		var target: Vector2 = targets[name]
		var lands_ok: bool = name == "inside a wall (street level)" and geo.level_ok(target, 0)
		if err == "" and not lands_ok:
			out.append(_with(tag, target if is_finite(target.x) else Vector2.ZERO, "a move %s was accepted" % name))
		# Whatever the client sends, the server path sanitises and resolves safely.
		var wire := PlanCodec.decode_plan(PlanCodec.encode_plan(plan), squad)
		wire.sanitize(ms, ms.teams[0])
		var enemy_data: Array[UnitData] = []
		for u in ms.teams[1]:
			enemy_data.append((u as UnitState).unit_data)
		var other := TurnPlan.new(enemy_data)
		var before := us.pos
		MatchRunner.resolve_turn(ms, wire, other)
		if not Geometry2D.is_point_in_polygon(us.pos, z) or not (is_finite(us.pos.x) and is_finite(us.pos.y)):
			out.append(_with(tag, before, "after a move %s the character is at %s" % [name, str(us.pos)]))


func _check_nav(ms: MatchState, tag: Dictionary, rng: RandomNumberGenerator, out: Array, grazes: Array) -> void:
	var geo := ms.geometry()
	var z := ms.layout.zone
	var spots: Array[Vector2] = []
	var bb := ms.bounds()
	for _k in 400:
		var p := Vector2(rng.randf_range(bb.position.x, bb.end.x), rng.randf_range(bb.position.y, bb.end.y))
		if geo.ground_ok(p) and Geometry2D.is_point_in_polygon(p, z):
			spots.append(p)
		if spots.size() >= NAV_PAIRS * 2:
			break
	for i in range(0, spots.size() - 1, 2):
		var path := geo.nav_path(spots[i], spots[i + 1])
		if path.is_empty():
			continue   # separate street pockets are allowed (playable() bounds them)
		for k in path.size():
			if not Geometry2D.is_point_in_polygon(path[k], z) and _dist_ring(path[k], z) > 0.1:
				out.append(_with(tag, path[k], "route waypoint outside the zone"))
				break
			if k > 0 and not geo.ground_clear(path[k - 1], path[k]):
				# Through (a point on the leg is not open ground) or only
				# brushing an obstacle within the character's radius?
				var through := Vector2.INF
				var steps := maxi(2, int(path[k - 1].distance_to(path[k]) / 0.05))
				for st in steps + 1:
					var q := path[k - 1].lerp(path[k], float(st) / steps)
					# Really inside something (not just within the character's
					# radius of it, which ground_ok also refuses).
					var why := geo.why_not(q, 0)
					if geo.floors_at(q) > 0 or why in ["sealed", "water", "rail", "outside"]:
						through = q
						break
				if through != Vector2.INF:
					out.append(_with(tag, through, "route leg passes through %s" % ("a building" if geo.floors_at(through) > 0 else geo.why_not(through, 0))))
				else:
					grazes.append(_with(tag, path[k], "route leg brushes an obstacle within the character's radius"))
				break


func _check_los(ms: MatchState, tag: Dictionary, rng: RandomNumberGenerator, out: Array) -> void:
	var geo := ms.geometry()
	var bb := ms.bounds()
	var asym := 0
	var at := Vector2.ZERO
	var n := 0
	for _k in LOS_PAIRS * 6:
		var a := Vector2(rng.randf_range(bb.position.x, bb.end.x), rng.randf_range(bb.position.y, bb.end.y))
		var b := Vector2(rng.randf_range(bb.position.x, bb.end.x), rng.randf_range(bb.position.y, bb.end.y))
		if not (geo.ground_ok(a) and geo.ground_ok(b)):
			continue
		n += 1
		if Visibility.has_los(ms, a, 0, b, 0) != Visibility.has_los(ms, b, 0, a, 0):
			asym += 1
			at = a
		if n >= LOS_PAIRS:
			break
	if asym > 0:
		out.append(_with(tag, at, "%d of %d sight lines differ by direction" % [asym, n]))


func _check_jumps(ms: MatchState, tag: Dictionary, rng: RandomNumberGenerator, out: Array) -> void:
	var geo := ms.geometry()
	for u in ms.all_units():
		if u.is_bailed or u.level != 0:
			continue
		var roof := _roof_near(ms, u.pos, rng)
		if roof == Vector3.INF:
			continue
		var r := geo.jump_route(u.pos, 0, Vector2(roof.x, roof.y), int(roof.z))
		if bool(r.get("ok", false)):
			var land := Vector2(roof.x, roof.y)
			if not geo.level_ok(land, int(roof.z)) or not Geometry2D.is_point_in_polygon(land, ms.layout.zone):
				out.append(_with(tag, land, "jump accepted onto an invalid spot"))
		var off := u.pos + Vector2(CityGeometry.JUMP_RANGE * 3.0, 0)
		if bool(geo.jump_route(u.pos, 0, off, 0).get("ok", false)):
			out.append(_with(tag, u.pos, "jump past its range accepted"))


# --- Geometry helpers (self-contained) ----------------------------------------------------

## Roads whose surface is within `tol` of `p` (negative tol: that far inside
## the curb): [{r, cls, half, dist, dir}], nearest segment per road.
func _roads_at(d: TokyoDistrict, p: Vector2, tol: float) -> Array:
	var idx := _index_for(d)
	var cell := Vector2i(int(floor(p.x / ROAD_CELL)), int(floor(p.y / ROAD_CELL)))
	# Segments are filed in every cell within (half width + ROAD_PAD) of
	# them, so a query reaching further than ROAD_PAD looks at neighbours.
	var reach := int(ceil(maxf(0.0, tol - ROAD_PAD) / ROAD_CELL))
	var best := {}
	var seen := {}
	for dz in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			for rs in idx.get(cell + Vector2i(dx, dz), []):
				var key: int = rs[0] * 100000 + rs[1]
				if seen.has(key):
					continue
				seen[key] = true
				var r: Dictionary = d.roads[rs[0]]
				var pts: PackedVector2Array = r["pts"]
				var a := pts[rs[1]]
				var b := pts[rs[1] + 1]
				var q := Geometry2D.get_closest_point_to_segment(p, a, b)
				var dist := q.distance_to(p)
				var half := float(r["w"]) * 0.5
				if dist <= half + tol and (not best.has(rs[0]) or dist < float(best[rs[0]]["dist"])):
					best[rs[0]] = { "r": rs[0], "cls": int(r["cls"]), "half": half, "dist": dist, "dir": (b - a).normalized() }
	var out: Array = best.values()
	out.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return float(x["dist"]) - float(x["half"]) < float(y["dist"]) - float(y["half"]))
	return out


func _index_for(d: TokyoDistrict) -> Dictionary:
	if _road_index.has(d.id):
		return _road_index[d.id]
	var cells := {}
	for ri in d.roads.size():
		var r: Dictionary = d.roads[ri]
		var pts: PackedVector2Array = r["pts"]
		var reach := float(r["w"]) * 0.5 + ROAD_PAD
		for s in pts.size() - 1:
			var lo := Vector2(minf(pts[s].x, pts[s + 1].x), minf(pts[s].y, pts[s + 1].y)) - Vector2.ONE * reach
			var hi := Vector2(maxf(pts[s].x, pts[s + 1].x), maxf(pts[s].y, pts[s + 1].y)) + Vector2.ONE * reach
			for cx in range(int(floor(lo.x / ROAD_CELL)), int(floor(hi.x / ROAD_CELL)) + 1):
				for cz in range(int(floor(lo.y / ROAD_CELL)), int(floor(hi.y / ROAD_CELL)) + 1):
					var key := Vector2i(cx, cz)
					if not cells.has(key):
						cells[key] = []
					cells[key].append([ri, s])
	_road_index[d.id] = cells
	return cells


static func _area(z: PackedVector2Array) -> float:
	var a := 0.0
	for k in z.size():
		a += z[k].cross(z[(k + 1) % z.size()])
	return a * 0.5


static func _self_intersects(z: PackedVector2Array) -> bool:
	var n := z.size()
	for i in n:
		var a := z[i]
		var b := z[(i + 1) % n]
		for j in range(i + 2, n):
			if i == 0 and j == n - 1:
				continue
			var c := z[j]
			var d := z[(j + 1) % n]
			if Geometry2D.segment_intersects_segment(a, b, c, d) != null:
				return true
	return false


static func _dist_ring(p: Vector2, z: PackedVector2Array) -> float:
	var best := INF
	for k in z.size():
		best = minf(best, Geometry2D.get_closest_point_to_segment(p, z[k], z[(k + 1) % z.size()]).distance_to(p))
	return best


static func _dist_polyline(p: Vector2, pts: PackedVector2Array) -> float:
	var best := INF
	for k in pts.size() - 1:
		best = minf(best, Geometry2D.get_closest_point_to_segment(p, pts[k], pts[k + 1]).distance_to(p))
	return best


## Points every `step` along the closed ring.
static func _resample(z: PackedVector2Array, step: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for k in z.size():
		var a := z[k]
		var b := z[(k + 1) % z.size()]
		var n := maxi(1, int(a.distance_to(b) / step))
		for s in n:
			out.append(a.lerp(b, float(s) / n))
	return out


static func _bbox(z: PackedVector2Array) -> Rect2:
	var r := Rect2(z[0], Vector2.ZERO)
	for p in z:
		r = r.expand(p)
	return r
