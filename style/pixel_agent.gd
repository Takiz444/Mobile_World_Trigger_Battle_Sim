class_name PixelAgent
extends RefCounted
## A squad character as pixel art in the DOS look, dressed in its loadout:
## the menus' picture of who a unit is and what it carries (AgentView
## animates it). Original art drawn here in code, on a W x H canvas, in
## DosStyle's 16 colours only, with a 1-pixel ink outline like the card
## sprites.
##
##   Suit    the unit's colour (UiTheme.unit_color: its most-held trigger
##           type), snapped the way the menus' palette pass snaps the unit
##           badge, so suit and badge always match.
##   Hands   Main triggers go in the right hand (screen left, the character
##           faces you), Sub triggers in the left hand (screen right). Each
##           hand holds one trigger: the focused slot when it can be held,
##           else the first weapon on that side, else the first Shield.
##   Gear    everything else equipped shows too: blades sheathed at the hip,
##           rifles slung on the back, Trion cubes orbiting the head, a Shield
##           as a hex on the forearm, Bagworm as a cape, Grasshopper as
##           glowing ankle bands, Spider as a wire spool on the belt.
##
## What a trigger looks like follows its rules (type and traits: guard,
## flexible, sniper range, demolish, jump), and its colours come from its
## DosStyle.ART entry, so a new trigger is drawn without new art here.

const W := 48
const H := 58
## Canvas row of the soles (the stage puts the floor under it).
const FEET_Y := 51
## Hand centres: [main / right hand (screen left), sub / left hand].
const HAND: Array[Vector2i] = [Vector2i(14, 33), Vector2i(33, 33)]
## Screen x direction pointing away from the body, per hand.
const OUT: Array[int] = [-1, 1]
## Hip anchors for sheathed blades, per side.
const HIP: Array[Vector2i] = [Vector2i(17, 33), Vector2i(30, 33)]
## Top-left of each 2x2 eye (AgentView blinks them).
const EYES: Array[Vector2i] = [Vector2i(19, 12), Vector2i(27, 12)]
const SKIN := DosStyle.WHITE
const SKIN_SHADE := DosStyle.LGRAY
const EYE := DosStyle.LBLUE
const TRIM := DosStyle.WHITE

enum Kind { NONE, BLADE, BLADE_SHORT, BLADE_BROAD, CUBE, RIFLE, RIFLE_HEAVY, SHIELD, CLOAK, JUMP, WIRE }

## Hair per character (index = squad position, wrapping): colour, highlight.
const HAIR: Array[Vector2i] = [
	Vector2i(DosStyle.BLACK, DosStyle.DGRAY),     # spiky
	Vector2i(DosStyle.BROWN, DosStyle.YELLOW),    # side-swept
	Vector2i(DosStyle.MAGENTA, DosStyle.LMAGENTA), # long
]


## How `card` is drawn on a character.
static func kind_of(card: TriggerCard) -> int:
	if card == null:
		return Kind.NONE
	match card.card_type:
		TriggerCard.CardType.MELEE:
			if card.guard:
				return Kind.BLADE_BROAD
			return Kind.BLADE_SHORT if card.flexible else Kind.BLADE
		TriggerCard.CardType.RANGED:
			if card.staggers:
				return Kind.BLADE_BROAD   # the blade itself is thrown
			if UiTheme.category_of(card) == "sniper":
				return Kind.RIFLE_HEAVY if card.demolish or card.power >= 8 else Kind.RIFLE
			return Kind.CUBE
		TriggerCard.CardType.SHIELD:
			return Kind.SHIELD
		TriggerCard.CardType.STEALTH:
			return Kind.CLOAK
		TriggerCard.CardType.UTILITY:
			if card.cuts:
				return Kind.BLADE
			return Kind.JUMP if (card.jump or card.dash or card.teleport) else Kind.WIRE
	return Kind.NONE


static func is_weapon(kind: int) -> bool:
	return kind in [Kind.BLADE, Kind.BLADE_SHORT, Kind.BLADE_BROAD, Kind.CUBE, Kind.RIFLE, Kind.RIFLE_HEAVY]


## Can be held in a hand (worn gear can't).
static func is_holdable(kind: int) -> bool:
	return is_weapon(kind) or kind == Kind.SHIELD


## The slot index held in one hand, or -1 (empty hand). `focus`: a slot to
## hold if its trigger can be held (a hovered or selected slot).
static func hand_index(slots: Array, focus: int = -1) -> int:
	if focus >= 0 and focus < slots.size() and is_holdable(kind_of(slots[focus] as TriggerCard)):
		return focus
	for i in slots.size():
		if is_weapon(kind_of(slots[i] as TriggerCard)):
			return i
	for i in slots.size():
		if kind_of(slots[i] as TriggerCard) == Kind.SHIELD:
			return i
	return -1


## A copy of `u` with `card` in one slot (the Loadout page's try-on). Only
## the slots and name are copied: enough for the look and the unit colour.
static func with_slot(u: UnitData, slot_is_sub: bool, index: int, card: TriggerCard) -> UnitData:
	var v := UnitData.new()
	v.unit_name = u.unit_name
	v.skin = u.skin
	v.main_trigger_slots = u.main_trigger_slots.duplicate()
	v.sub_trigger_slots = u.sub_trigger_slots.duplicate()
	v.ensure_slot_arrays()
	v.set_slot(card, slot_is_sub, index)
	return v


## A copy of `u` wearing skin `key` (the Shop's preview; `u` is untouched).
static func wearing(u: UnitData, key: String) -> UnitData:
	var v := with_slot(u, false, 0, u.get_slot(false, 0))
	v.skin = key
	return v


## The look of unit `u`: see compose. `variant`: the character's squad
## position (hair). `focus`: (side 0 main / 1 sub, slot) to hold, or x < 0.
static func for_unit(u: UnitData, variant: int, focus := Vector2i(-1, -1)) -> Dictionary:
	return compose(u.main_trigger_slots, u.sub_trigger_slots, UiTheme.unit_color(u), variant, focus, u.skin)


## Head-and-shoulders crop of the character (HEADSHOT px square, centred on
## the face), masked to a circle so it sits inside a round badge.
const HEADSHOT := 26
## Canvas pixel of the headshot's top-left (the face sits a little high, so
## the collar and shoulder stripes show under the chin).
const HEADSHOT_AT := Vector2i(11, 0)
static var _headshots := {}


## The squad position (hair) of `u`: its index in the player's squad (by
## identity, then by name), else a stable pick from its name, so the same
## character always gets the same face on every screen.
static func variant_of(u: UnitData) -> int:
	var squad := SquadStore.get_squad()
	for i in squad.size():
		if squad[i] == u:
			return i
	for i in squad.size():
		if squad[i].unit_name == u.unit_name:
			return i
	return posmod(hash(u.unit_name), HAIR.size())


## Unit `u`'s headshot texture (the profile picture on every badge), drawn in
## its loadout and colour like the full character. Cached by look.
static func headshot(u: UnitData, variant: int = -1) -> ImageTexture:
	var v := variant if variant >= 0 else variant_of(u)
	var look := for_unit(u, v)
	var key := str(look["key"])
	if _headshots.has(key):
		return _headshots[key]
	var src: Image = look["image"]
	var img := Image.create(HEADSHOT, HEADSHOT, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	img.blit_rect(src, Rect2i(HEADSHOT_AT, Vector2i(HEADSHOT, HEADSHOT)), Vector2i.ZERO)
	# Orbiting Trion cubes are drawn live by AgentView; a badge gets one
	# still cube per shooter trigger over the shoulder instead.
	var cubes: Array = look.get("cubes", [])
	for k in mini(cubes.size(), 2):
		var c: Dictionary = cubes[k]
		var at := Vector2i(3 + k * 17, 17)
		for y in 3:
			for x in 3:
				img.set_pixel(at.x + x, at.y + y, c["core"] if y < 2 else c["edge"])
	# Circle mask: the badge ring frames it.
	var r := HEADSHOT * 0.5
	for y in HEADSHOT:
		for x in HEADSHOT:
			var d := Vector2(x + 0.5 - r, y + 0.5 - r).length()
			if d > r:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
	var tex := ImageTexture.create_from_image(img)
	if _headshots.size() > 64:
		_headshots.clear()
	_headshots[key] = tex
	return tex


## Draws a character. Returns:
##   image   W x H RGBA, palette colours and transparency only
##   hands   [main slot index, sub slot index] held (-1 empty)
##   held    [main card, sub card] held (null empty)
##   cubes   Trion cubes AgentView animates: {at: Vector2 (canvas px),
##           core, edge: Color, held: bool, side: int}; orbiting ones
##           (held false) carry their index and count
##   glints  Array of PackedVector2Array: blade / barrel lines a glint runs along
##   jump    Grasshopper equipped (the character hops)
##   aura    palette index of the skin's stage glow (-1: the standard stage)
##   sparkle / petals   the skin's stage extras (AgentView)
##   visor   the eyes are covered (AgentView doesn't blink them)
##   key     changes whenever anything drawn changes
## `skin`: a ShopCatalog skin key (ShopArt.SKIN_LOOKS dresses it); "" is
## the standard suit in the unit's colour.
static func compose(main: Array, sub: Array, suit_color: Color, variant: int, focus := Vector2i(-1, -1),
		skin: String = "") -> Dictionary:
	var a := _Canvas.new()
	var sides: Array = [main, sub]
	var hands: Array[int] = [
		hand_index(main, focus.y if focus.x == 0 else -1),
		hand_index(sub, focus.y if focus.x == 1 else -1)]
	var held: Array = [null, null]
	var sheath: Array = [null, null]
	var forearm_hex := [false, false]
	var slung: Array[TriggerCard] = []
	var orbit: Array[TriggerCard] = []
	var cloak := false
	var jump := false
	var wire := false
	for side in 2:
		var slots: Array = sides[side]
		for i in slots.size():
			var card := slots[i] as TriggerCard
			var kind := kind_of(card)
			if kind == Kind.NONE:
				continue
			if i == hands[side]:
				held[side] = card
				continue
			match kind:
				Kind.BLADE, Kind.BLADE_SHORT, Kind.BLADE_BROAD:
					if sheath[side] == null:
						sheath[side] = card
				Kind.RIFLE, Kind.RIFLE_HEAVY:
					if slung.size() < 2:
						slung.append(card)
				Kind.CUBE:
					if orbit.size() < 4:
						orbit.append(card)
				Kind.SHIELD:
					forearm_hex[side] = true
				Kind.CLOAK:
					cloak = true
				Kind.JUMP:
					jump = true
				Kind.WIRE:
					wire = true

	var tone := DosStyle.tones(DosStyle.nearest(suit_color))
	var suit := DosStyle.c(tone.x)
	var suit_dark := DosStyle.c(tone.y)
	var hair := HAIR[posmod(variant, HAIR.size())]
	var trim := DosStyle.c(TRIM)
	var dress := ShopArt.skin_look(skin)
	if not dress.is_empty():
		var s: Array = dress.get("suit", [-1, -1])
		if int(s[0]) >= 0:
			suit = DosStyle.c(int(s[0]))
			suit_dark = DosStyle.c(int(s[1]))
		if int(dress.get("trim", -1)) >= 0:
			trim = DosStyle.c(int(dress["trim"]))
		var hc: Array = dress.get("hair", [-1, -1])
		if int(hc[0]) >= 0:
			hair = Vector2i(int(hc[0]), int(hc[1]))
	var glints: Array[PackedVector2Array] = []

	# Behind the body: cape, slung rifles.
	if cloak:
		_cape(a)
	for k in slung.size():
		_slung_rifle(a, slung[k], k == 1)
	if posmod(variant, HAIR.size()) == 2:
		_long_hair_back(a, DosStyle.c(hair.x))
	var accessory := str(dress.get("accessory", ""))
	var accent := DosStyle.c(int(dress.get("accent", DosStyle.WHITE)))
	if accessory == "scarf":
		_scarf_tail(a, accent)
	_body(a, suit, suit_dark, trim)
	for side in 2:
		if sheath[side] != null:
			_sheath(a, side)
	_arms(a, suit, suit_dark, trim)
	_head(a)
	_hair(a, posmod(variant, HAIR.size()), DosStyle.c(hair.x), DosStyle.c(hair.y))
	_accessory(a, accessory, accent)
	if cloak:
		a.sym(19, 19, 19, DosStyle.c(DosStyle.LMAGENTA))   # cape clasps
	if wire:
		_spool(a)

	# Held triggers (cubes float: AgentView draws them).
	var cubes: Array[Dictionary] = []
	for side in 2:
		var card := held[side] as TriggerCard
		match kind_of(card):
			Kind.BLADE:
				glints.append(_blade(a, side, card))
			Kind.BLADE_SHORT:
				glints.append(_blade_short(a, side, card))
			Kind.BLADE_BROAD:
				glints.append(_blade_broad(a, side, card))
			Kind.RIFLE:
				glints.append(_rifle(a, side, card, false))
			Kind.RIFLE_HEAVY:
				glints.append(_rifle(a, side, card, true))
			Kind.CUBE:
				var at := Vector2(HAND[side]) + Vector2(OUT[side] * 3, -7)
				cubes.append({ "at": at, "core": DosStyle.core_color(card), "edge": DosStyle.edge_color(card),
					"held": true, "side": side })
	for k in orbit.size():
		cubes.append({ "at": Vector2(23.5, 9.0), "core": DosStyle.core_color(orbit[k]), "edge": DosStyle.edge_color(orbit[k]),
			"held": false, "side": -1, "index": k, "count": orbit.size() })

	a.outline()

	# Trion light: no ink outline (it glows, and the Shield is see-through).
	for side in 2:
		if kind_of(held[side] as TriggerCard) == Kind.SHIELD:
			_shield(a, a.hand(side, 6, -4), 5, DosStyle.c(DosStyle.LCYAN), DosStyle.c(DosStyle.CYAN))
		if forearm_hex[side]:
			_shield(a, Vector2i(HAND[side].x, 26), 2, DosStyle.c(DosStyle.LCYAN), DosStyle.c(DosStyle.CYAN))
	if jump:
		a.sym(47, 18, 22, DosStyle.c(DosStyle.LGREEN))

	var key := "%d|%d|%d|%d|%s" % [hash(a.img.get_data()), cubes.size(), hash(str(cubes)), int(jump), skin]
	return { "image": a.img, "hands": hands, "held": held, "cubes": cubes, "glints": glints,
		"jump": jump, "key": key, "aura": int(dress.get("aura", -1)), "sparkle": bool(dress.get("sparkle", false)),
		"petals": bool(dress.get("petals", false)), "visor": accessory == "visor" }


# --- Body ----------------------------------------------------------------------

static func _body(a: _Canvas, suit: Color, suit_dark: Color, trim: Color) -> void:
	var ink := DosStyle.INK
	# Boots: dark grey on a black sole (black would vanish into the shadow).
	a.sym(48, 18, 22, DosStyle.c(DosStyle.DGRAY))
	for y in range(49, 51):
		a.sym(y, 17, 22, DosStyle.c(DosStyle.DGRAY))
	a.sym(51, 17, 22, ink)
	a.sym(49, 18, 18, DosStyle.c(DosStyle.LGRAY))
	# Legs with knee pads in the suit colour.
	for y in range(37, 48):
		a.sym(y, 18, 22, suit_dark)
	for y in [42, 43]:
		a.sym(y, 19, 21, suit)
	for y in range(33, 37):
		a.sym(y, 18, 23, suit_dark)
	# Belt and buckle.
	a.sym(32, 17, 23, ink)
	a.rect(23, 32, 24, 32, DosStyle.c(DosStyle.YELLOW))
	# Jacket: shoulders, body, flared hem with a trim line, shading on the
	# right (light comes from the upper left), front opening, chest emblem.
	a.sym(19, 17, 23, suit)
	a.sym(20, 16, 23, suit)
	for y in range(21, 32):
		a.sym(y, 17, 23, suit)
		a.px(30, y, suit_dark)
		a.px(23, y, suit_dark)
	a.sym(30, 16, 16, suit)
	a.px(31, 30, suit_dark)
	a.sym(31, 16, 23, trim)
	a.rect(26, 23, 28, 25, ink)
	a.px(27, 24, DosStyle.c(DosStyle.LCYAN))
	# Collar and neck.
	a.sym(18, 20, 21, suit)
	a.rect(22, 18, 25, 18, DosStyle.c(SKIN_SHADE))
	a.sym(19, 20, 21, trim)
	a.rect(23, 19, 24, 19, DosStyle.c(SKIN_SHADE))
	a.rect(23, 20, 24, 20, ink)
	# Shoulder stripes.
	a.sym(20, 16, 17, trim)


static func _arms(a: _Canvas, suit: Color, suit_dark: Color, trim: Color) -> void:
	a.sym(20, 14, 15, suit)
	for y in range(21, 31):
		a.sym(y, 13, 15, suit)
		a.px(34, y, suit_dark)
	a.sym(31, 13, 15, trim)
	for side in 2:
		_hand(a, side)
	a.px(34, 32, DosStyle.c(SKIN_SHADE))
	a.px(34, 33, DosStyle.c(SKIN_SHADE))


## A fist (drawn again over a held rifle's grip).
static func _hand(a: _Canvas, side: int) -> void:
	var skin := DosStyle.c(SKIN)
	var c := HAND[side]
	a.rect(c.x - 1, c.y - 1, c.x + 1, c.y, skin)
	a.rect(mini(c.x, c.x - OUT[side]), c.y + 1, maxi(c.x, c.x - OUT[side]), c.y + 1, skin)


static func _head(a: _Canvas) -> void:
	var skin := DosStyle.c(SKIN)
	var shade := DosStyle.c(SKIN_SHADE)
	a.sym(6, 19, 23, skin)
	a.sym(7, 18, 23, skin)
	for y in range(8, 16):
		a.sym(y, 17, 23, skin)
	a.sym(16, 18, 23, skin)
	a.sym(17, 20, 23, skin)
	for y in range(9, 16):
		a.px(30, y, shade)
	a.rect(28, 16, 29, 16, shade)
	a.rect(26, 17, 27, 17, shade)
	a.rect(16, 12, 16, 13, skin)    # ears
	a.rect(31, 12, 31, 13, shade)
	for e in EYES:
		a.rect(e.x, e.y, e.x + 1, e.y, DosStyle.INK)
		a.rect(e.x, e.y + 1, e.x + 1, e.y + 1, DosStyle.c(EYE))
	a.rect(23, 15, 24, 15, shade)   # mouth


static func _hair(a: _Canvas, style: int, hair: Color, hi: Color) -> void:
	a.sym(4, 19, 23, hair)
	a.sym(5, 18, 23, hair)
	for y in range(6, 10):
		a.sym(y, 17, 23, hair)
	for y in range(10, 13):
		a.sym(y, 17, 17, hair)       # sideburns
	match style:
		0:  # spiky
			a.sym(3, 18, 19, hair)
			a.sym(3, 23, 23, hair)
			a.sym(2, 18, 18, hair)
			a.sym(2, 23, 23, hair)
			a.sym(10, 18, 18, hair)
			a.sym(10, 21, 22, hair)
			a.rect(20, 5, 22, 5, hi)
			a.rect(19, 6, 20, 6, hi)
		1:  # side-swept
			a.sym(3, 20, 23, hair)
			a.rect(17, 10, 26, 10, hair)
			a.rect(17, 11, 18, 11, hair)
			a.rect(21, 5, 24, 5, hi)
			a.rect(20, 6, 21, 6, hi)
		_:  # long: bangs, and locks down to the shoulders
			a.sym(3, 20, 23, hair)
			a.sym(10, 18, 19, hair)
			a.sym(10, 23, 23, hair)
			for y in range(10, 22):
				a.sym(y, 16, 16, hair)
			a.rect(20, 5, 23, 5, hi)
			a.rect(16, 11, 16, 13, hi)


# --- Skin accessories ------------------------------------------------------------

## A skin's headgear / neckwear (ShopArt.SKIN_LOOKS accessory), drawn over
## the head and hair before the ink outline. The head spans x 17..30 and
## rows 4..17; the eyes are rows 12..13.
static func _accessory(a: _Canvas, kind: String, accent: Color) -> void:
	var ink := DosStyle.INK
	var white := DosStyle.c(DosStyle.WHITE)
	match kind:
		"visor":
			# A glowing band over the eyes with a shine on its upper edge.
			a.rect(17, 11, 30, 13, accent)
			a.rect(17, 11, 30, 11, DosStyle.c(DosStyle.tones(DosStyle.nearest(accent)).y))
			a.rect(19, 12, 21, 12, white)
			a.px(16, 12, ink)
			a.px(31, 12, ink)
		"scarf":
			# Wrapped around the neck; the tail is drawn behind the body.
			a.sym(18, 19, 23, accent)
			a.sym(19, 18, 23, accent)
			a.rect(26, 20, 29, 20, accent)
			a.rect(20, 19, 21, 19, DosStyle.c(DosStyle.tones(DosStyle.nearest(accent)).y))
		"headband":
			a.rect(17, 8, 30, 9, accent)
			a.rect(23, 8, 24, 9, white)        # the plate
			a.rect(31, 9, 33, 9, accent)       # tails
			a.rect(32, 10, 35, 10, accent)
			a.px(36, 11, accent)
		"headset":
			# Band over the crown, ear cup, and a mic toward the mouth.
			a.rect(17, 3, 30, 3, DosStyle.c(DosStyle.DGRAY))
			a.rect(15, 10, 16, 14, DosStyle.c(DosStyle.DGRAY))
			a.rect(15, 11, 15, 13, accent)
			a.line(Vector2i(16, 15), Vector2i(20, 16), DosStyle.c(DosStyle.DGRAY))
			a.px(21, 16, accent)
		"flower":
			# A five-petal blossom pinned over one ear.
			var c := Vector2i(28, 5)
			for o in [Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(-1, 1), Vector2i(1, 1)]:
				a.px(c.x + o.x, c.y + o.y, DosStyle.c(DosStyle.LMAGENTA))
			a.px(c.x, c.y, DosStyle.c(DosStyle.YELLOW))
			a.px(c.x, c.y + 1, accent)
		"horns":
			# Trion horns: from the temples, curving up and out, bright tips.
			for side in 2:
				var sx := -1 if side == 0 else 1
				var base := Vector2i(19 if side == 0 else 28, 4)
				a.line(base, base + Vector2i(sx * 2, -3), DosStyle.c(DosStyle.DGRAY))
				a.px(base.x + sx, base.y, DosStyle.c(DosStyle.DGRAY))
				a.px(base.x + sx * 2, base.y - 3, accent)
				a.px(base.x + sx * 3, base.y - 4, accent)
		"crown":
			# A crown of light on the hair: band, three points, a jewel.
			a.rect(19, 3, 28, 3, accent)
			a.rect(19, 2, 28, 2, DosStyle.c(DosStyle.BROWN))
			for x in [19, 23, 24, 28]:
				a.px(x, 1, accent)
			for x in [19, 28]:
				a.px(x, 0, white)
			a.px(23, 0, accent)
			a.px(24, 0, accent)
			a.rect(23, 2, 24, 2, DosStyle.c(DosStyle.LRED))


## The scarf's tail, fluttering out behind one shoulder (under the body).
static func _scarf_tail(a: _Canvas, accent: Color) -> void:
	var dark := DosStyle.c(DosStyle.tones(DosStyle.nearest(accent)).y)
	var pts := [Vector2i(30, 19), Vector2i(32, 20), Vector2i(34, 21), Vector2i(36, 21), Vector2i(38, 22)]
	for p in pts:
		a.rect(p.x, p.y, p.x + 1, p.y + 1, accent)
	a.px(39, 24, dark)
	a.px(37, 23, dark)


static func _long_hair_back(a: _Canvas, hair: Color) -> void:
	for y in range(8, 20):
		a.sym(y, 15, 16, hair)


# --- Gear ------------------------------------------------------------------------

## Bagworm: a dark cape from the shoulders, flaring to a ragged hem.
static func _cape(a: _Canvas) -> void:
	var cape := DosStyle.c(DosStyle.DGRAY)
	var fold := DosStyle.INK
	a.sym(17, 17, 23, cape)
	for y in range(18, 48):
		var left := 16 - (y - 18) / 3
		a.sym(y, left, 23, cape)
		if y >= 26 and y < 47:
			a.sym(y, left + 3, left + 3, fold)
	for x in range(6, 42):
		if (x / 2) % 2 == 0:
			a.px(x, 48, cape)


## A rifle slung across the back, stock low on one side, muzzle over the
## other shoulder (two cross).
static func _slung_rifle(a: _Canvas, card: TriggerCard, mirrored: bool) -> void:
	var from := Vector2i(10, 46)
	var to := Vector2i(37, 9)
	if mirrored:
		from = Vector2i(W - 1 - from.x, from.y)
		to = Vector2i(W - 1 - to.x, to.y)
	var body := a.line(from, to, DosStyle.c(DosStyle.DGRAY))
	var edge := Vector2i(1, 0)
	for p in body:
		a.px(int(p.x) + edge.x, int(p.y), DosStyle.c(DosStyle.LGRAY))
	a.px(to.x, to.y, DosStyle.core_color(card))
	a.px(to.x + edge.x, to.y, DosStyle.core_color(card))


## A blade sheathed at the hip: hilt up by the belt, scabbard angled out.
static func _sheath(a: _Canvas, side: int) -> void:
	var o := OUT[side]
	var h := HIP[side]
	var at := func(u: int, v: int) -> Vector2i: return Vector2i(h.x + o * u, h.y + v)
	var scab: PackedVector2Array = a.line(at.call(0, 2), at.call(4, 14), DosStyle.INK)
	for p in scab:
		a.px(int(p.x) - o, int(p.y), DosStyle.c(DosStyle.DGRAY))
	a.line(at.call(-1, -1), at.call(-3, -4), DosStyle.c(DosStyle.BROWN))
	var g1: Vector2i = at.call(0, 1)
	var g2: Vector2i = at.call(-1, 1)
	a.px(g1.x, g1.y, DosStyle.c(DosStyle.YELLOW))
	a.px(g2.x, g2.y, DosStyle.c(DosStyle.YELLOW))


## Spider: a wire spool on the belt with a loose end.
static func _spool(a: _Canvas) -> void:
	var y := DosStyle.c(DosStyle.YELLOW)
	var w := DosStyle.c(DosStyle.LGRAY)
	a.rect(26, 33, 29, 36, y)
	a.rect(27, 34, 28, 35, w)
	for p in [Vector2i(29, 37), Vector2i(30, 39), Vector2i(30, 41), Vector2i(31, 43)]:
		a.px(p.x, p.y, w)


# --- Held triggers -----------------------------------------------------------------

## A long blade (Kogetsu): guard over the fist, blade raised and angled out.
static func _blade(a: _Canvas, side: int, card: TriggerCard) -> PackedVector2Array:
	var core := DosStyle.core_color(card)
	var edge := DosStyle.edge_color(card)
	var pts := a.line(a.hand(side, 0, -3), a.hand(side, 6, -21), core)
	for i in pts.size() - 1:
		a.px(int(pts[i].x) + OUT[side], int(pts[i].y), edge)
	for u in range(-1, 3):
		var g := a.hand(side, u, -2)
		a.px(g.x, g.y, DosStyle.c(DosStyle.YELLOW))
	var p := a.hand(side, 0, 2)
	a.px(p.x, p.y, DosStyle.c(DosStyle.BROWN))
	return pts


## A short, curving blade straight out of the hand (Scorpion: flexible).
static func _blade_short(a: _Canvas, side: int, card: TriggerCard) -> PackedVector2Array:
	var core := DosStyle.core_color(card)
	var edge := DosStyle.edge_color(card)
	var pts := a.line(a.hand(side, 0, -2), a.hand(side, 2, -8), core)
	pts.append_array(a.line(a.hand(side, 2, -8), a.hand(side, 5, -12), core))
	for i in pts.size() - 1:
		a.px(int(pts[i].x) + OUT[side], int(pts[i].y), edge)
	return pts


## A broad guarding blade (Raygust: guard): wide, straight, rimmed.
static func _blade_broad(a: _Canvas, side: int, card: TriggerCard) -> PackedVector2Array:
	var rim := DosStyle.core_color(card)
	var fill := DosStyle.c(DosStyle.LCYAN)
	var shade := DosStyle.edge_color(card)
	var rim_line := PackedVector2Array()
	for v in range(-16, -2):
		for u in range(1, 5):
			var p := a.hand(side, u, v)
			a.px(p.x, p.y, rim if u == 1 else (shade if u == 4 else fill))
		rim_line.insert(0, Vector2(a.hand(side, 1, v)))
	for u in [2, 3]:
		var t := a.hand(side, u, -17)
		a.px(t.x, t.y, fill)
	for u in range(-1, 6):
		var g := a.hand(side, u, -2)
		a.px(g.x, g.y, DosStyle.c(DosStyle.YELLOW))
	return rim_line


## A sniper rifle held upright at the side, barrel angled out; `heavy`
## (Ibis: demolish) is bulkier with a muzzle brake. A dark body with a light
## inner edge reads on any suit; a band in the trigger's colour says which.
static func _rifle(a: _Canvas, side: int, card: TriggerCard, heavy: bool) -> PackedVector2Array:
	var body := DosStyle.c(DosStyle.DGRAY)
	var light := DosStyle.c(DosStyle.LGRAY)
	var band := DosStyle.edge_color(card)
	var r0 := 1 if heavy else 2
	var r1 := 4
	var v0 := -7 if heavy else -6
	var v1 := 3 if heavy else 2
	# Receiver (the fist wraps it at v 0) and stock.
	for v in range(v0, v1 + 1):
		for u in range(r0, r1 + 1):
			var p := a.hand(side, u, v)
			a.px(p.x, p.y, light if u == r0 else body)
	for v in range(v1 + 1, v1 + 6):
		for u in range(r0 + 1, r1 + 1):
			var p := a.hand(side, u, v)
			a.px(p.x, p.y, body)
	for u in range(r0, r1 + 1):
		var p := a.hand(side, u, v0 + 2)
		a.px(p.x, p.y, band)
	# Scope on the outer side, lens up.
	var sc := r1 + 1
	for v in range(v0 - 3, v0 + 2):
		var p := a.hand(side, sc, v)
		a.px(p.x, p.y, DosStyle.INK)
	var lens := a.hand(side, sc, v0 - 4)
	a.px(lens.x, lens.y, DosStyle.c(DosStyle.LCYAN))
	# Barrel, angled out; two pixels wide on the heavy one.
	var top := -21 if heavy else -24
	var barrel := a.line(a.hand(side, 3, v0 - 1), a.hand(side, 6, top), light)
	for p in barrel:
		a.px(int(p.x) + OUT[side], int(p.y), body)
		if heavy:
			a.px(int(p.x) + 2 * OUT[side], int(p.y), body)
	var tip := a.hand(side, 6, top)
	if heavy:
		for v in [top - 1, top - 2]:
			for u in range(5, 10):
				var m := a.hand(side, u, v)
				a.px(m.x, m.y, band)
	var muzzle := tip + Vector2i(0, -3 if heavy else -1)
	a.px(muzzle.x, muzzle.y, DosStyle.core_color(card))
	_hand(a, side)   # the fist wraps the grip
	return barrel


## A Trion hex of half-width `r` (5: a held Shield, 11 rows tall; 2: the
## forearm emblem, 5 rows): outline in `edge`, a see-through checker of
## `fill` inside, a highlight top-left on the big one.
static func _shield(a: _Canvas, c: Vector2i, r: int, edge: Color, fill: Color) -> void:
	# Half-width per row away from the middle row: flat sides, cut corners.
	var profile: Array[int] = [2, 2, 1]
	if r >= 4:
		profile = [5, 5, 5, 5, 3, 1]
	var last := profile.size() - 1
	for dv in range(-last, last + 1):
		var d := absi(dv)
		var hw := profile[d]
		var outer := profile[d + 1] if d < last else -1
		for du in range(-hw, hw + 1):
			var p := c + Vector2i(du, dv)
			# Edge: the row's ends, the top and bottom rows, and the part of
			# a row that sticks out past the next row out (the cut corners).
			if absi(du) == hw or d == last or absi(du) > outer:
				a.px(p.x, p.y, edge)
			elif posmod(p.x + p.y, 2) == 0:
				a.px(p.x, p.y, fill)
	if r >= 4:
		a.px(c.x - r + 2, c.y - 2, DosStyle.c(DosStyle.WHITE))
		a.px(c.x - r + 2, c.y - 1, DosStyle.c(DosStyle.WHITE))


# --- Canvas ------------------------------------------------------------------------

## The image being drawn, with the few primitives the art uses.
class _Canvas:
	var img: Image

	func _init() -> void:
		img = Image.create(W, H, false, Image.FORMAT_RGBA8)
		img.fill(Color(0, 0, 0, 0))

	func px(x: int, y: int, c: Color) -> void:
		if x >= 0 and y >= 0 and x < W and y < H:
			img.set_pixel(x, y, c)

	## Filled rectangle, corners inclusive.
	func rect(x0: int, y0: int, x1: int, y1: int, c: Color) -> void:
		for y in range(mini(y0, y1), maxi(y0, y1) + 1):
			for x in range(mini(x0, x1), maxi(x0, x1) + 1):
				px(x, y, c)

	## Span x0..x1 on row y and its mirror image (the body is symmetric
	## about x = 23.5).
	func sym(y: int, x0: int, x1: int, c: Color) -> void:
		rect(x0, y, x1, y, c)
		rect(W - 1 - x1, y, W - 1 - x0, y, c)

	## A 1-pixel line (Bresenham); returns its pixels from `p0` to `p1`.
	func line(p0: Vector2i, p1: Vector2i, c: Color) -> PackedVector2Array:
		var out := PackedVector2Array()
		var x := p0.x
		var y := p0.y
		var dx := absi(p1.x - p0.x)
		var dy := -absi(p1.y - p0.y)
		var sx := 1 if p0.x < p1.x else -1
		var sy := 1 if p0.y < p1.y else -1
		var err := dx + dy
		while true:
			px(x, y, c)
			out.append(Vector2(x, y))
			if x == p1.x and y == p1.y:
				break
			var e2 := 2 * err
			if e2 >= dy:
				err += dy
				x += sx
			if e2 <= dx:
				err += dx
				y += sy
		return out

	## A point in a hand's frame: `u` pixels away from the body, `v` down.
	func hand(side: int, u: int, v: int) -> Vector2i:
		return Vector2i(HAND[side].x + OUT[side] * u, HAND[side].y + v)

	## A 1-pixel ink outline around everything drawn so far.
	func outline() -> void:
		var src := img.duplicate() as Image
		for y in H:
			for x in W:
				if src.get_pixel(x, y).a > 0.0:
					continue
				for o in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var q: Vector2i = Vector2i(x, y) + o
					if q.x >= 0 and q.y >= 0 and q.x < W and q.y < H and src.get_pixel(q.x, q.y).a > 0.0:
						img.set_pixel(x, y, DosStyle.INK)
						break
