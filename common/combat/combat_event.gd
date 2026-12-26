class_name CombatEvent
extends RefCounted
## One entry in the deterministic resolution log (for replay and the log).
## `time` is seconds into the turn (0..TurnEngine.TURN_SECONDS).

enum Phase { STATE, MOVEMENT, DEFENSE, ATTACK, RESOLUTION }

# What happened, for effects, sounds and other front ends. The message is for
# reading only: nothing may work anything out from its words.
const LOOK := "look"              # turns to watch a spot
const STEALTH := "stealth"        # Bagworm on
const CLOAK := "cloak"            # Chameleon on
const PLACE := "place"            # something left on the street (Spider)
const SPEND := "spend"            # `damage` = Trion spent on `card`
const NO_TRION := "no_trion"      # too low on Trion: it fizzles
const NO_SPOT := "no_spot"        # can't be placed there
const MOVE := "move"
const LEAP := "leap"              # a move with `card`: jump, blink, dash
const BLOCKED := "blocked"        # waits, lands, or has its move called off
const REVEAL := "reveal"          # drops out of hiding by attacking
const HIT := "hit"                # `card` lands; `stopped` = what shields took
const TAG := "tag"                # lands with an effect instead of damage
const SPLASH := "splash"          # caught in the blast of someone else's hit
const MISS := "miss"              # no target, no shot, out of reach
const BLAST := "blast"            # brings a building down
const WEIGHT := "weight"          # weighed down (Lead Bullet)
const STEADY := "steady"          # a second weight too soon: no effect
const TRAP := "trap"              # walks into a Switchbox: Blade
const RADAR := "radar"            # sharpens the squad's radar
const FOUND := "found"            # a beacon or trap is found out
const STAGGER := "stagger"        # loses the attack it was winding up
const TRIP := "trip"              # runs into a Spider wire
const MARK := "mark"              # marked (Starmaker)
const DAMAGE := "damage"          # a hit applied
const BAIL := "bail"              # out of Trion

var time: float
var phase: int
var actor: UnitState
var target: UnitState
var message: String
var damage: int = 0
var kind := ""
## The card the event is about. Only set when the message names it too, so it
## tells a player nothing more than the text does.
var card: TriggerCard
## Damage the target's shields took off a hit.
var stopped: int = 0


func _init(p_time: float, p_phase: int, p_message: String, p_actor: UnitState = null, p_target: UnitState = null, p_damage: int = 0) -> void:
	time = p_time
	phase = p_phase
	message = p_message
	actor = p_actor
	target = p_target
	damage = p_damage


## Fills in what the event is about: `CombatEvent.new(...).of(HIT, card)`.
func of(p_kind: String, p_card: TriggerCard = null, p_stopped: int = 0) -> CombatEvent:
	kind = p_kind
	card = p_card
	stopped = p_stopped
	return self


func summary() -> String:
	return "[%.1fs] %s" % [time, message]
