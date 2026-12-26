# AGENTS.md — Trion Tactics (Mobile World Trigger Battle Sim)

Guidance for coding agents and contributors working in this repository.

## Project Identity & Toolchain

- **Game:** *Trion Tactics* — simultaneous-execution, continuous-time (5-second turn) 3v3 tactics game set across 12 real Tokyo districts, inspired by *World Trigger*'s Away Mission Test Battle Simulation Exercise.
- **Design Doc:** `Project Docs/GDDV1.pdf` (reference map & visuals also in `Project Docs/`).
- **Engine:** **Godot 4.7.2 stable** (`project.godot` uses `4.7`, CI `.github/workflows/tests.yml`, `.github/workflows/build-ios.yml`, and `deploy/Dockerfile` all pin `4.7.2`).
- **Renderer:** `Forward Plus` on desktop (`project.godot`), `gl_compatibility` (WebGL 2.0) on Web (`GfxLite` + `ShaderWarmup` adapt materials and spread shader compilation across frames).
- **Physics:** `Jolt Physics` (`project.godot` `[physics] 3d/physics_engine`).
- **Entry Scene:** `res://ui/welcome/welcome.tscn` → `res://ui/hangar/hangar.tscn` → `res://levels/board/main.tscn` (plus `res://ui/profile/profile.tscn`).
- **Server Scene:** `res://server/server.tscn` (headless REST + WebSocket backend written in GDScript).

## Repository Map

All UI and 3D board scenes are built **procedurally in GDScript** from minimal root `.tscn` wrappers (do not expect populated node trees inside `.tscn` files).

| Path | Ownership |
|---|---|
| `common/hex_grid/` | `HexCoord` (legacy sheet coordinates + `GROUND_Y` / `FLOOR_HEIGHT` constants). |
| `common/data/` | `TriggerCard`, `TriggerLibrary` (`TABLE`: all 32 triggers, one row each, + `Move`/`Look`/`Wait` + standard unit stats), `UnitData` (8-slot Trigger Holder, Trion budget, talents), `Talents` (Stamina/HP/ATK), `Achievements` (profile badges: progress totals + one-match feats), `PlanAction`, `TurnPlan` (two parallel 5-second lanes: Movement + Actions, timing, validation). |
| `common/map/` | `TokyoMap`, `TokyoDistrict`, `CityLayout`, `CityGeometry`, `CityBox`, `BlockedMask` (12 real Tokyo districts in `common/map/tokyo/*.json`, irregular city-block battle zones, oriented boxes, rivers/rails/bridges), plus legacy `MapData` & `BuildingRects` (development test stage). |
| `common/combat/` | `UnitState`, `MatchState`, `CombatEvent`, `Visibility` (focus/peripheral/awareness cones, 3D ray-vs-box LOS, radar pings, fog-filtered views), `TurnEngine` (deterministic 0.05 s step simultaneous resolver), `ArenaRules` (the arena's card hand: dealing, cycling, what a played card or drawn path plans and why it is refused; shared by the portrait arena and the practice server), `BattleTally` (per-character damage / hits / bail-outs from unfiltered events; server-side only), `MatchRunner` (shared match construction, turn recording, winner/tiebreak, fallback plan). |
| `common/bot/` | `BotBrain`: plans a squad's turn from its encoded fog view and what it remembers of earlier ones (JSON-safe `memory`), deterministic per seed, no scene tree. `TRAITS` is the place for difficulty tiers and personas. `BotSquads`: the rivals local matches field, which between them carry every trigger. `levels/board/enemy_ai.gd` is the thin wrapper local matches use. |
| `common/net/` | `PlanCodec` (JSON serialization + strict server-side squad/plan validation + state snapshots), `NetProtocol`, `ServerConfig` (`PRODUCTION_URL`, `web_origin()`), `GameConnection`, `HttpBackend`, `HttpServer` (hardened TCP HTTP/1.1 JSON server), `Ladder` (trophies, arenas, Glicko-2, live clock), `Matchmaker`, `LiveHub` / `LiveClient`, `AccountStore`, `NameRules` + `blocked_names.txt`. |
| `common/squad_store.gd` | Static session-scoped player squad persisted to `user://squad.json` (and `localStorage` on Web). |
| `common/match_session.gd` | Static session-scoped match config (`Mode.LOCAL` / `Mode.ONLINE`, `test_stage`, server URL, match ID, team, token, live flags). |
| `levels/board/` | Landscape battle. `main.gd` (world env, lights, board, UI, controller wiring; applies `GameStyle`), `board_camera.gd` (ortho orbit/pan/zoom + touch; first-person view through a tapped character), `city_board.gd` (free-point raycast picking, overlays, Tokyo or sheet map host), `tokyo_city.gd` / `tokyo_ground.gd` / `tokyo_props.gd` / `low_poly.gd` (low-poly Tokyo renderer + physics solids), `city_buildings.gd` (legacy sheet renderer), `board_units.gd`, `enemy_ai.gd`, `spotlight.gd`, `squad_markers.gd`, `place_banner.gd`, `gfx_lite.gd` (WebGL 2 compatibility material/shader adapter), `shader_warmup.gd` (progressive per-frame shader compile curtain), `match_controller.gd`. |
| `levels/board/*.gdshader*` | `tokyo_common.gdshaderinc`, `tokyo_building.gdshader`, `tokyo_vc.gdshader`, `tokyo_water.gdshader`, `tokyo_glow.gdshader`, `building.gdshader`, `street.gdshader`, `hp_bar.gdshader`, `shield.gdshader`, `spotlight.gdshader`. |
| `levels/arena/`, `levels/tutorial/` | Portrait Clash-style battle vs AI (`ArenaHUD`, `ArenaController`, `arena_main.gd`); guided tutorial on the board (`TutorialDirector`, `TutorialOverlay`). |
| `style/` | **The look, for every screen.** `GameStyle` (the PIXEL / CLASSIC switch; `apply_world`, `apply_ui`, style colours), `DosStyle` (16-colour DOS palette for screens + 16 muted `World` tones for the 3D city, pixel font, per-card sprite art + effect recipe names), `PixelCard` (the pixel trigger card used by both the arena and the landscape timeline), `PixelAgent` + `AgentView` (the squad character drawn in its loadout on an animated Trion stage: Squad page, Loadout try-on; `PixelAgent.headshot` is every character badge's profile picture), `PixelToon` + `dos_palette.gdshader` + `pixel_outline.gdshader` (3D pixel art), `style/fx/` (`CombatPresenter`, `BoardFx`, `ScreenFx`: per-card combat effects, hit-stop, shake, pop-ups). Screens ask `GameStyle` for colours, fonts and cards; they do not hard-code a look. |
| `style/rig/`, `style/sprites/` | Animated characters. `style/rig/<id>.rig.json` (`trion-rig.v1`: rigid parts on bones, clips of held 12 fps poses) is loaded by `CharacterRig`; `style/sprites/<id>.png` + `.json` is that rig baked to 8 directions, shown by `SpritePlayer` (`SpriteSheet` finds the picture, `team_swap.gdshader` recolours the team slot). In battle `SpriteStage` draws them above the palette pass with depth-only copies of the city, `FighterSprite` is one fighter's billboard and `SpritePlayback` picks its clip. Both are generated: edit `tools/sprites/characters/<id>.gd`, then export and bake (Standard Commands). |
| `ui/` | `UiTheme` + `theme.tres` (menus), `ui/welcome/` (`WelcomeUI`), `ui/hangar/` (`HangarUI`, `HangarSlot`, `LoadoutCard`, `QueueOverlay` + `MapPreview`: orbiting 3D battlefield preview while queueing), `ui/profile/` (`ProfileUI`: battle log of the last 10, favorite character, top moves, badges), `ui/timeline/` (`TimelineUI`; `ActionCard` is the classic-look card), `ui/event_log/` (`EventLogUI`). |
| `server/` | `MatchServer` (`server.gd`), `Auth0Client`, `PasswordHash`, `server/db/` (`GameStore`, `JsonFileStore`, `DirStore`, `PostgrestStore`, `MongoStore`). `server/practice/` (`PracticeServer`, `PracticeMatch`): a separate localhost-only server that plays arena matches against the bot for a page on the same computer; not part of `MatchServer`. |
| `deploy/` | `Dockerfile` (`server` + `web` Caddy targets), `docker-compose.yml`, `Caddyfile`, `fetch_web_templates.py`, `bootstrap.sh`, `backup.sh`, `mongo-gateway/`, `native/` (`install.sh`, `make_bundle.sh`). |
| `tools/` | `tools/practice.sh` (finds Godot and starts the practice server), `tools/sprites/` (character sources, rig exporter, sprite baker), `tools/serve_web.py` (local Web export + HTTP dev server with optional same-origin API proxy), `tools/tokyo/` (PLATEAU/OSM district builder). |
| `docs/` | `docs/multiplayer/LAUNCH_PLAN.md`, `docs/tutorial/` (`UX_NITS_LOG.md`), `docs/web/`. |
| `test/` | Headless suites (`rules_test`, `tokyo_test`, `smoke_test`, `security_test`, `net_test`, `online_test`, `live_test`, `account_test`, `auth0_test`, `matchmaking_test`, `store_test`, `stress_test`) + headless `tutorial_test`, `dos_style_test`, `sprite_test`, `battle_log_test`, `practice_test`, `bot_test`, `card_test` (every trigger complete, its effect and its counter, bots use it, rules fingerprint), `shop_test` + `bot_bench` (bot-vs-bot matches in bulk: standoffs, match length, side bias, planning time) and `card_sim` (win and use rate per trigger) + headed visual QA (`screenshot.tscn`, `tokyo_shot.tscn`, `profile_shot.tscn`, `sprite_gallery.tscn`, `arena_shot.tscn`) + headed drivers (`arena_e2e_headed`, `tutorial_e2e_headed`, `fx_gallery_headed`, `card_shot`, `match_film_headed`). |

## Architectural Invariants (Do Not Break)

1. **Single Source of Truth for Rules:** Both the client and headless server execute `MatchRunner`, `TurnEngine`, `Visibility`, `CityGeometry`, `TokyoMap`, `Ladder`, and `PlanCodec`. Never fork combat, visibility, or validation logic into client-only or server-only copies.
2. **Visual-to-Rules Geometry Parity:** `CityLayout` / `CityGeometry` drives both `Visibility` LOS math and 3D physics solids (`TokyoCity` / `CityBuildings` on collision layer 2). `test/smoke_test.tscn` and `test/tokyo_test.tscn` verify 3D physics raycasts match rules LOS — keep them in sync.
3. **Server-Authoritative Fog of War:** Opponent plans and full `MatchState` must never leak to clients. Even local matches run `_truth` through `MatchRunner.record_turn()` and `Visibility.encode_view()`.
4. **Determinism:** All combat randomness must flow through `MatchState.rng` (seeded). Never call global `randf()`/`randi()` inside `common/combat/`.
5. **One Owner for the Look:** colours, fonts, cards, world shading and combat effects come from `style/` through `GameStyle`; a new screen applies `GameStyle.apply_world` / `GameStyle.apply_ui` (HUDs) / `GameStyle.apply_menu` (menus; `UiTheme` reads the look too) instead of building its own look. `docs/` carries a `.gdignore` (evidence media is not a game asset).
6. **No Autoloads for Pure State:** Cross-scene state uses static properties on `RefCounted` classes (`SquadStore`, `MatchSession`).
7. **Naming & Style:** `snake_case` for files/folders, `PascalCase` for `class_name` and node names, static typing (`:=`, typed arrays/returns) throughout.
8. **WebGL 2 / Compatibility Safety:** Every new 3D material or spatial shader used on the board must route through `GfxLite` (or be verified in a real WebGL 2 browser with `ShaderWarmup`).

## Standard Commands

### Register New `class_name` Scripts (Required Before Headless Tests)
```bash
godot --headless --editor --quit --path .
```

### Add or Change a Trigger
One row in `TriggerLibrary.TABLE` (stats, traits, rules text, role, price) and one entry in `DosStyle.ART` (sprite, colours, effect recipe): the loadout, shop, starters and costs read the table. A new trait is a `TriggerCard` property read by `TurnEngine`; nothing may look at a card's name. State it leaves behind goes into both `Visibility.encode_view` (what rivals may know) and `PlanCodec.encode_state`. Give it a `BotBrain` rule, a place in `BotSquads` and a counter in `card_test`, then set a new `NetProtocol.VERSION`, `MIN_SUPPORTED` and `RULES` (card_test prints the fingerprint).

### Run Headless Test Suites
```bash
godot --headless --path . res://test/rules_test.tscn
godot --headless --path . res://test/tokyo_test.tscn
godot --headless --path . res://test/smoke_test.tscn
godot --headless --path . res://test/card_test.tscn
godot --headless --path . res://test/shop_test.tscn
godot --headless --path . res://test/bot_test.tscn
# After changing a trigger's numbers: win and use rate per card (arguments in test/card_sim.gd):
godot --headless --path . res://test/card_sim.tscn -- mode=weapons from=0 count=300
# After changing the bot, in bulk (arguments in test/bot_bench.gd):
godot --headless --path . res://test/bot_bench.tscn -- map=arena from=1 count=100
# Loopback socket suites (need local TCP/WS bind permission):
godot --headless --path . res://test/security_test.tscn
godot --headless --path . res://test/net_test.tscn
godot --headless --path . res://test/online_test.tscn
godot --headless --path . res://test/live_test.tscn
godot --headless --path . res://test/account_test.tscn
godot --headless --path . res://test/auth0_test.tscn
godot --headless --path . res://test/practice_test.tscn
```

### Rebuild Character Sprites
```bash
godot --headless --path . --script res://tools/sprites/export_rigs.gd   # poses -> style/rig/*.rig.json
# The baker draws, so no --headless; software rendering is fine:
xvfb-run -a godot --path . --rendering-method gl_compatibility --rendering-driver opengl3 res://tools/sprites/bake.tscn
godot --headless --path . --import && godot --headless --path . res://test/sprite_test.tscn
godot --path . res://test/sprite_gallery.tscn                            # look at it
```

### Export & Run Web Build Locally
```bash
# One-time: install Godot 4.7.2 Web templates (~10 MB, SHA-512 verified)
python3 deploy/fetch_web_templates.py 4.7.2 "$HOME/Library/Application Support/Godot/export_templates/4.7.2.stable"

# Export and serve locally at http://127.0.0.1:8000/
python3 tools/serve_web.py --export --port 8000
# Optional same-origin proxy to local headless MatchServer:
python3 tools/serve_web.py --proxy http://127.0.0.1:8080
```

### Visual QA Screenshot (Headed — Do Not Pass `--headless`)
```bash
godot --path . res://test/screenshot.tscn -- out.png [ortho_size] [pitch_deg] [turns] [center|unit]
```

### Portrait Match Film (Headed Movie Maker)
```bash
# Parse-check first so a typo cannot leave an idle window open.
godot --headless --path . --check-only --script res://test/match_film_headed.gd
# Temporary override.cfg (git-ignored) gives the 780x1688 portrait movie size:
#   [display] window/size/window_width_override=780, window_height_override=1688
godot --path . --fixed-fps 30 --quit-after 15000 --write-movie /abs/out.avi \
    res://test/match_film_headed.tscn -- seed=4
# Full quality for recordings_raw/ (git-ignored), compressed for the repo:
ffmpeg -i /abs/out.avi -an -c:v libx264 -crf 22 -pix_fmt yuv420p -movflags +faststart recordings_raw/film.mp4
ffmpeg -i recordings_raw/film.mp4 -c:v libx264 -preset slow -crf 31 -tune animation -pix_fmt yuv420p -movflags +faststart docs/.../film.mp4
```
Receipts land in `docs/tutorial/2026-11-30-match-film/runs/`. Delete `override.cfg` afterwards.

### Run Headless Backend Locally
```bash
godot --headless --path . res://server/server.tscn
```

### Run the Practice Server (bot matches for a local page)
```bash
./tools/practice.sh        # GODOT=/path/to/godot and TT_PRACTICE_PORT override
```
It binds 127.0.0.1 only and answers only pages from localhost / 127.0.0.1. Clients of it draw what `Visibility.encode_view` allows and send intentions; rules, hands, costs and legality stay in `ArenaRules` / `PracticeMatch`.

## Verification Discipline

Keep claims scoped to what was actually executed:
- Headless `rules_test` / `tokyo_test` / `smoke_test` verify deterministic logic, serialization, and physics-vs-LOS parity — they do **not** verify WebGL 2 shaders, browser input, `localStorage`, or responsive UI layout.
- Any visual, shader, UI, or Web-export change must be verified in a real headed run or real browser session (with console errors and rendered screenshots checked).
