class_name WalletClient
extends RefCounted
## Talks to the server about the player's coins and Shop items; Wallet keeps
## the device's copy for the UI and every answer updates it (Wallet.apply).
## Each call takes an HttpBackend that is in the tree and pointed at the
## server. The account is the one saved for that server (AccountStore); when
## there is none, a guest account is registered (as GameConnection does), so
## a new player can earn and shop before ever queueing.

## Why the last call failed ("" after a success).
static var last_error := ""
## Why the last match asked about paid nothing ("" = it paid, or unknown).
static var last_note := ""
## XP summary of the last match settled (Progression; {} = none).
static var last_xp := {}
## Tests and recordings set this: never talk to a server (settle pays nothing).
static var offline := false


## The coins for a finished match, for its result screen. An online match
## (`match_id`) was paid by the server when it ended, so this reads what it
## paid; a match played without the server claims: `kind` "practice" or
## "tutorial". Returns {paid, note, xp}; `note` says why nothing was paid ("" =
## nothing to say), `xp` is the match's Progression summary. `host` holds the request while it runs.
static func settle(host: Node, result: String, kind: String, match_id := "") -> Dictionary:
	var url := MatchSession.server_url if MatchSession.server_url != "" else ServerConfig.default_url()
	last_xp = {}
	if offline or url == "":
		return { "paid": 0, "note": "" }
	if match_id != "" and AccountStore.load_for(url).is_empty():
		return { "paid": 0, "note": "" }   # an anonymous friendly room
	var backend := HttpBackend.new()
	backend.name = "WalletBackend"
	backend.server_url = url
	host.add_child(backend)
	var out := {}
	if match_id != "":
		var paid := await refresh(backend, match_id)
		out = { "paid": maxi(paid, 0), "note": last_error if paid < 0 else last_note }
	else:
		var key := "%d-%d" % [int(Time.get_unix_time_from_system()), randi() % 1000000]
		var got := await claim(backend, result, kind, key, "Player%04d" % (randi() % 10000))
		out = got if not got.is_empty() else { "paid": 0, "note": last_error }
	if is_instance_valid(backend):
		backend.queue_free()
	out["xp"] = last_xp
	return out


## The saved account for the backend's server, registering a guest named
## `guest_name` if there is none and `create` is set. {} on failure.
static func account_for(backend: HttpBackend, guest_name := "", create := true) -> Dictionary:
	var acc := AccountStore.load_for(backend.server_url)
	if not acc.is_empty() or not create:
		return acc
	var res := await backend.register_account(guest_name.strip_edges() if guest_name.strip_edges() != "" else "Player")
	if not res.get("success", false):
		last_error = _why(res)
		return {}
	AccountStore.save_for(backend.server_url, res["body"])
	return AccountStore.load_for(backend.server_url)


## Fetches the wallet. With `match_id`, returns the coins that match paid
## (0 if none); -1 on failure. Never registers an account.
static func refresh(backend: HttpBackend, match_id := "") -> int:
	var acc := await account_for(backend, "", false)
	if acc.is_empty():
		last_error = "No account on this server yet."
		return -1
	var res := await backend.wallet(acc, match_id)
	if not res.get("success", false):
		last_error = _why(res)
		return -1
	last_error = ""
	last_note = str(res["body"].get("note", ""))
	last_xp = res["body"]["xp"] if res["body"].get("xp") is Dictionary else {}
	Wallet.apply(res["body"].get("wallet"))
	return int(res["body"].get("reward", 0))


## Buys Shop item `id` (`free`: with a free pick from a level). Returns "" on
## success, else why not.
static func buy(backend: HttpBackend, id: String, guest_name := "", free := false) -> String:
	var acc := await account_for(backend, guest_name)
	if acc.is_empty():
		return last_error
	var res := await backend.shop_buy(acc, id, free)
	if res["body"] is Dictionary and res["body"].has("wallet"):
		Wallet.apply(res["body"]["wallet"])
	last_error = "" if res.get("success", false) else _why(res)
	return last_error


## Wears profile icon `key` ("" = initials). Returns "" or why not.
static func wear(backend: HttpBackend, key: String) -> String:
	var acc := await account_for(backend, "", false)
	if acc.is_empty():
		last_error = "No account on this server yet."
		return last_error
	var res := await backend.shop_wear(acc, key)
	if not res.get("success", false):
		last_error = _why(res)
		return last_error
	last_error = ""
	Wallet.apply(res["body"].get("wallet"))
	return ""


## Claims a match played without the server (`kind` "practice" /
## "tutorial"; `key` names it so it pays once). Returns {paid, note}, or {}
## on failure (last_error).
static func claim(backend: HttpBackend, result: String, kind: String, key: String, guest_name := "") -> Dictionary:
	var acc := await account_for(backend, guest_name)
	if acc.is_empty():
		return {}
	var res := await backend.claim_reward(acc, result, kind, key)
	if not res.get("success", false):
		last_error = _why(res)
		return {}
	last_error = ""
	last_xp = res["body"]["xp"] if res["body"].get("xp") is Dictionary else {}
	Wallet.apply(res["body"].get("wallet"))
	return { "paid": int(res["body"].get("paid", 0)), "note": str(res["body"].get("note", "")) }


static func _why(res: Dictionary) -> String:
	match int(res.get("status", 0)):
		0:
			return "Can't reach the server: coins and Shop items live on your account."
		403:
			return "Your session has ended. Please sign in again."
		429:
			return "Too many requests; try again in a bit."
	return str(res.get("error", "?"))
