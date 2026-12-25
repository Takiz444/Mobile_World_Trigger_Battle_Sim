class_name RigTones
extends RefCounted
## How a rig's flat palette becomes pixel art: each palette hex has four
## tones (light, base, shade, line). `line` is the ink-like tone drawn where
## one part passes in front of another.
##
## Colours are the 16 DOS colours (DosStyle) plus the MID tones below. Apart
## from the skin, every mid tone is one of the 64 colours an EGA screen could
## mix, so characters sit with the rest of the art.

## The only colours outside DosStyle.PALETTE a character may use.
const MID: Array[Color] = [
	Color("#ffbb88"), Color("#cc7755"),    # skin, and its shade
	Color("#ffaa00"),                      # hair shade (amber)
	Color("#000055"),                      # navy
	Color("#555500"),                      # line on gold
]

## The team slot is baked in these key colours and recoloured when shown
## (team_swap.gdshader): light, base, shade, line. Not used by anything else.
const TEAM_KEY: Array[Color] = [Color("#ff00ff"), Color("#cc00cc"), Color("#880088"), Color("#440044")]
## What the keys become, per team (index as DosStyle.TEAM).
const TEAM_TONES := [
	[Color("#55ffff"), Color("#55ffff"), Color("#00aaaa"), Color("#005555")],
	[Color("#ff5555"), Color("#ff5555"), Color("#aa0000"), Color("#550000")],
]

const _TONES := {
	"#ffbb88": ["#ffbb88", "#ffbb88", "#cc7755", "#aa5500"],
	"#ffff55": ["#ffff55", "#ffaa00", "#aa5500", "#aa5500"],
	"#0000aa": ["#5555ff", "#0000aa", "#000055", "#000000"],
	"#ffffff": ["#ffffff", "#ffffff", "#aaaaaa", "#555555"],
	"#aaaaaa": ["#ffffff", "#aaaaaa", "#555555", "#000000"],
	"#555555": ["#aaaaaa", "#555555", "#555555", "#000000"],
	"#000000": ["#000000", "#000000", "#000000", "#000000"],
	"#aa5500": ["#ffff55", "#aa5500", "#555500", "#000000"],
}


## [light, base, shade, line] of palette entry `slot_name`.
static func of(slot_name: String, entry: Dictionary) -> Array:
	if slot_name == "team":
		return TEAM_KEY
	var hex := str(entry.get("hex", "#ffffff")).to_lower()
	var out: Array = []
	if _TONES.has(hex):
		for t in _TONES[hex]:
			out.append(Color(str(t)))
	else:
		# A colour with no hand-picked ramp: the DOS light / dark pair.
		var pair := DosStyle.tones(DosStyle.nearest(Color(hex)))
		out = [DosStyle.c(pair.x), DosStyle.c(pair.x), DosStyle.c(pair.y), DosStyle.INK]
	if entry.get("emissive", false):
		out[2] = out[1]     # light has no shaded side
	return out


## Every colour a baked character may contain.
static func allowed() -> Array[Color]:
	var out: Array[Color] = []
	out.append_array(DosStyle.PALETTE)
	out.append_array(MID)
	out.append_array(TEAM_KEY)
	return out
