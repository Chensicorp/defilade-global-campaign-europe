extends "res://tests/gc_test.gd"

const Campaign := preload("res://core/gc_campaign.gd")

func _new(player := "UKR"):
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", 3, player)
	c.world.factions["UKR"]["stock"]["supply"] = 5000.0
	c.sim.update_supply()
	return c

func test_a_quiet_country_is_unchanged() -> void:
	var c = _new()
	var P = c.sim.politics
	check(P.quiet(c.world.factions["UKR"]), "nothing decided")
	eq(P.mult(c.world.factions["UKR"], "aid"), 1.0)
	eq(c.sim.politics.dilemmas.size(), 12)

func test_courses_reach_operations_and_battle() -> void:
	var c = _new()
	var P = c.sim.politics
	var before: Dictionary = c.sim.offensives.doctrine("UKR").duplicate()
	var id: String = c.world.armies_of("UKR")[0]["id"]
	var st0: Dictionary = c.sim.BattleState.condition(c.world, [id], "UKR")
	check(P.set_course("UKR", "lives", 1)["ok"], "at any cost")
	check(float(c.sim.offensives.doctrine("UKR")["persist"]) > float(before["persist"]) + 0.3, "commanders press on")
	check(float(c.sim.offensives.doctrine("UKR")["meat"]) > float(before["meat"]), "and may send waves")
	check(float(c.sim.BattleState.condition(c.world, [id], "UKR")["squads"]) > float(st0["squads"]), "more squads on the field")
	check(not P.set_course("UKR", "call", 1)["ok"], "one big decision at a time")
	c.world.turn += 3
	check(P.set_course("UKR", "call", 1)["ok"], "three weeks later")
	check(not P.set_course("UKR", "lives", 0)["ok"], "a course holds eight weeks")
	c.world.turn += 5
	check(P.set_course("UKR", "lives", -1)["ok"], "then it may turn")
	check(float(c.sim.offensives.doctrine("UKR")["persist"]) < float(before["persist"]), "now they call it off sooner")
	eq(float(c.sim.offensives.doctrine("UKR")["meat"]), 0.0, "no waves")

func test_the_battle_order_shows_politics() -> void:
	var c = _new()
	var a: Dictionary = c.world.armies_of("UKR")[0]
	a["units"] = {"rifles": 80, "tank": 4, "artillery": 8}
	a["sup"] = 1.0
	var foe: Dictionary = c.world.armies_of("RUS")[0]
	foe["units"] = {"rifles": 60, "mg": 10, "at": 10}
	foe["sup"] = 1.0
	var b := {"region": a["region"], "attacker": "RUS", "defender": "UKR", "turn": 1, "defenders": [a["id"]], "attackers": [c.world.armies_of("RUS")[0]["id"]]}
	var plain: int = c.bridge.battle_order(b, "UKR")["men"]["player"]
	c.sim.politics.set_course("UKR", "call", 1, true)
	c.sim.politics.set_course("UKR", "works", 1, true)
	var o: Dictionary = c.bridge.battle_order(b, "UKR")
	check(int(o["men"]["player"]) > plain, "full companies, by men: a pair with a drone is two squads: %d > %d" % [int(o["men"]["player"]), plain])
	var said := str(o["state"])
	check(not said.contains("%") and (said.contains("the artillery fires more often") or said.contains("артиллерия стреляет чаще")), "and the player sees why, in words: " + said)

func test_grief_men_and_aid() -> void:
	var c = _new()
	var n = c.sim.nation
	var fd: Dictionary = c.world.factions["UKR"]
	var men: float = n.income("UKR")["manpower"]
	fd["war_support"] = 60.0
	n._support("UKR", -10.0)
	var plain := 60.0 - float(fd["war_support"])
	c.sim.politics.set_course("UKR", "word", 1, true)
	c.sim.politics.set_course("UKR", "call", 1, true)
	fd["war_support"] = 60.0
	n._support("UKR", -10.0)
	check(60.0 - float(fd["war_support"]) < plain, "silence dulls the pain")
	check(n.income("UKR")["manpower"] > men * 1.2, "more men")
	check(c.sim.politics.mult(fd, "aid") < 0.9, "less aid")

func test_a_promise_must_be_kept_in_time() -> void:
	for kept in [true, false]:
		var c = _new()
		var P = c.sim.politics
		var fd: Dictionary = c.world.factions["UKR"]
		var t: String = c.sim.offensives.targets("UKR")[0]
		check(P.promise("UKR", t, 4)["ok"], "given")
		check(not P.promise("UKR", t, 4)["ok"], "only one at a time")
		var ws := float(fd["war_support"])
		if kept:
			c.world.regions[t]["owner"] = "UKR"
		else:
			P._check_promise("UKR")
			check(not P.promise_of("UKR").is_empty(), "there is time")
			c.world.turn += 4
		P._check_promise("UKR")
		check(P.promise_of("UKR").is_empty(), "settled")
		check((float(fd["war_support"]) > ws) == kept, "people judge")
		check((P.mult(fd, "aid") > 1.0) == kept, "allies too")

func test_dilemmas_follow_the_front() -> void:
	var c = _new()
	var P = c.sim.politics
	var ids := func(): return P.fitting("UKR").map(func(e): return e["id"])
	check(not ("pol_mothers" in ids.call()), "no failed operation yet")
	var g: Dictionary = c.world.factions["UKR"]["generals"][0]
	c.world.offensives_done.append({"faction": "UKR", "result": "failed", "turn": c.world.turn, "commander": g["id"], "target": "ukr_sumy"})
	check("pol_mothers" in ids.call() and "pol_general" in ids.call(), "now it is about the failure")
	c.world.factions["UKR"]["pol_next"] = c.world.turn
	P._dilemma("UKR")
	eq(c.world.player_events.size(), 1, "a card waits")
	c.world.player_events.clear()
	c.sim.events.choose("pol_general", 0, "UKR", "ukr_kyiv")
	check(c.world.factions["UKR"]["generals"].all(func(x): return x["id"] != g["id"]), "dismissed")
	c.sim.events.choose("pol_mothers", 0, "UKR", "ukr_kyiv")
	eq(P.course("UKR", "lives"), -1, "a card can turn the course")

func test_cards_are_whole() -> void:
	var c = _new()
	for e in c.sim.politics.dilemmas:
		eq(e["options"].size(), 3, e["id"])
		check(FileAccess.file_exists("res://data/world2026/crisis2027/images/%s.jpg" % e["image"]), "picture of " + e["id"])
		for k in e["need"] + e.get("not", []):
			check(c.sim.politics.facts("UKR").has(k) or str(k).contains(":"), "known fact %s" % k)
		for o in e["options"]:
			check(c.sim.events.describe(o, "UKR", "ukr_kyiv") != "" or e["id"] == "pol_date", "its effects are told: %s" % o["text"])
			for ef in o["effects"]:
				if ef.has("key"):
					check(c.sim.politics.KEYS.has(ef["key"]), ef["key"])

func test_ai_steers_by_numbers() -> void:
	var c = _new("")
	var P = c.sim.politics
	c.world.factions["UKR"]["war_support"] = 20.0
	for i in 6:
		c.world.turn += 9
		P._ai("UKR")
		P._ai("RUS")
	eq(P.course("UKR", "lives"), -1, "a tired democracy spares its men")
	check(P.course("RUS", "lives") >= 0, "Russia does not")
	eq(P.course("RUS", "word"), 1)
	c.world.wars.clear()
	for i in 6:
		c.world.turn += 9
		P._ai("UKR")
	eq(P.course("UKR", "lives"), 0, "peace brings the middle back")

func test_save_keeps_politics() -> void:
	var c = _new()
	c.sim.politics.set_course("UKR", "works", 1)
	c.sim.politics.promise("UKR", c.sim.offensives.targets("UKR")[0], 8)
	var path := "user://test_politics.json"
	c.world.save_json(path)
	var d = Campaign.new()
	check(d.load_game(path, "UKR"), "loaded")
	eq(d.sim.politics.course("UKR", "works"), 1)
	eq(d.sim.politics.sum(d.world.factions["UKR"], "b_guns"), 0.3)
	check(not d.sim.politics.promise_of("UKR").is_empty(), "the word stands")
	d.sim.politics.end_turn()
	DirAccess.remove_absolute(path)
