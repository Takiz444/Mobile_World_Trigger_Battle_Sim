class_name DosStyle
extends RefCounted
## The game's pixel-art style guide, in code: the palette, font and card art
## of the pixel look (GameStyle.PIXEL) on every screen that applies it
## (cards, HUD, combat effects, popups). Everything below is original art
## authored here; nothing is imported.
##
##   Palette  the 16 colors of a DOS (EGA / VGA text mode) screen, and the
##            roles they play (team, Trion, damage, block, panel ...).
##            The 3D world is quantized to them plus 16 mid-tones of its own
##            (WORLD_TONES; dos_palette.gdshader, PixelToon).
##   Font     a 5x7 pixel font (all caps, like a DOS prompt), as a Godot
##            FontFile for UI and as raw pixels for baked text images.
##   Art      one 16x16 sprite per card / action, its frame color, its combat
##            effect recipe (BoardFx / CombatPresenter read `fx`), the colors
##            the effect uses, and the manga sound word drawn on big hits.
##
## Adding a trigger: add an ART entry (sprite, frame, core, edge, fx, word)
## and, if no existing recipe fits, a recipe in CombatPresenter._release
## (and _wind_up). Shop art (coins, profile icons, skins) is ShopArt.

# --- Palette -----------------------------------------------------------------

enum { BLACK, BLUE, GREEN, CYAN, RED, MAGENTA, BROWN, LGRAY, DGRAY, LBLUE, LGREEN, LCYAN, LRED, LMAGENTA, YELLOW, WHITE }

const PALETTE: Array[Color] = [
	Color("#000000"), Color("#0000aa"), Color("#00aa00"), Color("#00aaaa"),
	Color("#aa0000"), Color("#aa00aa"), Color("#aa5500"), Color("#aaaaaa"),
	Color("#555555"), Color("#5555ff"), Color("#55ff55"), Color("#55ffff"),
	Color("#ff5555"), Color("#ff55ff"), Color("#ffff55"), Color("#ffffff"),
]

## The 3D world's own mid-tones ("Trion-32": these 16 and the 16 above). The
## ground and the city are made of them, so the bright DOS colours are left to
## characters, danger and effects. UI and menus never use them.
enum World { ASPHALT_DARK, ASPHALT, ASPHALT_LIGHT, CONCRETE_DARK, CONCRETE, CONCRETE_LIGHT,
	GRASS_DARK, GRASS, GRASS_LIGHT, BRICK_DARK, BRICK, SKIN, SKIN_SHADE, DUSK, DUSK_LIGHT, GLASS }

const WORLD_TONES: Array[Color] = [
	Color("#26272d"), Color("#35363d"), Color("#47474f"), Color("#66645f"),
	Color("#7d7a72"), Color("#98948a"), Color("#2c4a2c"), Color("#3f6238"),
	Color("#587c48"), Color("#5a3a30"), Color("#835544"), Color("#ffbb88"),
	Color("#cc7755"), Color("#1d2140"), Color("#363c66"), Color("#566a78"),
]

# Roles. Use these names in game code, not raw palette indices.
const INK := Color("#000000")
const PANEL := Color("#0000aa")       # the blue DOS window
const PANEL_DARK := Color("#000000")
const LINE := Color("#55ffff")
const TEXT := Color("#ffffff")
const DIM := Color("#aaaaaa")
const ACTIVE := Color("#ffff55")
const TEAM: Array[Color] = [Color("#55ffff"), Color("#ff5555")]
const TEAM_DARK: Array[Color] = [Color("#00aaaa"), Color("#aa0000")]
const TRION := Color("#ff55ff")
const TRION_DARK := Color("#aa00aa")
const DAMAGE := Color("#ff5555")
const BLOCK := Color("#55ffff")
const GOOD := Color("#55ff55")
const MISS := Color("#aaaaaa")
const CARD_FACE := Color("#aaaaaa")
const CARD_LIGHT := Color("#ffffff")
const CARD_SHADE := Color("#555555")


static func c(index: int) -> Color:
	return PALETTE[clampi(index, 0, 15)]


static func world(tone: World) -> Color:
	return WORLD_TONES[tone]


## Every colour the palette pass can show, in the shader's order: the menus'
## 16, or with `with_world` the battle's 32.
static func pass_palette(with_world: bool) -> Array[Color]:
	var out := PALETTE.duplicate()
	if with_world:
		out.append_array(WORLD_TONES)
	return out


static func team(t: int) -> Color:
	return TEAM[clampi(t, 0, 1)]


## The palette index a colour lands on under the menus' palette pass
## (dos_palette.gdshader with dither 0: saturate 1.35, then the nearest
## colour by the shader's weighted distance). Art drawn in this index shows
## exactly the colour the pass would give `col`, e.g. a unit badge's colour.
static func nearest(col: Color, saturate: float = 1.35) -> int:
	var grey := col.r * 0.299 + col.g * 0.587 + col.b * 0.114
	var r := clampf(lerpf(grey, col.r, saturate), 0.0, 1.0)
	var g := clampf(lerpf(grey, col.g, saturate), 0.0, 1.0)
	var b := clampf(lerpf(grey, col.b, saturate), 0.0, 1.0)
	var best := 0
	var best_d := INF
	for i in PALETTE.size():
		var p := PALETTE[i]
		var d := 2.0 * (r - p.r) * (r - p.r) + 4.0 * (g - p.g) * (g - p.g) + 3.0 * (b - p.b) * (b - p.b)
		if d < best_d:
			best_d = d
			best = i
	return best


## Light and dark tone of a palette colour, for shading art: LRED -> (LRED,
## RED), RED -> (LRED, RED), LGRAY -> (LGRAY, DGRAY), BLACK -> (DGRAY, BLACK).
static func tones(index: int) -> Vector2i:
	const PAIRS := [Vector2i(LRED, RED), Vector2i(YELLOW, BROWN), Vector2i(LGRAY, DGRAY),
		Vector2i(LCYAN, CYAN), Vector2i(LGREEN, GREEN), Vector2i(LBLUE, BLUE),
		Vector2i(LMAGENTA, MAGENTA), Vector2i(WHITE, LGRAY), Vector2i(DGRAY, BLACK)]
	for p in PAIRS:
		if p.x == index or p.y == index:
			return p
	return Vector2i(index, index)


## The logo's material (style/logo.gdshader): with `pixel` (the pixel
## look), its dimmer lower rays come through the menus' palette pass in the
## same cyan as the rest. Its `sweep` parameter runs the intro's light band.
static func logo_material(pixel: bool) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = LOGO_SHADER
	m.set_shader_parameter("ray_fix", pixel)
	return m


const LOGO_SHADER := preload("res://style/logo.gdshader")


# --- Card / action art -------------------------------------------------------
# Sprites: 16 rows of 16 characters. "." is transparent, 0-9 a-f index the
# palette (0 black, 1 blue, 2 green, 3 cyan, 4 red, 5 magenta, 6 brown,
# 7 light gray, 8 dark gray, 9 light blue, a light green, b light cyan,
# c light red, d light magenta, e yellow, f white).
#
# frame: card border / type color. core, edge: effect colors (bright, dark).
# fx: combat recipe. word: the manga sound drawn on a heavy hit.

const ART := {
	"Kogetsu": { "frame": LRED, "core": WHITE, "edge": LCYAN, "fx": "blade_heavy", "word": "ZAN!", "sprite": [
		"..............00", ".............0f0", "............0fb0", "...........0fb0.",
		"..........0fb0..", ".........0fb0...", "........0fb0....", ".......0fb0.....",
		"......0fb0......", "..0..0fb0.......", "..0e0fb0........", "...0ee0.........",
		"...060e0........", "..060.00........", ".060............", ".00.............",
	] },
	"Scorpion": { "frame": LRED, "core": WHITE, "edge": LMAGENTA, "fx": "blade_quick", "word": "SHK!", "sprite": [
		"................", "......000.......", ".....0fff0......", "....0f00bf0.....",
		"....0f0.0bf0....", ".....0...0bf0...", "..........0bf0..", "...........0b0..",
		"..........0bf0..", ".........0bf0...", "........0bf0....", ".......0bf0.....",
		"......0bf0......", ".....0880.......", "....0880........", ".....00.........",
	] },
	"Raygust": { "frame": LRED, "core": WHITE, "edge": CYAN, "fx": "blade_guard", "word": "GONG!", "sprite": [
		"......0000......", ".....0ffff0.....", "....0fbbbbf0....", "....0fb33bf0....",
		"....0fb33bf0....", "....0fb33bf0....", "....0fb33bf0....", "....0fb33bf0....",
		"....0fb33bf0....", "....0fbbbbf0....", ".....0ffff0.....", "...0000ee0000...",
		"...0eeeeeeee0...", "....00066000....", "......0660......", ".......00.......",
	] },
	"Asteroid": { "frame": YELLOW, "core": YELLOW, "edge": BROWN, "fx": "cubes", "word": "RATATA", "sprite": [
		"................", ".fffe.fffe.fffe.", ".feee.feee.feee.", ".feee.feee.feee.",
		".eee6.eee6.eee6.", "................", ".fffe.fffe.fffe.", ".feee.feee.feee.",
		".feee.feee.feee.", ".eee6.eee6.eee6.", "................", ".fffe.fffe.fffe.",
		".feee.feee.feee.", ".feee.feee.feee.", ".eee6.eee6.eee6.", "................",
	] },
	"Viper": { "frame": LGREEN, "core": LGREEN, "edge": GREEN, "fx": "cubes_curve", "word": "WHOOSH", "sprite": [
		"................", "............ffa.", "............faa.", "........ffa.a22.",
		"........faa.....", "........a22.....", ".....ffa........", ".....faa........",
		".....a22........", "...2............", "..ffa...........", "..faa...........",
		"..a22...........", "..2.............", "...2............", "....2...........",
	] },
	"Hound": { "frame": LBLUE, "core": LBLUE, "edge": BLUE, "fx": "cubes_homing", "word": "ZIP ZIP", "sprite": [
		"..........ccc...", ".........c...c..", "........c..c..c.", "........c.ccc.c.",
		"..f9....c..c..c.", "..9111...c...c..", "..........ccc...", "................",
		"................", "...........1....", "...f9......1....", "...91111..1.....",
		".........f9.....", ".........91.....", "................", "................",
	] },
	"Lead Bullet": { "frame": DGRAY, "core": DGRAY, "edge": BLACK, "fx": "cube_heavy", "word": "THUD", "sprite": [
		"................", "....00000000....", "...0777777770...", "...0788888870...",
		"...0788888870...", "...0788888870...", "...0788888870...", "...0788888870...",
		"...0788888870...", "...0777777770...", "....00000000....", "................",
		"..eee.eee.eee...", "...e...e...e....", "................", "................",
	] },
	"Egret": { "frame": LGREEN, "core": WHITE, "edge": LGREEN, "fx": "beam", "word": "PSHH", "sprite": [
		"................", ".............f..", "............fff.", ".....00000...f..",
		"....0b7770......", ".....00000......", "......0.0.......", ".00000000000000.",
		"07777777777777f0", ".0888888800000..", ".088880.........", ".08880..........",
		".0000...........", "................", "................", "................",
	] },
	"Ibis": { "frame": LGREEN, "core": YELLOW, "edge": LRED, "fx": "beam_heavy", "word": "KA-BOOM", "sprite": [
		"................", "................", "................", "....000000......",
		"...0bb77770.....", "....000000......", ".....0..0....e..", "0000000000000...",
		"07777777777770ef", "08888888888880ee", "0000088000000...", "...0880......e..",
		"...0880.........", "...0000.........", "................", "................",
	] },
	"Shield": { "frame": LCYAN, "core": LCYAN, "edge": CYAN, "fx": "shield", "word": "CLANG", "sprite": [
		"................", ".....000000.....", "....0bbbbbb0....", "...0bffbbbbb0...",
		"..0bfbbbbbbbb0..", ".0bfbbb33bbbbb0.", ".0bbbb3333bbbb0.", ".0bbb333333bbb0.",
		".0bbb333333bbb0.", ".0bbbb3333bbbb0.", ".0bbbbb33bbbbb0.", "..0bbbbbbbbbb0..",
		"...0bbbbbbbb0...", "....0bbbbbb0....", ".....000000.....", "................",
	] },
	"Bagworm": { "frame": LMAGENTA, "core": LBLUE, "edge": DGRAY, "fx": "cloak", "word": "FSSH", "sprite": [
		"................", "......0000......", ".....088880.....", "....08888880....",
		"...0881111880...", "...081f11f180...", "...0811111180...", "..088111111880..",
		"..088881188880..", ".08888888888880.", ".08988888888980.", "0888888888888880",
		"0898888888888980", "0888888888888880", "0000000000000000", "................",
	] },
	"Grasshopper": { "frame": LBLUE, "core": LGREEN, "edge": LBLUE, "fx": "jump", "word": "BOING", "sprite": [
		".......00.......", "......0aa0......", ".....0aaaa0.....", "....0aaaaaa0....",
		"...0000aa0000...", "......0aa0......", "......0aa0......", "......0000......",
		"................", "...0000000000...", "...0999999990...", "....09....90....",
		"...0999999990...", "....09....90....", "..077777777770..", "..000000000000..",
	] },
	"Spider": { "frame": LGREEN, "core": LGRAY, "edge": YELLOW, "fx": "wire", "word": "TWANG", "sprite": [
		"................", ".000........000.", ".0e0........0e0.", ".0e0777777770e0.",
		".0e0.7....7.0e0.", ".0e0..7..7..0e0.", ".0e0...77...0e0.", ".0e0...77...0e0.",
		".0e0..7..7..0e0.", ".0e0.7....7.0e0.", ".0e0777777770e0.", ".0e0........0e0.",
		".0e0........0e0.", "00e00......00e00", "066660....066660", "000000....000000",
	] },
	# Shop triggers (ShopCatalog).
	"Senku": { "frame": LRED, "core": WHITE, "edge": LBLUE, "fx": "blade_long", "word": "SENKU!", "sprite": [
		"............000.", "...9.......0ff0.", "..9.......0fbf0.", ".9.......0fb0...",
		".........0b0....", "...9....0fb0....", "..9....0fb0.....", ".9....0fb0......",
		"......0b0.......", "..0..0fb0.......", "..0e0fb0........", "...0ee0.........",
		"...060e0........", "..060.00........", ".060............", ".00.............",
	] },
	"Lightning": { "frame": LGREEN, "core": YELLOW, "edge": WHITE, "fx": "beam_quick", "word": "ZAP", "sprite": [
		"................", "..........0000..", "..........0ee0..", ".........0ee0...",
		".........0e000..", "........0eeee0..", "..........0e0...", ".00000000000e00.",
		"0777777777777ff0", ".088888888000...", ".08880..........", ".0880...........",
		".000............", "................", "................", "................",
	] },
	"Meteora": { "frame": YELLOW, "core": LRED, "edge": YELLOW, "fx": "cubes_blast", "word": "BOOM!", "sprite": [
		"......e.........", "...e..e..e......", "....e.e.e.......", "..eee.f.eee.....",
		"....e.e.e.......", "...e..e..e......", "......e.........", "........000000..",
		".......0cccc6c0.", "......0cffcc6c0.", ".....0cccccc660.", ".....0cccccc60..",
		".....0666666c0..", ".....06cccc6c0..", ".....0666666.0..", "......000000....",
	] },
	"Starmaker": { "frame": YELLOW, "core": YELLOW, "edge": WHITE, "fx": "tracer", "word": "MARK", "sprite": [
		"................", "..........0.....", ".........0e0....", ".........0e0....",
		".....0000efe0000", "......0eefffee0.", ".......0eefee0..", "........0eee0...",
		".......0ee0ee0..", ".......0e0.0e0..", "......00.....00.", "....e...........",
		"...e............", "..e.............", ".e..............", "................",
	] },
	"Tomahawk": { "frame": YELLOW, "core": LGREEN, "edge": YELLOW, "fx": "cubes_curve_blast", "word": "KABOOM", "sprite": [
		"................", "...........0000.", "..........0aaf0.", ".........0aaaa0.",
		"..2......0222a0.", ".2.......00000..", "2.....e.........", "2....e.e........",
		".2..e.f.e.......", "..2..e.e........", "...2..e.........", "....22..000000..",
		"......20eeefe0..", "........0eee60..", "........0e6660..", "........000000..",
	] },
	"Thruster": { "frame": LBLUE, "core": LCYAN, "edge": LBLUE, "fx": "dash", "word": "VWOOM", "sprite": [
		"................", "................", "................", "........00000...",
		".......09999b0..", "..b...0999999b0.", ".bb..09911119bb0", "bbbb0991111199b0",
		".bb..09911119bb0", "..b...0999999b0.", ".......09999b0..", "........00000...",
		"................", "..9.9.9.........", "................", "................",
	] },
	"Teleporter": { "frame": LBLUE, "core": LCYAN, "edge": WHITE, "fx": "blink", "word": "VIP", "sprite": [
		"......b.........", ".....bfb........", "....b.f.b.......", "......f.........",
		"....0bbbbb0.....", "...0b99999b0....", "....0bbbbb0.....", "................",
		"........9.......", "........9.......", "................", "........9.......",
		"...0bbbbbbbbb0..", "..0b999999999b0.", "...0bbbbbbbbb0..", "................",
	] },
	"Chameleon": { "frame": LMAGENTA, "core": LCYAN, "edge": DGRAY, "fx": "cloak", "word": "...", "sprite": [
		"................", "......0.0.......", ".....0...0......", "....0.....0.....",
		"...0.......0....", "...0..b...b.....", "..0...f...f..0..", "..0..........0..",
		".0....3.3.3...0.", ".0...3.3.3.3..0.", "0..............0", "0.9..........9.0",
		"0..............0", ".0.0.0.0.0.0.0..", "................", "................",
	] },
	"Gimlet": { "frame": YELLOW, "core": YELLOW, "edge": BROWN, "fx": "drill", "word": "DRRRR", "sprite": [
		".............00.", "...........00ff0", "..........0eef0.", "........00eee0..",
		".......066ee60..", "......0eee660...", ".....0eeeee0....", "....066eee60....",
		"...0eee6660.....", "..0eeeeee0......", "..06eeee60......", "..0e666e0.......",
		".7.0eee0........", "7.7.000.........", "..7.7...........", "...7............",
	] },
	"Salamander": { "frame": YELLOW, "core": LRED, "edge": YELLOW, "fx": "cubes_homing_blast", "word": "FWOOM", "sprite": [
		"..........0000..", "..0......0cccc0.", ".0c0....0ceeeec0", "0c0.....0ce0ee0c",
		"0cc0....0ceeeeec", "0ce0...0cceeeec0", "0cee000cceeccc0.", ".0ceecceeec000..",
		".0cceeeeec0.....", "..0ccceec0c0....", "...00cec00cc0...", "...0cec0..0ec0..",
		"...0cc0...000...", "....00...0c0....", "........0cec0...", ".........0c0....",
	] },
	"Mantis": { "frame": LRED, "core": LMAGENTA, "edge": WHITE, "fx": "blade_whip", "word": "SHRIP", "sprite": [
		"......000000....", "....00dddddd0...", "...0ddffffffd0..", "..0dff000000fd0.",
		".0df00......0fd0", ".0df0........0f0", "0df0.........0f0", "0df0........0f0.",
		"0df0.......0f0..", ".0df0.......0...", ".0dff0..........", "..0dff0.........",
		"...0dff0........", "....0660........", "...0660.........", "..0660..........",
	] },
	"Kogetsu Spear": { "frame": LRED, "core": WHITE, "edge": LCYAN, "fx": "blade_thrust", "word": "THRUST", "sprite": [
		"............000.", "...........0bff0", "..........0bffb0", ".........0bffb0.",
		".........0fbb0..", "........0ccb0...", ".......0ec00....", "......066c0.....",
		".....0660cc0....", "....0660.0c0....", "...0660...0.....", "..0660..........",
		".0660...........", "0660............", "060.............", ".0..............",
	] },
	"Raygust Throw": { "frame": LRED, "core": LCYAN, "edge": WHITE, "fx": "blade_throw", "word": "CLANG!", "sprite": [
		"......bbbb......", "...bb......b....", "..b...000...b...", ".....0fff0......",
		".....0fbbf0.....", ".b...0fb3bf0..b.", "b.....0fb3bf0..b", "b....000fb3bf0.b",
		"b...0ee00fb3f0.b", ".b..0eee00fff0b.", ".....0eee0000...", "....066ee0......",
		"...066000...b...", "..0660.....b....", "...0b....bb.....", ".....bbbb.......",
	] },
	"Mole Claw": { "frame": LRED, "core": LMAGENTA, "edge": WHITE, "fx": "blade_mole", "word": "CRACK", "sprite": [
		"....0...........", "...0f0....0.....", "...0ff0..0f0....", ".0.0fd0..0ff0...",
		"0f00fdd0.0fd0...", "0ff0fdd0.0fdd00.", "0fd00fdd00fdd0f0", "0fdd0fdd0fdd0ff0",
		"0fdd0fdd0fdd0fd0", ".0fdd0dd0dd0fdd0", ".0fdd0dd0dd0dd0.", "766d676dd676d667",
		"6666666666666666", "6466664666466646", "6664666666664666", "...0........0...",
	] },
	"Raygust Guard": { "frame": LCYAN, "core": LCYAN, "edge": WHITE, "fx": "shield", "word": "TING", "sprite": [
		"..000000000000..", ".0ffffffffffff0.", ".0fbbbbbbbbbbf0.", ".0fb33333333bf0.",
		".0fb3ffff333bf0.", ".0fb3f333333bf0.", ".0fb3f333333bf0.", ".0fb33333333bf0.",
		".0fb33333333bf0.", ".0fb333333f3bf0.", ".0fb333ffff3bf0.", ".0fbb333333bbf0.",
		"..0fbbbbbbbbf0..", "...0fffeefff0...", "....00666600....", "......0000......",
	] },
	"Radar Boost": { "frame": LGREEN, "core": LGREEN, "edge": GREEN, "fx": "radar", "word": "PING!", "sprite": [
		".....000000.....", "...0022222200...", "..022000000220..", ".020000a0000020.",
		".020000a00f0020.", "0200000a0fef0020", "0200000a02f20020", "0200000a22222020",
		"02aaaaaaaaaaaa20", "0200000a00000020", "0200000a00000020", ".020000a0000020.",
		".020000a0000020.", "..02200a000220..", "...0022222200...", ".....000000.....",
	] },
	"Dummy Beacon": { "frame": LGREEN, "core": LRED, "edge": LGRAY, "fx": "beacon", "word": "BIP", "sprite": [
		".......00.......", "..c...0ee0...c..", ".c..c.0ee0.c..c.", ".c.c..0770..c.c.",
		".c..c.0770.c..c.", "..c...0770...c..", "....00077000....", "...0777777770...",
		"..078888888870..", "..078cc88aa870..", "..078cc88aa870..", "..078888888870..",
		"..078555555870..", "..078888888870..", "...0777777770...", "....00000000....",
	] },
	"Switchbox: Blade": { "frame": LGREEN, "core": WHITE, "edge": LMAGENTA, "fx": "blade_trap", "word": "SNAP!", "sprite": [
		".......00.......", "......0ff0......", "...0..0fb0..0...", "..0f0.0fb0.0f0..",
		"..0fb00fb00fb0..", "..0fb00fb00fb0..", "..0fb00fb00fb0..", "..0fb00fb00fb0..",
		"...0b00fb00b0...", "..00dddddddd00..", ".0dd55555555dd0.", "0d5555dddd5555d0",
		"0d5555dddd5555d0", ".0dd55555555dd0.", "..00dddddddd00..", "....00000000....",
	] },
	"Idaten": { "frame": LRED, "core": YELLOW, "edge": WHITE, "fx": "dash_cut", "word": "IDATEN!", "sprite": [
		"..........000...", ".........0eee0..", ".........0eef0..", ".b.b.b..06600000",
		".......0eeeeffff", "b.b.b.0eee000000", ".....0eee0......", ".b.b.b0eee0.....",
		".......0eee0....", "..b.b.0ee0ee0...", ".....0ee0.0ee0..", "b.b.0ee0...0e0..",
		"....0e0.....0...", "000000000000000.", "fffffffffffffff0", "000000000000000.",
	] },
	"Look": { "frame": LGRAY, "core": WHITE, "edge": LGRAY, "fx": "look", "word": "!", "sprite": [
		"................", "................", "................", ".....000000.....",
		"...00ffffff00...", "..0fff0000fff0..", ".0ff00111100ff0.", "0ff0011ff1100ff0",
		"0ff0011111100ff0", ".0ff00111100ff0.", "..0fff0000fff0..", "...00ffffff00...",
		".....000000.....", "................", "................", "................",
	] },
	"Move": { "frame": LBLUE, "core": LCYAN, "edge": LBLUE, "fx": "move", "word": "", "sprite": [
		"................", "................", "................", "................",
		".........00.....", ".........0b0....", "0000000000bb0...", "0bbbbbbbbbbbb0..",
		"0bbbbbbbbbbbbb0.", "0bbbbbbbbbbbb0..", "0000000000bb0...", ".........0b0....",
		".........00.....", "................", "................", "................",
	] },
	"Wait": { "frame": LGRAY, "core": YELLOW, "edge": BROWN, "fx": "wait", "word": "", "sprite": [
		"................", "...0000000000...", "...0666666660...", "....0eeeeee0....",
		"....0eeeeee0....", ".....0eeee0.....", "......0ee0......", ".......00.......",
		"......0..0......", ".....0....0.....", "....0..ee..0....", "....0.eeee.0....",
		"...0666666660...", "...0000000000...", "................", "................",
	] },
}

const SPRITE_SIZE := 16


## The art entry for a card (unknown cards fall back to Wait's look).
static func art(card: TriggerCard) -> Dictionary:
	if card == null:
		return ART["Wait"]
	return art_named(card.card_name)


static func art_named(card_name: String) -> Dictionary:
	return ART.get(card_name, ART["Wait"])


static func frame_color(card: TriggerCard) -> Color:
	return c(int(art(card)["frame"]))


static func core_color(card: TriggerCard) -> Color:
	return c(int(art(card)["core"]))


static func edge_color(card: TriggerCard) -> Color:
	return c(int(art(card)["edge"]))


static var _sprite_cache: Dictionary = {}


## The card's 16x16 sprite as a nearest-filtered texture (cached).
static func sprite(card_name: String) -> ImageTexture:
	if not _sprite_cache.has(card_name):
		_sprite_cache[card_name] = ImageTexture.create_from_image(sprite_image(card_name))
	return _sprite_cache[card_name]


static func sprite_image(card_name: String) -> Image:
	var rows: Array = art_named(card_name)["sprite"]
	var img := Image.create(SPRITE_SIZE, SPRITE_SIZE, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in mini(rows.size(), SPRITE_SIZE):
		var row: String = rows[y]
		for x in mini(row.length(), SPRITE_SIZE):
			var ch := row[x]
			if ch != ".":
				img.set_pixel(x, y, c(("0x" + ch).hex_to_int()))
	return img


# --- Pixel font --------------------------------------------------------------
# 5x7 glyphs on a 6x9 cell. Each row is 5 bits, leftmost pixel = 16.
# Lowercase draws as uppercase.

const GLYPH_W := 5
const GLYPH_H := 7
const ADVANCE := 6
const FONT_PX := 8   # FontFile fixed size: font_size 8 = 1x, 16 = 2x, 24 = 3x
const DESCENT := 2

const GLYPHS := {
	"A": [14, 17, 17, 31, 17, 17, 17], "B": [30, 17, 17, 30, 17, 17, 30], "C": [14, 17, 16, 16, 16, 17, 14],
	"D": [30, 17, 17, 17, 17, 17, 30], "E": [31, 16, 16, 30, 16, 16, 31], "F": [31, 16, 16, 30, 16, 16, 16],
	"G": [14, 17, 16, 23, 17, 17, 15], "H": [17, 17, 17, 31, 17, 17, 17], "I": [14, 4, 4, 4, 4, 4, 14],
	"J": [7, 2, 2, 2, 2, 18, 12], "K": [17, 18, 20, 24, 20, 18, 17], "L": [16, 16, 16, 16, 16, 16, 31],
	"M": [17, 27, 21, 21, 17, 17, 17], "N": [17, 17, 25, 21, 19, 17, 17], "O": [14, 17, 17, 17, 17, 17, 14],
	"P": [30, 17, 17, 30, 16, 16, 16], "Q": [14, 17, 17, 17, 21, 18, 13], "R": [30, 17, 17, 30, 20, 18, 17],
	"S": [15, 16, 16, 14, 1, 1, 30], "T": [31, 4, 4, 4, 4, 4, 4], "U": [17, 17, 17, 17, 17, 17, 14],
	"V": [17, 17, 17, 17, 17, 10, 4], "W": [17, 17, 17, 21, 21, 21, 10], "X": [17, 17, 10, 4, 10, 17, 17],
	"Y": [17, 17, 10, 4, 4, 4, 4], "Z": [31, 1, 2, 4, 8, 16, 31],
	"0": [14, 17, 19, 21, 25, 17, 14], "1": [4, 12, 4, 4, 4, 4, 14], "2": [14, 17, 1, 2, 4, 8, 31],
	"3": [31, 2, 4, 2, 1, 17, 14], "4": [2, 6, 10, 18, 31, 2, 2], "5": [31, 16, 30, 1, 1, 17, 14],
	"6": [6, 8, 16, 30, 17, 17, 14], "7": [31, 1, 2, 4, 8, 8, 8], "8": [14, 17, 17, 14, 17, 17, 14],
	"9": [14, 17, 17, 15, 1, 2, 12],
	" ": [0, 0, 0, 0, 0, 0, 0], "!": [4, 4, 4, 4, 4, 0, 4], "?": [14, 17, 1, 2, 4, 0, 4],
	".": [0, 0, 0, 0, 0, 12, 12], ",": [0, 0, 0, 0, 12, 4, 8], ":": [0, 12, 12, 0, 12, 12, 0],
	";": [0, 12, 12, 0, 12, 4, 8], "-": [0, 0, 0, 14, 0, 0, 0], "+": [0, 4, 4, 31, 4, 4, 0],
	"/": [1, 1, 2, 4, 8, 16, 16], "%": [24, 25, 2, 4, 8, 19, 3], "'": [4, 4, 8, 0, 0, 0, 0],
	"\"": [10, 10, 0, 0, 0, 0, 0], "(": [2, 4, 8, 8, 8, 4, 2], ")": [8, 4, 2, 2, 2, 4, 8],
	"[": [14, 8, 8, 8, 8, 8, 14], "]": [14, 2, 2, 2, 2, 2, 14], "<": [2, 4, 8, 16, 8, 4, 2],
	">": [8, 4, 2, 1, 2, 4, 8], "=": [0, 0, 31, 0, 31, 0, 0], "#": [10, 10, 31, 10, 31, 10, 10],
	"*": [0, 4, 21, 14, 21, 4, 0], "_": [0, 0, 0, 0, 0, 0, 31],
	"▶": [16, 24, 28, 30, 28, 24, 16], "◀": [1, 3, 7, 15, 7, 3, 1], "✕": [0, 17, 10, 4, 10, 17, 0], "×": [0, 17, 10, 4, 10, 17, 0],
	"·": [0, 0, 0, 4, 0, 0, 0], "→": [0, 4, 2, 31, 2, 4, 0], "✓": [0, 1, 1, 2, 20, 8, 0],
	"…": [0, 0, 0, 0, 0, 0, 21], "↺": [14, 17, 1, 5, 18, 28, 16],
	"—": [0, 0, 0, 31, 0, 0, 0], "−": [0, 0, 0, 14, 0, 0, 0], "&": [12, 18, 20, 8, 21, 18, 13],
	"©": [14, 17, 23, 25, 23, 17, 14], "@": [14, 17, 23, 21, 23, 16, 14],
}

static var _font: FontFile


## The pixel font as a FontFile (bitmap; draw it with nearest filtering).
static func font() -> FontFile:
	if _font != null:
		return _font
	var keys: Array = GLYPHS.keys()
	var cols := 16
	var cell := Vector2i(GLYPH_W + 1, GLYPH_H + 1)
	var img := Image.create(cols * cell.x, ceili(keys.size() / float(cols)) * cell.y, false, Image.FORMAT_RGBA8)
	img.fill(Color(1, 1, 1, 0))
	var f := FontFile.new()
	f.fixed_size = FONT_PX
	f.fixed_size_scale_mode = TextServer.FIXED_SIZE_SCALE_INTEGER_ONLY
	f.antialiasing = TextServer.FONT_ANTIALIASING_NONE
	f.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
	f.hinting = TextServer.HINTING_NONE
	f.generate_mipmaps = false
	var sz := Vector2i(FONT_PX, 0)
	var rects := {}
	for k in keys.size():
		var ch: String = keys[k]
		var at := Vector2i((k % cols) * cell.x, (k / cols) * cell.y)
		var rows: Array = GLYPHS[ch]
		for y in GLYPH_H:
			for x in GLYPH_W:
				if int(rows[y]) & (16 >> x):
					img.set_pixel(at.x + x, at.y + y, Color.WHITE)
		rects[ch] = Rect2(at, Vector2(GLYPH_W, GLYPH_H))
	f.set_texture_image(0, sz, 0, img)
	f.set_cache_ascent(0, FONT_PX, GLYPH_H)
	f.set_cache_descent(0, FONT_PX, DESCENT)
	for ch in rects:
		_add_glyph(f, sz, (ch as String).unicode_at(0), rects[ch])
		var lower := (ch as String).to_lower()
		if lower != ch:
			_add_glyph(f, sz, lower.unicode_at(0), rects[ch])
	_font = f
	return _font


static func _add_glyph(f: FontFile, sz: Vector2i, code: int, r: Rect2) -> void:
	f.set_glyph_advance(0, FONT_PX, code, Vector2(ADVANCE, 0))
	f.set_glyph_offset(0, sz, code, Vector2(0, -GLYPH_H))
	f.set_glyph_size(0, sz, code, r.size)
	f.set_glyph_uv_rect(0, sz, code, r)
	f.set_glyph_texture_idx(0, sz, code, 0)


## Font size for a pixel scale (1x, 2x, 3x ...).
static func px(scale: int) -> int:
	return FONT_PX * maxi(1, scale)


## Text width in pixels at `scale`.
static func text_width(s: String, scale: int = 1) -> int:
	return s.length() * ADVANCE * scale


## Text baked into an image at 1x with a 1-pixel ink outline (for 3D sprites
## and manga sound words). Scale it up with nearest filtering.
static func text_image(s: String, color: Color, outline: Color = INK) -> Image:
	var s_up := s.to_upper()
	var w := maxi(1, s_up.length() * ADVANCE + 1)
	var h := GLYPH_H + 2
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var mask := PackedByteArray()
	mask.resize(w * h)
	for i in s_up.length():
		var rows: Array = GLYPHS.get(s_up[i], GLYPHS["?"])
		for y in GLYPH_H:
			for x in GLYPH_W:
				if int(rows[y]) & (16 >> x):
					mask[(y + 1) * w + i * ADVANCE + x + 1] = 1
	for y in h:
		for x in w:
			if mask[y * w + x] == 1:
				img.set_pixel(x, y, color)
			elif outline.a > 0.0:
				for o in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var q: Vector2i = Vector2i(x, y) + o
					if q.x >= 0 and q.y >= 0 and q.x < w and q.y < h and mask[q.y * w + q.x] == 1:
						img.set_pixel(x, y, outline)
						break
	return img


## Draws `s` with the pixel font and a hard ink outline (4 offsets), the
## DOS-style replacement for anti-aliased outlined text.
static func draw_text(ci: CanvasItem, pos: Vector2, s: String, scale: int, color: Color, width: float = -1.0,
		align := HORIZONTAL_ALIGNMENT_LEFT, outline: Color = INK) -> void:
	var f := font()
	var size_px := px(scale)
	var o := float(scale)
	if outline.a > 0.0:
		for d in [Vector2(o, 0), Vector2(-o, 0), Vector2(0, o), Vector2(0, -o), Vector2(o, o)]:
			ci.draw_string(f, pos + d, s, align, width, size_px, outline)
	ci.draw_string(f, pos, s, align, width, size_px, color)


## A DOS window box: flat fill, 1-scale ink border, and a light top-left
## bevel (like a text-mode dialog).
static func draw_box(ci: CanvasItem, r: Rect2, fill: Color, edge: Color = INK, bevel: Color = Color(0, 0, 0, 0), t: float = 2.0) -> void:
	ci.draw_rect(r, edge)
	var inner := r.grow(-t)
	ci.draw_rect(inner, fill)
	if bevel.a > 0.0:
		ci.draw_rect(Rect2(inner.position, Vector2(inner.size.x, t)), bevel)
		ci.draw_rect(Rect2(inner.position, Vector2(t, inner.size.y)), bevel)


## A theme for pixel-font Controls (labels, buttons) in the DOS look.
static func theme() -> Theme:
	var th := Theme.new()
	th.default_font = font()
	th.default_font_size = px(2)
	for type in ["Label", "Button"]:
		th.set_color("font_shadow_color", type, INK)
		th.set_constant("shadow_offset_x", type, 2)
		th.set_constant("shadow_offset_y", type, 2)
		th.set_constant("shadow_outline_size", type, 0)
	th.set_color("font_color", "Label", TEXT)
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = {"normal": PANEL, "hover": c(LBLUE), "pressed": INK, "disabled": c(DGRAY), "focus": PANEL}[state]
		sb.border_color = INK if state != "focus" else ACTIVE
		sb.set_border_width_all(2)
		sb.content_margin_left = 8
		sb.content_margin_right = 8
		sb.content_margin_top = 4
		sb.content_margin_bottom = 4
		th.set_stylebox(state, "Button", sb)
	th.set_color("font_color", "Button", TEXT)
	th.set_color("font_hover_color", "Button", ACTIVE)
	th.set_color("font_pressed_color", "Button", ACTIVE)
	th.set_color("font_disabled_color", "Button", DIM)
	return th
