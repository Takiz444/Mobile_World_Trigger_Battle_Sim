class_name NetProtocol
extends RefCounted
## Wire-protocol version shared by client and server. Store builds stay on
## players' phones for weeks, so the server must tell old builds to update
## instead of failing in odd ways.
##
## Bump VERSION on any change to request/response shapes, the live message
## set, or the combat rules (the server resolves turns, but clients replay
## and preview with the same code). Raise MIN_SUPPORTED when the server
## drops support for older clients.
##
## The client checks GET /health on connect (GameConnection) and sends its
## version in the live "hello"; the server answers an outdated client with
## {type: "error", code: "outdated"}.

## 3: credentials moved out of URLs (Authorization header / body), the match
##    seed is no longer sent, `turn` is mandatory on submit, account resume.
## 4: three-character squads with talent points; random spawns.
## 5: vision is a detection radius plus one sight cone.
## 6: detection radius 2.
## 7: each match is played on a random section of the city ("map" field).
## 8: free movement in continuous space and time-based turns (no hexes, no AT).
## 9: matchmaking ready check (ticket status "found" + POST /queue/{t}/accept),
##    queue heartbeats, Glicko-2 ratings.
## 10: buildings have only a ground floor and a roof; a turn that ends
##     mid-jump lands the character (nobody is left stuck inside a wall).
##     Version 9 clients can still play: the server resolves turns and
##     resyncs their state.
## 11: the battlefield is Tokyo: "map" is a district section
##     ["shibuya", x, z, w, h] with oriented buildings, sealed towers,
##     elevated decks, water and railways. Older clients can't draw it or
##     plan routes on it, so they must update.
## 12: battle zones follow the streets: "map" is ["asakusa", zone index];
##     district data rebuilt (grid-aligned, lower buildings, zones).
## 13: attacks never miss and hit x3 harder; attacks with no target unit
##     auto-target; Ibis can aim at a building ("to") and brings buildings
##     down (views and state snapshots carry "destroyed"); jumps fly at
##     their apex. Rules differ, so older clients must update.
## 14: one Trion pool: triggers spend Trion when they go off
##     (TriggerCard.trion_use_cost) and standard Trion is rebalanced for
##     the x3 hits (see TriggerLibrary.STANDARD_TRION_HP). Older clients
##     would predict different Trion, so they must update.
## 15: battle zones rebuilt (borders keep to curbs, cross streets squarely
##     and keep out of buildings); "map" zone indices point at different
##     zones, so older clients must update. A roof spot must be inside the
##     zone at every probe point (CityGeometry.level_ok), as the floor is.
## 16: 5-second turns (TurnPlan.TURN_SECONDS; Lead Bullet 2.5 s, live
##     replay window 6 s) and timeline gaps (PlanAction.delay, from main's
##     battle-phase update). Older clients plan and predict different turns.
## 17: eight new triggers (Senku, Lightning, Meteora, Starmaker, Tomahawk,
##     Thruster, Teleporter, Chameleon: splash, marks, cloaking, dashes and
##     teleports, carried in views and state snapshots as "cloak" / "mark"),
##     character skins in squads ("skin"), and the server-held wallet
##     (/account/wallet, /account/reward, /shop/buy, /shop/wear; matches
##     report "coins"). Older clients resolve turns differently.
## 18: triggers rebalanced and 11 new ones (Gimlet, Salamander, Mantis,
##     Kogetsu Spear, Raygust Throw, Mole Claw, Raygust Guard, Radar Boost,
##     Dummy Beacon, Switchbox: Blade, Idaten); Hound homes, Spider trips,
##     Lead Bullet can't be chained, Ibis pays for buildings, walking squad
##     mates no longer hold each other up. Views and
##     snapshots carry "beacons", "traps", "radar", "steady" and "wall";
##     events carry "kind", "card", "a", "t" and "stopped". Older clients
##     resolve turns differently.
##     Also: a bot can take the other seat of a search nobody answered ("bot" in
##     tickets, matches, history entries and resume info, "bot_in" while
##     queued); Agent Level ("progress" and "picks" in the wallet, "xp" with a
##     match's reward, "free" on /shop/buy). Older clients would show such a
##     match without saying that the opponent is a bot, so they must update.
const VERSION := 18
const MIN_SUPPORTED := 18

## Fingerprint of the card table and the rules' numbers this version plays by
## (card_test works it out and compares). A change here changes how turns
## resolve, so it needs a new VERSION and MIN_SUPPORTED.
const RULES := "df2833a68b73"


static func is_supported(client_version: int, min_supported: int = MIN_SUPPORTED) -> bool:
	return client_version >= min_supported
