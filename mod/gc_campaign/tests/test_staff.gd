extends "res://tests/gc_test.gd"
## The Russian General Staff (gc_staff): the choice, the hydra, reports, money, both ends.

const Campaign := preload("res://core/gc_campaign.gd")

func _new(path := "hydra", player := "RUS"):
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", 3, player)
	if path != "":
		c.sim.staff.choose(path)
	kept.append(c)
	return c

func _order(S, kind := "take") -> String:
	var pool: Array = S.sim.offensives.targets("RUS").filter(func(t): return S._enemy_land(t)) if kind == "take" else S.w.regions_of("RUS")
	S.s()["order"] = {"kind": kind, "region": pool[0], "due": S.w.turn, "given": S.w.turn, "far": false}
	return pool[0]

func test_silent_until_the_choice() -> void:
	var c = _new("")
	check(c.sim.staff.choice_due("RUS"))
	c.step(c.advisor_orders())
	check(not c.sim.staff.on(), "no choice, no hydra")
	check(not c.world.factions["RUS"].get("pol_mods", []).any(func(m): return m["why"] == "staff"))
	c = _new("", "UKR")
	check(not c.sim.staff.choice_due("UKR") and not c.sim.staff.choice_due("RUS"), "Ukraine is not asked")

func test_choice() -> void:
	var c = _new("hydra")
	var S = c.sim.staff
	check(S.on() and S.hydra() and not S.choice_due("RUS"))
	eq(c.sim.outcome.aim("RUS")["kind"], "hydra")
	eq(S.s()["people"].size(), 15)
	check(not c.world.factions["RUS"]["generals"].any(func(g): return g["name"] == "Valery Gerasimov"), "he sits in Moscow, not in an army")
	check(S.forecast() > 0.0)
	c = _new("reform")
	check(not c.sim.staff.hydra())
	eq(c.sim.staff.forecast(), 0.0, "an honest chief gets nothing")

func test_stealing_hurts_the_army() -> void:
	var c = _new()
	var S = c.sim.staff
	var P = c.sim.politics
	var fd: Dictionary = c.world.factions["RUS"]
	S.set_level("arms", 0)
	var clean: float = P.sum(fd, "b_armour")
	S.set_level("arms", 3)
	check(P.sum(fd, "b_armour") < clean - 0.15, "tanks on paper")
	var f3: float = S.forecast()
	S.set_level("arms", 1)
	check(S.forecast() < f3, "and money for it")

func test_money_goes_up_the_tree() -> void:
	var c = _new()
	var S = c.sim.staff
	S.set_tribute(2)
	var cash := float(S.s()["cash"])
	var want: float = S.forecast()
	S._steal()
	check(absf(float(S.s()["cash"]) - cash - want) < 0.01, "forecast and result agree")
	var leaf: Dictionary = S.person("rear_2")
	check(float(leaf["account"]) > 0.0)
	var acc := float(leaf["account"])
	check(S.act("squeeze", "rear_2")["ok"] and float(leaf["account"]) < acc)
	check(not S.act("squeeze", "rear_2")["ok"], "not twice in a row")
	check(S.act("jail", "rear_2")["ok"])
	eq(leaf["state"], "empty")
	c.world.turn += S.VACANCY
	S._fill_desks()
	eq(leaf["state"], "in", "a new man at the desk")

func test_report_a_lie() -> void:
	var c = _new()
	var S = c.sim.staff
	var region := _order(S)
	var t := float(S.s()["trust"])
	var held: float = S.boss_regions()
	check(S.report("lie")["ok"])
	check(float(S.s()["trust"]) > t, "he is pleased")
	check(S.boss_regions() > held, "his map is bigger than ours")
	check(S.s()["order"].is_empty())
	check(S.film(region)["ok"])
	# The lie becomes the truth when the region is taken.
	c.world.regions[region]["owner"] = "RUS"
	S._lies_week()
	check(S.s()["lies"].is_empty())

func test_blame_and_truth() -> void:
	var c = _new()
	var S = c.sim.staff
	_order(S)
	var who: String = S.scapegoats()[0]["id"]
	check(S.report("blame", who)["ok"])
	eq(S.person(who)["state"], "empty")
	_order(S)
	var t := float(S.s()["trust"])
	check(S.report("truth")["ok"] and float(S.s()["trust"]) < t)

func test_peace_and_billions() -> void:
	var c = _new()
	var S = c.sim.staff
	check(not S.can_sign()["ok"] and not S.can_talk()["ok"])
	S.s()["cash"] = 100.0
	check(S.move("crypto")["ok"] and not S.move("crypto")["ok"], "one parcel a week")
	check(float(S.s()["abroad"]) > 30.0)
	S.s()["abroad"] = 3200.0
	S.s()["talks"] = 100.0
	check(not S.can_sign()["ok"], "too early")
	c.world.turn += S.FREEZE_FROM
	check(S.can_sign()["ok"])
	var leader: String = S.boss()
	S.s()["trust"] = 100.0
	S.s()["knows"] = 0.0
	S.s()["lies"] = [{"region": "x", "turn": 1, "film": false}, {"region": "y", "turn": 1, "film": false}]
	check(S.persuade_chance() > 0.9)
	for i in 30:
		if S.over():
			break
		S.persuade()
		c.world.turn += 1
	eq(S.boss(), leader, "he stays")
	check(c.sim.outcome.wars("RUS").is_empty(), "the guns are silent")
	eq(c.sim.outcome.aim("RUS")["verdict"], "victory")
	eq(S.s()["ending"], "hero")

func test_bad_ends() -> void:
	for x in [["knows", 100.0, "jailed"], ["trust", 0.0, "fired"]]:
		var c = _new()
		c.sim.staff.s()[x[0]] = x[1]
		c.sim.outcome.check("RUS")
		eq(c.sim.outcome.aim("RUS")["verdict"], "defeat")
		eq(c.sim.staff.s()["ending"], x[2])

func test_reform_cases() -> void:
	var c = _new("reform")
	var S = c.sim.staff
	check(not S.can("jail", "arms_1")["ok"], "no file, no prison")
	check(S.act("case", "arms_1")["ok"] and S.act("case", "rear_1")["ok"])
	check(not S.can("case", "build_1")["ok"], "two cases at a time")
	for i in 4:
		S._reform_week()
	var d: float = S.dirty()
	check(S.act("jail", "arms_1")["ok"] and S.act("turn", "rear_1")["ok"])
	check(S.dirty() < d)
	c.world.turn += S.VACANCY
	S._fill_desks()
	check(S.person("arms_1")["honest"], "an honest man takes the desk")

func test_takeover_and_ultimatum() -> void:
	var c = _new("reform")
	var S = c.sim.staff
	check(not S.can_take_power()["ok"])
	S.s()["army"] = 100.0
	for p in S.s()["people"]:
		p["honest"] = true
	check(S.power_chance() > 0.9)
	S.take_power()
	check(S.in_power() and c.world.factions["RUS"]["leader"]["name"] == S.book["chief"]["name"])
	eq(S.s()["ask"]["kind"], "fork")
	S.set_goal("europe")
	check(S.europe().size() > 60)
	var share: float = S.europe_share()
	check(share < 0.3)
	var f: String = S.candidates()[0]
	S._subdue(f)
	check(S.europe_share() > share and not c.world.at_war("RUS", f), "a client counts")
	for id in S.europe():
		c.world.regions[id]["owner"] = "RUS"
	eq(S.verdict(), "victory")

func test_the_honest_man_stops_the_war() -> void:
	var c = _new("peace")
	var S = c.sim.staff
	eq(S.goal(), "peace")
	S.s()["phase"] = "power"
	check(not S.can_stop()["ok"])
	var land: Array = S.foreign_land()
	check(land.size() >= 5)
	S.s()["army"] = 60.0
	S.s()["talks"] = 20.0
	S.set_goal("peace")
	eq(S.s()["talks"], 20.0, "the same word twice does not start the talks anew")
	land.sort_custom(func(a, b): return S._kremlin_worth(a) > S._kremlin_worth(b))
	check(S.give_back(land[0])["ok"])
	var town := float(S.s()["talks"]) - 20.0
	check(c.world.regions[land[0]]["owner"] == "UKR" and town > 3.0)
	S.s()["cool"] = {}
	check(S.give_back(land[-1])["ok"])
	check(float(S.s()["talks"]) - 20.0 - town < town, "a village weighs less than a town")
	check(not S.can_fork(), "no way back after that")
	S.s()["talks"] = 100.0
	c.world.factions["RUS"]["stability"] = 60.0
	check(S.stop_war()["ok"])
	eq(S.s()["ending"], "peacemaker")
	eq(c.sim.outcome.aim("RUS")["verdict"], "victory")
	check(c.sim.outcome.wars("RUS").is_empty())

func test_the_term_of_the_campaign() -> void:
	## Every road ends with the seventy-two weeks; a late takeover gets some more.
	for path in ["hydra", "peace", "europe"]:
		var c = _new(path)
		var a: Dictionary = c.sim.outcome.aim("RUS")
		eq(int(a["until"]) - c.world.turn, c.sim.outcome.WEEKS, path)
		if path == "hydra":
			continue
		var S = c.sim.staff
		S.s()["army"] = 100.0
		for p in S.s()["people"]:
			p["honest"] = true
		c.world.turn += 60
		S.take_power()
		eq(int(a["until"]) - c.world.turn, S.POWER_WEEKS)

func test_a_fight_for_a_trench_is_small_news() -> void:
	for path in ["hydra", "peace"]:
		var got := []
		for local in [false, true]:
			var S = _new(path).sim.staff
			var t := float(S.s()["trust"])
			S.on_battle({"grade": "victory", "local": local})
			got.append(float(S.s()["trust"]) - t)
		check(got[1] > 0.0 and got[1] < 0.5 * got[0], path)

func test_the_kremlin_names_towns() -> void:
	var c = _new()
	var S = c.sim.staff
	for i in 12:
		c.world.turn += 1
		S._give_order()
		check(c.world.hub(S.s()["order"]["region"]), S.s()["order"]["region"])

func test_every_region_is_painted() -> void:
	## One corner on a neighbour's border was enough to leave a district without a colour.
	var View = load("res://ui/gc_map_view.gd")
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/world2026/geometry.json"))
	for id in d["regions"]:
		for ring in d["regions"][id]:
			var poly: PackedVector2Array = View._flat(ring)
			if _area(poly) < 0.001:
				continue          # a rock in the sea
			var x := 0.0
			for part in View._simple_parts(poly):
				var tri := Geometry2D.triangulate_polygon(part)
				for i in range(0, tri.size(), 3):
					x += _area([part[tri[i]], part[tri[i + 1]], part[tri[i + 2]]])
			check(absf(x / _area(poly) - 1.0) < 0.03, id)

func _area(p) -> float:
	var x := 0.0
	for i in p.size():
		x += p[i].cross(p[(i + 1) % p.size()])
	return absf(x) * 0.5

func test_he_stays_through_riots() -> void:
	var c = _new("hydra")
	var S = c.sim.staff
	var leader: String = S.boss()
	c.world.factions["RUS"]["stability"] = 5.0
	S.s()["trust"] = 60.0
	c.sim.nation._crises("RUS")
	S._riots_week()
	eq(S.boss(), leader)
	eq(S.s()["trust"], 60.0 + S.RIOTS)
	check(c.world.factions["RUS"]["stability"] >= 40.0)

func test_cards_are_sound() -> void:
	for path in ["hydra", "reform", "power"]:
		var c = _new("reform" if path == "power" else path)
		var S = c.sim.staff
		if path == "power":
			S.s()["phase"] = "power"
		for card in S.book["cards"]:
			if card["path"] != path:
				continue
			for i in card["options"].size():
				S.s()["ask"] = {"kind": "card", "card": card["id"], "who": S._pick(str(card["who"]))}
				S.describe(card["options"][i]["fx"])
				S.answer(i)
				check(S.s()["ask"].is_empty())
				for p in S.s()["people"]:
					if p["state"] == "empty":
						p["state"] = "in"

func test_weeks_and_saves() -> void:
	for path in ["hydra", "reform"]:
		var c = _new(path)
		for i in 8:
			c.step(c.advisor_orders())
			if c.phase == c.Phase.BATTLES:
				c.auto_resolve_pending()
			for e in c.world.player_events.duplicate():
				c.sim.events.choose(e["id"], 0)
		var file := "user://staff_test.json"
		c.world.save_json(file)
		var d = Campaign.new()
		check(d.load_game(file, "RUS"))
		check(d.sim.staff.on())
		eq(d.sim.staff.boss_regions(), c.sim.staff.boss_regions())
		d.step(d.advisor_orders())
		check(absf(d.sim.staff.forecast() - c.sim.staff.forecast()) < 60.0)

func test_a_village_does_not_stop_the_talks() -> void:
	## On the map of districts some village changes hands almost every week: only a town sets the talks back.
	var c = _new("hydra")
	var S = c.sim.staff
	var back := {}
	for town in [false, true]:
		S.s()["talks"] = 50.0
		S.s()["land"] = c.world.regions_of("RUS")
		var pool: Array = S.sim.offensives.targets("RUS").filter(func(t): return S._enemy_land(t) and c.world.hub(t) == town and (town or c.world.size(t) < 0.2))
		check(not pool.is_empty(), "there is a place to take")
		c.world.set_owner(pool[0], "RUS")
		S._land_week()
		back[town] = 50.0 - float(S.s()["talks"])
	eq(back[false], 0.0)
	check(float(back[true]) > 0.0, "a town does")

func test_a_rising_far_from_the_front_does_not_stop_the_talks() -> void:
	## The Volga rose and was taken back: not a word about it at the talks, though the regions there are large.
	var c = _new("hydra")
	var S = c.sim.staff
	var w = c.world
	var rebels: Array = w.factions.keys().filter(func(f): return str(w.factions[f].get("movement", "")) != "" and f != "RUS")
	check(not rebels.is_empty(), "there is a movement")
	var far: Array = w.regions_of("RUS").filter(func(id): return w.hub(id) and not w.regions[id]["neighbors"].any(func(n): return w.regions[n]["owner"] == "UKR"))
	S.s()["talks"] = 50.0
	S.s()["land"] = w.regions_of("RUS")
	for who in [rebels[0], "RUS"]:
		w.set_owner(far[0], who)
		S._land_week()
		eq(float(S.s()["talks"]), 50.0, "owner " + who)
	w.set_owner(far[0], "UKR")
	S._land_week()
	check(float(S.s()["talks"]) < 50.0, "the enemy army there is another matter")

func test_the_kremlin_names_another_town() -> void:
	## The next order asks for a town the player has not been asked for, as long as the front has one.
	var S = _new("hydra").sim.staff
	var last := ""
	var names := {}
	for i in 6:
		S.w.turn += 7
		S.s()["order"] = {}
		S.s()["ask"] = {}
		S._give_order()
		var r: String = S.s()["order"].get("region", "")
		check(r != "" and r != last, "not the same town twice in a row: " + r)
		names[r] = true
		last = r
	check(names.size() >= 4, "%d towns" % names.size())

func test_no_parliament_for_the_general_staff() -> void:
	var c = _new("hydra")
	c.world.turn += 20
	c.world.player_events.clear()
	c.sim.politics._dilemma("RUS")
	eq(c.world.player_events, [])

func test_the_go_betweens_wait_for_the_front() -> void:
	## Nothing is paid for talks that cannot go on.
	var S = _new("hydra").sim.staff
	S.s()["talking"] = true
	S.s()["cash"] = 100.0
	for b in S.BRANCHES:
		S.s()["levels"][b] = 0
	var land: float = S.s()["land0"]
	S.s()["land0"] = land + 20.0
	S._hydra_week()
	eq(S.s()["cash"], 100.0)
	check(S.s()["talking"], "they have not left")
	S.s()["land0"] = land
	S._hydra_week()
	eq(S.s()["cash"], 100.0 - S.TALKS_COST)

func test_a_threatened_ally_leaves() -> void:
	var c = _new("reform")
	var S = c.sim.staff
	S.s()["phase"] = "power"
	S.set_goal("europe")
	S.s()["ask"] = {}
	c.world.factions["RUS"]["stock"]["supply"] = 9999.0
	var tried := 0
	for f in S.candidates():
		if c.world.allied("RUS", f) and S.can_ultimatum(f)["ok"]:
			S.ultimatum(f)
			tried += 1
			check(not c.world.at_war("RUS", f) or not c.world.allied("RUS", f), f + " cannot be an enemy and an ally")
	check(tried > 0, "an ally of the alliance can be asked too")
