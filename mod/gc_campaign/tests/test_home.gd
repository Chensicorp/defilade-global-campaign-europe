extends "res://tests/gc_test.gd"
## The Ukrainian campaign: allies (gc_allies), the country behind the front (gc_home), the double aim (gc_outcome).

const Campaign := preload("res://core/gc_campaign.gd")

func _new(player := "UKR"):
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", 3, player)
	return c

func _offer(c, a: String, i: int) -> void:
	var o: Dictionary = c.sim.allies.book[a]["deals"][i].duplicate(true)
	o["ally"] = a
	c.world.factions["UKR"]["ally_offer"] = o
	c.sim.allies.cards("UKR")

func test_only_a_country_with_a_book() -> void:
	var c = _new("POL")
	check(c.sim.home.of("POL").is_empty() and c.sim.allies.of("POL").is_empty(), "Poland has no such campaign")
	check(not c.sim.outcome.aim("POL").has("hold"))
	c = _new()
	eq(c.sim.allies.of("UKR").size(), 7)
	eq(int(c.sim.outcome.aim("UKR")["hold"]), 35)
	check(not c.world.factions.has("USA"), "the main ally is not on the map")

func test_trust_decides_the_help() -> void:
	var c = _new()
	var A = c.sim.allies
	var before: float = A.gives("UKR", "DEU")
	A.add("UKR", "DEU", 40.0, "event")
	A._spread("UKR")
	check(A.gives("UKR", "DEU") > 1.5 * before, "a friend sends more")
	check(c.sim.politics.sum(c.world.factions["UKR"], "b_armour") > 0.1, "and armour")
	A.add("UKR", "DEU", -90.0, "event")
	A._spread("UKR")
	eq(A.gives("UKR", "DEU"), 0.0, "an offended one nothing")

func test_interests_collide() -> void:
	var c = _new()
	var A = c.sim.allies
	var pol: float = A.trust("UKR", "POL")
	var deu: float = A.trust("UKR", "DEU")
	check(A.trip("UKR", "POL")["ok"])
	check(A.trust("UKR", "POL") > pol and A.trust("UKR", "DEU") < deu, "Warsaw is glad, Berlin is not")
	check(not A.trip("UKR", "GBR")["ok"], "one trip in three weeks")
	c.world.note("strike", "x", {"faction": "UKR", "weapon": "missile", "region": c.world.factions["RUS"]["capital"]})
	deu = A.trust("UKR", "DEU")
	A.end_turn("UKR")
	check(A.trust("UKR", "DEU") < deu - 1.0, "a strike on Moscow is a bad night in Berlin")

func test_a_deal_kept_and_a_deal_broken() -> void:
	var c = _new()
	var A = c.sim.allies
	var st: Dictionary = c.world.factions["UKR"]["stock"]
	var s0 := float(st["supply"])
	_offer(c, "DEU", 0)
	c.sim.events.choose("ally_deal", 0, "UKR", "")
	check(float(st["supply"]) >= s0 + 239.0, "half at once")
	c.world.turn += 8
	var t0: float = A.trust("UKR", "DEU")
	A._check_deal("UKR", "DEU", 0, 0)
	check(A.trust("UKR", "DEU") > t0 + 7.0 and float(st["supply"]) >= s0 + 479.0, "the rest and the trust")
	_offer(c, "TUR", 0)
	c.sim.events.choose("ally_deal", 0, "UKR", "")
	t0 = A.trust("UKR", "TUR")
	A._check_deal("UKR", "TUR", 1, 0)
	check(A.trust("UKR", "TUR") < t0 - 14.0 and A.deals("UKR").is_empty(), "a strike breaks it")

func test_parliament_and_decrees() -> void:
	var c = _new()
	var H = c.sim.home
	H.of("UKR")["majority"] = 60.0
	check(H.law("UKR", "call", 1)["passes"])
	eq(H.law("UKR", "works", 1), {}, "nobody asks about tanks")
	H.of("UKR")["majority"] = 30.0
	var swe: float = c.sim.allies.trust("UKR", "SWE")
	var s := float(c.world.factions["UKR"]["stability"])
	check(c.sim.politics.set_course("UKR", "word", 1)["ok"], "a decree is always possible")
	check(float(c.world.factions["UKR"]["stability"]) <= s - 7.0 and c.sim.allies.trust("UKR", "SWE") < swe - 5.0, "and has its price")

func test_elections() -> void:
	for good in [true, false]:
		var c = _new()
		var fd: Dictionary = c.world.factions["UKR"]
		c.sim.politics.set_course("UKR", "call", 1, true)
		check(c.sim.home.call_election("UKR")["ok"])
		check(c.sim.politics.sum(fd, "prep") < 0.0, "a campaign distracts the staff")
		c.world.turn += 8
		fd["stability"] = 70.0 if good else 26.0
		fd["war_support"] = 85.0 if good else 30.0
		c.sim.home.of("UKR")["weary"] = 20.0 if good else 80.0
		c.sim.home._week("UKR")
		check(not c.sim.home.voting("UKR"))
		eq(c.sim.politics.course("UKR", "call"), 1 if good else 0, "a new government starts anew")
		check(float(c.sim.home.of("UKR")["majority"]) > 50.0)
		check(not c.sim.home.can_call("UKR")["ok"], "not again so soon")

func test_your_battles_hold_the_country_together() -> void:
	var c = _new()
	var fd: Dictionary = c.world.factions["UKR"]
	c.sim.outcome.fought("UKR", "decisive")
	c.sim.outcome.fought("UKR", "defeat")
	var s := float(fd["stability"])
	c.sim.home._week("UKR")
	check(float(fd["stability"]) > s + 1.0, "a great victory calms the country")
	s = float(fd["stability"])
	c.sim.home._week("UKR")
	check(float(fd["stability"]) <= s, "once")

func test_victory_needs_a_country() -> void:
	var c = _new()
	for id in c.sim.outcome.home("UKR"):
		c.world.regions[id]["owner"] = "UKR"
	c.world.factions["UKR"]["stability"] = 30.0
	eq(c.sim.outcome.verdict("UKR"), "", "the land is back, the country is not")
	c.world.factions["UKR"]["stability"] = 45.0
	eq(c.sim.outcome.verdict("UKR"), "victory")
	c.world.factions["UKR"]["stability"] = 30.0
	c.world.turn += c.sim.outcome.WEEKS
	eq(c.sim.outcome.verdict("UKR"), "hollow")
	c.world.factions["UKR"]["falls"] = c.sim.outcome.FALLS
	eq(c.sim.outcome.verdict("UKR"), "defeat")

func test_to_stand_is_the_first_aim() -> void:
	var c = _new()
	var o = c.sim.outcome
	eq(o.verdict("UKR"), "", "not before the last week")
	c.world.turn += o.WEEKS
	c.world.factions["UKR"]["stability"] = 45.0
	eq(o.verdict("UKR"), "stood", "no land taken back, the state is there")
	c.world.factions["UKR"]["stability"] = 30.0
	eq(o.verdict("UKR"), "hollow")
	c.world.factions["UKR"]["stability"] = 45.0
	for id in o.hubs(o.home("UKR")).filter(func(r): return c.world.regions[r]["owner"] == "UKR").slice(0, o.have("UKR") - o.stand_at("UKR") + 1):
		c.world.regions[id]["owner"] = "RUS"
	eq(o.verdict("UKR"), "lost", "too little is left")

func test_events_speak_to_it_and_a_save_keeps_it() -> void:
	var c = _new()
	var ev = c.sim.events
	ev.effect({"do": "stat", "stat": "weariness", "of": "THIS", "add": 50}, "UKR", "")
	ev.effect({"do": "trust", "ally": "ALL", "add": -20}, "UKR", "")
	check(ev.condition({"stat": "weariness", "op": ">", "value": 70}, "UKR", ""))
	check(ev.condition({"trust": "TUR", "op": "<", "value": 30}, "UKR", ""))
	check(ev.condition({"voting": false}, "UKR", ""))
	check(c.sim.politics.facts("UKR")["protest"])
	_offer(c, "SWE", 0)
	c.world.player_events.append({"id": "ally_deal", "turn": 1, "country": "UKR", "region": ""})
	c.world.save_json("user://home.json")
	var d = Campaign.new()
	check(d.load_game("user://home.json", "auto"))
	check(d.sim.events.events.has("ally_deal"), "the offer is still on the table")
	eq(int(d.sim.home.of("UKR")["weary"]), int(c.sim.home.of("UKR")["weary"]))
	d.step(d.advisor_orders())
	check(int(d.world.turn) >= 2)

func test_the_main_ally_has_no_name() -> void:
	for f in c_flags():
		check(not f.contains("США") and not f.contains("Америк") and not f.contains("америк"), f)

func c_flags() -> Array:
	return load("res://core/gc_text.gd").FLAGS.values()

func test_the_story_waits_for_a_freed_region() -> void:
	var c = _new()
	var ev = c.sim.events
	var e: Dictionary = ev.events["ud_teacher"]
	check(not ev.conditions(e["when"], "UKR", ev._region(e)), "nothing is free yet")
	var id: String = c.sim.outcome.aim("UKR")["lost"][0]
	c.world.regions[id]["owner"] = "UKR"
	eq(ev._region(e), id)
	check(ev.conditions(e["when"], "UKR", id))

func test_every_effect_of_the_story_is_explained() -> void:
	var c = _new()
	for e in c.sim.events.events.values():
		if str(e.get("country", "")) != "UKR":
			continue
		for o in e.get("options", []):
			for list in [o.get("effects", [])] + o.get("outcomes", []).map(func(x): return x.get("effects", [])):
				for ef in list:
					if str(ef["do"]) in ["event", "fate"] or str(ef.get("set", "")).begins_with("mem_"):
						continue
					check(not c.sim.events.describe_effects([ef], "UKR", "ukr_kyiv").is_empty(), "%s: %s" % [e["id"], str(ef)])

func test_an_answer_tells_what_came_of_it() -> void:
	var c = _new()
	var ev = c.sim.events
	var e: Dictionary = ev.events["c43_school"]
	eq(ev.choose("c43_school", 0, "UKR", "ukr_kyiv"), str(e["options"][0]["after"]))
	eq(ev.told["effects"].size(), e["options"][0]["effects"].size())
	_offer(c, "DEU", 0)
	check(ev.choose("ally_deal", 2, "UKR", "") != "", "a deal speaks too")
	check(ev.condition({"month": [7]}, "UKR", "") and not ev.condition({"month": [1, 12]}, "UKR", ""), "seasons")

func test_the_memory_of_the_stories_is_not_shown() -> void:
	var c = _new()
	eq(c.sim.events.describe_effects([{"do": "flag", "set": "mem_x"}, {"do": "event", "id": "c43_wall", "in": 3}], "UKR", ""), [])

func test_a_save_in_the_middle_of_a_week_is_the_same_country() -> void:
	## What an event or a decree does to weariness is felt at once: loading must not change it.
	var c = _new()
	c.sim.events.effect({"do": "stat", "stat": "weariness", "of": "THIS", "add": 30}, "UKR", "")
	for decree in [false, true]:
		if decree:
			c.sim.home._decree("UKR")
		c.world.save_json("user://home_week.json")
		var d = Campaign.new()
		check(d.load_game("user://home_week.json", "auto"))
		for k in c.world.factions["UKR"]["home_fx"]:
			check(absf(float(d.world.factions["UKR"]["home_fx"][k]) - float(c.world.factions["UKR"]["home_fx"][k])) < 0.0001, "home_fx." + k)
