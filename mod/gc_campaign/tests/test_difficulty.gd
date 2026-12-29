extends "res://tests/gc_test.gd"
## The levels of difficulty: what they change and what they leave alone.

const Campaign := preload("res://core/gc_campaign.gd")
const D := preload("res://core/gc_difficulty.gd")

func _new(who: String, level: String):
	D.chosen = level
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", 3, who)
	D.chosen = D.NORMAL
	return c

func _men(level: String, f: String) -> float:
	return float(_new("UKR", level).sim.income(f)["manpower"])

func test_the_enemy_gets_less_or_more_and_the_rest_of_the_world_the_same() -> void:
	check(_men("recruit", "RUS") < _men("officer", "RUS"))
	check(_men("general", "RUS") > _men("officer", "RUS"))
	check(_men("recruit", "UKR") > _men("officer", "UKR"))
	eq(_men("general", "UKR"), _men("officer", "UKR"))
	eq(_men("general", "FRA"), _men("officer", "FRA"))

func test_the_works_follow_the_level() -> void:
	var made := D.LEVELS.map(func(l): return _new("UKR", l)).map(func(c): c.sim.machines.park("RUS"); return c.sim.machines.flow("RUS"))
	check(str(made[0]) != str(made[1]) and str(made[1]) != str(made[2]), str(made))

func test_the_country_tires_by_the_level() -> void:
	var up := []
	for l in D.LEVELS:
		var c = _new("UKR", l)
		var h: Dictionary = c.sim.home.of("UKR")
		var was := float(h["weary"])
		c.sim.home.tire("UKR", 10.0, "time")
		up.append(float(h["weary"]) - was)
		was = float(h["weary"])
		c.sim.home.tire("UKR", -5.0, "rest")
		check(absf(was - float(h["weary"]) - 5.0) < 0.001, "rest is worth the same everywhere")
	check(up[0] < up[1] and up[1] < up[2], str(up))

func test_the_kremlin_is_patient_by_the_level() -> void:
	var down := []
	for l in D.LEVELS:
		var c = _new("RUS", l)
		c.sim.staff.choose("hydra")
		var was := float(c.sim.staff.s()["trust"])
		c.sim.staff._add("trust", -10.0)
		down.append(was - float(c.sim.staff.s()["trust"]))
	check(down[0] < down[1] and down[1] < down[2], str(down))

func test_the_level_is_saved_and_an_old_save_is_an_officer() -> void:
	var c = _new("UKR", "general")
	var d = JSON.parse_string(JSON.stringify(c.world.to_dict()))
	var w = Campaign.World.new()
	w.from_dict(d.duplicate(true))
	eq(D.of(w), "general")
	d.erase("difficulty")
	w.from_dict(d)
	eq(D.of(w), D.NORMAL)
	eq(D.income(w, "RUS"), 1.0)

func test_a_beginner_is_not_run_over_by_tanks() -> void:
	var most := {}
	for l in ["recruit", "officer"]:
		var c = _new("UKR", l)
		var w = c.world
		var ours: Dictionary = w.armies_of("UKR")[0]
		var theirs: Dictionary = w.armies_of("RUS")[0]
		ours["units"] = {"rifles": 20, "mg": 4}
		theirs["units"] = {"rifles": 20, "tank": 12, "ifv": 6}
		var b := {"region": ours["region"], "attacker": "RUS", "defender": "UKR", "attackers": [theirs["id"]], "defenders": [ours["id"]], "factor": 1.0, "turn": 1}
		var f: Dictionary = c.bridge.battle_order(b, "UKR")["force"]
		most[l] = int(f["enemy"].get("tank", 0)) + int(f["enemy"].get("ifv", 0))
		eq(int(theirs["units"]["tank"]), 12, "the rest stay in their army")
	eq(most["recruit"], 2)
	check(most["officer"] > 4, str(most))

func test_tanks_do_not_attack_without_infantry() -> void:
	## Poland, week 17: 31 men and 38 machines of the enemy were "worn out" for the staff and 12 machines on the field.
	var c = _new("UKR", "officer")
	var w = c.world
	var ours: Dictionary = w.armies_of("UKR")[0]
	var theirs: Dictionary = w.armies_of("RUS")[0]
	ours["units"] = {"rifles": 20, "mg": 4}
	theirs["units"] = {"rifles": 1, "tank": 2, "ifv": 2}
	var hulls := func(men: int, attacks: bool) -> int:
		c.sim.machines.set_men(theirs, men)
		var b := {"region": ours["region"], "attacker": "RUS", "defender": "UKR", "attackers": [theirs["id"]], "defenders": [ours["id"]], "factor": 1.0, "turn": 1}
		if not attacks:
			b = {"region": theirs["region"], "attacker": "UKR", "defender": "RUS", "attackers": [ours["id"]], "defenders": [theirs["id"]], "factor": 1.0, "turn": 1}
		var f: Dictionary = c.bridge.battle_order(b, "UKR")["force"]["enemy"]
		return int(f.get("tank", 0)) + int(f.get("ifv", 0))
	eq(hulls.call(30, true), 2, "hardly a man left to go with them")
	check(hulls.call(30, false) == 4, "a garrison without men has a few more, not all of them")
	theirs["units"]["rifles"] = 10
	check(hulls.call(500, true) >= 10, "an attack with its infantry is as strong as before")

func test_names_in_both_languages() -> void:
	var lang: String = D.Words.Tx.lang
	for l in D.Words.Tx.LANGS:
		D.Words.Tx.lang = l
		eq(D.LEVELS.map(D.name_of).filter(func(x): return x != "").size(), 3)
		check(D.about("recruit") != D.about("officer") and D.about("officer") != D.about("general"))
	D.Words.Tx.lang = lang
