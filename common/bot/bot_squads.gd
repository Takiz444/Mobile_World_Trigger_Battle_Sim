class_name BotSquads
extends RefCounted
## Loadouts for rivals the game fields itself (arena, board, practice
## and matchmaking bots), so a player meets every trigger there is. Each build follows
## one idea and obeys the same rules as a player's (slots, Trion budget,
## talent points; card_test checks them all).

## name -> [Main triggers, Sub triggers, [stamina, hp, atk]]
const BUILDS := {
	"swordsman": [["Kogetsu", "Senku", "Shield", "Idaten"], ["Shield", "Grasshopper"], [1, 1, 1]],
	"lancer": [["Kogetsu Spear", "Asteroid", "Shield"], ["Raygust Guard", "Thruster", "Bagworm"], [2, 1, 0]],
	"whip": [["Mantis", "Scorpion", "Shield", "Chameleon"], ["Mole Claw", "Grasshopper"], [2, 0, 1]],
	"mole": [["Scorpion", "Hound", "Shield"], ["Mole Claw", "Lead Bullet", "Dummy Beacon", "Bagworm"], [1, 1, 1]],
	"wall": [["Raygust", "Raygust Throw", "Shield"], ["Raygust Guard", "Thruster", "Radar Boost"], [0, 2, 1]],
	"driller": [["Asteroid", "Gimlet", "Shield"], ["Hound", "Radar Boost"], [0, 1, 2]],
	"flame": [["Salamander", "Meteora", "Shield"], ["Shield", "Dummy Beacon", "Bagworm"], [1, 1, 1]],
	"snake": [["Tomahawk", "Viper", "Shield"], ["Starmaker", "Radar Boost", "Shield"], [1, 0, 2]],
	"marksman": [["Egret", "Ibis", "Shield", "Bagworm"], ["Dummy Beacon", "Spider"], [0, 1, 2]],
	"spotter": [["Lightning", "Egret", "Shield"], ["Switchbox: Blade", "Teleporter", "Bagworm"], [2, 0, 1]],
	"trapper": [["Asteroid", "Hound", "Shield"], ["Switchbox: Blade", "Spider", "Lead Bullet"], [1, 2, 0]],
}

## Who may lead, back up and cover: one of each makes a squad, so there is
## always somebody close, somebody in the middle and somebody far or sly.
const ROLES := [["swordsman", "lancer", "whip", "wall"], ["driller", "flame", "snake", "mole"], ["marksman", "spotter", "trapper"]]


## The three rivals of a match: always the same ones for the same `seed`.
## At level easy only one of them brings a build; the other two carry what a
## new player has, because full squads of these builds beat the starter one.
static func pick(seed: int, level: String = "") -> Array[UnitData]:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([seed, "bot_squads"])
	var out: Array[UnitData] = []
	for i in ROLES.size():
		var names: Array = ROLES[i]
		out.append(build(names[rng.randi_range(0, names.size() - 1)], TriggerLibrary.default_unit_name(i)))
	if level == BotLevels.EASY:
		var starter := TriggerLibrary.sample_units()
		var one := rng.randi_range(0, ROLES.size() - 1)
		for i in out.size():
			if i != one:
				out[i] = starter[i]
				out[i].ensure_slot_arrays()
	return out


static func build(build_name: String, unit_name: String) -> UnitData:
	var row: Array = BUILDS[build_name]
	var u := UnitData.new()
	u.unit_name = unit_name
	u.ensure_slot_arrays()
	for k in row[0].size():
		u.main_trigger_slots[k] = TriggerLibrary.get_card(row[0][k])
	for k in row[1].size():
		u.sub_trigger_slots[k] = TriggerLibrary.get_card(row[1][k])
	u.talent_stamina = int(row[2][0])
	u.talent_hp = int(row[2][1])
	u.talent_atk = int(row[2][2])
	Talents.apply(u)
	return u
