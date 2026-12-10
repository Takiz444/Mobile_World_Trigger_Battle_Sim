class_name MatchSession
extends RefCounted
## Session-scoped multiplayer config (static, survives scene changes without an
## Autoload). Configured by the Hangar before entering the battle scene.

enum Mode { LOCAL, ONLINE }

static var mode: int = Mode.LOCAL
static var server_url: String = "http://127.0.0.1:8080"
static var match_id: String = ""
static var team: int = 0
static var token: String = ""   # secret from create/join; authorizes submits
## Live match (short server clock, pushed over the live WebSocket) instead of
## async polling. `live_url` is the server-advertised wss:// URL, or "" to
## derive it from server_url (LiveClient.derive_url).
static var live: bool = false
## A ranked (matchmade) match: it pays ShopCatalog.RANKED_BONUS extra coins.
static var ranked: bool = false
static var live_url: String = ""
static var seed: int = 12345
static var squad: Array[UnitData] = []
## Development test stage (the Welcome screen's Test button): a local match
## on a random half of the original hex map sheet (MapData.random_section)
## instead of a Tokyo zone. Cleared by
## the Hangar.
static var test_stage: bool = false
## Interactive 3-turn onboarding match on the compact tutorial courtyard
## (MapData.tutorial_arena). Cleared by the Hangar.
static var tutorial: bool = false
## Seed for the next local (vs AI) match, picked by the Hangar so its
## match-found splash can preview the battlefield; -1 for a fresh random one.
## MatchController uses it once and clears it (a Rematch is a new map).
static var local_seed: int = -1
