class_name BotLevels
extends RefCounted
## How good a bot opponent is: easy, normal or hard. A level only changes how
## well BotBrain decides (its `traits`): how soon it attacks, how often, how
## carefully it picks a spot, how reliably it thinks of its Shield and how
## long it remembers. Every level sees the same fogged view a player would,
## and fights with the same Trion, stats and rules.

const EASY := "easy"
const NORMAL := "normal"
const HARD := "hard"
## Weakest first.
const IDS: Array[String] = [EASY, NORMAL, HARD]

## name: shown to the player; pitch: one line for a picker; traits: over
## BotBrain.TRAITS (measured with test/bot_bench.gd, each level against the
## one below).
const LEVELS := {
	EASY: { "name": "Easy", "pitch": "Attacks once a turn, picks its spots loosely and often forgets its Shield.",
		"traits": { "shots": 1, "reaction": 0.8, "guard": 0.4, "aggression": 0.6, "noise": 15.0 } },
	NORMAL: { "name": "Normal", "pitch": "Covers itself, but is slow to attack and leaves openings.",
		"traits": { "shots": 1, "reaction": 1.5, "noise": 10.0 } },
	HARD: { "name": "Hard", "pitch": "Uses every second of the turn. For players who know the cards.",
		"traits": {} },
}


static func is_level(id: Variant) -> bool:
	return id is String and LEVELS.has(id)


## `id` if it is a level, else `fallback`.
static func clean(id: Variant, fallback := EASY) -> String:
	return id if is_level(id) else fallback


static func traits(id: String) -> Dictionary:
	return LEVELS[clean(id, HARD)]["traits"]


static func name_of(id: String) -> String:
	return str(LEVELS[clean(id)]["name"])
