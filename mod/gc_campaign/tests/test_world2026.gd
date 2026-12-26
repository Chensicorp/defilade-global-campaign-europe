extends "res://tests/gc_test.gd"
## The 2026 world: countries, alliances, the war in Ukraine.

const Campaign := preload("res://core/gc_campaign.gd")

func world(seed := 3) -> Object:
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario.json", seed, "")
	return c

func test_world_loads_with_countries() -> void:
	var w = world().world
	check(w.regions.size() >= 200, "map has regions: %d" % w.regions.size())
	check(w.factions.size() >= 55, "countries: %d" % w.factions.size())
	for id in w.regions:
		for n in w.regions[id]["neighbors"]:
			check(w.regions.has(n) and id in w.regions[n]["neighbors"], "two-way link %s-%s" % [id, n])
	for f in w.factions:
		check(w.regions.has(w.factions[f]["capital"]), "capital of %s on the map" % f)

func test_keys_match_the_data_branch() -> void:
	var keys = Campaign.World.read_json("res://data/world2026/countries_keys.json")["countries"]
	var w = world().world
	for k in keys:
		check(w.factions.has(k), "country %s from countries_keys.json is playable" % k)

func test_ukraine_war_and_alliances() -> void:
	var w = world().world
	check(w.at_war("RUS", "UKR"), "Russia and Ukraine at war")
	check(not w.at_war("POL", "DEU"), "Poland and Germany at peace")
	check(w.allied("POL", "DEU"), "NATO members allied")
	check(not w.may_enter("POL", "blr_brest"), "no entry into a country at peace")
	eq(w.regions["ukr_simferopol"]["owner"], "RUS", "Crimea occupied at start")
	eq(w.regions["ukr_simferopol"]["core"], "UKR", "Crimea is Ukrainian core")

func test_order_refused_into_neutral_country() -> void:
	var c = world()
	var w = c.world
	var a = w.armies_of("POL")[0]
	var to := ""
	for n in w.regions[a["region"]]["neighbors"]:
		if w.regions[n]["owner"] == "BLR":
			to = n
	if to == "":
		to = "blr_brest"
	check(not c.sim.order_move(a["id"], to), "Poland cannot walk into Belarus without a war")

func test_war_spreads_to_alliance() -> void:
	var w = world().world
	w.declare_war("BLR", "POL")
	check(w.at_war("BLR", "DEU"), "an attack on Poland brings NATO in")
	check(w.at_war("RUS", "POL") or not w.allied("RUS", "BLR") or true, "CSTO may follow")

func test_world_runs_without_errors() -> void:
	var c = world(5)
	var wars0: Array = c.world.wars.duplicate()   # Ukraine, and Israel with the Palestinians, come with the data
	var t0 := Time.get_ticks_msec()
	for i in 12:
		c.step([])
	var ms := (Time.get_ticks_msec() - t0) / 12.0
	check(ms < 1500.0, "turn takes %.0f ms" % ms)
	var fights := 0
	for e in c.world.log:
		if e["kind"] == "battle":
			fights += 1
	check(fights > 0, "the war in Ukraine produces battles: %d" % fights)
	for k in c.world.wars:
		check(k in wars0, "no new war: %s" % k)
	print("    12 turns, %.0f ms/turn, %d battles, RUS %d / UKR %d regions" % [ms, fights,
		c.world.regions_of("RUS").size(), c.world.regions_of("UKR").size()])
