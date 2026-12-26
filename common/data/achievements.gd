class_name Achievements
extends RefCounted
## Profile badges. Shared: the server decides which ones a player has earned
## (at the end of each recorded match), the client draws them from the same
## list. Two kinds:
##   progress  a running total reaching `goal` (`stat` names the total, see
##             totals()); can be earned at any time, so accounts from before
##             badges get theirs when they load
##   feat      something done in one match (`feat` names the check in
##             feats()); earned only at the end of that match
## Ids are stored in accounts (account["badges"]: id -> unix time earned), so
## never rename one; retire it by leaving it out of BADGES.

const TIERS: Array[String] = ["bronze", "silver", "gold"]

const BADGES: Array[Dictionary] = [
	{ "id": "first_sortie", "name": "First Sortie", "tier": "bronze", "stat": "any_played", "goal": 1,
		"desc": "Finish your first match." },
	{ "id": "first_win", "name": "First Victory", "tier": "bronze", "stat": "any_wins", "goal": 1,
		"desc": "Win a match." },
	{ "id": "ranked_debut", "name": "Ranked Debut", "tier": "bronze", "stat": "ranked_wins", "goal": 1,
		"desc": "Win a ranked match." },
	{ "id": "trion_breaker", "name": "Trion Breaker", "tier": "bronze", "stat": "takedowns", "goal": 10,
		"desc": "Force 10 bail-outs." },
	{ "id": "last_stand", "name": "Last Stand", "tier": "bronze", "feat": "last_stand",
		"desc": "Win a fight with only one character left standing." },
	{ "id": "veteran", "name": "Veteran", "tier": "silver", "stat": "played", "goal": 25,
		"desc": "Finish 25 matches." },
	{ "id": "hot_streak", "name": "Hot Streak", "tier": "silver", "stat": "best_streak", "goal": 3,
		"desc": "Win 3 matches in a row." },
	{ "id": "full_arsenal", "name": "Full Arsenal", "tier": "silver", "stat": "triggers_used", "goal": 8,
		"desc": "Use 8 different triggers in battle." },
	{ "id": "b_rank", "name": "B-Rank", "tier": "silver", "stat": "best_trophies", "goal": 300,
		"desc": "Reach 300 trophies." },
	{ "id": "flawless", "name": "Flawless", "tier": "silver", "feat": "flawless",
		"desc": "Win a fight with your whole squad standing." },
	{ "id": "blitz", "name": "Blitz", "tier": "silver", "feat": "blitz",
		"desc": "Eliminate the enemy squad within 4 turns." },
	{ "id": "centurion", "name": "Centurion", "tier": "gold", "stat": "played", "goal": 100,
		"desc": "Finish 100 matches." },
	{ "id": "unstoppable", "name": "Unstoppable", "tier": "gold", "stat": "best_streak", "goal": 7,
		"desc": "Win 7 matches in a row." },
	{ "id": "ace_striker", "name": "Ace Striker", "tier": "gold", "stat": "takedowns", "goal": 100,
		"desc": "Force 100 bail-outs." },
	{ "id": "a_rank", "name": "A-Rank", "tier": "gold", "stat": "best_trophies", "goal": 1800,
		"desc": "Reach 1800 trophies." },
	{ "id": "one_man_squad", "name": "One-Man Squad", "tier": "gold", "feat": "one_man_squad",
		"desc": "Have one character force 3 bail-outs in a single match." },
]

## A feat's turn limit (blitz).
const BLITZ_TURNS := 4


static func get_def(id: String) -> Dictionary:
	for b in BADGES:
		if b["id"] == id:
			return b
	return {}


## The totals progress badges read, from an account record (server shape:
## stats, wins, best_trophies, move_counts).
static func totals(acc: Dictionary) -> Dictionary:
	var st: Dictionary = acc.get("stats", {}) if acc.get("stats") is Dictionary else {}
	var moves: Dictionary = acc.get("move_counts", {}) if acc.get("move_counts") is Dictionary else {}
	var triggers := 0
	for card in moves:
		if TriggerLibrary.get_card(str(card)) != null and int(moves[card]) > 0:
			triggers += 1
	return {
		"played": int(st.get("played", 0)),
		"wins": int(st.get("wins", 0)),
		# With the matches against online bots; every other total leaves them out.
		"any_played": int(st.get("played", 0)) + int(st.get("bot_played", 0)),
		"any_wins": int(st.get("wins", 0)) + int(st.get("bot_wins", 0)),
		"best_streak": int(st.get("best_streak", 0)),
		"takedowns": int(st.get("takedowns", 0)),
		"ranked_wins": int(acc.get("wins", 0)),
		"best_trophies": int(acc.get("best_trophies", 0)),
		"triggers_used": triggers,
	}


## Which feats one finished match shows. `m`: {result ("win"/"loss"/"draw"),
## reason, turns, standing (own characters left), squad_size, best_takedowns
## (most bail-outs by one own character)}.
static func feats(m: Dictionary) -> Dictionary:
	var won := str(m.get("result", "")) == "win"
	# A surrender or a walk-away is a win, but not a fight won.
	var fought := str(m.get("reason", "")) in ["elimination", "turn_cap"]
	var standing := int(m.get("standing", 0))
	return {
		"flawless": won and fought and standing > 0 and standing >= int(m.get("squad_size", 0)),
		"last_stand": won and fought and standing == 1 and int(m.get("squad_size", 0)) > 1,
		"blitz": won and str(m.get("reason", "")) == "elimination" and int(m.get("turns", 99)) <= BLITZ_TURNS,
		"one_man_squad": int(m.get("best_takedowns", 0)) >= 3,
	}


## Ids of badges earned now and not in `have` (id -> earned time). `fight`
## is a feats() input for the match that just ended, or {} for none.
static func newly_earned(acc: Dictionary, have: Dictionary, fight: Dictionary = {}) -> Array[String]:
	var t := totals(acc)
	var f := feats(fight) if not fight.is_empty() else {}
	var out: Array[String] = []
	for b in BADGES:
		if have.has(b["id"]):
			continue
		if b.has("stat") and int(t.get(b["stat"], 0)) >= int(b["goal"]):
			out.append(b["id"])
		elif b.has("feat") and bool(f.get(b["feat"], false)):
			out.append(b["id"])
	return out


## Every badge in display order with the player's standing:
## [{id, earned, earned_at, progress, goal}]. Feats are 0 or 1 of 1.
static func board(acc: Dictionary, have: Dictionary) -> Array:
	var t := totals(acc)
	var out: Array = []
	for b in BADGES:
		var earned := have.has(b["id"])
		var goal := int(b.get("goal", 1))
		var progress := goal if earned else (mini(int(t.get(b["stat"], 0)), goal) if b.has("stat") else 0)
		out.append({ "id": b["id"], "earned": earned, "earned_at": float(have.get(b["id"], 0.0)),
			"progress": progress, "goal": goal })
	return out
