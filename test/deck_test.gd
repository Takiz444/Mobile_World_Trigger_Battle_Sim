extends Node
## Headless checks for the card collection (CardDeck) and the card held up to
## the light (FoilCard):
##   godot --headless --path . res://test/deck_test.tscn
## How it looks: test/deck_shot.tscn (headed).

var _failures := 0


func _ready() -> void:
	SquadStore.persist = false
	Wallet.persist = false
	PracticeLevel.persist = false
	WalletClient.offline = true
	HangarUI.offline = true
	SquadStore.reset_to_defaults()
	Wallet.apply({ "coins": 100, "earned": 100, "owned": ["trigger:Senku"] })
	await _deck()
	await _touch()
	_foil()
	await _from_the_hangar()
	await _in_a_match()
	Wallet._listeners.clear()
	print("DECK TEST %s (%d failures)" % ["PASS" if _failures == 0 else "FAIL", _failures])
	get_tree().quit(1 if _failures > 0 else 0)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures += 1
		printerr("  FAIL: ", what)


func _names(list: Array[TriggerCard]) -> Array:
	return list.map(func(c: TriggerCard) -> String: return c.card_name)


func _press(key: Key) -> void:
	var ev := InputEventKey.new()
	ev.keycode = key
	ev.physical_keycode = key
	ev.pressed = true
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _deck() -> void:
	get_window().size = Vector2i(390, 844)
	var deck := CardDeck.open(self, SquadStore.get_squad())
	await get_tree().process_frame
	await get_tree().process_frame
	var names := _names(deck.shown)
	var want: Array = TriggerLibrary.TABLE.keys()
	names.sort()
	want.sort()
	_check(names == want, "every trigger once")
	_check(deck._tiles.size() == want.size() and deck._tiles.all(func(t: CardDeck.Tile) -> bool: return t.face is PixelCard and t.face.card != null), "each a real pixel card")
	# Kinds.
	var total := 0
	for k in range(1, CardDeck.KINDS.size()):
		deck.show_kind(k)
		total += deck.shown.size()
		_check(deck.shown.size() > 0 and deck._tiles.size() == deck.shown.size(), "%s has cards" % CardDeck.KINDS[k])
		_check(deck.shown.all(func(c: TriggerCard) -> bool: return CardDeck.kind_of(c) == k), "%s shows only its own" % CardDeck.KINDS[k])
		_check(deck._filters[k].button_pressed and not deck._filters[0].button_pressed, "its button is down")
	_check(total == want.size(), "the kinds split the deck")
	deck.show_kind(1)
	_check(_names(deck.shown).has("Kogetsu") and not _names(deck.shown).has("Viper"), "Kogetsu is a blade, Viper is not")
	deck.show_kind(0)
	_check(deck.shown.size() == want.size(), "and back to all")
	# Marks.
	var mark := func(n: String) -> String: return str(deck.mark_of(TriggerLibrary.get_card(n))["text"])
	_check(mark.call("Shield") == "SQUAD x6" and mark.call("Kogetsu") == "SQUAD", "in the loadout: how often (%s)" % mark.call("Shield"))
	_check(mark.call("Senku") == "OWNED" and mark.call("Viper") == "OWNED", "owned: bought, or from the start")
	_check(mark.call("Idaten") == "SHOP 900", "still in the Shop, with its price")
	# One card.
	deck.inspect(0)
	_check(deck._inspect.visible and not deck._scroll.visible and deck._foil.card == deck.shown[0] and deck._back.visible, "a card is held up")
	deck.turn(1)
	_check(deck.index == 1 and deck._foil.card == deck.shown[1] and deck._name.text == deck.shown[1].card_name.to_upper(), "the next one")
	deck.turn(-1)
	deck.turn(-1)
	_check(deck.index == deck.shown.size() - 1, "round to the last")
	deck.turn(1)
	_check(deck.index == 0, "and to the first")
	for i in deck.shown.size():
		deck.inspect(i)
		var c := deck.shown[i]
		var text := " ".join(CardDeck.rules(c)).to_lower()
		for part in c.trait_text().split(" · ", false):
			_check(text.contains(part.to_lower()), "%s: every rule is shown (%s)" % [c.card_name, part])
		var said := {}
		for f in CardDeck.facts(c):
			said[f[0]] = f[1]
		_check(said["EQUIP"] == "%d TRION" % c.trion_equip_cost and said.has("SLOT") and said.has("TIME") and said.has("EACH USE"), "%s: its numbers" % c.card_name)
		_check(said.has("HIT") == (c.power > 0), "%s: its damage" % c.card_name)
	# Keys.
	deck.inspect(3)
	_press(KEY_RIGHT)
	_check(deck.index == 4, "the right arrow: next (%d)" % deck.index)
	_press(KEY_LEFT)
	_press(KEY_LEFT)
	_check(deck.index == 2, "the left arrow: previous")
	_press(KEY_ESCAPE)
	_check(deck.index == -1 and deck._scroll.visible, "Esc: back to the deck")
	_press(KEY_DOWN)
	_press(KEY_RIGHT)
	_press(KEY_DOWN)
	_check(deck._cursor == 1 + deck._grid.columns, "arrows walk the deck (%d)" % deck._cursor)
	_press(KEY_ENTER)
	_check(deck.index == 1 + deck._grid.columns, "Enter holds the card up")
	# Room for a thumb, at the phone's size and wide.
	for s in [Vector2(390, 844), Vector2(1280, 720), Vector2(360, 640)]:
		deck.set_anchors_preset(Control.PRESET_TOP_LEFT)
		deck.size = s
		deck._layout()
		await get_tree().process_frame
		for b in deck.find_children("*", "Button", true, false):
			_check(b.size.x >= 44.0 and b.size.y >= 44.0, "%s is %s at %s" % [b.text, b.size, s])
		var all := Rect2(Vector2.ZERO, s)
		for b in [deck._prev, deck._next, deck._back, deck._head.get_node("Close")]:
			_check(all.encloses((b as Button).get_global_rect()), "%s is on the screen at %s" % [b.text, s])
		var card := Rect2(deck._foil.get_global_rect().get_center() - FoilCard.CARD * deck._foil.pixel_size() * 0.5, FoilCard.CARD * deck._foil.pixel_size())
		_check(not card.intersects(deck._prev.get_global_rect()) and not card.intersects(deck._next.get_global_rect()) and not card.intersects(deck._info_scroll.get_global_rect()), "nothing covers the card at %s" % s)
	var log := [0]
	deck.closed.connect(func() -> void: log[0] += 1)
	_press(KEY_ESCAPE)
	_press(KEY_ESCAPE)
	await get_tree().process_frame
	_check(log[0] == 1 and not is_instance_valid(deck) and get_node_or_null("CardDeckLayer") == null, "Esc again: closed, nothing left")


## A tap opens a card; a drag over the deck does not.
func _touch() -> void:
	var c := PixelCard.new()
	c.card = TriggerLibrary.get_card("Viper")
	c.size = Vector2(84, 112)
	c.tap_enabled = true
	add_child(c)
	var taps := [0]
	c.tapped.connect(func(_c: TriggerCard) -> void: taps[0] += 1)
	var click := func(at: Vector2, down: bool) -> void:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = down
		ev.position = at
		c._gui_input(ev)
	click.call(Vector2(40, 40), true)
	click.call(Vector2(42, 41), false)
	click.call(Vector2(40, 40), true)
	click.call(Vector2(40, 90), false)
	_check(taps[0] == 1, "a tap is a tap, a drag is not (%d)" % taps[0])
	var at := PixelCard.parts(Vector2(84, 112))
	_check((at["art"] as Rect2).size == Vector2(48, 48) and (at["face"] as Rect2).encloses(at["window"]) and (at["face"] as Rect2).encloses(at["plate"])
		and not (at["window"] as Rect2).intersects(at["plate"]), "a card's parts lie where they are drawn")
	c.free()


func _foil() -> void:
	var f := FoilCard.new()
	f.size = Vector2(390, 380)
	add_child(f)
	f.set_process(false)
	_check(f.pixel_size() == 3.0, "whole pixels: 3 on a phone (%s)" % f.pixel_size())
	var kinds := {}
	for c in TriggerLibrary.all_cards():
		kinds[FoilCard.foil_of(c)] = true
	_check(kinds.size() == FoilCard.Foil.size(), "every foil is on some card")
	f.show_card(TriggerLibrary.get_card("Shield"))
	_check(f._mat.get_shader_parameter("pattern") == FoilCard.Foil.PRISM and f._face.card.card_name == "Shield", "a shield is a prism")
	var run := func(seconds: float) -> void:
		for i in int(seconds * 60.0):
			f.step(1.0 / 60.0)
	run.call(1.0)
	var a := f.tilt
	run.call(1.0)
	_check(a.distance_to(f.tilt) > 0.02 and f.tilt.length() < 0.4, "left alone it sways a little")
	var move := func(at: Vector2, down: Variant, finger := true) -> void:
		var ev: InputEventMouse
		if down == null:
			ev = InputEventMouseMotion.new()
		else:
			ev = InputEventMouseButton.new()
			ev.button_index = MOUSE_BUTTON_LEFT
			ev.pressed = down
		ev.position = at
		ev.device = InputEvent.DEVICE_ID_EMULATION if finger else 0
		f._gui_input(ev)
	var flicks: Array = []
	f.flicked.connect(func(d: int) -> void: flicks.append(d))
	move.call(Vector2(195, 190), true)
	move.call(Vector2(320, 190), null)
	run.call(1.0)
	_check(absf(f.tilt.x - FoilCard.TURN.x) < 0.03 and absf(f.tilt.y) < 0.03, "it turns under the finger (%s)" % f.tilt)
	move.call(Vector2(320, 190), false)
	run.call(1.5)
	_check(f.tilt.distance_to(f.wanted()) < 0.08 and absf(f.tilt.x) <= FoilCard.SWAY.x + 0.05 and flicks.is_empty(), "let go, it springs back (%s)" % f.tilt)
	move.call(Vector2(195, 20), null, false)
	run.call(1.0)
	_check(f.tilt.y < -0.3, "a mouse turns it without a button (%s)" % f.tilt)
	move.call(Vector2(300, 190), true)
	move.call(Vector2(180, 195), null)
	run.call(0.1)
	move.call(Vector2(180, 195), false)
	move.call(Vector2(100, 190), true)
	run.call(0.1)
	move.call(Vector2(200, 180), false)
	_check(flicks == [1, -1], "a flick left asks for the next card, right for the one before (%s)" % [flicks])
	f.step(5.0)
	_check(f.tilt.length() < 2.0, "a long frame does not throw it")
	f.free()


func _from_the_hangar() -> void:
	for size in [Vector2i(390, 844), Vector2i(1280, 720)]:
		get_window().size = size
		var hub: HangarUI = (load("res://ui/hangar/hangar.tscn") as PackedScene).instantiate()
		add_child(hub)
		await get_tree().process_frame
		_check(hub._nav_buttons.has("cards"), "the menu has the deck at %s" % size)
		(hub._nav_buttons["cards"] as Button).pressed.emit()
		(hub._nav_buttons["cards"] as Button).pressed.emit()
		await get_tree().process_frame
		_check(hub.find_children("CardDeck", "", true, false).size() == 1 or hub.get_node_or_null("CardDeckLayer") != null, "it opens, once")
		_check(hub.current_page() == "home", "over the page that was open")
		hub._deck.close()
		await get_tree().process_frame
		hub.go("cards")
		_check(is_instance_valid(hub._deck), "and opens again")
		hub.free()
	get_window().size = Vector2i(1280, 720)


## Opening the deck in a battle changes nothing about the plan, and the clock
## runs on.
func _in_a_match() -> void:
	get_window().size = Vector2i(390, 844)
	MatchSession.local_seed = 5
	var arena: Node = load("res://levels/arena/arena.tscn").instantiate()
	add_child(arena)
	for i in 5:
		await get_tree().process_frame
	var ctl: ArenaController = arena.get_node("ArenaController")
	var hud: ArenaHUD = arena._hud
	var b := hud._deck_btn
	_check(b.size.x >= 44.0 and b.size.y >= 44.0 and not hud.field_rect().intersects(b.get_global_rect()), "the button is big enough and off the field")
	for c in hud._cards + [hud._next]:
		_check(not b.get_global_rect().intersects((c as Control).get_global_rect()), "and off the cards")
	var plan := JSON.stringify(PlanCodec.encode_plan(ctl._plan))
	var hand: Array = (ctl._decks[ctl._active]["hand"] as Array).duplicate()
	var clock := ctl._clock
	b.pressed.emit()
	await get_tree().process_frame
	var deck := ctl._deck
	_check(is_instance_valid(deck) and deck.mouse_filter == Control.MOUSE_FILTER_STOP, "it opens and keeps taps to itself")
	# A finger and the match's own keys stay in the deck.
	var active := ctl._active
	var log := [0]
	var probe := Probe.new()
	probe.got = log
	arena.add_child(probe)
	for down in [true, false]:
		var touch := InputEventScreenTouch.new()
		touch.position = Vector2(200, 300)
		touch.pressed = down
		Input.parse_input_event(touch)
	Input.flush_buffered_events()
	_press(KEY_SPACE)
	_press(KEY_1)
	_check(log[0] == 0 and ctl._active == active and not ctl._drawing, "nothing reaches the match under it (%d)" % log[0])
	deck.inspect(2)
	for i in 20:
		await get_tree().process_frame
	_check(ctl._clock < clock and not get_tree().paused, "the clock runs on")
	_check(deck._status.text.begins_with("TURN 1 · PLAN "), "and shows in the deck (%s)" % deck._status.text)
	deck.close()
	await get_tree().process_frame
	_check(JSON.stringify(PlanCodec.encode_plan(ctl._plan)) == plan and ctl._decks[ctl._active]["hand"] == hand and ctl._phase == ArenaController.Phase.PLAN, "the plan and the hand are as they were")
	arena.free()


## Counts the input nobody took.
class Probe extends Node:
	var got := [0]

	func _unhandled_input(_ev: InputEvent) -> void:
		got[0] += 1
