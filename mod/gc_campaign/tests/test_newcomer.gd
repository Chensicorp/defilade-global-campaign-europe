extends "res://tests/gc_test.gd"
## What a new player is told in the first hour: the outcome of an answer, recruits that can be paid for, the odds of the week, the generals' names.

const Campaign := preload("res://core/gc_campaign.gd")
const Say := preload("res://ui/gc_say.gd")

func _new(f: String):
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", 1, f)
	return c

func test_an_outcome_tells_our_own_country_first() -> void:
	var c = _new("UKR")
	var t: String = Say.effects(c.sim.events, [{"do": "stat", "of": "POL", "stat": "supply", "add": -50}, {"do": "stat", "stat": "supply", "add": 200},
		{"do": "fort", "region": "ukr_kyiv", "add": 1}, {"do": "fort", "region": "ukr_sumy", "add": 1}, {"do": "flag", "set": "gas_cut"}], "UKR", "")
	eq(t, "Запасы сильно пополнятся. Польша: уйдёт часть запасов. %s, %s: укреплений станет больше." % [c.world.regions["ukr_kyiv"]["name"], c.world.regions["ukr_sumy"]["name"]])

func test_recruits_are_ordered_only_while_they_can_be_paid() -> void:
	var c = _new("UKR")
	var home := "ukr_kyiv"
	check(c.can_queue_recruits(home)["ok"], "a rich country recruits")
	check(not c.can_queue_recruits("rus_moscow" if c.world.regions.has("rus_moscow") else c.world.regions_of("RUS")[0])["ok"], "not on foreign land")
	var n := 0
	while c.can_queue_recruits(home)["ok"] and n < 200:
		c.queue().append({"kind": "recruit", "faction": "UKR", "region": home, "units": c.recruit_package(home), "into": "new"})
		n += 1
	check(n > 0 and n < 200, "the orders come to an end: %d" % n)
	var before: int = c.world.armies_of("UKR").size()
	var rep: Dictionary = c.step(c.queue().duplicate(true))
	eq(rep["recruited"].filter(func(id): return c.world.armies.has(id) and c.world.armies[id]["faction"] == "UKR").size(), n, "every order that was taken is carried out (%d armies before)" % before)

func test_the_odds_of_the_week_count_who_is_there() -> void:
	var c = _new("UKR")
	var O = c.sim.offensives
	c.advise()
	for i in 6:
		if not O.ops_of("UKR").is_empty():
			break
		c.step(c.queue().duplicate(true))
		c.auto_resolve_pending()
		c.advise()
	check(not O.ops_of("UKR").is_empty(), "the staff has planned an operation")
	var op: Dictionary = O.ops_of("UKR")[0]
	var far: String = ""
	for id in c.world.regions_of("UKR"):
		if id != op["target"] and not (op["target"] in c.world.regions[id]["neighbors"]):
			far = id
	for id in op["armies"]:
		c.world.armies[id]["region"] = far
	eq(O.on_the_way(op), op["armies"].size(), "nobody is there yet")
	check(float(O.estimate(op)["odds"]) < 0.2, "nobody breaks through from afar: %s" % O.estimate(op)["odds"])
	for id in op["armies"]:
		c.world.armies[id]["region"] = op["staging"]
	eq(O.on_the_way(op), 0)
	check(float(O.estimate(op)["odds"]) > 0.2, "with everybody at the start line there is a chance: %s" % O.estimate(op)["odds"])

func test_two_generals_do_not_share_a_name() -> void:
	for f in ["UKR", "RUS"]:
		var c = _new(f)
		for i in 12:
			c.world.add_army(f, c.world.factions[f]["capital"], {"rifles": 2})
		c.sim.nation.assign_generals(f)
		var seen := {}
		for g in c.world.factions[f]["generals"]:
			var last: String = str(g["name"]).get_slice(" ", str(g["name"]).get_slice_count(" ") - 1)
			if g.get("fictional", false):
				check(not seen.has(last), "%s: two generals %s" % [f, last])
			seen[last] = true
