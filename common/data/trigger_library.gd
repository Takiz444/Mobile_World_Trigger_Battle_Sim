class_name TriggerLibrary
extends RefCounted
## Every trigger in the game, in one table (TABLE), and the standard unit.
##
## Adding a trigger: one row here, one entry in DosStyle.ART (picture, effect
## colours and recipe). The catalog, what it costs in battle, the starter
## list and the shop (ShopCatalog) are all read from this table; the rules
## only ever look at a card's stats and traits, never at its name.

## Standard unit stats. Every unit uses these; the server rejects squads that
## claim anything else (loadouts are the only customization).
## Hits ((8-13) x TurnEngine.DAMAGE_SCALE 3) and trigger use
## (TriggerCard.trion_use_cost) drain the same pool, so a character bails out
## in a few turns: 3-4 standard hits.
const STANDARD_TRION_HP := 120
const STANDARD_RATING := 5
const STANDARD_TRION_CAPACITY := 100
## One old hex spacing in metres (ranges below are written in hexes for
## readability and converted).
const HEX := 1.7320508075688772

## Attacker, Shooter, Sniper, Trapper or Scout: what a card is for.
const ATTACKER := "Attacker"
const SHOOTER := "Shooter"
const SNIPER := "Sniper"
const TRAPPER := "Trapper"
const SCOUT := "Scout"
const GUARD := "Guard"

## Card name -> row:
##   id      stable key; never reuse or change one (the name is what saves,
##           wallets and the network carry today)
##   type    TriggerCard.CardType        role   what it is for (see above)
##   equip   Trion budget in a loadout   use    Trion spent each time it goes off
##   time    seconds                     power  damage on top of the attack rating
##   sub     may go in a Sub slot        traits TriggerCard properties
##   note    a line of rules text the traits don't already give
##   short   what a small card says when the whole name doesn't fit
##   price, rarity, pitch   shop triggers only; without a price it is a starter
const TABLE := {
	# Attacker triggers (melee).
	"Kogetsu": { "id": "kogetsu", "type": TriggerCard.CardType.MELEE, "role": ATTACKER,
		"equip": 20, "use": 9, "time": 1.4, "power": 9 },
	"Scorpion": { "id": "scorpion", "type": TriggerCard.CardType.MELEE, "role": ATTACKER,
		"equip": 15, "use": 6, "time": 1.1, "power": 6, "sub": true, "traits": { "flexible": true } },
	"Raygust": { "id": "raygust", "type": TriggerCard.CardType.MELEE, "role": ATTACKER,
		"equip": 15, "use": 6, "time": 1.3, "power": 4, "sub": true, "traits": { "guard": true } },
	# Shooter / gunner bullets.
	"Asteroid": { "id": "asteroid", "type": TriggerCard.CardType.RANGED, "role": SHOOTER,
		"equip": 20, "use": 9, "time": 1.9, "power": 5, "traits": { "attack_range": 5 * HEX } },
	"Viper": { "id": "viper", "type": TriggerCard.CardType.RANGED, "role": SHOOTER,
		"equip": 20, "use": 9, "time": 1.8, "power": 4, "sub": true, "traits": { "attack_range": 5 * HEX, "curved": true } },
	"Hound": { "id": "hound", "type": TriggerCard.CardType.RANGED, "role": SHOOTER,
		"equip": 20, "use": 9, "time": 1.9, "power": 4, "sub": true, "traits": { "attack_range": 6 * HEX, "homing": true } },
	"Lead Bullet": { "id": "lead_bullet", "type": TriggerCard.CardType.RANGED, "role": TRAPPER,
		"equip": 10, "use": 3, "time": 0.9, "sub": true, "traits": { "attack_range": 5 * HEX, "piercing": true, "effect": "weight" } },
	# Sniper rifles.
	"Egret": { "id": "egret", "type": TriggerCard.CardType.RANGED, "role": SNIPER,
		"equip": 20, "use": 12, "time": 2.4, "power": 5, "traits": { "attack_range": 10 * HEX } },
	"Ibis": { "id": "ibis", "type": TriggerCard.CardType.RANGED, "role": SNIPER,
		"equip": 25, "use": 18, "time": 2.8, "power": 6, "traits": { "attack_range": 9 * HEX, "piercing": true, "demolish": true } },
	# Defense / utility. No use cost: Shield and moves already cost their time.
	"Shield": { "id": "shield", "type": TriggerCard.CardType.SHIELD, "role": GUARD,
		"equip": 10, "use": 0, "time": 0.0, "sub": true, "traits": { "full_guard": true } },
	"Bagworm": { "id": "bagworm", "type": TriggerCard.CardType.STEALTH, "role": SCOUT,
		"equip": 10, "use": 6, "time": 0.6, "sub": true, "traits": { "off_radar": true } },
	"Grasshopper": { "id": "grasshopper", "type": TriggerCard.CardType.UTILITY, "role": SCOUT,
		"equip": 15, "use": 0, "time": CityGeometry.JUMP_TIME, "sub": true, "traits": { "jump": true } },
	"Spider": { "id": "spider", "type": TriggerCard.CardType.UTILITY, "role": TRAPPER,
		"equip": 15, "use": 3, "time": 1.2, "sub": true, "traits": { "places": "wire" } },
	# Shop triggers (ShopCatalog): bought with coins, then equipped like any
	# other. Same budget rules; each brings its own trick.
	"Senku": { "id": "senku", "type": TriggerCard.CardType.MELEE, "role": ATTACKER,
		"equip": 20, "use": 12, "time": 1.9, "power": 8, "traits": { "reach": 2.5 * HEX },
		"price": 450, "rarity": TriggerCard.Rarity.EPIC,
		"pitch": "Kogetsu's extending slash: a heavy blade that reaches two buildings' width." },
	"Lightning": { "id": "lightning", "type": TriggerCard.CardType.RANGED, "role": SNIPER,
		"equip": 15, "use": 6, "time": 1.3, "power": 1, "traits": { "attack_range": 9 * HEX },
		"note": "the fastest rifle: light hits, rapid fire",
		"price": 250, "rarity": TriggerCard.Rarity.COMMON,
		"pitch": "A light rifle that fires twice as fast as Egret. Chip enemies down from afar." },
	"Meteora": { "id": "meteora", "type": TriggerCard.CardType.RANGED, "role": SHOOTER,
		"equip": 20, "use": 12, "time": 2.1, "power": 7, "traits": { "attack_range": 4 * HEX, "splash": 2.0 },
		"price": 450, "rarity": TriggerCard.Rarity.EPIC,
		"pitch": "Explosive cubes: the blast also hits everyone standing near the target." },
	"Starmaker": { "id": "starmaker", "type": TriggerCard.CardType.RANGED, "role": SCOUT,
		"equip": 10, "use": 3, "time": 0.7, "sub": true, "traits": { "attack_range": 7 * HEX, "effect": "mark" },
		"price": 300, "rarity": TriggerCard.Rarity.RARE,
		"pitch": "Tracer rounds: a tagged enemy can't hide behind walls, and every hit on it bites deeper." },
	"Tomahawk": { "id": "tomahawk", "type": TriggerCard.CardType.RANGED, "role": SHOOTER,
		"equip": 25, "use": 15, "time": 2.2, "power": 7, "traits": { "attack_range": 5 * HEX, "curved": true, "splash": 2.0 },
		"price": 900, "rarity": TriggerCard.Rarity.LEGENDARY,
		"pitch": "Viper + Meteora: explosive bullets that curve around buildings." },
	"Chameleon": { "id": "chameleon", "type": TriggerCard.CardType.STEALTH, "role": SCOUT,
		"equip": 15, "use": 6, "time": 0.6, "sub": true, "traits": { "invisible": true },
		"price": 600, "rarity": TriggerCard.Rarity.EPIC,
		"pitch": "Optical camouflage: vanish from enemy eyes until you strike." },
	"Thruster": { "id": "thruster", "type": TriggerCard.CardType.UTILITY, "role": SCOUT,
		"equip": 15, "use": 0, "time": 0.0, "sub": true, "traits": { "dash": true },
		"price": 300, "rarity": TriggerCard.Rarity.RARE,
		"pitch": "A Trion jet: dash along the street at 2.5x speed to close in or escape." },
	"Teleporter": { "id": "teleporter", "type": TriggerCard.CardType.UTILITY, "role": SCOUT,
		"equip": 20, "use": 0, "time": CityGeometry.TELEPORT_TIME, "sub": true, "traits": { "teleport": true },
		"price": 600, "rarity": TriggerCard.Rarity.EPIC,
		"pitch": "Blink up to 6 m: through walls, onto rooftops, out of a trap." },
	# Second wave: each asks for a different decision, none is a stronger copy.
	"Gimlet": { "id": "gimlet", "type": TriggerCard.CardType.RANGED, "role": SHOOTER,
		"equip": 25, "use": 15, "time": 2.0, "power": 6, "traits": { "attack_range": 5 * HEX, "piercing": true },
		"price": 600, "rarity": TriggerCard.Rarity.EPIC,
		"pitch": "Two Asteroids spun into a drill: it bores straight through a raised shield." },
	"Salamander": { "id": "salamander", "short": "Salamand.", "type": TriggerCard.CardType.RANGED, "role": SHOOTER,
		"equip": 25, "use": 15, "time": 2.0, "power": 6, "traits": { "attack_range": 6 * HEX, "homing": true, "splash": 2.0 },
		"price": 900, "rarity": TriggerCard.Rarity.LEGENDARY,
		"pitch": "Meteora + Hound: it chases someone running for cover and takes their friends along." },
	"Mantis": { "id": "mantis", "type": TriggerCard.CardType.MELEE, "role": ATTACKER,
		"equip": 20, "use": 9, "time": 1.5, "power": 6, "traits": { "reach": 3.5, "flexible": true },
		"price": 450, "rarity": TriggerCard.Rarity.EPIC,
		"pitch": "Two Scorpions joined into a whip: it bends around a shield from two bodies away." },
	"Kogetsu Spear": { "id": "kogetsu_spear", "short": "Spear", "type": TriggerCard.CardType.MELEE, "role": ATTACKER,
		"equip": 20, "use": 9, "time": 1.4, "power": 7, "traits": { "reach": 2.6, "charge": 3 },
		"price": 300, "rarity": TriggerCard.Rarity.RARE,
		"pitch": "A Kogetsu on a pole. Keep running: it hits hardest on the charge." },
	"Raygust Throw": { "id": "raygust_throw", "short": "Throw", "type": TriggerCard.CardType.RANGED, "role": ATTACKER,
		"equip": 20, "use": 12, "time": 1.8, "power": 5, "traits": { "attack_range": 3 * HEX, "staggers": true },
		"price": 450, "rarity": TriggerCard.Rarity.EPIC,
		"pitch": "Hurl the whole blade: catch someone in the middle of an attack and it never happens." },
	"Mole Claw": { "id": "mole_claw", "type": TriggerCard.CardType.MELEE, "role": ATTACKER,
		"equip": 15, "use": 9, "time": 1.5, "power": 5, "sub": true, "traits": { "reach": 3.0, "burrows": true },
		"price": 300, "rarity": TriggerCard.Rarity.RARE,
		"pitch": "A Scorpion through the ground. Whoever stands still behind a shield finds out." },
	"Raygust Guard": { "id": "raygust_guard", "short": "Guard", "type": TriggerCard.CardType.SHIELD, "role": GUARD,
		"equip": 15, "use": 0, "time": 0.0, "sub": true, "traits": { "wall": true },
		"price": 250, "rarity": TriggerCard.Rarity.COMMON,
		"pitch": "Raygust in shield mode: walk straight at a rifle. Just don't let them get behind you." },
	"Radar Boost": { "id": "radar_boost", "short": "Radar", "type": TriggerCard.CardType.UTILITY, "role": SCOUT,
		"equip": 10, "use": 3, "time": 0.6, "sub": true, "traits": { "sharpens_radar": true },
		"price": 250, "rarity": TriggerCard.Rarity.COMMON,
		"pitch": "Your blips stop lying: know exactly where they are next turn. Finds fake ones out." },
	"Dummy Beacon": { "id": "dummy_beacon", "short": "Beacon", "type": TriggerCard.CardType.UTILITY, "role": SCOUT,
		"equip": 10, "use": 3, "time": 0.8, "sub": true, "traits": { "places": "beacon" },
		"price": 300, "rarity": TriggerCard.Rarity.RARE,
		"pitch": "A box that pretends to be you on their radar. Leave it here and go there." },
	"Switchbox: Blade": { "id": "switchbox_blade", "short": "Switchbox", "type": TriggerCard.CardType.UTILITY, "role": TRAPPER,
		"equip": 15, "use": 6, "time": 1.0, "sub": true, "traits": { "places": "trap" },
		"price": 450, "rarity": TriggerCard.Rarity.EPIC,
		"pitch": "Blades hidden in the street. Guess which way they will come." },
	"Idaten": { "id": "idaten", "type": TriggerCard.CardType.UTILITY, "role": ATTACKER,
		"equip": 25, "use": 18, "time": 0.0, "power": 4, "traits": { "dash": true, "cuts": true, "once": true },
		"price": 900, "rarity": TriggerCard.Rarity.LEGENDARY,
		"pitch": "Dash straight through them, blade out. Shoot with one hand while your feet attack." },
}

## Trion spent per use, by name (cards that cost none are left out). Read from
## TABLE.
static var USE_COST: Dictionary = _use_costs()

static var _basic: Dictionary = {}
static var _catalog: Dictionary = {}


static func get_move_card() -> TriggerCard:
	return _basic_card("Move", TriggerCard.CardType.MOVE, 0.0, false)


## Look: keep watching a point (sets the vision cone and shield arc).
static func get_look_card() -> TriggerCard:
	return _basic_card("Look", TriggerCard.CardType.UTILITY, 0.3, true, "watch")


## Wait: pause a lane (both lanes have it).
static func get_wait_card() -> TriggerCard:
	return _basic_card("Wait", TriggerCard.CardType.UTILITY, 0.0, true, "pause")


static func _basic_card(card_name: String, type: int, time: float, dual: bool, trait_name := "") -> TriggerCard:
	if not _basic.has(card_name):
		var c := TriggerCard.new()
		c.id = card_name.to_lower()
		c.card_name = card_name
		c.action_time = time
		c.card_type = type
		c.is_dual_slot_compatible = dual
		c.free_action = true
		if trait_name != "":
			c.set(trait_name, true)
		_basic[card_name] = c
	return _basic[card_name]


static func make_card(card_name: String, time: float, trion_cost: int, type: int, dual_slot: bool, power: int = 0) -> TriggerCard:
	var c := TriggerCard.new()
	c.card_name = card_name
	c.action_time = time
	c.trion_equip_cost = trion_cost
	c.card_type = type
	c.is_dual_slot_compatible = dual_slot
	c.power = power
	return c


static func _from_row(card_name: String, row: Dictionary) -> TriggerCard:
	var c := make_card(card_name, row["time"], row["equip"], row["type"], row.get("sub", false), row.get("power", 0))
	c.id = row["id"]
	c.role = row["role"]
	c.trion_use_cost = row["use"]
	c.short_name = row.get("short", "")
	c.note = row.get("note", "")
	var traits: Dictionary = row.get("traits", {})
	for key in traits:
		c.set(key, traits[key])
	return c


## The trigger catalog, built once (cards are compared by identity).
static func sample_cards() -> Dictionary:
	if _catalog.is_empty():
		for card_name in TABLE:
			_catalog[card_name] = _from_row(card_name, TABLE[card_name])
	return _catalog


static func _use_costs() -> Dictionary:
	var out := {}
	for card_name in TABLE:
		if int(TABLE[card_name]["use"]) > 0:
			out[card_name] = int(TABLE[card_name]["use"])
	return out


## The names of the triggers every player owns from the start.
static func starter_names() -> Array[String]:
	var out: Array[String] = []
	for card_name in TABLE:
		if not TABLE[card_name].has("price"):
			out.append(card_name)
	return out


## What the shop sells, cheapest first: card name -> {price, rarity, pitch}.
static func shop_rows() -> Dictionary:
	var names: Array = TABLE.keys().filter(func(n: String) -> bool: return TABLE[n].has("price"))
	var order: Array = TABLE.keys()
	names.sort_custom(func(a: String, b: String) -> bool:
		if int(TABLE[a]["price"]) != int(TABLE[b]["price"]):
			return int(TABLE[a]["price"]) < int(TABLE[b]["price"])
		return order.find(a) < order.find(b))
	var out := {}
	for n in names:
		out[n] = { "price": TABLE[n]["price"], "rarity": TABLE[n]["rarity"], "pitch": TABLE[n]["pitch"] }
	return out


## Resolves a card by name (network serialization). Null for unknown names.
static func get_card(card_name: String) -> TriggerCard:
	match card_name:
		"Move":
			return get_move_card()
		"Look":
			return get_look_card()
		"Wait":
			return get_wait_card()
	return sample_cards().get(card_name)


## The card that leaves a `kind` on the street ("wire", "beacon", "trap").
static func placed_by(kind: String) -> TriggerCard:
	for c in sample_cards().values():
		if (c as TriggerCard).places == kind:
			return c
	return null


## Full trigger catalog (the Hangar's available-cards palette).
static func all_cards() -> Array[TriggerCard]:
	var result: Array[TriggerCard] = []
	for c in sample_cards().values():
		result.append(c)
	return result


## Characters have no fixed roles: every one is a blank Trion body the
## player names and builds (triggers + talents). The default squad is three
## starter builds named "Unit 1".."Unit 3", with a talent spread that uses
## the whole pool (Talents.POINTS).
const SQUAD_SIZE := 3

## The name a character gets until the player renames it.
static func default_unit_name(index: int) -> String:
	return "Unit %d" % (index + 1)


## Names of the old fixed roster. Saved squads still using them are renamed
## to the defaults when loaded (SquadStore.migrate_names).
const LEGACY_NAMES: Array[String] = ["Assassin", "Sniper", "Scout"]


static func sample_units() -> Array[UnitData]:
	var c := sample_cards()
	var result: Array[UnitData] = []
	# Starter build 1: blades, stealth to get close, a jump to engage.
	result.append(_make_unit(
		default_unit_name(0),
		[c["Kogetsu"], c["Scorpion"], c["Shield"], c["Bagworm"]],
		[c["Shield"], c["Grasshopper"]],
		[1, 1, 1]
	))
	# Starter build 2: long-range rifles from cover and rooftops.
	result.append(_make_unit(
		default_unit_name(1),
		[c["Egret"], c["Ibis"], c["Shield"], c["Bagworm"]],
		[c["Shield"], c["Grasshopper"]],
		[0, 1, 2]
	))
	# Starter build 3: homing shots, wires, and Lead Bullet to pin targets.
	result.append(_make_unit(
		default_unit_name(2),
		[c["Asteroid"], c["Hound"], c["Shield"], c["Spider"]],
		[c["Shield"], c["Lead Bullet"], c["Grasshopper"]],
		[2, 1, 0]
	))
	return result


## `talents` = [stamina, hp, atk].
static func _make_unit(unit_name: String, main: Array, sub: Array, talents: Array = [0, 0, 0]) -> UnitData:
	var u := UnitData.new()
	u.unit_name = unit_name
	u.main_trigger_slots = _to_cards(main)
	u.sub_trigger_slots = _to_cards(sub)
	u.talent_stamina = int(talents[0])
	u.talent_hp = int(talents[1])
	u.talent_atk = int(talents[2])
	Talents.apply(u)
	return u


static func _to_cards(source: Array) -> Array[TriggerCard]:
	var result: Array[TriggerCard] = []
	for item in source:
		result.append(item as TriggerCard)
	return result
