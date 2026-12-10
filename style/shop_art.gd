class_name ShopArt
extends RefCounted
## The Shop's art, in the DosStyle pixel look: the coin, rarity colours,
## profile icons (16x16 sprites set in a round badge) and how each skin
## dresses a character (PixelAgent draws it, AgentView lights the stage).
## Original art authored here in code, DOS palette only, like DosStyle's
## card sprites. What is for sale and its price is ShopCatalog.

# --- Coin ------------------------------------------------------------------------

const COIN_SPRITE: Array[String] = [
	"................", ".....000000.....", "...00eeeeee00...", "..0eeffeeeee60..",
	"..0effe6666e60..", ".0eefe6eeee6e60.", ".0eef6eeffe6e60.", ".0eee6eeffe6e60.",
	".0eee6eeeee6e60.", ".0eee6eeeee6e60.", ".0eee66666666e0.", "..0eeeeeeeee660.",
	"..06eeeeeee6660.", "...0066666660...", ".....000000.....", "................",
]

static var _coin: ImageTexture


## The coin as a 16x16 nearest-filtered texture.
static func coin_texture() -> ImageTexture:
	if _coin == null:
		_coin = ImageTexture.create_from_image(sprite_image(COIN_SPRITE))
	return _coin


## 16 rows of 16 palette characters (DosStyle.ART's format) as an image.
static func sprite_image(rows: Array) -> Image:
	var img := Image.create(DosStyle.SPRITE_SIZE, DosStyle.SPRITE_SIZE, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in mini(rows.size(), DosStyle.SPRITE_SIZE):
		var row: String = rows[y]
		for x in mini(row.length(), DosStyle.SPRITE_SIZE):
			if row[x] != ".":
				img.set_pixel(x, y, DosStyle.c(("0x" + row[x]).hex_to_int()))
	return img


# --- Rarity ------------------------------------------------------------------------

## Palette index of each ShopCatalog.Rarity (frame and glow of its cards).
const RARITY_INDEX: Array[int] = [DosStyle.LGRAY, DosStyle.LCYAN, DosStyle.LMAGENTA, DosStyle.YELLOW]


static func rarity_color(rarity: int) -> Color:
	return DosStyle.c(RARITY_INDEX[clampi(rarity, 0, RARITY_INDEX.size() - 1)])


# --- Profile icons --------------------------------------------------------------------
# bg: the badge colour (its light / dark tone pair is used, DosStyle.tones).

const ICON_ART := {
	"trion_cube": { "bg": DosStyle.BLUE, "sprite": [
		"................", "........0.......", "......00b00.....", "....00bbfbb00...",
		"..00bbbfffbbb00.", "..0b3bbbfbbb330.", "..0b333bbb33330.", "..0b33333333330.",
		"..0b33333333330.", "..0bb3333333330.", "..0bb3333333330.", "...00b333333300.",
		".....00b3330....", ".......000......", "................", "................",
	] },
	"border_emblem": { "bg": DosStyle.BLUE, "sprite": [
		"................", "..000000000000..", "..0ffffffffff0..", "..0f99999999f0..",
		"..0f9f9999f9f0..", "..0f9ff99ff9f0..", "..0f99ffff99f0..", "..0f999ff999f0..",
		"..0f99999999f0..", "...0f999999f0...", "...0f99ff99f0...", "....0f9ff9f0....",
		".....0f99f0.....", "......0ff0......", ".......00.......", "................",
	] },
	"kogetsu": { "bg": DosStyle.RED, "sprite": [
		"................", "0f0..........0f0", "0bf0........0fb0", ".0bf0......0fb0.",
		"..0bf0....0fb0..", "...0bf0..0fb0...", "....0bf00fb0....", ".....0bffb0.....",
		".....0bffb0.....", "....0e0bb0e0....", "...0e0e00e0e0...", "..060.0..0.060..",
		".060........060.", "060..........060", "00............00", "................",
	] },
	"scope": { "bg": DosStyle.GREEN, "sprite": [
		"................", ".....000000.....", "...00aaaaaa00...", "..0aa0....0aa0..",
		"..0a0..a...0a0..", ".0a0...a....0a0.", ".0a....a.....a0.", ".0aaaa.c.aaaaa0.",
		".0a....a.....a0.", ".0a0...a....0a0.", "..0a0..a...0a0..", "..0aa0....0aa0..",
		"...00aaaaaa00...", ".....000000.....", "................", "................",
	] },
	"tower": { "bg": DosStyle.MAGENTA, "sprite": [
		"........c.......", "........c.......", ".......0c0......", ".......0f0......",
		"......0cfc0.....", "......0cfc0.....", ".....0ffffc0....", ".....0c0f0c0....",
		"....0cc0f0cc0...", "....0c0fff0c0...", "...0ffffffffc0..", "...0c0..f..0c0..",
		"..0cc0..f..0cc0.", "..0c0...f...0c0.", ".0cc0.......0cc0", ".000.........000",
	] },
	"black_cat": { "bg": DosStyle.CYAN, "sprite": [
		"................", "..00........00..", "..080......080..", "..0880....0880..",
		"..088800008880..", "..088888888880..", ".08888888888880.", ".088aa8888aa880.",
		".088a08888a0880.", ".08888888888880.", "0f88888dd88888f0", ".08888888888880.",
		"..0f88800888f0..", "...0088888800...", ".....000000.....", "................",
	] },
	"drone": { "bg": DosStyle.DGRAY, "sprite": [
		"................", "......0000......", "....00888800....", "...0877777780...",
		"..087700007780..", "..0870cccc0780..", "..0870cffc0780..", "..0870cccc0780..",
		"..087700007780..", "...0877777780...", "..0800888800080.", ".080..0880..080.",
		"080...0880...080", "00.....00.....00", "................", "................",
	] },
	"black_trigger": { "bg": DosStyle.BLACK, "sprite": [
		"................", ".....dddddd.....", "...dd000000dd...", "..d0088888800d..",
		"..d0800000080d..", ".d080dddddd080d.", ".d080d0000d080d.", ".d080d0dd0d080d.",
		".d080d0dd0d080d.", ".d080d0000d080d.", ".d080dddddd080d.", "..d0800000080d..",
		"..d0088888800d..", "...dd000000dd...", ".....dddddd.....", "................",
	] },
}

## Side of an icon badge in pixels (the same as a PixelAgent headshot, so
## UnitBadge frames both alike).
const ICON_SIZE := 26
static var _icons := {}


## Profile icon `key` as a round ICON_SIZE badge texture, or null for none.
static func icon_texture(key: String) -> ImageTexture:
	if not ICON_ART.has(key):
		return null
	if _icons.has(key):
		return _icons[key]
	var art: Dictionary = ICON_ART[key]
	var tone := DosStyle.tones(int(art["bg"]))
	var light := DosStyle.c(tone.x)
	var dark := DosStyle.c(tone.y)
	if int(art["bg"]) == DosStyle.BLACK:
		light = DosStyle.c(DosStyle.MAGENTA)
		dark = DosStyle.INK
	var img := Image.create(ICON_SIZE, ICON_SIZE, false, Image.FORMAT_RGBA8)
	var r := ICON_SIZE * 0.5
	for y in ICON_SIZE:
		for x in ICON_SIZE:
			var d := Vector2(x + 0.5 - r, y + 0.5 - r)
			if d.length() > r:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
				continue
			# Dark disc, a dithered light band across the top-left (light
			# comes from the upper left, like the rest of the art).
			var lit := (d.x + d.y) < -r * 0.55 and (x + y) % 2 == 0
			img.set_pixel(x, y, light if lit or (d.x + d.y) < -r * 0.95 else dark)
	var spr := sprite_image(art["sprite"])
	var at := Vector2i((ICON_SIZE - DosStyle.SPRITE_SIZE) / 2, (ICON_SIZE - DosStyle.SPRITE_SIZE) / 2)
	img.blend_rect(spr, Rect2i(Vector2i.ZERO, spr.get_size()), at)
	var tex := ImageTexture.create_from_image(img)
	_icons[key] = tex
	return tex


# --- Skins ----------------------------------------------------------------------------
# Per ShopCatalog.SKINS key. Palette indices; -1 keeps the default.
#   suit       [light, dark] jacket and trousers (default: the unit colour)
#   trim       jacket trim, cuffs and shoulder stripes (default white)
#   hair       [colour, highlight] (default: per squad position)
#   accessory  visor, scarf, headband, headset, flower, horns, crown
#   accent     the accessory's colour
#   aura       AgentView's stage: the motes' colour (and the beam's tint)
#   sparkle    twinkling stars around the character (rarer skins)
#   petals     motes drift down like blossoms instead of rising

const SKIN_LOOKS := {
	"night_ops": { "suit": [DosStyle.DGRAY, DosStyle.BLACK], "trim": DosStyle.LCYAN, "hair": [-1, -1],
		"accessory": "visor", "accent": DosStyle.LCYAN, "aura": DosStyle.LCYAN },
	"crimson_ace": { "suit": [DosStyle.LRED, DosStyle.RED], "trim": DosStyle.YELLOW, "hair": [-1, -1],
		"accessory": "scarf", "accent": DosStyle.YELLOW, "aura": DosStyle.LRED },
	"field_ranger": { "suit": [DosStyle.LGREEN, DosStyle.GREEN], "trim": DosStyle.BROWN, "hair": [DosStyle.BROWN, DosStyle.YELLOW],
		"accessory": "headband", "accent": DosStyle.LGREEN, "aura": DosStyle.LGREEN },
	"frost_operator": { "suit": [DosStyle.LCYAN, DosStyle.CYAN], "trim": DosStyle.WHITE, "hair": [DosStyle.WHITE, DosStyle.LCYAN],
		"accessory": "headset", "accent": DosStyle.LBLUE, "aura": DosStyle.LBLUE, "sparkle": true },
	"sakura_squad": { "suit": [DosStyle.LMAGENTA, DosStyle.MAGENTA], "trim": DosStyle.WHITE, "hair": [DosStyle.LMAGENTA, DosStyle.WHITE],
		"accessory": "flower", "accent": DosStyle.WHITE, "aura": DosStyle.LMAGENTA, "petals": true },
	"neighbor_horns": { "suit": [DosStyle.BLUE, DosStyle.BLACK], "trim": DosStyle.LMAGENTA, "hair": [DosStyle.LGRAY, DosStyle.WHITE],
		"accessory": "horns", "accent": DosStyle.LMAGENTA, "aura": DosStyle.LMAGENTA, "sparkle": true },
	"golden_trion": { "suit": [DosStyle.YELLOW, DosStyle.BROWN], "trim": DosStyle.WHITE, "hair": [DosStyle.WHITE, DosStyle.YELLOW],
		"accessory": "crown", "accent": DosStyle.YELLOW, "aura": DosStyle.YELLOW, "sparkle": true },
}


## How skin `key` dresses a character ({} = the standard suit).
static func skin_look(key: String) -> Dictionary:
	return SKIN_LOOKS.get(key, {})
