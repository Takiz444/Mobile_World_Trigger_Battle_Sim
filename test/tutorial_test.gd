extends Node
## Headless automated test for Tutorial v2 (continuous-time 3-turn onboarding).
## Verifies:
##   1. MapData.tutorial_arena() geometry, open street corridor, and clear LOS
##      between player and Training Bot spawns.
##   2. Turn 1 (Move), Turn 2 (Shield Full Guard absorbs Bot Asteroid + Asteroid
##      counter-hit), and Turn 3 (parallel Move + Kogetsu melee bail-out) through
##      MatchRunner.record_turn (attacks never miss).
##   3. Full TutorialDirector UI state machine on live main.tscn (WELCOME ->
##      Turn 1..3 -> COMPLETED + SquadStore.is_tutorial_completed()).

var _failed := 0


func _ready() -> void:
	SquadStore.persist = false
	PracticeLevel.persist = false
	Wallet.persist = false   # nor the player's coins
	WalletClient.offline = true   # and never claim coins from a real server
	HangarUI.offline = true
	SquadStore.reset_tutorial_progress_for_test()
	_run.call_deferred()


func _ok(cond: bool, msg: String) -> void:
	if cond:
		print("  ok: " + msg)
	else:
		print("  FAIL: " + msg)
		_failed += 1


func _run() -> void:
	_test_arena_and_turn_math()
	await _test_director_e2e()
	print("TUTORIAL TEST PASS" if _failed == 0 else "TUTORIAL TEST FAIL (%d)" % _failed)
	get_tree().quit(0 if _failed == 0 else 1)


func _test_arena_and_turn_math() -> void:
	var arena := MapData.tutorial_arena()
	_ok(arena.tiles.size() == 120, "tutorial_arena has 12x10 = 120 hex tiles")
	_ok(arena.buildings.size() > 0, "tutorial_arena includes flanking buildings")
	_ok(arena.spawns[0].size() == 1 and arena.spawns[1].size() == 1, "tutorial_arena has 1v1 spawns")

	var c := TriggerLibrary.sample_cards()
	var trainee := UnitData.new()
	trainee.unit_name = "Trainee"
	trainee.main_trigger_slots = [c["Kogetsu"], c["Asteroid"], c["Shield"], null]
	trainee.sub_trigger_slots = [c["Shield"], c["Grasshopper"], null, null]
	trainee.talent_stamina = 3   # same as MatchController's Trainee: Shield + Asteroid fit the turn
	Talents.apply(trainee)
	trainee.ensure_slot_arrays()

	var bot := UnitData.new()
	bot.unit_name = "Training Bot"
	bot.main_trigger_slots = [c["Asteroid"], c["Shield"], null, null]
	bot.sub_trigger_slots = [c["Shield"], null, null, null]
	bot.talent_stamina = 3
	Talents.apply(bot)
	bot.base_trion_hp = 60   # same as MatchController's tutorial bot
	bot.ensure_slot_arrays()

	var ms := MatchController._build_tutorial_state([trainee], [bot])
	var p: UnitState = ms.teams[0][0]
	var b: UnitState = ms.teams[1][0]
	var geo := ms.geometry()
	_ok(geo.ground_ok(p.pos) and geo.ground_ok(b.pos), "both tutorial spawns sit on walkable street")
	_ok(Visibility.has_los(ms, p.pos, 0, b.pos, 0), "clear LOS between player and Training Bot spawns")
	_ok(Visibility.spotted(ms, 0, b), "player sees Training Bot on Turn 1")
	_ok(Visibility.spotted(ms, 1, p), "Training Bot sees player on Turn 1")

	# Turn 1: Player moves 3.5 m toward bot; bot looks at player
	var p1 := TurnPlan.new([trainee])
	var mv1 := PlanAction.new(TriggerLibrary.get_move_card())
	mv1.set_point(p.pos + (b.pos - p.pos).normalized() * 3.5, 0)
	p1.add(0, mv1)
	var b1 := TurnPlan.new([bot])
	var lk1 := PlanAction.new(TriggerLibrary.get_look_card())
	lk1.set_point(p.pos, 0)
	b1.add(0, lk1)
	_ok(p1.is_all_valid(ms, ms.teams[0]), "Turn 1 player Move plan is valid")
	MatchRunner.record_turn(ms, p1, b1, func(n: int) -> int: return n)
	_ok(p.pos.distance_to(b.pos) < 5.0, "Turn 1 advances player within 5 m of bot (%.2f m)" % p.pos.distance_to(b.pos))
	_ok(MatchRunner.winner(ms) == -1, "match continues after Turn 1")

	# Turn 2: Player queues Shield (1.5s Full Guard) + Asteroid; bot fires Asteroid at 1.38s
	var p2 := TurnPlan.new([trainee])
	var sh := PlanAction.new(TriggerLibrary.get_card("Shield"))
	sh.hold = TurnPlan.DEFAULT_SHIELD_HOLD
	p2.add(0, sh)
	var ast := PlanAction.new(TriggerLibrary.get_card("Asteroid"))
	ast.target_unit = 0
	p2.add(0, ast)
	var b2 := TurnPlan.new([bot])
	var bot_shot := PlanAction.new(TriggerLibrary.get_card("Asteroid"))
	bot_shot.target_unit = 0
	b2.add(0, bot_shot)
	_ok(p2.is_all_valid(ms, ms.teams[0]), "Turn 2 Shield + Asteroid plan is valid")
	var hp_before := p.trion_hp
	MatchRunner.record_turn(ms, p2, b2, func(n: int) -> int: return n)
	var taken := hp_before - p.trion_hp
	# Both sides also pay Asteroid's Trion when it fires (TriggerCard.trion_use_cost).
	var shot_cost: int = TriggerLibrary.USE_COST["Asteroid"]
	_ok(taken - shot_cost < 5 * TurnEngine.DAMAGE_SCALE, "Full Guard Shield mitigates Training Bot's Asteroid (took %d dmg + %d spent)" % [taken - shot_cost, shot_cost])
	_ok(b.trion_hp == 60 - 30 - shot_cost, "Player's Asteroid hits Training Bot for 30, and it paid %d to fire (got %d)" % [shot_cost, b.trion_hp])

	# Turn 3: Parallel Move (into melee reach) + Kogetsu melee finisher
	var p3 := TurnPlan.new([trainee])
	var mv3 := PlanAction.new(TriggerLibrary.get_move_card())
	mv3.set_point(b.pos + (p.pos - b.pos).normalized() * 1.15, 0)
	p3.add(0, mv3)
	var kog := PlanAction.new(TriggerLibrary.get_card("Kogetsu"))
	kog.target_unit = 0
	p3.add(0, kog)
	var b3 := TurnPlan.new([bot])
	var lk3 := PlanAction.new(TriggerLibrary.get_look_card())
	lk3.set_point(p.pos, 0)
	b3.add(0, lk3)
	_ok(p3.is_all_valid(ms, ms.teams[0]), "Turn 3 parallel Move + Kogetsu plan is valid")
	MatchRunner.record_turn(ms, p3, b3, func(n: int) -> int: return n)
	_ok(b.is_bailed, "Training Bot bails out from parallel Move + Kogetsu")
	_ok(MatchRunner.winner(ms) == 0, "Player wins tutorial on Turn 3")


func _test_director_e2e() -> void:
	MatchSession.mode = MatchSession.Mode.LOCAL
	MatchSession.live = false
	MatchSession.test_stage = false
	MatchSession.tutorial = true
	var main_scene: Node = load("res://levels/board/main.tscn").instantiate()
	add_child(main_scene)
	await get_tree().process_frame
	await get_tree().process_frame

	var controller := main_scene.get_node("MatchController") as MatchController
	var timeline := main_scene.get_node("UILayer/TimelineUI") as TimelineUI
	var director := controller.get_node("TutorialDirector") as TutorialDirector
	_ok(director != null, "TutorialDirector mounted in main.tscn when MatchSession.tutorial = true")
	_ok(director.current_step == TutorialDirector.Step.WELCOME, "Tutorial starts on WELCOME step")

	# Click Start Tutorial
	director._on_action_pressed()
	_ok(director.current_step == TutorialDirector.Step.T1_TAP_MOVE, "WELCOME -> T1_TAP_MOVE")

	# Turn 1: tap Move -> pick recommended spot -> submit
	timeline._on_card_tapped(TriggerLibrary.get_move_card())
	_ok(director.current_step == TutorialDirector.Step.T1_PICK_STREET, "T1_TAP_MOVE -> T1_PICK_STREET")
	var spot1 := director.get_recommended_spot()
	controller._on_point_selected(spot1, 0, -1)
	_ok(director.current_step == TutorialDirector.Step.T1_SUBMIT, "T1_PICK_STREET -> T1_SUBMIT")
	# Resolve directly via Turn 1 completion hook to avoid long realtime sleep in headless test
	var frames1 := MatchRunner.record_turn(
		controller._truth, timeline.get_plan(), _bot_look(controller), func(n: int) -> int: return n
	)
	_ok(frames1[0].size() > 1, "Turn 1 recorded replay frames")
	controller._after_resolution(MatchRunner.winner(controller._truth))
	_ok(director.current_step == TutorialDirector.Step.T2_TAP_SHIELD, "Turn 1 resolved -> T2_TAP_SHIELD")

	# Turn 2: Shield -> Asteroid -> aim Bot -> submit
	timeline._on_card_tapped(TriggerLibrary.get_card("Shield"))
	_ok(director.current_step == TutorialDirector.Step.T2_TAP_ASTEROID, "T2_TAP_SHIELD -> T2_TAP_ASTEROID")
	timeline._on_card_tapped(TriggerLibrary.get_card("Asteroid"))
	_ok(director.current_step == TutorialDirector.Step.T2_AIM_BOT, "T2_TAP_ASTEROID -> T2_AIM_BOT")
	controller._on_point_selected(controller.get_tutorial_enemy().pos, 0, -1)
	_ok(director.current_step == TutorialDirector.Step.T2_SUBMIT, "T2_AIM_BOT -> T2_SUBMIT")
	var b2 := TurnPlan.new([controller._truth.teams[1][0].unit_data])
	var bshot := PlanAction.new(TriggerLibrary.get_card("Asteroid"))
	bshot.target_unit = 0
	b2.add(0, bshot)
	MatchRunner.record_turn(controller._truth, timeline.get_plan(), b2, func(n: int) -> int: return n)
	controller._after_resolution(MatchRunner.winner(controller._truth))
	_ok(director.current_step == TutorialDirector.Step.T3_TAP_MOVE, "Turn 2 resolved -> T3_TAP_MOVE")

	# Turn 3: Move -> close spot -> Kogetsu -> aim Bot -> submit -> COMPLETED
	timeline._on_card_tapped(TriggerLibrary.get_move_card())
	_ok(director.current_step == TutorialDirector.Step.T3_PICK_CLOSE, "T3_TAP_MOVE -> T3_PICK_CLOSE")
	controller._on_point_selected(director.get_recommended_spot(), 0, -1)
	_ok(director.current_step == TutorialDirector.Step.T3_TAP_KOGETSU, "T3_PICK_CLOSE -> T3_TAP_KOGETSU")
	timeline._on_card_tapped(TriggerLibrary.get_card("Kogetsu"))
	_ok(director.current_step == TutorialDirector.Step.T3_AIM_MELEE, "T3_TAP_KOGETSU -> T3_AIM_MELEE")
	controller._on_point_selected(controller.get_tutorial_enemy().pos, 0, -1)
	_ok(director.current_step == TutorialDirector.Step.T3_SUBMIT, "T3_AIM_MELEE -> T3_SUBMIT")
	MatchRunner.record_turn(controller._truth, timeline.get_plan(), _bot_look(controller), func(n: int) -> int: return n)
	controller._after_resolution(MatchRunner.winner(controller._truth))
	_ok(director.current_step == TutorialDirector.Step.COMPLETED, "Turn 3 bail-out -> COMPLETED")
	_ok(SquadStore.is_tutorial_completed(), "SquadStore marks tutorial completed")

	# Clean up
	main_scene.queue_free()
	MatchSession.tutorial = false


func _bot_look(controller: MatchController) -> TurnPlan:
	var b := TurnPlan.new([controller._truth.teams[1][0].unit_data])
	var lk := PlanAction.new(TriggerLibrary.get_look_card())
	lk.set_point(controller._truth.teams[0][0].pos, 0)
	b.add(0, lk)
	return b
