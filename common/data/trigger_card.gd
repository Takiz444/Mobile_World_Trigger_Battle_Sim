class_name TriggerCard
extends Resource
## One Trigger (weapon / utility) or basic action card.
##
## Deck-building uses the Trion equip cost (GDD section 6). In battle every
## action takes time instead of Action Tokens: `action_time` seconds of the
## character's 5-second turn (shorter with Stamina, see Talents). Move and
## Jump take as long as the route; Shield and Wait last as long as the player
## chooses.

enum CardType { MOVE, MELEE, RANGED, SHIELD, UTILITY, STEALTH }

@export var card_name: String = ""
## Deck-building Trion budget cost (loadout weight).
@export var trion_equip_cost: int = 0
## Trion the body spends each time this trigger goes off in battle (the same
## pool that hits drain; see TurnEngine.spend). A character can't spend its
## last point: an action it can't afford fizzles.
@export var trion_use_cost: int = 0
## Seconds the action takes, before Stamina (0 = depends on route / hold).
@export var action_time: float = 1.0
## Base combat damage contributed by this card (added to attack_rating).
@export var power: int = 0
## Whether this card may be equipped in a Sub (off-hand) slot.
@export var is_dual_slot_compatible: bool = false
@export var card_icon: Texture2D

## Classification for lanes and trigger rules.
@export var card_type: CardType = CardType.UTILITY

# --- Trigger traits -----------------------------------------------------------
## Attack reach in metres (melee strikes at MELEE_RANGE).
@export var attack_range: float = 1.8
## Homing bullets (Hound).
@export var homing: bool = false
## Curved trajectories (Viper): shoot around buildings at a target the team sees.
@export var curved: bool = false
## Piercing (Ibis, Lead Bullet): ignores Shields; Full Guard only halves it.
@export var piercing: bool = false
## Demolishing (Ibis): a shot blocked by buildings blasts through them and
## brings each one down entirely (towers and other sealed solids still block).
@export var demolish: bool = false
## Flexible blade (Scorpion): strikes around shields (only Full Guard holds).
@export var flexible: bool = false
## Blade-shield (Raygust): a front shield is up while swinging.
@export var guard: bool = false
## Jump (Grasshopper): a fast leap onto the street or a roof.
@export var jump: bool = false
## Bonus hit chance (unused: attacks never miss).
@export var accuracy_bonus: float = 0.0
## Special on-hit effect: "weight" (Lead Bullet) roots the target; "mark"
## (Starmaker) tags it so the shooter's team sees it through walls.
@export var effect: String = ""
## Melee reach in metres (Senku: a blade extended by Trion). 0 = the
## standard TurnEngine.MELEE_RANGE.
@export var reach: float = 0.0
## Explosive (Meteora, Tomahawk): other enemies within this many metres of
## the target, on its level, take half a hit from the blast. 0 = none.
@export var splash: float = 0.0
## Optical camouflage (Chameleon): unseen by enemy eyes until they stand
## right next to you or you attack (radar still shows you).
@export var invisible: bool = false
## Dash (Thruster): a street move at CityGeometry.DASH_BOOST x walking
## speed, up to CityGeometry.DASH_RANGE metres.
@export var dash: bool = false
## Teleport (Teleporter): vanish and reappear at a spot within
## CityGeometry.TELEPORT_RANGE, walls in between or not.
@export var teleport: bool = false
## Basic action every character has (Move, Look, Wait).
@export var free_action: bool = false


## How far this card strikes in melee (metres).
func melee_reach() -> float:
	return reach if reach > 0.0 else TurnEngine.MELEE_RANGE


## Whether this card goes to a picked spot in one leap (Grasshopper,
## Teleporter) rather than along a walked route.
func is_leap() -> bool:
	return jump or teleport


## Human-readable summary for tooltips.
func describe() -> String:
	var dual := " (sub)" if is_dual_slot_compatible else ""
	var timing := "%.1f s" % action_time if action_time > 0.0 else "time varies"
	var text := "%s%s\n%s · %s" % [card_name, dual, _type_name(card_type), timing]
	if power > 0:
		text += " · Power %d" % power
	if card_type == CardType.RANGED:
		text += " · Range %.0f m" % attack_range
	if trion_equip_cost > 0:
		text += " · Trion %d" % trion_equip_cost
	if trion_use_cost > 0:
		text += " · Uses %d Trion" % trion_use_cost
	var traits := trait_text()
	if traits != "":
		text += "\n" + traits
	return text


## One-line description of this trigger's special behaviour.
func trait_text() -> String:
	var parts: Array[String] = []
	if homing:
		parts.append("homing bullets")
	if curved:
		parts.append("curved: shoots around buildings at targets your team sees")
	if piercing:
		parts.append("pierces shields")
	if demolish:
		parts.append("blasts through buildings and brings them down")
	if flexible:
		parts.append("strikes around shields")
	if guard:
		parts.append("front shield up while swinging")
	if jump:
		parts.append("jump up to %.1f m, onto rooftops" % CityGeometry.JUMP_RANGE)
	if effect == "weight":
		parts.append("weighs the target down: no moving for %.0f s" % TurnEngine.WEIGHT_SECONDS)
	if effect == "mark":
		parts.append("marks the target: your team sees it through walls for %.0f s" % TurnEngine.MARK_SECONDS)
	if reach > 0.0:
		parts.append("long reach: slashes up to %.1f m away" % reach)
	if splash > 0.0:
		parts.append("explodes: enemies within %.1f m of the target take half damage" % splash)
	if invisible:
		parts.append("invisible to enemy eyes until you attack or they come within %.1f m (radar still shows you)" % Visibility.CLOAK_REVEAL_RANGE)
	if dash:
		parts.append("dash along the street at %.1fx speed, up to %.0f m" % [CityGeometry.DASH_BOOST, CityGeometry.DASH_RANGE])
	if teleport:
		parts.append("blink to a spot up to %.1f m away, through walls, onto roofs" % CityGeometry.TELEPORT_RANGE)
	match card_name:
		"Shield":
			parts.append("hold as long as you like; standing still = Full Guard all round")
		"Bagworm":
			parts.append("hidden from radar until you attack (this turn)")
		"Lightning":
			parts.append("the fastest rifle: light hits, rapid fire")
		"Spider":
			parts.append("string a wire up to %.0f m away: your team gets +defense on it" % TurnEngine.SPIDER_RANGE)
		"Look":
			parts.append("keep watching a point, even while moving")
		"Wait":
			parts.append("pause this lane")
	return " · ".join(parts)


static func _type_name(t: int) -> String:
	match t:
		CardType.MOVE:
			return "Move"
		CardType.MELEE:
			return "Melee"
		CardType.RANGED:
			return "Ranged"
		CardType.SHIELD:
			return "Shield"
		CardType.UTILITY:
			return "Utility"
		CardType.STEALTH:
			return "Stealth"
	return "?"
