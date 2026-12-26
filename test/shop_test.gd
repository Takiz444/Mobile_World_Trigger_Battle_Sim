extends Node
## Headless checks for the Shop: catalog, the Wallet rules, the server-held
## wallet (buy, wear, claims, match pay, squad checks, restart), WalletClient,
## and skins in the squad codec:
##   godot --headless --path . res://test/shop_test.tscn
## Never touches the player's save (Wallet.persist = false) or a real server.

var _failures := 0


const PORT := 18160
const DIR := "user://test_shop_store"

var _server: MatchServer
var _b: HttpBackend


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	Wallet.persist = false
	SquadStore.persist = false
	PracticeLevel.persist = false
	_catalog()
	_rules()
	_copy()
	_codec()
	_wipe(DIR)
	_server = MatchServer.new()
	_server.store = DirStore.new(DIR)
	_server.port = PORT
	add_child(_server)
	_b = HttpBackend.new()
	_b.server_url = "http://127.0.0.1:%d" % PORT
	add_child(_b)
	await _wait(func() -> bool: return _server._http._tcp.is_listening(), 5.0)
	await _server_wallet()
	await _restart()
	remove_child(_server)
	_server.queue_free()
	await get_tree().create_timer(0.2).timeout
	_wipe(DIR)
	Wallet._listeners.clear()
	print("SHOP TEST %s (%d failures)" % ["PASS" if _failures == 0 else "FAIL", _failures])
	get_tree().quit(1 if _failures > 0 else 0)


func _catalog() -> void:
	var ids := {}
	for it in ShopCatalog.items():
		_check(not ids.has(it["id"]), "item id %s is unique" % it["id"])
		ids[it["id"]] = true
		_check(int(it["price"]) > 0 and ShopCatalog.pitch(it) != "", "%s has a price and a pitch" % it["id"])
		_check(ShopCatalog.item(it["id"]) == it, "%s is found by id" % it["id"])
	for n in ShopCatalog.STARTER_TRIGGERS:
		_check(TriggerLibrary.get_card(n) != null and not ShopCatalog.is_shop_trigger(n), "starter %s is free" % n)
	for card in TriggerLibrary.all_cards():
		_check(ShopCatalog.is_starter(card.card_name) != ShopCatalog.is_shop_trigger(card.card_name),
			"%s is either a starter or for sale" % card.card_name)
	_check(ShopCatalog.reward("win") > ShopCatalog.reward("draw") and ShopCatalog.reward("draw") > ShopCatalog.reward("loss")
		and ShopCatalog.reward("loss") > 0, "a win pays more than a draw, a draw more than a loss")
	_check(ShopCatalog.reward("win", true) > ShopCatalog.reward("win"), "ranked pays a bonus")
	_check(ShopCatalog.item("trigger:Kogetsu").is_empty() and ShopCatalog.item("nope").is_empty(), "nothing else is for sale")


## The rules on wallet dictionaries (what the server runs on accounts).
func _rules() -> void:
	var w := Wallet.fresh()
	_check(int(w["coins"]) == ShopCatalog.STARTING_COINS, "a new wallet starts with %d" % ShopCatalog.STARTING_COINS)
	_check(Wallet.has_item(w, "trigger:Kogetsu") and not Wallet.has_item(w, "trigger:Senku"), "starters owned, shop triggers not")
	var price := int(ShopCatalog.item("trigger:Lightning")["price"])
	_check(Wallet.buy_into(w, "trigger:Lightning") == "" and Wallet.has_item(w, "trigger:Lightning")
		and int(w["coins"]) == ShopCatalog.STARTING_COINS - price, "buying spends the price and unlocks the trigger")
	_check(Wallet.buy_into(w, "trigger:Lightning") != "", "an item is bought once")
	_check(Wallet.buy_into(w, "trigger:Tomahawk") != "" and not Wallet.has_item(w, "trigger:Tomahawk"), "can't buy without the coins")
	_check(Wallet.buy_into(w, "trigger:Kogetsu") != "" and Wallet.buy_into(w, "skin:nope") != "", "can't buy what isn't for sale")
	var before := int(w["coins"])
	_check(Wallet.pay_into(w, 40, "match:a") == 40 and Wallet.pay_into(w, 40, "match:a") == 0
		and int(w["coins"]) == before + 40 and int(w["earned"]) == 40, "a match pays once")
	_check(Wallet.wear_in(w, "black_cat") != "" and Wallet.wear_in(w, "nope") != "", "can't wear an icon you don't own")
	_match_terms()
	w["coins"] = 10000
	_check(Wallet.buy_into(w, "icon:black_cat") == "" and Wallet.wear_in(w, "black_cat") == "" and w["icon"] == "black_cat",
		"wear a bought icon")
	for i in Wallet.REWARDS_MAX + 5:
		Wallet.pay_into(w, 1, "k%d" % i)
	_check((w["rewards"] as Dictionary).size() == Wallet.REWARDS_MAX, "the paid-match list stays short")
	var back := Wallet.clean(JSON.parse_string(JSON.stringify(w)))
	_check(back["owned"] == w["owned"] and back["icon"] == "black_cat" and int(back["coins"]) == int(w["coins"]),
		"a wallet survives JSON")
	var bad := Wallet.clean({ "coins": -50, "owned": ["trigger:Kogetsu", "skin:golden_trion", 7, "skin:golden_trion"], "icon": "tower" })
	_check(int(bad["coins"]) == 0 and bad["owned"] == ["skin:golden_trion"] and bad["icon"] == "",
		"a bad wallet is cleaned (no negative coins, unknown items, or unowned icon)")
	_check(int(Wallet.clean("junk")["coins"]) == ShopCatalog.STARTING_COINS, "junk becomes a new wallet")
	var squad := PlanCodec.encode_squad(TriggerLibrary.sample_units())
	_check(Wallet.squad_error({}, squad) == "", "starter squads need no account")
	squad[0]["main"][0] = "Senku"
	_check(Wallet.squad_error({}, squad) != "" and Wallet.squad_error(Wallet.fresh(), squad) != "", "a shop trigger must be owned")
	squad[0]["main"][0] = "Lightning"
	squad[1]["skin"] = "frost_operator"
	_check(Wallet.squad_error(w, squad) != "", "a skin must be owned")
	w["owned"].append("skin:frost_operator")
	_check(Wallet.squad_error(w, squad) == "", "owned triggers and skins are fine")


## The device's copy: takes the server's view, tells listeners.
func _copy() -> void:
	var calls := [0]
	Wallet.listen(func() -> void: calls[0] += 1)
	Wallet.reset()
	_check(Wallet.balance() == ShopCatalog.STARTING_COINS and not Wallet.synced, "the copy starts as a new wallet")
	Wallet.apply({ "coins": 900, "owned": ["trigger:Senku", "bogus"], "icon": "scope", "earned": 5 })
	_check(Wallet.synced and Wallet.balance() == 900 and Wallet.owns_trigger("Senku") and Wallet.owned.size() == 1
		and Wallet.icon == "", "apply takes the server's view (cleaned)")
	_check(Wallet.cant_buy("trigger:Senku") != "" and Wallet.cant_buy("trigger:Meteora") == "", "the copy answers what's buyable")
	_check(calls[0] == 2, "listeners hear every change (%d)" % calls[0])
	Wallet._listeners.clear()


## The server holds the wallet: buy, wear, claims, match pay, squad checks.
func _server_wallet() -> void:
	var guest: Dictionary = (await _b.register_account("Shopper"))["body"]
	var other: Dictionary = (await _b.register_account("Rival"))["body"]
	var w0: Dictionary = (await _b.wallet(guest))["body"].get("wallet", {})
	_check(int(w0.get("coins", -1)) == ShopCatalog.STARTING_COINS, "a new account has the starting coins")
	_check(int((await _b.wallet({ "player_id": guest["player_id"], "secret": "nope" }))["status"]) == 403,
		"someone else's wallet is private")
	var bought := await _b.shop_buy(guest, "trigger:Lightning")
	_check(bought["success"] and (bought["body"]["wallet"]["owned"] as Array).has("trigger:Lightning"), "buying on the server")
	var poor := await _b.shop_buy(guest, "skin:golden_trion")
	_check(int(poor["status"]) == 409 and int(poor["body"]["wallet"]["coins"]) == ShopCatalog.STARTING_COINS - 250,
		"can't buy without the coins (and the answer carries the wallet)")
	_check(int((await _b.shop_wear(guest, "black_cat"))["status"]) == 409, "can't wear an unowned icon")

	# Practice claims: capped per day, one per key; the tutorial once, for a win.
	var first := await _b.claim_reward(guest, "win", "practice", "p0")
	_check(int(first["body"].get("paid", 0)) == ShopCatalog.reward("win"), "a practice win pays")
	_check(int((await _b.claim_reward(guest, "win", "practice", "p0"))["body"].get("paid", -1)) == 0, "a practice match pays once")
	for i in Wallet.PRACTICE_DAILY:
		await _b.claim_reward(guest, "loss", "practice", "q%d" % i)
	var capped := await _b.claim_reward(guest, "win", "practice", "late")
	_check(int(capped["body"].get("paid", -1)) == 0 and str(capped["body"].get("note", "")) != ""
		and int(capped["body"]["wallet"]["practice_left"]) == 0, "practice coins are capped per day")
	_check(int((await _b.claim_reward(guest, "loss", "tutorial", "tutorial"))["body"].get("paid", -1)) == 0, "losing the tutorial pays no bonus")
	_check(int((await _b.claim_reward(guest, "win", "tutorial", "tutorial"))["body"].get("paid", 0)) == ShopCatalog.TUTORIAL_REWARD
		and int((await _b.claim_reward(guest, "win", "tutorial", "again"))["body"].get("paid", -1)) == 0, "the tutorial bonus pays once")
	_check(int((await _b.claim_reward(guest, "win", "ranked", "x"))["status"]) == 400
		and int((await _b.claim_reward(guest, "flawless", "practice", "x"))["status"]) == 400, "claims can't invent kinds or results")

	# Squads: shop triggers and skins only from an account that owns them.
	var squad := PlanCodec.encode_squad(TriggerLibrary.sample_units())
	var locked := squad.duplicate(true)
	locked[0]["main"][0] = "Meteora"
	_check(int((await _b.create_match(locked, "async", guest))["status"]) == 403, "an unbought trigger can't be played")
	_check(int((await _b.create_match(locked))["status"]) == 403, "nor without an account")
	_check(int((await _b.queue_ranked(guest["player_id"], guest["secret"], locked))["status"]) == 403, "nor in ranked")
	var mine := squad.duplicate(true)
	mine[0]["main"][0] = "Lightning"
	var room := await _b.create_match(mine, "async", guest)
	_check(room["success"], "a bought trigger can be played")

	# A match the server runs pays both accounts once, the winner more.
	var id := str(room["body"]["match_id"])
	var joined := await _b.join_match(id, squad, other)
	var coins_before := int((await _b.wallet(guest))["body"]["wallet"]["coins"])
	await _play_turns(id, [str(room["body"]["token"]), str(joined["body"]["token"])], Wallet.MIN_TURNS)
	await _b.forfeit(id, str(joined["body"]["token"]))
	var after := await _b.wallet(guest, id)
	var level_coins := (after["body"]["xp"]["levels"] as Array).size() * Progression.COINS_PER_LEVEL
	_check(level_coins > 0 and int(after["body"]["reward"]) == ShopCatalog.reward("win")
		and int(after["body"]["wallet"]["coins"]) == coins_before + ShopCatalog.reward("win") + level_coins,
		"the winner is paid by the server, and for the levels reached")
	_check(int((await _b.wallet(other, id))["body"]["reward"]) == ShopCatalog.reward("loss"), "the loser is paid less")
	var m := await _b.get_match(id, str(room["body"]["token"]))
	var coins: Array = m["body"].get("coins", [])
	_check(coins.size() == 2 and int(coins[0]) == ShopCatalog.reward("win") and int(coins[1]) == ShopCatalog.reward("loss"),
		"the match reports the coins")
	var hist: Array = (await _b.profile(guest["player_id"], guest["secret"]))["body"]["history"]
	_check(int(hist[0].get("coins", 0)) == ShopCatalog.reward("win"), "the battle log shows the coins")
	_check((await _b.profile(guest["player_id"], guest["secret"]))["body"].has("wallet"), "the profile carries the wallet")

	# Making rooms and quitting them earns nobody anything.
	var farm := int((await _b.wallet(guest))["body"]["wallet"]["coins"]) + int((await _b.wallet(other))["body"]["wallet"]["coins"])
	var farm_id := ""
	for i in 3:
		var r := await _b.create_match(squad, "async", guest)
		farm_id = str(r["body"]["match_id"])
		var j := await _b.join_match(farm_id, squad, other)
		await _b.forfeit(farm_id, str(j["body"]["token"]))
	_check(int((await _b.wallet(guest))["body"]["wallet"]["coins"]) + int((await _b.wallet(other))["body"]["wallet"]["coins"]) == farm,
		"friendly rooms quit on turn 1 pay no coins")
	var told := (await _b.wallet(guest, farm_id))["body"] as Dictionary
	_check(int(told["reward"]) == 0 and str(told["note"]).contains("3 turns"), "the wallet says why it paid nothing")
	var lone := await _b.create_match(squad, "async", guest)
	var stranger := await _b.join_match(str(lone["body"]["match_id"]), squad)
	await _play_turns(str(lone["body"]["match_id"]), [str(lone["body"]["token"]), str(stranger["body"]["token"])], Wallet.MIN_TURNS)
	await _b.forfeit(str(lone["body"]["match_id"]), str(stranger["body"]["token"]))
	_check(int((await _b.wallet(guest, str(lone["body"]["match_id"])))["body"]["reward"]) == 0,
		"a friendly room with an anonymous rival pays no coins")

	# The client side: WalletClient keeps the copy in step.
	Wallet.reset()
	AccountStore.save_for(_b.server_url, guest)
	_check(await WalletClient.refresh(_b, id) == ShopCatalog.reward("win") and Wallet.synced
		and Wallet.owns_trigger("Lightning"), "WalletClient.refresh pulls the account's wallet")
	_check(await WalletClient.buy(_b, "trigger:Senku") != "" and WalletClient.last_error.begins_with("Need"),
		"WalletClient.buy reports the server's reason")
	_check(await WalletClient.buy(_b, "icon:trion_cube") == "" and Wallet.owns_icon("trion_cube"), "WalletClient.buy buys")
	_check(await WalletClient.wear(_b, "trion_cube") == "" and Wallet.icon == "trion_cube", "WalletClient.wear dresses")
	AccountStore.clear_for(_b.server_url)


## Which finished matches pay.
func _match_terms() -> void:
	var w := Wallet.fresh()
	var win := ShopCatalog.reward("win")
	_check(Wallet.pay_match(w, "a", "loss", true, "forfeit", 0, true, "d1")["paid"] == 0, "quitting ranked at once pays nothing")
	_check(Wallet.pay_match(w, "b", "win", true, "elimination", 1, true, "d1")["paid"] == ShopCatalog.reward("win", true),
		"a quick ranked knockout pays in full")
	_check(Wallet.pay_match(w, "c", "loss", true, "afk", 9, true, "d1")["paid"] == 0
		and Wallet.pay_match(w, "d", "draw", true, "afk", 9, true, "d1")["paid"] == 0, "being away pays nothing")
	_check(Wallet.pay_match(w, "e", "loss", false, "forfeit", Wallet.MIN_TURNS, true, "d1")["paid"] == ShopCatalog.reward("loss"),
		"surrendering a real match still pays the loss")
	for i in Wallet.FRIENDLY_DAILY:
		Wallet.pay_match(w, "f%d" % i, "win", false, "elimination", 5, true, "d1")
	var over := Wallet.pay_match(w, "g", "win", false, "elimination", 5, true, "d1")
	_check(over["paid"] == 0 and str(over["note"]) != "", "friendly coins are capped per day")
	_check(Wallet.pay_match(w, "h", "win", true, "forfeit", 0, true, "d1")["paid"] == 0,
		"ranked walkovers share that cap")
	_check(Wallet.pay_match(w, "i", "win", true, "elimination", 5, true, "d1")["paid"] == ShopCatalog.reward("win", true),
		"played ranked matches have no cap")
	_check(Wallet.pay_match(Wallet.clean(w), "j", "win", false, "elimination", 5, true, "d1")["paid"] == 0, "the count is saved")
	_check(Wallet.pay_match(w, "k", "win", false, "elimination", 5, true, "d2")["paid"] == win, "the cap resets the next day")


## Wallets survive a restart.
func _restart() -> void:
	var pid := ""
	for id in _server._accounts:
		if str(_server._accounts[id]["name"]) == "Shopper":
			pid = id
	var before: Dictionary = (_server._accounts[pid]["wallet"] as Dictionary).duplicate(true)
	remove_child(_server)
	_server.queue_free()
	await get_tree().create_timer(0.2).timeout
	_server = MatchServer.new()
	_server.store = DirStore.new(DIR)
	_server.port = PORT
	add_child(_server)
	await _wait(func() -> bool: return _server._http._tcp.is_listening(), 5.0)
	var after: Dictionary = _server._accounts[pid]["wallet"]
	_check(after["coins"] == before["coins"] and after["owned"] == before["owned"] and after["icon"] == before["icon"]
		and after["rewards"] == before["rewards"], "wallets survive a restart")


func _codec() -> void:
	var squad := TriggerLibrary.sample_units()
	var plain := PlanCodec.encode_squad(squad)
	_check(not plain[0].has("skin"), "a squad without skins encodes as before")
	squad[0].skin = "frost_operator"
	var arr: Array = JSON.parse_string(JSON.stringify(PlanCodec.encode_squad(squad)))
	_check(PlanCodec.validate_squad(arr) == "", "a skinned squad is valid")
	_check(PlanCodec.decode_squad(arr)[0].skin == "frost_operator", "skins survive the codec")
	arr[0]["skin"] = "not_a_skin"
	_check(PlanCodec.validate_squad(arr) != "", "an unknown skin is rejected")
	arr[0]["skin"] = 5
	_check(PlanCodec.validate_squad(arr) != "", "a malformed skin is rejected")
	var shop := TriggerLibrary.sample_units()
	shop[0].main_trigger_slots[0] = TriggerLibrary.get_card("Senku")
	_check(PlanCodec.validate_squad(JSON.parse_string(JSON.stringify(PlanCodec.encode_squad(shop)))) == "",
		"the server accepts shop triggers")


## Both sides stand their ground for `turns` turns.
func _play_turns(id: String, tokens: Array, turns: int) -> void:
	for i in turns:
		for team in 2:
			var plan := MatchRunner.build_fallback_plan(_server._matches[id]["teams"][team])
			var res := await _b.submit_plan(id, tokens[team], int(_server._matches[id]["turn"]), PlanCodec.encode_plan(plan))
			if not res.get("success", false):
				_check(false, "turn %d submits (%s)" % [i + 1, res])
				return


func _wait(cond: Callable, timeout_sec: float) -> void:
	var end := Time.get_ticks_msec() + int(timeout_sec * 1000.0)
	while not cond.call() and Time.get_ticks_msec() < end:
		await get_tree().process_frame


func _wipe(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	for kind in GameStore.KINDS:
		var dir := "%s/%s" % [path, kind]
		for f in DirAccess.get_files_at(dir):
			DirAccess.remove_absolute("%s/%s" % [dir, f])
		DirAccess.remove_absolute(dir)
	DirAccess.remove_absolute(path)


func _check(ok: bool, what: String) -> void:
	if ok:
		print("  ok: " + what)
	else:
		_failures += 1
		print("  FAIL: " + what)
