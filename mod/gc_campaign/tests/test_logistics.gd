extends "res://tests/gc_test.gd"

const Campaign := preload("res://core/gc_campaign.gd")

func _new(player := "UKR"):
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", 3, player)
	c.world.factions["UKR"]["stock"]["supply"] = 5000.0
	c.sim.update_supply()
	return c

func _army(c, region: String) -> Dictionary:
	return c.world.armies_in(region, "UKR")[0]

func test_supply_comes_from_the_rear() -> void:
	var c = _new()
	var L = c.sim.logistics
	check(L.level["ukr_kyiv"] >= 0.99, "the capital has everything")
	for f in ["UKR", "RUS"]:
		for a in c.world.armies_of(f):
			check(L.army_level(a) > 0.5, "the war starts with fed armies: %s %s" % [f, a["region"]])
	var way: Array = L.route("ukr_sumy")
	check(way.size() >= 2 and way[-1] == "ukr_sumy" and L.parent[way[0]] == "", "a route from a source")
	check(L.traffic[way[0]] >= L.demand["ukr_sumy"], "the source carries what the front eats")

func test_a_broken_route_starves_the_front_and_mends() -> void:
	var c = _new()
	var L = c.sim.logistics
	var before: float = L.level["ukr_sumy"]
	L.break_way("ukr_sumy", 1.0)
	L.update()
	check(L.level["ukr_sumy"] < before - 0.3, "less arrives")
	eq(L.problems("ukr_sumy")[0][0], "cut", "and the desk says why")
	var r: Dictionary = L.act("UKR", "repair", "ukr_sumy")
	check(r["ok"], r["text"])
	check(absf(L.level["ukr_sumy"] - before) < 0.01, "crews mend it at once")
	L.break_way("ukr_sumy", 0.5)
	for i in 3:
		L.end_turn()
	eq(L.cut("ukr_sumy"), 0.0, "or it mends by itself in weeks")

func test_crowds_share() -> void:
	var c = _new()
	var L = c.sim.logistics
	var before: float = L.level["ukr_sumy"]
	c.world.add_army("UKR", "ukr_sumy", {"tank": 60})
	L.update()
	check(L.level["ukr_sumy"] < before * 0.6, "the roads do not feed a crowd")
	eq(L.problems("ukr_sumy")[0][0], "crowd")
	var crowded: float = L.level["ukr_sumy"]
	check(L.act("UKR", "front", "ukr_sumy")["ok"], "main direction")
	check(L.level["ukr_sumy"] > crowded, "more trains there")
	check(L.capacity("ukr_odesa") < 1.3 * L.CAPACITY[4], "less elsewhere")

func test_a_pocket_lives_on_its_stores_then_melts() -> void:
	var c = _new()
	var L = c.sim.logistics
	var a := _army(c, "ukr_sumy")
	for n in c.world.regions["ukr_sumy"]["neighbors"]:
		c.world.regions[n]["owner"] = "RUS"
	c.sim.update_supply()
	eq(L.problems("ukr_sumy")[0][0], "pocket")
	var power: float = c.world.army_power(a)
	c.sim.attrition()
	check(float(a["strength"]) > 0.9, "the first week hardly hurts")
	var id: String = a["id"]
	for i in 3:
		c.sim.attrition()
	check(float(a["sup"]) < 0.05 and float(a["strength"]) < 0.9, "then the stores are gone")
	check(c.world.army_power(a) < power * 0.65, "and it hardly fights")
	for i in 14:
		c.sim.attrition()
	check(not c.world.armies.has(id), "in the end it melts away")

func test_a_front_depot_feeds_a_pocket() -> void:
	var c = _new()
	var L = c.sim.logistics
	check(L.act("UKR", "depot", "ukr_sumy")["ok"], "built")
	check(not L.can_act("UKR", "depot", "ukr_sumy")["ok"], "one per region")
	for i in 3:
		L.end_turn()
	var store: float = L.depot("ukr_sumy")["store"]
	check(store > 200.0, "it fills up")
	for n in c.world.regions["ukr_sumy"]["neighbors"]:
		c.world.regions[n]["owner"] = "RUS"
	c.sim.update_supply()
	c.sim.attrition()
	eq(float(_army(c, "ukr_sumy")["sup"]), 1.0, "cut off, but fed")
	check(L.depot("ukr_sumy")["store"] < store, "from the depot")
	var had := float(c.world.factions["RUS"]["stock"]["supply"])
	c.sim.hand_over("ukr_sumy", "RUS")
	check(float(c.world.factions["RUS"]["stock"]["supply"]) > had and L.depot("ukr_sumy").is_empty(), "lost with the region, half goes to the enemy")

func test_convoy_and_guard() -> void:
	var c = _new()
	var L = c.sim.logistics
	check(not L.can_act("UKR", "airdrop", "ukr_sumy")["ok"], "nobody is hungry")
	_army(c, "ukr_sumy")["sup"] = 0.1
	check(L.act("UKR", "airdrop", "ukr_sumy")["ok"], "a convoy goes")
	check(float(_army(c, "ukr_sumy")["sup"]) > 0.6, "and arrives while the way is open")
	var chance: float = c.sim.strikes.stop_chance("missile", "ukr_sumy")
	check(L.act("UKR", "guard", "ukr_sumy")["ok"], "guarded")
	check(c.sim.strikes.stop_chance("missile", "ukr_sumy") > chance, "air defence helps")

func test_aid_needs_open_gateways() -> void:
	var c = _new()
	var L = c.sim.logistics
	var gates: Array = L.gateways("UKR")
	check("ukr_yavoriv" in gates and "ukr_odesa" in gates and not ("ukr_sumy" in gates), "aid comes from the west and by sea: %s" % str(gates))
	eq(L.aid_share("UKR"), 1.0)
	for id in gates:
		L.break_way(id, 1.0)
	check(L.aid_share("UKR") < 0.4, "broken crossings hold it up")

func test_operations_wait_for_the_roads() -> void:
	var c = _new()
	var ops = c.sim.offensives
	var t: String = ops.targets("UKR")[0]
	var r: Dictionary = ops.plan({"faction": "UKR", "target": t, "armies": ops.free_armies("UKR", t).slice(0, 2).map(func(x): return x[0]), "plan": "fires", "turns": 3})
	var op: Dictionary = ops.find(r["id"])
	var pace: float = ops.prep_speed(op)
	c.sim.logistics.break_way(op["staging"], 1.0)
	c.sim.logistics.update()
	check(ops.prep_speed(op) < pace * 0.9, "a broken route slows the preparation")

func test_countries_differ_and_politics_plugs_in() -> void:
	var c = _new()
	var L = c.sim.logistics
	check(L.params("UKR")["repair"] > L.params("RUS")["repair"], "per country")
	var was: float = L.params("UKR")["repair"]
	L.adjust("UKR", "repair", 0.1)
	check(absf(L.params("UKR")["repair"] - was - 0.1) < 0.001, "a decision shifts it")

func test_save_keeps_it() -> void:
	var c = _new()
	var L = c.sim.logistics
	L.act("UKR", "depot", "ukr_sumy")
	L.end_turn()
	L.break_way("ukr_kharkiv", 0.6)
	L.update()
	var path := "user://test_logistics.json"
	check(c.world.save_json(path), "saved")
	var d = Campaign.new()
	check(d.load_game(path, "UKR"), "loaded")
	d.sim.logistics.ready()
	check(absf(d.sim.logistics.level["ukr_kharkiv"] - L.level["ukr_kharkiv"]) < 0.001, "same levels")
	eq(float(d.sim.logistics.depot("ukr_sumy")["store"]), float(L.depot("ukr_sumy")["store"]))
	c.step([])
	d.step([])
	DirAccess.remove_absolute(path)

func test_supply_reaches_the_battlefield() -> void:
	var c = _new()
	var a := _army(c, "ukr_sumy")
	a["units"] = {"rifles": 10, "tank": 6, "artillery": 4}
	a["strength"] = 1.0
	var b := {"region": "ukr_sumy", "attacker": "RUS", "defender": "UKR", "turn": 1, "defenders": [a["id"]],
		"attackers": [c.world.armies_of("RUS")[0]["id"]]}
	a["sup"] = 1.0
	var full: Dictionary = c.bridge.battle_order(b, "UKR").duplicate(true)
	check(full["defenders"].size() >= 7 and "tanks" in full["defenders"] and full["dug"] == 2, "fed: the whole force, dug in")
	check(full["state"].filter(func(x): return x.contains("Our")).is_empty(), "nothing to complain about")
	a["sup"] = 0.1
	var dry: Dictionary = c.bridge.battle_order(b, "UKR").duplicate(true)
	check(dry["defenders"].size() < full["defenders"].size(), "hungry: fewer squads %s" % str(dry["defenders"]))
	check(not ("tanks" in dry["defenders"]) and dry["dug"] == 1, "no fuel, worse trenches")
	check(dry["state"].size() >= 3, "and the player is told why")
	b.merge({"winner": "UKR", "attacker_loss": 0.8, "defender_loss": 0.1})
	c.sim.BattleState.trophies(c.world, b)
	check(float(a["sup"]) > 0.3, "a won battle fills the stores")
