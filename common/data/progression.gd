class_name Progression
extends RefCounted
## Agent Level: what matches add up to. Pure rules shared by the server (which
## holds the truth in account["progress"] and grants XP once per match) and
## the client (which draws it).
##
## Every level pays coins; some also bring a free pick from the Shop or a new
## title. A level never makes a character stronger: triggers picked here can
## be bought with coins too, and talents, Trion and damage don't know levels.
##
## A record: { xp: lifetime total, day, capped: matches counted toward
## CAPPED_DAILY on `day`, first_win_day, grants: {match key: summary} }

const MAX_LEVEL := 50
## XP from level 1 to 2, and how much more each next level needs.
const LEVEL_BASE := 100
const LEVEL_STEP := 20

const XP_WIN := 60
const XP_DRAW := 40
const XP_LOSS := 30
## Per bail-out your squad forced, for at most BAILOUTS_MAX of them.
const XP_BAILOUT := 5
const BAILOUTS_MAX := 3
## The first win of a UTC day against a player or an online bot.
const XP_FIRST_WIN := 100
const XP_TUTORIAL := 100
## Share of the XP a match against an online bot, or a practice match played
## without the server, is worth.
const SHARE_BOT := 0.6
const SHARE_PRACTICE := 0.3
## Online bot and friendly matches give XP at most this many times a day.
const CAPPED_DAILY := 20

const COINS_PER_LEVEL := 50
## Level -> kind of Shop item to pick for free.
const PICKS := { 3: "trigger", 5: "icon", 6: "trigger", 10: "trigger", 15: "icon", 20: "skin", 30: "skin", 40: "skin" }
## Paid instead of a pick when there is nothing left to pick.
const PICK_COINS := 250
const KIND_NAMES := { "trigger": "trigger", "icon": "profile icon", "skin": "character skin" }
## Level -> title worn from then on.
const TITLES := { 1: "Trainee", 4: "C-Rank Agent", 8: "B-Rank Agent", 13: "Squad Captain", 18: "A-Rank Agent",
	25: "Ace Agent", 35: "Commander", 50: "Border Legend" }
## Match summaries kept per account (for result screens opened again).
const GRANTS_MAX := 30


# --- Levels -----------------------------------------------------------------------

## XP from `level` to the next one (0 at the top).
static func need(level: int) -> int:
	return LEVEL_BASE + LEVEL_STEP * (level - 1) if level < MAX_LEVEL else 0


## Where `xp` in total stands: {level, into, need}.
static func at(xp: int) -> Dictionary:
	var level := 1
	var left := maxi(xp, 0)
	while level < MAX_LEVEL and left >= need(level):
		left -= need(level)
		level += 1
	return { "level": level, "into": left if level < MAX_LEVEL else 0, "need": need(level) }


static func title(level: int) -> String:
	var out := ""
	for l in TITLES:
		if level >= int(l):
			out = str(TITLES[l])
	return out


## What reaching `level` brings, as short lines for the player.
static func rewards_of(level: int) -> Array[String]:
	var out: Array[String] = ["+%d coins" % COINS_PER_LEVEL]
	if PICKS.has(level):
		out.append("Free %s (your pick)" % KIND_NAMES[PICKS[level]])
	if TITLES.has(level):
		out.append("Title: %s" % TITLES[level])
	return out


## The next level after `level` that brings more than coins, or 0.
static func next_special(level: int) -> int:
	for l in range(level + 1, MAX_LEVEL + 1):
		if PICKS.has(l) or TITLES.has(l):
			return l
	return 0


# --- The record (server) ------------------------------------------------------------

static func fresh() -> Dictionary:
	return { "xp": 0, "day": "", "capped": 0, "first_win_day": "", "grants": {} }


## `d` as a well-formed record; anything else is a new player's.
static func clean(d: Variant) -> Dictionary:
	var p := fresh()
	if not (d is Dictionary):
		return p
	p["xp"] = maxi(0, int(d["xp"])) if PlanCodec._is_number(d.get("xp")) else 0
	p["day"] = str(d.get("day", ""))
	p["capped"] = maxi(0, int(d["capped"])) if PlanCodec._is_number(d.get("capped")) else 0
	p["first_win_day"] = str(d.get("first_win_day", ""))
	if d.get("grants") is Dictionary:
		for key in d["grants"]:
			if d["grants"][key] is Dictionary:
				p["grants"][str(key)] = d["grants"][key]
	return p


## What the owner's client is shown.
static func view(p: Dictionary, today: String) -> Dictionary:
	var out := at(int(p["xp"]))
	out["xp"] = int(p["xp"])
	out["first_win_ready"] = str(p["first_win_day"]) != today
	return out


## XP lines of a match: [[text, xp]]. `kind` is "player", "friend", "bot" or
## "practice".
static func match_lines(kind: String, result: String, bailouts: int, first_win: bool) -> Array:
	var share: float = { "bot": SHARE_BOT, "practice": SHARE_PRACTICE }.get(kind, 1.0)
	var base: int = { "win": XP_WIN, "draw": XP_DRAW }.get(result, XP_LOSS)
	var lines: Array = [[{ "win": "Victory", "draw": "Draw" }.get(result, "Good fight"), roundi(base * share)]]
	var outs := clampi(bailouts, 0, BAILOUTS_MAX)
	if outs > 0:
		lines.append(["%d bail-out%s" % [outs, "" if outs == 1 else "s"], roundi(outs * XP_BAILOUT * share)])
	if first_win:
		lines.append(["First win today", XP_FIRST_WIN])
	return lines


## Adds a finished match to `p`, once per `key`. Returns its summary
## {xp, lines, from, to, levels: levels reached}, or {} if it was counted
## already. {xp: 0, note} when the daily limit is reached.
static func add_match(p: Dictionary, key: String, kind: String, result: String, bailouts: int, today: String) -> Dictionary:
	if (p["grants"] as Dictionary).has(key):
		return {}
	if kind == "bot" or kind == "friend":
		if str(p["day"]) != today:
			p["day"] = today
			p["capped"] = 0
		if int(p["capped"]) >= CAPPED_DAILY:
			return _grant(p, key, [], "Daily XP from bots and friends used up.")
		p["capped"] = int(p["capped"]) + 1
	var first := result == "win" and kind != "practice" and str(p["first_win_day"]) != today
	if first:
		p["first_win_day"] = today
	return _grant(p, key, match_lines(kind, result, bailouts, first), "")


## The tutorial's XP, once.
static func add_tutorial(p: Dictionary) -> Dictionary:
	return {} if (p["grants"] as Dictionary).has("tutorial") else _grant(p, "tutorial", [["Tutorial", XP_TUTORIAL]], "")


static func _grant(p: Dictionary, key: String, lines: Array, note: String) -> Dictionary:
	var from := at(int(p["xp"]))
	var sum := 0
	for l in lines:
		sum += int(l[1])
	p["xp"] = int(p["xp"]) + sum
	var to := at(int(p["xp"]))
	var out := { "xp": sum, "lines": lines, "from": from, "to": to,
		"levels": range(int(from["level"]) + 1, int(to["level"]) + 1), "note": note }
	var grants: Dictionary = p["grants"]
	grants[key] = out
	while grants.size() > GRANTS_MAX:
		# The tutorial pays once ever, so its mark stays.
		var oldest: Array = grants.keys().filter(func(k: String) -> bool: return k != "tutorial")
		grants.erase(oldest[0])
	return out


## `d` (a view) as the client keeps it.
static func clean_view(d: Variant) -> Dictionary:
	var xp := maxi(0, int(d["xp"])) if d is Dictionary and PlanCodec._is_number(d.get("xp")) else 0
	var out := at(xp)
	out["xp"] = xp
	out["first_win_ready"] = d is Dictionary and d.get("first_win_ready") == true
	return out
