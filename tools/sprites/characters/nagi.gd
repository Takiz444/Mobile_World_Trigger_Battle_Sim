extends RefCounted
## Nagi, a sword attacker: windswept yellow hair, a long team-colour scarf, a
## short navy coat with split tails, light trousers, a long bright blade.
## Poses are written for RigAuthor (read its pose keys first).

const FOOT_R := [-0.12, 0.0, 0.08, 0.0, -8.0]    # the stance: sword side leads
const FOOT_L := [0.13, 0.0, -0.08, 0.0, 34.0]


static func build() -> RigAuthor:
	var a := RigAuthor.new()
	a.id = "nagi"
	a.display_name = "Nagi"
	_palette(a)
	_bones(a)
	_parts(a)
	a.clip("idle", true, _idle(), [], { "hold": 2 })
	a.clip("run", true, _run(), [{ "frame": 0, "name": "footstep" }, { "frame": 4, "name": "footstep" }], { "speed": 2.4 })
	a.clip("slash", false, _slash(), [{ "frame": 2, "name": "release" }, { "frame": 3, "name": "footstep" }, { "frame": 3, "name": "impact" }],
		{ "trails": [{ "frame": 3, "from": "bladeBase", "to": "bladeTip" }, { "frame": 4, "from": "bladeBase", "to": "bladeTip" }] })
	a.clip("hit", false, _hit(), [{ "frame": 1, "name": "footstep" }])
	return a


static func _palette(a: RigAuthor) -> void:
	a.slot("skin", "#ffbb88")
	a.slot("hair", "#ffff55")
	a.slot("coat", "#0000aa")
	a.slot("trim", "#ffffff")
	a.slot("trousers", "#aaaaaa")
	a.slot("boots", "#555555")
	a.slot("ink", "#000000")
	a.slot("eye", "#0000aa", true)
	a.slot("team", "#55ffff")
	a.slot("blade", "#ffffff", true)
	a.slot("gold", "#aa5500")


static func _bones(a: RigAuthor) -> void:
	a.bone("root", null, Vector3.ZERO)
	a.bone("hips", "root", Vector3(0, 0.60, 0))
	a.bone("torso", "hips", Vector3(0, 0.06, 0))
	a.bone("neck", "torso", Vector3(0, 0.37, 0.01))
	a.bone("hair", "neck", Vector3(0, 0.26, -0.06))
	for s in ["L", "R"]:
		var x := 1.0 if s == "L" else -1.0
		a.bone("upperArm" + s, "torso", Vector3(0.18 * x, 0.31, 0))
		a.bone("foreArm" + s, "upperArm" + s, Vector3(0, -0.20, 0))
		a.bone("hand" + s, "foreArm" + s, Vector3(0, -0.19, 0))
		a.bone("thigh" + s, "hips", Vector3(0.08 * x, -0.02, 0))
		a.bone("shin" + s, "thigh" + s, Vector3(0, -0.27, 0))
		a.bone("foot" + s, "shin" + s, Vector3(0, -0.25, 0))
		a.bone("coat" + s, "hips", Vector3(0.08 * x, 0.02, -0.07))
	a.bone("scarf1", "torso", Vector3(0.05, 0.36, -0.12))
	a.bone("scarf2", "scarf1", Vector3(0, -0.22, 0))
	a.socket("handR", "handR", Vector3.ZERO)
	a.socket("handL", "handL", Vector3.ZERO)
	a.socket("bladeBase", "handR", Vector3(0, 0, 0.12))
	a.socket("bladeTip", "handR", Vector3(0, 0, 0.74))
	a.socket("chest", "torso", Vector3(0, 0.22, 0.1))
	a.socket("head", "neck", Vector3(0, 0.18, 0))


static func _parts(a: RigAuthor) -> void:
	# Legs: slim light trousers, heavy dark boots.
	a.pair("thigh", "capsule", Vector3(0.125, 0.33, 0.135), Vector3(0, -0.13, 0), "trousers")
	a.pair("shin", "capsule", Vector3(0.11, 0.24, 0.115), Vector3(0, -0.07, 0), "trousers")
	a.pair("shin", "cylinder", Vector3(0.135, 0.16, 0.14), Vector3(0, -0.18, 0), "boots")
	a.pair("foot", "box", Vector3(0.12, 0.09, 0.21), Vector3(0, -0.015, 0.03), "boots")
	# Coat: chest, waist, two tails with a white hem.
	a.part("torso", "box", Vector3(0.31, 0.24, 0.20), Vector3(0, 0.22, 0), "coat")
	a.part("torso", "box", Vector3(0.25, 0.16, 0.17), Vector3(0, 0.05, 0), "coat")
	a.part("torso", "box", Vector3(0.045, 0.28, 0.02), Vector3(0, 0.15, 0.10), "trim")
	a.part("hips", "box", Vector3(0.27, 0.05, 0.20), Vector3(0, 0.05, 0), "ink")
	a.part("hips", "box", Vector3(0.27, 0.12, 0.18), Vector3(0, -0.03, 0), "coat")
	a.pair("coat", "box", Vector3(0.15, 0.27, 0.05), Vector3(0.01, -0.13, -0.02), "coat", Vector3(8, 0, 0))
	a.pair("coat", "box", Vector3(0.16, 0.04, 0.06), Vector3(0.01, -0.27, -0.04), "trim", Vector3(8, 0, 0))
	# Arms.
	a.pair("upperArm", "capsule", Vector3(0.125, 0.29, 0.13), Vector3(0, -0.09, 0), "coat")
	a.pair("foreArm", "capsule", Vector3(0.11, 0.21, 0.11), Vector3(0, -0.07, 0), "coat")
	a.pair("foreArm", "cylinder", Vector3(0.13, 0.045, 0.13), Vector3(0, -0.145, 0), "trim")
	a.pair("hand", "sphere", Vector3(0.10, 0.11, 0.11), Vector3(0, -0.01, 0), "skin")
	# Scarf: a thick wrap, two long tail pieces.
	a.part("torso", "cylinder", Vector3(0.29, 0.11, 0.27), Vector3(0, 0.36, 0), "team")
	a.part("scarf1", "box", Vector3(0.12, 0.25, 0.045), Vector3(0, -0.11, 0), "team")
	a.part("scarf2", "box", Vector3(0.14, 0.24, 0.04), Vector3(0, -0.10, 0), "team")
	for x in [-1.0, 1.0]:     # swallow-tail end
		a.part("scarf2", "cone", Vector3(0.075, 0.12, 0.05), Vector3(0.034 * x, -0.27, 0), "team", Vector3(180, 0, 0))
	# Head: the face sits high and wide, the board camera looks down on it.
	a.part("neck", "sphere", Vector3(0.34, 0.34, 0.33), Vector3(0, 0.16, 0.01), "skin")
	a.part("neck", "box", Vector3(0.04, 0.05, 0.04), Vector3(0, 0.125, 0.165), "skin")     # nose: the profile
	for x in [-1.0, 1.0]:
		a.part("neck", "box", Vector3(0.054, 0.065, 0.03), Vector3(0.080 * x, 0.195, 0.142), "ink", Vector3(0, 31 * x, 0))
		a.part("neck", "box", Vector3(0.054, 0.035, 0.03), Vector3(0.080 * x, 0.146, 0.142), "eye", Vector3(0, 31 * x, 0))
	# Hair: a cap set back from the face, a fringe, and big spikes all blown to
	# the left and back, so every side has its own silhouette.
	a.part("neck", "sphere", Vector3(0.39, 0.31, 0.37), Vector3(0, 0.265, -0.05), "hair")
	a.part("neck", "sphere", Vector3(0.37, 0.30, 0.22), Vector3(0, 0.17, -0.09), "hair")
	a.part("neck", "cone", Vector3(0.14, 0.11, 0.08), Vector3(0.10, 0.285, 0.105), "hair", Vector3(160, 0, 40))
	a.part("neck", "cone", Vector3(0.14, 0.14, 0.08), Vector3(-0.02, 0.275, 0.135), "hair", Vector3(165, 0, 24))
	a.part("neck", "cone", Vector3(0.12, 0.11, 0.09), Vector3(-0.12, 0.29, 0.085), "hair", Vector3(165, 0, 14))
	a.part("hair", "cone", Vector3(0.24, 0.34, 0.20), Vector3(0.03, 0.13, 0.02), "hair", Vector3(-14, 0, -30))
	a.part("hair", "cone", Vector3(0.24, 0.36, 0.20), Vector3(0.14, 0.06, -0.02), "hair", Vector3(-24, 0, -68))
	a.part("hair", "cone", Vector3(0.22, 0.26, 0.20), Vector3(-0.09, 0.10, -0.03), "hair", Vector3(-20, 0, 4))
	a.part("hair", "cone", Vector3(0.24, 0.34, 0.20), Vector3(0.05, 0.05, -0.14), "hair", Vector3(-62, 0, -26))
	a.part("hair", "cone", Vector3(0.20, 0.26, 0.16), Vector3(0.10, -0.10, -0.12), "hair", Vector3(-112, 0, -34))
	a.part("hair", "cone", Vector3(0.20, 0.24, 0.16), Vector3(-0.08, -0.12, -0.11), "hair", Vector3(-125, 0, -10))
	# Blade: grip, guard, a white core with a team-colour back.
	var along := Vector3(90, 0, 0)
	a.part("handR", "box", Vector3(0.045, 0.20, 0.045), Vector3(0, 0, -0.02), "gold", along)
	a.part("handR", "box", Vector3(0.05, 0.035, 0.16), Vector3(0, 0, 0.085), "gold", along)
	a.part("handR", "box", Vector3(0.05, 0.56, 0.055), Vector3(0, -0.02, 0.38), "blade", along)
	a.part("handR", "box", Vector3(0.045, 0.50, 0.045), Vector3(0, 0.03, 0.35), "team", along)
	a.part("handR", "cone", Vector3(0.045, 0.10, 0.05), Vector3(0, 0.026, 0.65), "team", along)
	a.part("handR", "cone", Vector3(0.055, 0.12, 0.08), Vector3(0, -0.01, 0.71), "blade", along)


# --- Clips -----------------------------------------------------------------------

## On guard, breathing: the feet never move; hips sink, chest and blade follow
## a frame later, the scarf a frame after that. The blade points 22 degrees off
## a sprite direction, so from no side does it vanish behind the head.
static func _idle() -> Array:
	var out: Array = []
	for i in 6:
		var t := TAU * i / 6.0
		var hip := cos(t)
		var chest := cos(t - 0.9)
		var wind := sin(t - 1.6)
		out.append({
			"hips": [0.01 * sin(t), 0.548 + 0.012 * hip, 0.0], "hips_r": [0, 14, 0],
			"torso": [7.0 - 2.5 * chest, 10, 0], "head": [-4.0 - 1.5 * chest, 0, 0],
			"footR": FOOT_R, "footL": FOOT_L,
			"handR": [-0.35, 0.67 + 0.018 * chest, 0.17], "blade": [-0.85, 0.20 + 0.06 * chest, 0.35],
			"handL": [0.31, 0.66 + 0.016 * chest, 0.0],
			"scarf1": [34.0 + 7.0 * wind, 0, 10], "scarf2": [18.0 + 16.0 * sin(t - 2.6), 0, 6],
			"coatL": [8.0 + 3.0 * wind, 0, 4], "coatR": [8.0 + 3.0 * wind, 0, -4],
			"hair": [2.0 * wind, 0, 0] })
	return out


## One foot's path, contact first; the other foot runs it 4 frames later.
## Frames 0-2 are on the ground, 0.20 m a frame: 2.4 m/s, 1.6 m a loop.
const STEP := [
	[0.0, 0.20, -14.0], [0.0, 0.0, 0.0], [0.0, -0.20, 28.0], [0.05, -0.32, 58.0],
	[0.22, -0.30, 72.0], [0.24, -0.04, 40.0], [0.20, 0.20, 2.0], [0.08, 0.29, -16.0]]
const RUN_HIPS := [0.525, 0.50, 0.545, 0.575]     # contact, down, passing, up


static func _run() -> Array:
	var out: Array = []
	for i in 8:
		var r: Array = STEP[i]
		var l: Array = STEP[(i + 4) % 8]
		var swing := cos(TAU * (i - 0.3) / 8.0)          # +1: right leg forward
		var bob := cos(TAU * (i - 1) / 4.0)              # +1: lowest
		out.append({
			"hips": [-0.012 * cos(TAU * (i - 1) / 8.0), RUN_HIPS[i % 4], 0.02], "hips_r": [8, 12.0 * swing, 0],
			"torso": [16.0 + 3.0 * bob, -26.0 * swing, 0], "head": [2.0 + 3.0 * bob, -3.0 * swing, 0],
			"footR": [-0.065, r[0], r[1], r[2], 0.0], "footL": [0.065, l[0], l[1], l[2], 0.0],
			"handR": [-0.36, 0.70 - 0.02 * bob, -0.10 - 0.07 * swing], "elbowR": [-0.6, 0.1, -1.0],
			"blade": [-0.82, -0.02 - 0.05 * bob, -0.46],
			"handL": [0.24, 0.76 + 0.09 * swing, 0.08 + 0.22 * swing], "elbowL": [0.5, -0.5, -1.0],
			"scarf1": [46.0 + 8.0 * sin(TAU * i / 4.0), 0, 8.0 * swing], "scarf2": [12.0 + 18.0 * sin(TAU * (i - 1) / 4.0), 0, 0],
			"coatL": [64.0 + 14.0 * bob, 0, 5], "coatR": [64.0 + 14.0 * bob, 0, -5],
			"hair": [-6.0 * bob, 0, 0] })
	return out


## A wide right-to-left cut: coil, step in, cut through, overshoot, recover.
static func _slash() -> Array:
	return [
		# 0 sink and turn away
		{ "hips": [-0.03, 0.53, -0.03], "hips_r": [0, -10, 0], "torso": [4, -22, 2], "head": [0, 0, 0],
			"footR": [-0.11, 0.0, 0.12, 0, -12], "footL": FOOT_L,
			"handR": [-0.42, 0.88, -0.02], "elbowR": [-0.8, 0.0, -0.8], "blade": [-0.45, 0.75, -0.25],
			"handL": [0.20, 0.80, 0.24], "elbowL": [1, -0.5, 0],
			"scarf1": [30, 0, -6], "scarf2": [10, 0, -10], "coatL": [6, 0, 4], "coatR": [14, 0, -8] },
		# 1 full coil: the blade behind the head, the off hand aims
		{ "hips": [-0.05, 0.50, -0.07], "hips_r": [0, -28, 0], "torso": [-4, -38, 5], "head": [2, 6, 0],
			"footR": [-0.10, 0.0, 0.10, 18, -14], "footL": FOOT_L,
			"handR": [-0.38, 1.02, -0.18], "elbowR": [-1, 0.3, 0.0], "blade": [-0.32, 0.42, -0.75],
			"handL": [0.16, 0.86, 0.33], "elbowL": [1, -0.5, 0.2],
			"scarf1": [24, 0, -20], "scarf2": [8, 0, -18], "coatL": [4, 0, 6], "coatR": [18, 0, -14] },
		# 2 the step starts, the blade still held back
		{ "hips": [-0.03, 0.52, 0.02], "hips_r": [4, -30, 0], "torso": [4, -42, 5], "head": [4, 8, 0],
			"footR": [-0.10, 0.10, 0.26, -6, -8], "footL": [0.13, 0.0, -0.13, 8, 38],
			"handR": [-0.36, 1.04, -0.14], "elbowR": [-1, 0.3, 0.0], "blade": [-0.38, 0.42, -0.80],
			"handL": [0.20, 0.84, 0.32], "elbowL": [1, -0.5, 0.2],
			"scarf1": [44, 0, -16], "scarf2": [16, 0, -10], "coatL": [14, 0, 6], "coatR": [24, 0, -10] },
		# 3 strike: the foot lands, the blade has crossed to the front
		{ "hips": [0.0, 0.455, 0.10], "hips_r": [6, 14, 0], "torso": [16, 16, -4], "head": [4, 2, 0],
			"footR": [-0.10, 0.0, 0.33, 0, -4], "footL": [0.13, 0.0, -0.15, 32, 34],
			"handR": [-0.14, 0.76, 0.36], "elbowR": [-1, 0.0, -0.2], "blade": [0.06, -0.06, 1.0],
			"handL": [0.36, 0.80, -0.06], "elbowL": [0.6, 0.2, -1],
			"scarf1": [52, 0, 34], "scarf2": [20, 0, 30], "coatL": [26, 0, 4], "coatR": [32, 0, -20] },
		# 4 cut through to the left
		{ "hips": [0.02, 0.445, 0.12], "hips_r": [6, 30, 0], "torso": [16, 34, -6], "head": [4, 14, 0],
			"footR": [-0.10, 0.0, 0.33, 0, -4], "footL": [0.13, 0.0, -0.15, 36, 34],
			"handR": [0.16, 0.70, 0.40], "elbowR": [-0.8, 0.5, 0.4], "blade": [0.95, -0.12, 0.28],
			"handL": [0.36, 0.78, -0.16], "elbowL": [0.5, 0.3, -1],
			"scarf1": [48, 0, 44], "scarf2": [18, 0, 36], "coatL": [18, 0, 10], "coatR": [34, 0, -26] },
		# 5 overshoot: the weight arrives late
		{ "hips": [0.03, 0.455, 0.11], "hips_r": [4, 36, 0], "torso": [14, 42, -4], "head": [2, 18, 0],
			"footR": [-0.10, 0.0, 0.33, 0, -4], "footL": [0.13, 0.0, -0.15, 34, 34],
			"handR": [0.24, 0.72, 0.30], "elbowR": [-0.8, 0.6, 0.6], "blade": [0.80, 0.02, -0.40],
			"handL": [0.37, 0.76, -0.20], "elbowL": [0.5, 0.3, -1],
			"scarf1": [38, 0, 20], "scarf2": [26, 0, 26], "coatL": [10, 0, 10], "coatR": [22, 0, -14] },
		# 6 push back off the front foot, the blade comes home over the front
		{ "hips": [0.0, 0.51, 0.04], "hips_r": [2, 22, 0], "torso": [8, 20, 0], "head": [0, 6, 0],
			"footR": [-0.11, 0.05, 0.22, 8, -6], "footL": [0.13, 0.0, -0.13, 8, 38],
			"handR": [-0.12, 0.78, 0.36], "blade": [0.30, 0.55, 0.70],
			"handL": [0.34, 0.70, -0.06],
			"scarf1": [26, 0, -6], "scarf2": [30, 0, 4], "coatL": [4, 0, 6], "coatR": [8, 0, -4] },
		# 7 a touch past the guard, then idle
		{ "hips": [-0.01, 0.555, -0.01], "hips_r": [0, 11, 0], "torso": [4, 6, 0], "head": [-5, 1, 0],
			"footR": FOOT_R, "footL": FOOT_L,
			"handR": [-0.35, 0.71, 0.18], "blade": [-0.80, 0.42, 0.42],
			"handL": [0.31, 0.67, 0.0],
			"scarf1": [30, 0, 4], "scarf2": [10, 0, -6], "coatL": [6, 0, 4], "coatR": [6, 0, -4] },
	]


## Struck from the front: snap back, stagger a step, fold, recover.
static func _hit() -> Array:
	return [
		{ "hips": [0.0, 0.55, -0.07], "hips_r": [-10, 16, 0], "torso": [-22, 4, 4], "head": [-34, 10, 6],
			"footR": FOOT_R, "footL": FOOT_L,
			"handR": [-0.40, 0.84, 0.08], "elbowR": [-1, 0, 0], "blade": [-0.62, 0.65, 0.42],
			"handL": [0.355, 0.88, -0.01], "elbowL": [1, 0, 0],
			"scarf1": [-6, 0, 10], "scarf2": [-22, 0, 8], "coatL": [-12, 0, 4], "coatR": [-12, 0, -4], "hair": [18, 0, 0] },
		{ "hips": [0.02, 0.50, -0.15], "hips_r": [-12, 22, 4], "torso": [-20, 8, 8], "head": [-26, 14, 10],
			"footR": [-0.11, 0.0, 0.13, -20, -8], "footL": [0.15, 0.0, -0.32, 6, 42],
			"handR": [-0.44, 0.76, 0.06], "elbowR": [-1, 0, -0.4], "blade": [-0.85, 0.20, 0.42],
			"handL": [0.37, 0.82, -0.19], "elbowL": [1, 0, -0.4],
			"scarf1": [8, 0, 18], "scarf2": [-10, 0, 14], "coatL": [16, 0, 8], "coatR": [16, 0, -6], "hair": [8, 0, 0] },
		{ "hips": [0.02, 0.455, -0.14], "hips_r": [10, 20, 2], "torso": [24, 6, 2], "head": [20, 8, 4],
			"footR": [-0.11, 0.0, 0.10, 0, -8], "footL": [0.15, 0.0, -0.32, 14, 42],
			"handR": [-0.36, 0.56, 0.10], "blade": [-0.70, -0.16, 0.65],
			"handL": [0.10, 0.70, 0.12], "elbowL": [1, -0.4, 0.2],
			"scarf1": [36, 0, 14], "scarf2": [24, 0, 12], "coatL": [24, 0, 6], "coatR": [24, 0, -4], "hair": [-10, 0, 0] },
		{ "hips": [0.01, 0.50, -0.07], "hips_r": [6, 16, 0], "torso": [15, 8, 0], "head": [8, 6, 2],
			"footR": [-0.11, 0.0, 0.12, 0, -8], "footL": [0.14, 0.05, -0.22, 14, 40],
			"handR": [-0.35, 0.62, 0.15], "blade": [-0.82, 0.02, 0.50],
			"handL": [0.24, 0.68, 0.08],
			"scarf1": [44, 0, 8], "scarf2": [30, 0, 8], "coatL": [14, 0, 6], "coatR": [14, 0, -4], "hair": [-4, 0, 0] },
		{ "hips": [0.0, 0.555, 0.01], "hips_r": [0, 14, 0], "torso": [4, 9, 0], "head": [-5, 1, 0],
			"footR": FOOT_R, "footL": FOOT_L,
			"handR": [-0.35, 0.69, 0.17], "blade": [-0.84, 0.30, 0.38],
			"handL": [0.31, 0.67, 0.0],
			"scarf1": [30, 0, 8], "scarf2": [12, 0, 6], "coatL": [6, 0, 4], "coatR": [6, 0, -4] },
	]
