class_name Wallet
extends RefCounted
## The player's coins and what they bought.
##
## The truth lives on the server, in the player's account (MatchServer:
## POST /account/wallet, /shop/buy, /shop/wear, /account/reward). Matches the
## server runs pay there directly; practice matches claim a capped reward.
## This class is two things:
##
##   1. The rules, as static functions on a wallet dictionary, run by both
##      the server (on the account) and the client (on its copy):
##        { coins, owned: [item ids], icon, earned, picks: {kind: free
##          picks left, from levels (Progression)} }
##      plus, server-side only, `rewards` (match key -> coins paid, so a
##      match pays once) and the practice-claim counter.
##   2. The device's copy for the UI (static vars, like SquadStore: no
##      Autoload), refreshed from the server by WalletClient and cached to
##      user://wallet.json (+ localStorage on Web) so the Shop opens at once.
##      Spending always goes through the server; the copy never mints coins.

const PATH := "user://wallet.json"
const WEB_KEY := "trion_tactics_wallet"
## Match keys remembered per account (a match shown twice pays once).
const REWARDS_MAX := 60
## Practice / arena matches (not run by the server) pay at most this many
## times per UTC day; the tutorial pays once per account.
const PRACTICE_DAILY := 10
## Friendly rooms and matches against an online bot together pay at most this
## many times per UTC day, and so do ranked matches the rival quit before
## MIN_TURNS.
const FRIENDLY_DAILY := 10
## Turns a match must last before quitting it still pays (friendly rooms
## need them however they end).
const MIN_TURNS := 3

## Tests set this false so they never read or write the player's save.
static var persist := true
static var coins := 0
static var owned: Array[String] = []
static var icon := ""
static var earned := 0
static var picks := {}
## The player's Agent Level (Progression.view), sent along with the wallet.
static var progress := Progression.clean_view(null)
## Its ladder standing {trophies, best_trophies, arena}, {} until the server told.
static var rank := {}
## Whether the copy has been confirmed by the server this session.
static var synced := false
static var _loaded := false

## Change listeners: callables taking no arguments.
static var _listeners: Array[Callable] = []


# --- Rules (shared by server and client) ------------------------------------------

## A new player's wallet: the starting coins, nothing bought.
static func fresh() -> Dictionary:
	return { "coins": ShopCatalog.STARTING_COINS, "owned": [], "icon": ShopCatalog.DEFAULT_ICON, "earned": 0,
		"rewards": {}, "practice_day": "", "practice_count": 0,
		"friendly_day": "", "friendly_count": 0, "tutorial_paid": false, "picks": {} }


## `d` as a well-formed wallet: drops anything malformed or no longer for
## sale, never negative. Anything that isn't a wallet becomes fresh().
static func clean(d: Variant) -> Dictionary:
	if not (d is Dictionary) or not PlanCodec._is_number(d.get("coins")):
		return fresh()
	var w := fresh()
	w["coins"] = maxi(0, int(d["coins"]))
	w["earned"] = maxi(0, int(d["earned"])) if PlanCodec._is_number(d.get("earned")) else 0
	var list: Array = []
	for id in (d.get("owned") if d.get("owned") is Array else []):
		if id is String and not ShopCatalog.item(id).is_empty() and not list.has(id):
			list.append(id)
	w["owned"] = list
	var worn: Variant = d.get("icon", "")
	w["icon"] = worn if worn is String and (worn == ShopCatalog.DEFAULT_ICON or list.has(ShopCatalog.icon_id(worn))) \
		else ShopCatalog.DEFAULT_ICON
	var rewards := {}
	if d.get("rewards") is Dictionary:
		for k in d["rewards"]:
			if PlanCodec._is_number(d["rewards"][k]):
				rewards[str(k)] = int(d["rewards"][k])
	w["rewards"] = rewards
	w["practice_day"] = str(d.get("practice_day", ""))
	w["practice_count"] = maxi(0, int(d["practice_count"])) if PlanCodec._is_number(d.get("practice_count")) else 0
	w["friendly_day"] = str(d.get("friendly_day", ""))
	w["friendly_count"] = maxi(0, int(d["friendly_count"])) if PlanCodec._is_number(d.get("friendly_count")) else 0
	w["tutorial_paid"] = d.get("tutorial_paid") == true
	if d.get("picks") is Dictionary:
		for kind in d["picks"]:
			if Progression.KIND_NAMES.has(kind) and PlanCodec._is_number(d["picks"][kind]) and int(d["picks"][kind]) > 0:
				w["picks"][kind] = int(d["picks"][kind])
	return w


## What the owner's client is shown (no server bookkeeping).
static func view(w: Dictionary, today := "") -> Dictionary:
	var used := int(w.get("practice_count", 0)) if str(w.get("practice_day", "")) == today else 0
	return { "coins": int(w["coins"]), "owned": (w["owned"] as Array).duplicate(), "icon": str(w["icon"]),
		"earned": int(w["earned"]), "practice_left": maxi(0, PRACTICE_DAILY - used),
		"tutorial_paid": bool(w.get("tutorial_paid", false)), "picks": (w.get("picks", {}) as Dictionary).duplicate() }


## Whether wallet `w` holds item `id` (starter triggers and the default
## skin / icon always count).
static func has_item(w: Dictionary, id: String) -> bool:
	if id.begins_with("trigger:") and ShopCatalog.is_starter(id.substr(8)):
		return true
	if id == ShopCatalog.skin_id(ShopCatalog.DEFAULT_SKIN) or id == ShopCatalog.icon_id(ShopCatalog.DEFAULT_ICON):
		return true
	return (w.get("owned", []) as Array).has(id)


## Why `w` can't buy item `id` ("" = it can).
static func why_not(w: Dictionary, id: String) -> String:
	var it := ShopCatalog.item(id)
	if it.is_empty():
		return "Not for sale."
	if has_item(w, id):
		return "Already yours."
	if int(w.get("coins", 0)) < int(it["price"]):
		return "Need %d more coins." % (int(it["price"]) - int(w.get("coins", 0)))
	return ""


## Buys item `id` into `w`. Returns "" on success, else why not.
static func buy_into(w: Dictionary, id: String) -> String:
	var why := why_not(w, id)
	if why != "":
		return why
	w["coins"] = int(w["coins"]) - int(ShopCatalog.item(id)["price"])
	(w["owned"] as Array).append(id)
	return ""


## Free picks `w` has left for item `id`'s kind.
static func picks_for(w: Dictionary, id: String) -> int:
	return int((w.get("picks", {}) as Dictionary).get(id.get_slice(":", 0), 0))


## Takes item `id` with a free pick instead of coins. "" or why not.
static func pick_into(w: Dictionary, id: String) -> String:
	if ShopCatalog.item(id).is_empty():
		return "Not for sale."
	if has_item(w, id):
		return "Already yours."
	if picks_for(w, id) <= 0:
		return "No free pick left for this."
	var kind := id.get_slice(":", 0)
	w["picks"][kind] = int(w["picks"][kind]) - 1
	if int(w["picks"][kind]) <= 0:
		(w["picks"] as Dictionary).erase(kind)
	(w["owned"] as Array).append(id)
	return ""


## What reaching `level` brings (Progression): coins, and maybe a free pick,
## or more coins when nothing of that kind is left.
static func level_up(w: Dictionary, level: int) -> void:
	pay_into(w, Progression.COINS_PER_LEVEL, "level:%d" % level)
	if not Progression.PICKS.has(level):
		return
	var kind: String = Progression.PICKS[level]
	var open := ShopCatalog.items(kind).filter(func(it: Dictionary) -> bool: return not has_item(w, str(it["id"])))
	if open.size() > int((w["picks"] as Dictionary).get(kind, 0)):
		w["picks"][kind] = int(w["picks"].get(kind, 0)) + 1
	else:
		pay_into(w, Progression.PICK_COINS, "pick:%d" % level)


## Wears profile icon `key` ("" = initials). Returns "" or why not.
static func wear_in(w: Dictionary, key: String) -> String:
	if key != ShopCatalog.DEFAULT_ICON and ShopCatalog.icon(key).is_empty():
		return "Not a profile icon."
	if not has_item(w, ShopCatalog.icon_id(key)):
		return "Buy it in the Shop first."
	w["icon"] = key
	return ""


## Pays `amount` into `w` once per `key`. Returns the coins paid (0 when
## the key was already paid).
static func pay_into(w: Dictionary, amount: int, key: String) -> int:
	var rewards: Dictionary = w["rewards"]
	if amount <= 0 or rewards.has(key):
		return 0
	rewards[key] = amount
	while rewards.size() > REWARDS_MAX:
		rewards.erase(rewards.keys()[0])
	w["coins"] = int(w["coins"]) + amount
	w["earned"] = int(w["earned"]) + amount
	return amount


## Whether a finished match pays coins: {why, capped}. `why` says why it pays
## nothing ("" = it pays); `capped` = it counts toward FRIENDLY_DAILY.
## `reason` is how it ended, `turns` how many turns were played, `both`
## whether both seats had an account, `bot` whether the server's bot sat in
## the other one.
static func match_terms(result: String, ranked: bool, reason: String, turns: int, both: bool, bot := false) -> Dictionary:
	var quit := reason == "forfeit" or reason == "afk"
	if reason == "afk" and result != "win":
		return { "why": "No coins: you were away.", "capped": false }
	if quit and turns < MIN_TURNS and result != "win":
		return { "why": "No coins for leaving before turn %d." % (MIN_TURNS + 1), "capped": false }
	if ranked:
		return { "why": "", "capped": quit and turns < MIN_TURNS }
	if bot:
		return { "why": "", "capped": true }
	if not both:
		return { "why": "Friendly rooms pay coins when both players have an account.", "capped": true }
	if turns < MIN_TURNS:
		return { "why": "Friendly matches pay coins from %d turns." % MIN_TURNS, "capped": true }
	return { "why": "", "capped": true }


## Pays `w` for a match the server ran, once per `key` (see match_terms).
## Returns {paid, note}; `note` says why nothing was paid.
static func pay_match(w: Dictionary, key: String, result: String, ranked: bool, reason: String, turns: int,
		both: bool, today: String, bot := false) -> Dictionary:
	var terms := match_terms(result, ranked, reason, turns, both, bot)
	if terms["why"] != "":
		return { "paid": 0, "note": terms["why"] }
	if terms["capped"]:
		if str(w["friendly_day"]) != today:
			w["friendly_day"] = today
			w["friendly_count"] = 0
		if int(w["friendly_count"]) >= FRIENDLY_DAILY:
			return { "paid": 0, "note": "Daily bot coins used up: beat another player to keep earning." if bot \
				else "Daily friendly coins used up: play ranked to keep earning." }
	var paid := pay_into(w, ShopCatalog.reward(result, ranked), key)
	if paid > 0 and terms["capped"]:
		w["friendly_count"] = int(w["friendly_count"]) + 1
	return { "paid": paid, "note": "" }


## Why the (encoded, validated) `squad` can't be played by the owner of
## `w` ({} = no account: starter triggers only, no skins). "" = it can.
static func squad_error(w: Dictionary, squad: Array) -> String:
	for i in squad.size():
		var u: Variant = squad[i]
		if not (u is Dictionary):
			continue
		for slot_list in [u.get("main", []), u.get("sub", [])]:
			for n in (slot_list if slot_list is Array else []):
				if n is String and n != "" and not has_item(w, ShopCatalog.trigger_id(n)):
					return "unit %d: %s isn't unlocked (Shop)" % [i, n]
		var skin: Variant = u.get("skin", "")
		if skin is String and skin != ShopCatalog.DEFAULT_SKIN and not has_item(w, ShopCatalog.skin_id(skin)):
			return "unit %d: the %s skin isn't yours (Shop)" % [i, skin]
	return ""


## The UTC day ("YYYY-MM-DD") practice claims are counted in.
static func day_of(unix: float) -> String:
	return Time.get_date_string_from_unix_time(int(unix))


# --- The device's copy ----------------------------------------------------------------

static func ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	if not _load():
		_take(fresh())


## Back to a new player's wallet (tests, signing out).
static func reset() -> void:
	_take(fresh())
	progress = Progression.clean_view(null)
	rank = {}
	synced = false
	_loaded = true
	save()
	_notify()


## Takes the server's view of the wallet (Wallet.view) as the truth.
static func apply(d: Variant) -> void:
	if not (d is Dictionary):
		return
	_take(clean(d))
	progress = Progression.clean_view(d.get("progress"))
	rank = d["rank"] if d.get("rank") is Dictionary else {}
	synced = true
	_loaded = true
	save()
	_notify()


static func as_dict() -> Dictionary:
	return { "coins": coins, "owned": Array(owned), "icon": icon, "earned": earned, "picks": picks, "progress": progress }


## Whether a free pick (from a level) would get item `id` now.
static func can_pick(id: String) -> bool:
	ensure_loaded()
	return picks_for(as_dict(), id) > 0 and not owns(id)


static func balance() -> int:
	ensure_loaded()
	return coins


static func owns(id: String) -> bool:
	ensure_loaded()
	return has_item(as_dict(), id)


## Whether the player may equip trigger `card_name` (starter or bought).
static func owns_trigger(card_name: String) -> bool:
	return owns(ShopCatalog.trigger_id(card_name))


static func owns_skin(key: String) -> bool:
	return owns(ShopCatalog.skin_id(key))


static func owns_icon(key: String) -> bool:
	return owns(ShopCatalog.icon_id(key))


## Why item `id` can't be bought right now ("" = it can, as far as this
## copy knows; the server has the last word).
static func cant_buy(id: String) -> String:
	ensure_loaded()
	return why_not(as_dict(), id)


static func _take(w: Dictionary) -> void:
	coins = int(w["coins"])
	var list: Array[String] = []
	for id in w["owned"]:
		list.append(str(id))
	owned = list
	icon = str(w["icon"])
	earned = int(w["earned"])
	picks = (w["picks"] as Dictionary).duplicate()


# --- Change listeners ------------------------------------------------------------------

## Calls `f` (no arguments) after every change. Use a bound method: those
## on freed objects are dropped automatically.
static func listen(f: Callable) -> void:
	_listeners.append(f)


static func _notify() -> void:
	var live: Array[Callable] = []
	for f in _listeners:
		if f.is_valid():
			live.append(f)
	_listeners = live
	for f in live:
		f.call()


# --- Saving the copy ---------------------------------------------------------------------

static func save() -> void:
	if not persist:
		return
	var text := JSON.stringify(as_dict())
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(text)
	if OS.has_feature("web"):
		JavaScriptBridge.eval(
			"(function(){ try { window.localStorage.setItem(%s, %s); } catch (e) {} })()" % [JSON.stringify(WEB_KEY), JSON.stringify(text)],
			true)


static func _load() -> bool:
	if not persist:
		return false
	var text := ""
	if OS.has_feature("web"):
		var res: Variant = JavaScriptBridge.eval(
			"(function(){ try { return window.localStorage.getItem(%s) || ''; } catch (e) { return ''; } })()" % JSON.stringify(WEB_KEY),
			true)
		text = res if res is String else ""
	if text == "" and FileAccess.file_exists(PATH):
		text = FileAccess.get_file_as_string(PATH)
	var parsed: Variant = JSON.parse_string(text) if text != "" else null
	if not (parsed is Dictionary):
		return false
	_take(clean(parsed))
	progress = Progression.clean_view(parsed.get("progress"))
	return true
