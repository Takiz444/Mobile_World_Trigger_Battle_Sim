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

## How rare a shop trigger is: how unusual its trick, never how strong.
enum Rarity { COMMON, RARE, EPIC, LEGENDARY }

## Stable key (TriggerLibrary.TABLE); the name is only what players read.
@export var id: String = ""
@export var card_name: String = ""
## What a small card says when the name doesn't fit ("" = its first word).
@export var short_name: String = ""
## What it is for (TriggerLibrary.ATTACKER ...).
@export var role: String = ""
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
## Homing bullets (Hound): they still land on a target that was a clear shot
## within the last TurnEngine.HOMING_SECONDS.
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
## Shield: held standing still it covers all round (Full Guard).
@export var full_guard: bool = false
## Radar camouflage (Bagworm): off enemy radar until you attack.
@export var off_radar: bool = false
## Raygust Guard: a stronger shield, in front only, also on the move.
@export var wall: bool = false
## Leaves something on a street spot: "wire" (Spider), "beacon" (Dummy
## Beacon) or "trap" (Switchbox: Blade).
@export var places: String = ""
## Radar Boost: sharpens the squad's radar for TurnEngine.RADAR_SECONDS.
@export var sharpens_radar: bool = false
## Kogetsu Spear: this much more power when its user is moving as it lands.
@export var charge: int = 0
## Raygust Throw: a hit no shield stops ends the attack being wound up.
@export var staggers: bool = false
## Mole Claw: comes up under any shield, but only finds someone standing still.
@export var burrows: bool = false
## Idaten: a dash in one straight line that cuts whoever stands near it.
@export var cuts: bool = false
## Can be planned only once a turn.
@export var once: bool = false
## Look: turns to a point and keeps facing it.
@export var watch: bool = false
## Wait: pauses its lane.
@export var pause: bool = false
## Basic action every character has (Move, Look, Wait).
@export var free_action: bool = false
## Rules text on top of what the traits say.
@export var note: String = ""


## How far this card strikes in melee (metres).
func melee_reach() -> float:
	return reach if reach > 0.0 else TurnEngine.MELEE_RANGE


## How far this card dashes (metres).
func dash_range() -> float:
	return CityGeometry.CUT_RANGE if cuts else CityGeometry.DASH_RANGE


## Whether this card goes to a picked spot in one leap (Grasshopper,
## Teleporter) rather than along a walked route.
func is_leap() -> bool:
	return jump or teleport


## Whether this card is used on a spot of the street (Look, Spider).
func takes_spot() -> bool:
	return watch or places != ""


## What to tap next, for a card that still needs a spot.
func aim_text(who: String) -> String:
	if watch:
		return "Tap the spot %s should keep watching." % who
	if places != "":
		return "Tap a street spot within %.0f m to set %s there." % [TurnEngine.PLACE_RANGE, card_name]
	if jump:
		return "Tap the street or a roof within %.1f m to jump there." % CityGeometry.JUMP_RANGE
	if teleport:
		return "Tap the street or a roof within %.0f m to blink there." % CityGeometry.TELEPORT_RANGE
	if dash:
		return "Tap a street spot within %.0f m to dash there." % dash_range()
	if card_type == CardType.MOVE:
		return "Tap the street or a roof to send %s there (tap a building again for lower floors)." % who
	return "Tap an enemy to target with %s." % card_name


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
		parts.append("homing: still hits if you had a clear shot in the last %.0f s" % TurnEngine.HOMING_SECONDS)
	if curved:
		parts.append("curved: shoots around buildings at targets your team sees")
	if piercing:
		parts.append("pierces shields (a Full Guard still stops a little)")
	if demolish:
		parts.append("blasts through buildings and brings them down")
	if flexible:
		parts.append("strikes around shields")
	if guard:
		parts.append("front shield up while swinging")
	if jump:
		parts.append("jump up to %.1f m, onto rooftops" % CityGeometry.JUMP_RANGE)
	if effect == "weight":
		parts.append("weighs the target down: no moving for %.1f s and its shields stop half; can't be repeated for %.1f s after" % [TurnEngine.WEIGHT_SECONDS, TurnEngine.STEADY_SECONDS])
	if effect == "mark":
		parts.append("marks the target for %.0f s: your team sees it through walls and every hit on it does %d more" % [TurnEngine.MARK_SECONDS, roundi(TurnEngine.MARK_POWER * TurnEngine.DAMAGE_SCALE)])
	if reach > 0.0:
		parts.append("long reach: slashes up to %.1f m away" % reach)
	if splash > 0.0:
		parts.append("explodes: enemies within %.1f m of the target take half damage" % splash)
	if invisible:
		parts.append("invisible to enemy eyes until you attack, raise a shield or they come within %.1f m (radar still shows you)" % Visibility.CLOAK_REVEAL_RANGE)
	if charge > 0:
		parts.append("+%d damage if you are moving when it lands" % roundi(charge * TurnEngine.DAMAGE_SCALE))
	if staggers:
		parts.append("a hit no shield stops knocks the target out of the attack it is winding up")
	if burrows:
		parts.append("comes up from below: ignores every shield, but only finds a target standing still")
	if cuts:
		parts.append("dash up to %.0f m in a straight line at %.0fx speed, past people: every enemy next to the line is cut" % [CityGeometry.CUT_RANGE, CityGeometry.CUT_BOOST])
	elif dash:
		parts.append("dash along the street at %.1fx speed, up to %.0f m" % [CityGeometry.DASH_BOOST, CityGeometry.DASH_RANGE])
	if teleport:
		parts.append("blink to a spot up to %.1f m away, through walls, onto roofs" % CityGeometry.TELEPORT_RANGE)
	if full_guard:
		parts.append("hold as long as you like; standing still = Full Guard all round")
	if wall:
		parts.append("stops %.0f%% more than Shield, also on the move, but only ever in front" % ((TurnEngine.WALL_MULT - 1.0) * 100.0))
	if sharpens_radar:
		parts.append("for %.0f s your squad's radar is exact (%.1f m) and sees through beacons; it doesn't find Bagworm" % [TurnEngine.RADAR_SECONDS, Visibility.PING_SHARP])
	if off_radar:
		parts.append("hidden from radar until you attack (this turn)")
	if places == "wire":
		parts.append("string a wire up to %.0f m away: the first enemy to run into it is stopped for %.0f s; your team shields better on it" % [TurnEngine.SPIDER_RANGE, TurnEngine.TRIP_SECONDS])
	if places == "beacon":
		parts.append("set it up to %.0f m away: while enemies can't see you, their radar shows you there; it breaks when they see it" % TurnEngine.PLACE_RANGE)
	if places == "trap":
		parts.append("hide it up to %.0f m away: the first enemy to walk past takes %d, shield or not; a rival using Look can spot it; %d at a time" % [TurnEngine.PLACE_RANGE, TurnEngine.TRAP_DAMAGE, TurnEngine.MAX_TRAPS])
	if once:
		parts.append("once a turn")
	if watch:
		parts.append("keep watching a point, even while moving")
	if pause:
		parts.append("pause this lane")
	if note != "":
		parts.append(note)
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
