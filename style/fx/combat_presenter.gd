class_name CombatPresenter
extends Node
## Combat presentation shared by MatchController and ArenaController. Purely
## cosmetic: turns one replay tick's visible events ({phase, kind, card, actor,
## target, damage, stopped}: see CombatEvent) into animation, in three beats:
##
##   1. wind-up  (ATTACK_DELAY): the attacker crouches; cubes form, a scope
##               glints, focus lines close in on a heavy swing
##   2. release: the card's recipe (DosStyle.ART fx) fires: blade smears,
##               cube volleys, beams
##   3. impact:  hit flash and knockback, pixel debris, Trion leaking, the
##               damage number, the card's manga sound word on a big hit, an
##               impact frame on the heaviest hits and bail-outs
##
## 3D effects come from BoardFx, 2D manga effects from ScreenFx (own canvas
## layer, under the HUD). Nothing here changes how long a tick takes.
##
## `punch` turns on the arena's Clash-style feel: hit-stop (Engine.time_scale
## dip) on every hit, sound words, impact frames, harder shake.
## `play_speed` is the time scale the replay runs at between hit-stops.

const ATTACK_DELAY := 0.2
## Real seconds the world freezes on a hit (punch mode); longer for a bail-out.
const HIT_STOP_SEC := 0.07
const HEAVY_STOP_SEC := 0.11
const BAIL_STOP_SEC := 0.18
const HIT_STOP_SCALE := 0.04
## A hit at least this big gets the sound word and a bigger number (10 raw
## damage; hits are scaled by TurnEngine.DAMAGE_SCALE).
const BIG_HIT := 10.0 * TurnEngine.DAMAGE_SCALE
## Damage that counts as one "unit" of shake / Trion leak (4 raw).
const DAMAGE_UNIT := TurnEngine.DAMAGE_SCALE
## Canvas layer of the manga layer: over the palette pass, under the HUD.
const SCREEN_LAYER := 0

var units_view: BoardUnits
var camera: BoardCamera
## Where the controller parks unseen enemies (never drawn).
var offboard := Vector2(100000, 100000)
var team := 0
var punch := false
var play_speed := 1.0
## Emitted on each landed hit (target, damage, bailed) for HUD reactions.
signal hit_landed(target: UnitState, damage: int, bailed: bool)
## Emitted when a character spends Trion on a trigger (HUD reactions).
signal trion_spent(user: UnitState, amount: int)

var _serial := 0
var _stops_running := 0
var _screen: ScreenFx


## The 2D manga layer (created on first use).
func screen_fx() -> ScreenFx:
	if _screen == null:
		var layer := CanvasLayer.new()
		layer.name = "ScreenFxLayer"
		layer.layer = SCREEN_LAYER
		add_child(layer)
		_screen = ScreenFx.new()
		_screen.name = "ScreenFx"
		layer.add_child(_screen)
	_screen.camera = camera
	return _screen


## Presents one frame's encoded events (PlanCodec.encode_events) against `ms`.
func present_frame(events: Array, ms: MatchState) -> void:
	var units := ms.all_units()
	var shown: Array = []
	for ev in events:
		var a := int(ev.get("a", -1))
		var t := int(ev.get("t", -1))
		shown.append({ "phase": int(ev.get("phase", -1)), "kind": str(ev.get("kind", "")),
			"card": TriggerLibrary.get_card(str(ev.get("card", ""))), "stopped": int(ev.get("stopped", 0)),
			"actor": units[a] if a >= 0 and a < units.size() else null,
			"target": units[t] if t >= 0 and t < units.size() else null,
			"damage": int(ev.get("damage", 0)) })
	present(shown)


## Whether the local player currently sees `u` standing on the board.
func on_board(u: UnitState) -> bool:
	return u != null and u.pos != offboard and (u.team == team or u.fog == Visibility.State.SIGHT) and units_view.has_marker(u)


func present(events: Array) -> void:
	_serial += 1
	var serial := _serial
	var fx: BoardFx = units_view.fx if units_view != null else null
	if fx == null:
		return
	var sfx := screen_fx()
	var attacks: Array = []
	var results: Array = []
	for ev in events:
		var actor: UnitState = ev["actor"]
		var target: UnitState = ev["target"]
		match int(ev["phase"]):
			CombatEvent.Phase.STATE:
				_present_state(ev, fx, sfx)
			CombatEvent.Phase.MOVEMENT:
				_present_move(ev, fx, sfx)
			CombatEvent.Phase.DEFENSE:
				if on_board(actor):
					fx.shield_flash(units_view.chest_pos(actor), Vector3.ZERO, DosStyle.BLOCK, true)
			CombatEvent.Phase.ATTACK:
				if actor != null and target != null and actor != target and actor.team != target.team:
					attacks.append(ev)
			CombatEvent.Phase.RESOLUTION:
				if target != null and (int(ev["damage"]) > 0 or ev["kind"] in [CombatEvent.WEIGHT, CombatEvent.MARK, CombatEvent.STEADY]):
					results.append(ev)
	if attacks.is_empty() and results.is_empty():
		return

	# 1. Wind-up.
	var shots: Array = []
	for ev in attacks:
		var shot := _shot(ev)
		if shot.is_empty():
			continue   # one side is in the fog: nothing drawn back to a hidden shooter
		_wind_up(shot, fx, sfx)
		shots.append(shot)
	await get_tree().create_timer(ATTACK_DELAY).timeout
	if serial != _serial or not is_inside_tree():
		return   # a newer tick (or a scene change) took over

	# 2. Release.
	var impact_delay := 0.0
	var by_target := {}
	for shot in shots:
		impact_delay = maxf(impact_delay, _release(shot, fx, sfx))
		by_target[shot["target"]] = shot
	if impact_delay > 0.0:
		await get_tree().create_timer(impact_delay).timeout
		if serial != _serial or not is_inside_tree():
			return

	# 3. Impact.
	for shot in shots:
		var target: UnitState = shot["target"]
		if shot["missed"]:
			sfx.popup(units_view.head_pos(target), "MISS", DosStyle.MISS, 2)
		elif shot["blocked"]:
			fx.shield_flash(shot["to"], (shot["from"] as Vector3) - (shot["to"] as Vector3), DosStyle.BLOCK)
			sfx.popup(units_view.head_pos(target) + Vector3(0, 0.3, 0), "BLOCK", DosStyle.BLOCK, 2 if punch else 1)
	var worst := 0
	var bailed_any := false
	var heavy_any := false
	for ev in results:
		var target: UnitState = ev["target"]
		if not units_view.has_marker(target):
			continue
		var damage := int(ev["damage"])
		var at := units_view.chest_pos(target)
		var shot: Dictionary = by_target.get(target, {})
		var art: Dictionary = shot.get("art", DosStyle.art_named("Asteroid"))
		var from_dir := Vector3.ZERO
		if not shot.is_empty():
			from_dir = (shot["from"] as Vector3) - at
		if ev["kind"] == CombatEvent.MARK:
			fx.ring(at, DosStyle.c(DosStyle.YELLOW), 1.3, false, Vector3.UP)
			sfx.icon(units_view.head_pos(target), "Starmaker", 1.0)
			sfx.popup(units_view.head_pos(target) + Vector3(0, 0.3, 0), "MARKED", DosStyle.ACTIVE, 2 if punch else 1)
			continue
		if ev["kind"] == CombatEvent.STEADY:
			sfx.popup(units_view.head_pos(target), "NO EFFECT", DosStyle.DIM, 1)
			continue
		if damage <= 0:
			fx.weight_drop(at, DosStyle.c(DosStyle.DGRAY), DosStyle.INK)
			sfx.popup(units_view.head_pos(target), "WEIGHTED", DosStyle.DIM, 2 if punch else 1)
			continue
		var heavy := damage >= BIG_HIT or str(art["fx"]) in ["blade_heavy", "beam_heavy"]
		if target.is_bailed:
			units_view.play_bail(target)
			sfx.impact_frame(at, DosStyle.TEXT)
			sfx.word(at, "BAIL OUT", DosStyle.ACTIVE)
			sfx.popup(units_view.head_pos(target), "-%d" % damage, DosStyle.DAMAGE, 3)
			worst = maxi(worst, roundi(14 * DAMAGE_UNIT))
			bailed_any = true
		elif on_board(target):
			units_view.flash_hit(target, from_dir, heavy)
			fx.pixel_burst(at, DosStyle.c(int(art["core"])), DosStyle.c(int(art["edge"])), 12 if heavy else 8, 3.4 if heavy else 2.6)
			fx.trion_leak(at, clampi(roundi(damage / DAMAGE_UNIT), 4, 14))
			sfx.popup(units_view.head_pos(target), "-%d" % damage, DosStyle.DAMAGE, 3 if heavy else 2)
			if punch and heavy:
				sfx.word(at, str(art["word"]), DosStyle.c(int(art["frame"])))
				if damage >= BIG_HIT + 2 * DAMAGE_UNIT or str(art["fx"]) == "beam_heavy":
					sfx.impact_frame(at, DosStyle.TEXT)
			worst = maxi(worst, damage)
			heavy_any = heavy_any or heavy
		hit_landed.emit(target, damage, target.is_bailed)
	if worst > 0:
		if camera != null:
			var strength := clampf(worst / (12.0 * DAMAGE_UNIT), 0.25, 1.0)
			camera.shake(clampf(strength * 1.6, 0.45, 1.0) if punch else strength)
		if punch:
			hit_stop(BAIL_STOP_SEC if bailed_any else (HEAVY_STOP_SEC if heavy_any else HIT_STOP_SEC))


## Turns an attack event into a shot description, or {} when either side
## is hidden from the local player.
func _shot(ev: Dictionary) -> Dictionary:
	var actor: UnitState = ev["actor"]
	var target: UnitState = ev["target"]
	var card: TriggerCard = ev["card"]
	var trap: bool = ev["kind"] == CombatEvent.TRAP   # whoever set it has nothing to do with it now
	if (not trap and not on_board(actor)) or not on_board(target):
		return {}
	var melee := actor.pos.distance_to(target.pos) <= TurnEngine.MELEE_RANGE + 0.3 and actor.level == target.level
	if card != null:
		melee = card.card_type == TriggerCard.CardType.MELEE or card.cuts
	var art: Dictionary = DosStyle.art(card) if card != null else DosStyle.art_named("Kogetsu" if melee else "Asteroid")
	return {
		"actor": actor, "target": target, "card": card, "art": art, "melee": melee,
		"from": units_view.chest_pos(target if trap else actor), "to": units_view.chest_pos(target),
		"missed": false,
		# Caught in a Meteora / Tomahawk blast (no shot of its own).
		"splash": ev["kind"] == CombatEvent.SPLASH,
		"trap": trap,
		"blocked": int(ev["stopped"]) > 0,
		"core": DosStyle.c(int(art["core"])), "edge": DosStyle.c(int(art["edge"])),
	}


func _wind_up(shot: Dictionary, fx: BoardFx, sfx: ScreenFx) -> void:
	var actor: UnitState = shot["actor"]
	var from: Vector3 = shot["from"]
	var to: Vector3 = shot["to"]
	var core: Color = shot["core"]
	var edge: Color = shot["edge"]
	var recipe := str(shot["art"]["fx"])
	if shot["splash"] or shot["trap"]:
		return
	units_view.play_windup(actor, to, shot["melee"], ATTACK_DELAY)
	var aim := from + (to - from).normalized() * 0.4 + Vector3(0, 0.15, 0)
	match recipe:
		"blade_heavy":
			if punch:
				sfx.focus_lines(from, core, ATTACK_DELAY + 0.1)
		"cubes", "cubes_curve", "cubes_homing", "cubes_blast", "cubes_curve_blast", "cubes_homing_blast":
			fx.charge(from + Vector3(0, 0.55, 0), core, edge, 3, ATTACK_DELAY)
		"tracer":
			fx.charge(from + Vector3(0, 0.55, 0), core, edge, 1, ATTACK_DELAY)
			sfx.glint(aim, DosStyle.ACTIVE)
		"drill":
			fx.charge(from + Vector3(0, 0.55, 0), core, edge, 2, ATTACK_DELAY)
			sfx.glint(aim, DosStyle.ACTIVE)
		"blade_mole":
			fx.ground_pulse(from - Vector3(0, 0.9, 0), core)
		"blade_throw", "blade_thrust":
			sfx.glint(aim, DosStyle.TEXT)
		"blade_long":
			sfx.focus_lines(from, core, ATTACK_DELAY + 0.1)
		"beam_quick":
			sfx.glint(aim, DosStyle.ACTIVE)
		"cube_heavy":
			fx.charge(from + Vector3(0, 0.55, 0), core, edge, 2, ATTACK_DELAY)
		"beam":
			sfx.glint(aim, DosStyle.TEXT)
		"beam_heavy":
			sfx.glint(aim, DosStyle.ACTIVE)
			if punch:
				sfx.focus_lines(from, core, ATTACK_DELAY + 0.05)


## Fires the card's recipe; returns seconds until it lands.
func _release(shot: Dictionary, fx: BoardFx, _sfx: ScreenFx) -> float:
	var actor: UnitState = shot["actor"]
	var from: Vector3 = shot["from"]
	var to: Vector3 = shot["to"]
	var core: Color = shot["core"]
	var edge: Color = shot["edge"]
	var missed: bool = shot["missed"]
	if shot["splash"]:
		# The blast reaches bystanders a beat after the main shot lands.
		_later(0.32, func() -> void: fx.explosion(to, core, edge, 0.6))
		return 0.34
	if shot["trap"]:
		_blades_up(fx, to, core, edge, 0.0)
		return 0.08
	units_view.play_attack(actor, to, shot["melee"])
	match str(shot["art"]["fx"]):
		"blade_long":
			# Senku: the blade stretches out — a wide arc and its echo.
			fx.slash_arc(to, to - from, core, edge, 1.5, -20.0)
			fx.slash_arc(to, to - from, edge, DosStyle.INK, 1.7, -12.0, 0.05)
			fx.slash_arc(to, to - from, core, edge, 1.2, 25.0, 0.1)
			return 0.1
		"beam_quick":
			return fx.beam(from, to, core, edge, false, missed)
		"drill":
			return fx.drill(from + Vector3(0, 0.55, 0), to, core, edge)
		"blade_throw":
			return fx.throw_blade(from, to, core, edge)
		"blade_whip":
			return fx.whip(from, to, core, edge)
		"blade_thrust":
			fx.beam(from, to, core, edge, false, false)
			fx.ring(to, edge, 0.7, false, to - from)
			return 0.06
		"blade_mole":
			_blades_up(fx, to, core, edge, 0.08)
			for k in 3:
				_later(0.02 * k, func() -> void: fx.pixel_burst(from.lerp(to, (k + 1) / 4.0) - Vector3(0, 0.85, 0), DosStyle.c(DosStyle.BROWN), core, 4, 1.4))
			return 0.16
		"dash_cut":
			fx.slash_arc(to, to - from, core, edge, 1.2, 4.0)
			fx.slash_arc(to, to - from, edge, DosStyle.INK, 1.4, -8.0, 0.05)
			return 0.05
		"cubes_blast", "cubes_curve_blast", "cubes_homing_blast":
			var mode: String = { "cubes_curve_blast": "curve", "cubes_homing_blast": "homing" }.get(str(shot["art"]["fx"]), "straight")
			var t := fx.volley(from + Vector3(0, 0.55, 0), to, core, edge, 4, mode, missed)
			if not missed:
				_later(t, func() -> void:
					fx.explosion(to, core, edge)
					if camera != null:
						camera.shake(0.35))
			return t
		"tracer":
			return fx.volley(from + Vector3(0, 0.55, 0), to, core, edge, 1, "homing", missed)
		"blade_heavy":
			fx.slash_arc(to, to - from, core, edge, 0.95, -38.0)
			fx.slash_arc(to, to - from, edge, DosStyle.INK, 1.1, -30.0, 0.05)
			return 0.07
		"blade_quick":
			fx.slash_arc(to, to - from, core, edge, 0.6, 42.0)
			fx.slash_arc(to, to - from, core, edge, 0.6, -42.0, 0.07)
			if not missed:
				fx.spike(to, core, edge)
			return 0.08
		"blade_guard":
			fx.bash(from, to, core, edge)
			return 0.07
		"cubes":
			return fx.volley(from + Vector3(0, 0.55, 0), to, core, edge, 6, "straight", missed)
		"cubes_curve":
			return fx.volley(from + Vector3(0, 0.55, 0), to, core, edge, 5, "curve", missed)
		"cubes_homing":
			return fx.volley(from + Vector3(0, 0.55, 0), to, core, edge, 5, "homing", missed)
		"cube_heavy":
			return fx.volley(from + Vector3(0, 0.55, 0), to, core, edge, 1, "heavy", missed)
		"beam":
			return fx.beam(from, to, core, edge, false, missed)
		"beam_heavy":
			if camera != null:
				camera.shake(0.5)
			return fx.beam(from, to, core, edge, true, missed)
	return fx.volley(from, to, core, edge, 3, "straight", missed)


## Blades out of the ground under `at` (Mole Claw, Switchbox: Blade).
func _blades_up(fx: BoardFx, at: Vector3, core: Color, edge: Color, delay: float) -> void:
	fx.ground_pulse(at - Vector3(0, 0.9, 0), edge)
	for k in 4:
		var off := Vector3.ZERO if k == 0 else Vector3(cos(TAU * k / 3.0), 0, sin(TAU * k / 3.0)) * 0.45
		_later(delay + 0.02 * k, func() -> void: fx.spike(at + off, core, edge))


## Runs `f` after `seconds` (scaled time, so hit-stop slows it too), unless
## this presenter is gone by then.
func _later(seconds: float, f: Callable) -> void:
	get_tree().create_timer(maxf(0.0, seconds)).timeout.connect(func() -> void:
		if is_inside_tree():
			f.call())


## Moves with a trigger of their own: Teleporter blinks out, a dash kicks.
func _present_move(ev: Dictionary, fx: BoardFx, sfx: ScreenFx) -> void:
	var actor: UnitState = ev["actor"]
	if not on_board(actor):
		return
	var card: TriggerCard = ev["card"]
	if card == null or not (card.teleport or card.dash):
		return
	if card.teleport:
		fx.blink(units_view.chest_pos(actor), DosStyle.core_color(card), DosStyle.edge_color(card))
	else:
		fx.thrust(units_view.chest_pos(actor), DosStyle.core_color(card), DosStyle.edge_color(card))
	sfx.icon(units_view.head_pos(actor), card.card_name, 0.6)


## Non-attack actions: Trion spending, stealth, wires, Look, fizzles.
func _present_state(ev: Dictionary, fx: BoardFx, sfx: ScreenFx) -> void:
	var actor: UnitState = ev["actor"]
	if not on_board(actor):
		return
	var card: TriggerCard = ev["card"]
	var head := units_view.head_pos(actor)
	var chest := units_view.chest_pos(actor)
	match str(ev["kind"]):
		CombatEvent.SPEND:
			var amount := int(ev["damage"])
			sfx.popup(head + Vector3(0, 0.2, 0), "-%d" % amount, DosStyle.TRION, 1, 22.0, 0.7)
			trion_spent.emit(actor, amount)
		CombatEvent.STEALTH:
			fx.cloak(chest, DosStyle.core_color(card))
			sfx.icon(head, card.card_name)
		CombatEvent.CLOAK:
			fx.cloak(chest, DosStyle.core_color(card))
			fx.blink(chest, DosStyle.core_color(card), DosStyle.edge_color(card))
			sfx.icon(head, card.card_name)
		CombatEvent.PLACE:
			fx.ground_pulse(chest - Vector3(0, 0.9, 0), DosStyle.edge_color(card))
			sfx.icon(head, card.card_name)
		CombatEvent.RADAR:
			for k in 3:
				_later(0.12 * k, func() -> void: fx.ring(chest - Vector3(0, 0.85, 0), DosStyle.core_color(card), 1.6 + 1.1 * k, true))
			sfx.icon(head, card.card_name)
		CombatEvent.FOUND:
			sfx.icon(head, card.card_name)
			sfx.popup(head + Vector3(0, 0.3, 0), "FOUND", DosStyle.ACTIVE, 1)
		CombatEvent.TRIP:
			fx.ground_pulse(chest - Vector3(0, 0.9, 0), DosStyle.edge_color(card))
			sfx.popup(head, "TRIPPED", DosStyle.ACTIVE, 2 if punch else 1)
		CombatEvent.STAGGER:
			# With the hit that did it, not before it lands.
			_later(ATTACK_DELAY + 0.2, func() -> void:
				fx.pixel_burst(head, DosStyle.c(DosStyle.YELLOW), DosStyle.TEXT, 8, 2.2)
				sfx.popup(head + Vector3(0, 0.6, 0), "INTERRUPTED", DosStyle.ACTIVE, 2 if punch else 1))
		CombatEvent.LOOK:
			sfx.icon(head, "Look", 0.6)
		CombatEvent.NO_TRION:
			sfx.popup(head, "NO TRION", DosStyle.DIM, 1)


## Freezes the world for `seconds` of unscaled frame time, then returns to
## play_speed once no other stop is still running. Counting overlapping stops
## (not wall-clock deadlines) keeps it correct under --write-movie.
func hit_stop(seconds: float) -> void:
	_stops_running += 1
	Engine.time_scale = HIT_STOP_SCALE
	await get_tree().create_timer(seconds, true, false, true).timeout
	_stops_running -= 1
	if _stops_running == 0:
		Engine.time_scale = play_speed


func _exit_tree() -> void:
	if punch:
		Engine.time_scale = 1.0
