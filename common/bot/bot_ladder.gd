class_name BotLadder
extends RefCounted
## Which bot a player should meet next: everyone starts against an easy one,
## three wins in a row bring a stronger one and two losses in a row a weaker
## one. Rules only, on a small dictionary that is safe as JSON:
##   { level: a BotLevels id, streak: wins in a row (> 0) or losses (< 0) }
## The server keeps one per account (matches where a bot fills the seat);
## PracticeLevel keeps one on the device.

const WINS_UP := 3
const LOSSES_DOWN := 2
## Trophies from which an account without a record starts higher.
const START_NORMAL := 100
const START_HARD := 300


static func fresh(level := BotLevels.EASY) -> Dictionary:
	return { "level": BotLevels.clean(level), "streak": 0 }


## Where an account with this many trophies starts.
static func for_trophies(trophies: int) -> Dictionary:
	if trophies >= START_HARD:
		return fresh(BotLevels.HARD)
	return fresh(BotLevels.NORMAL if trophies >= START_NORMAL else BotLevels.EASY)


## `d` as a well-formed record; anything else becomes `fallback` (or fresh).
static func clean(d: Variant, fallback: Dictionary = {}) -> Dictionary:
	if not (d is Dictionary) or not BotLevels.is_level(d.get("level")):
		return fallback if not fallback.is_empty() else fresh()
	var streak: Variant = d.get("streak", 0)
	return { "level": d["level"], "streak": clampi(int(streak), -LOSSES_DOWN, WINS_UP) if PlanCodec._is_number(streak) else 0 }


## The record after a finished match against a bot of `played` level
## ("win", "loss" or "draw"). A win over a stronger bot than the record's
## moves up to it at once; other levels than the record's own don't count.
static func after(d: Dictionary, played: String, result: String) -> Dictionary:
	var now := BotLevels.IDS.find(str(d["level"]))
	var other := BotLevels.IDS.find(played)
	if other != now:
		return fresh(played) if other > now and result == "win" else d.duplicate()
	var streak := int(d["streak"])
	match result:
		"win":
			streak = maxi(streak, 0) + 1
		"loss":
			streak = mini(streak, 0) - 1
		_:
			streak = 0
	if streak >= WINS_UP:
		return fresh(BotLevels.IDS[mini(now + 1, BotLevels.IDS.size() - 1)])
	if streak <= -LOSSES_DOWN:
		return fresh(BotLevels.IDS[maxi(now - 1, 0)])
	return { "level": d["level"], "streak": streak }
