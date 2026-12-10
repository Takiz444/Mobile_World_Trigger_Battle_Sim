class_name ShopCatalog
extends RefCounted
## What the Shop sells and what a match pays. Pure data shared by every
## screen (and by PlanCodec, which checks that a character's skin exists):
##
##   Triggers  the shop triggers in TriggerLibrary. The 13 starter triggers
##             are always owned; the rest are bought once, then equipped
##             like any other (same Trion budget rules).
##   Skins     outfits for a squad character (UnitData.skin): suit colours,
##             trim, hair and an accessory, drawn by PixelAgent. Purely
##             cosmetic; opponents see them too.
##   Icons     profile pictures (the badge on the Hangar and Profile),
##             drawn by ShopArt.
##
## Item ids are "<kind>:<key>" ("trigger:Meteora", "skin:night_ops",
## "icon:tower"). Wallet keeps the coins and what is owned; the art lives in
## style/ (ShopArt, PixelAgent, DosStyle), never here.

enum Rarity { COMMON, RARE, EPIC, LEGENDARY }

const RARITY_NAMES: Array[String] = ["Common", "Rare", "Epic", "Legendary"]

# --- Coins --------------------------------------------------------------------

## Coins a finished match pays: a win pays most, a loss still pays a little
## (so every match moves you toward something).
const REWARD_WIN := 40
const REWARD_DRAW := 20
const REWARD_LOSS := 15
## Extra for a ranked match (the ladder is harder than the AI).
const RANKED_BONUS := 10
## One-time reward for winning the tutorial.
const TUTORIAL_REWARD := 100
## Coins a new player starts with: enough for a first trigger.
const STARTING_COINS := 250


## Coins for a match `result` ("win", "draw", "loss").
static func reward(result: String, ranked := false) -> int:
	var base := REWARD_LOSS
	match result:
		"win":
			base = REWARD_WIN
		"draw":
			base = REWARD_DRAW
	return base + (RANKED_BONUS if ranked else 0)


# --- Triggers -----------------------------------------------------------------

## The triggers every player owns from the start.
const STARTER_TRIGGERS: Array[String] = [
	"Kogetsu", "Scorpion", "Raygust", "Asteroid", "Viper", "Hound", "Lead Bullet",
	"Egret", "Ibis", "Shield", "Bagworm", "Grasshopper", "Spider",
]

## Shop triggers: card name -> {price, rarity, pitch}.
const TRIGGERS := {
	"Lightning": { "price": 250, "rarity": Rarity.COMMON,
		"pitch": "A light rifle that fires twice as fast as Egret. Chip enemies down from afar." },
	"Starmaker": { "price": 300, "rarity": Rarity.RARE,
		"pitch": "Tracer rounds: a tagged enemy can't hide behind walls. Pair it with Viper or Tomahawk." },
	"Thruster": { "price": 300, "rarity": Rarity.RARE,
		"pitch": "A Trion jet: dash along the street at 2.5x speed to close in or escape." },
	"Senku": { "price": 450, "rarity": Rarity.EPIC,
		"pitch": "Kogetsu's extending slash: a heavy blade that reaches two buildings' width." },
	"Meteora": { "price": 450, "rarity": Rarity.EPIC,
		"pitch": "Explosive cubes: the blast also hits everyone standing near the target." },
	"Chameleon": { "price": 600, "rarity": Rarity.EPIC,
		"pitch": "Optical camouflage: vanish from enemy eyes until you strike." },
	"Teleporter": { "price": 600, "rarity": Rarity.EPIC,
		"pitch": "Blink up to 6 m: through walls, onto rooftops, out of a trap." },
	"Tomahawk": { "price": 900, "rarity": Rarity.LEGENDARY,
		"pitch": "Viper + Meteora: explosive bullets that curve around buildings." },
}


static func is_starter(card_name: String) -> bool:
	return STARTER_TRIGGERS.has(card_name)


static func is_shop_trigger(card_name: String) -> bool:
	return TRIGGERS.has(card_name)


static func trigger_id(card_name: String) -> String:
	return "trigger:" + card_name


# --- Skins ----------------------------------------------------------------------
# How each one looks (suit, trim, hair, accessory, stage aura) is ShopArt's
# SKIN_LOOKS (same keys); PixelAgent and AgentView draw it.

const DEFAULT_SKIN := ""

const SKINS := {
	"night_ops": { "name": "Night Ops", "price": 300, "rarity": Rarity.RARE,
		"pitch": "Black tactical suit and a glowing cyan visor. Made for rooftops at midnight." },
	"crimson_ace": { "name": "Crimson Ace", "price": 300, "rarity": Rarity.RARE,
		"pitch": "The A-rank red with gold trim and a scarf that trails in the wind." },
	"field_ranger": { "name": "Field Ranger", "price": 300, "rarity": Rarity.RARE,
		"pitch": "Sniper greens, a field headband, and a steady hand." },
	"frost_operator": { "name": "Frost Operator", "price": 600, "rarity": Rarity.EPIC,
		"pitch": "Ice-white hair and an operator's headset. Cool under pressure." },
	"sakura_squad": { "name": "Sakura Squad", "price": 600, "rarity": Rarity.EPIC,
		"pitch": "Spring-season colours with a blossom pin. Petals drift around the stage." },
	"neighbor_horns": { "name": "Neighbor Hunter", "price": 900, "rarity": Rarity.EPIC,
		"pitch": "Trion horns and a midnight cloak: the look of an away-mission veteran." },
	"golden_trion": { "name": "Golden Trion", "price": 1500, "rarity": Rarity.LEGENDARY,
		"pitch": "Gold suit, a crown of light, and a stage that sparkles. For the top of the ladder." },
}


static func skin(id: String) -> Dictionary:
	return SKINS.get(id, {})


static func skin_id(key: String) -> String:
	return "skin:" + key


## Whether `key` is a skin a character may wear ("" = the default outfit).
static func is_skin(key: String) -> bool:
	return key == DEFAULT_SKIN or SKINS.has(key)


# --- Profile icons ----------------------------------------------------------------
# The sprite art lives in ShopArt.ICON_ART (same keys).

const DEFAULT_ICON := ""

const ICONS := {
	"trion_cube": { "name": "Trion Cube", "price": 150, "rarity": Rarity.COMMON },
	"border_emblem": { "name": "Border Emblem", "price": 150, "rarity": Rarity.COMMON },
	"kogetsu": { "name": "Crossed Blades", "price": 200, "rarity": Rarity.COMMON },
	"scope": { "name": "Sniper Scope", "price": 200, "rarity": Rarity.COMMON },
	"tower": { "name": "Tokyo Tower", "price": 300, "rarity": Rarity.RARE },
	"black_cat": { "name": "Black Cat", "price": 300, "rarity": Rarity.RARE },
	"drone": { "name": "Scout Drone", "price": 600, "rarity": Rarity.EPIC },
	"black_trigger": { "name": "Black Trigger", "price": 1200, "rarity": Rarity.LEGENDARY },
}


static func icon(key: String) -> Dictionary:
	return ICONS.get(key, {})


static func icon_id(key: String) -> String:
	return "icon:" + key


# --- Items ------------------------------------------------------------------------

## Every item for sale, in shop order: [{id, kind, key, name, price, rarity}].
static func items(kind: String = "") -> Array:
	var out: Array = []
	if kind == "" or kind == "trigger":
		for n in TRIGGERS:
			out.append({ "id": trigger_id(n), "kind": "trigger", "key": n, "name": n,
				"price": int(TRIGGERS[n]["price"]), "rarity": int(TRIGGERS[n]["rarity"]) })
	if kind == "" or kind == "skin":
		for k in SKINS:
			out.append({ "id": skin_id(k), "kind": "skin", "key": k, "name": str(SKINS[k]["name"]),
				"price": int(SKINS[k]["price"]), "rarity": int(SKINS[k]["rarity"]) })
	if kind == "" or kind == "icon":
		for k in ICONS:
			out.append({ "id": icon_id(k), "kind": "icon", "key": k, "name": str(ICONS[k]["name"]),
				"price": int(ICONS[k]["price"]), "rarity": int(ICONS[k]["rarity"]) })
	return out


## The item with id `id`, or {}.
static func item(id: String) -> Dictionary:
	for it in items():
		if str(it["id"]) == id:
			return it
	return {}


## The one-line sales pitch of an item.
static func pitch(it: Dictionary) -> String:
	match str(it.get("kind", "")):
		"trigger":
			return str(TRIGGERS.get(it["key"], {}).get("pitch", ""))
		"skin":
			return str(SKINS.get(it["key"], {}).get("pitch", ""))
		"icon":
			return "A profile picture for your badge on the Hangar and Profile."
	return ""
