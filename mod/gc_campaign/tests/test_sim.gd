extends "res://tests/gc_test.gd"

const World := preload("res://core/gc_world.gd")
const Sim := preload("res://core/gc_sim.gd")

func make() -> Array:
	var w = World.new()
	w.setup(World.read_json("res://data/units.json"), World.read_json("res://data/regions.json"),
		World.read_json("res://data/scenario_europe.json"), 11)
	return [w, Sim.new(w)]

func test_supply_follows_own_territory() -> void:
	var ws = make()
	var w = ws[0]; var s = ws[1]
	s.update_supply()
	check(w.regions["pomerania"]["supplied"], "pomerania supplied")
	# Cut Pomerania off: give its only friendly link (Northern Germany, Saxony) to EAST.
	w.regions["germany_n"]["owner"] = "EAST"
	w.regions["saxony"]["owner"] = "EAST"
	s.update_supply()
	check(not w.regions["pomerania"]["supplied"], "pomerania cut off")

func test_recruit_pays_and_joins_army() -> void:
	var ws = make()
	var w = ws[0]; var s = ws[1]
	s.update_supply()
	var before := float(w.factions["WEST"]["stock"]["supply"])
	var army: Array = w.armies_in("pomerania", "WEST")
	var size0: int = w.army_size(army[0])
	var id: String = s.recruit("WEST", "pomerania", {"rifles": 2})
	eq(id, army[0]["id"], "joins existing army")
	eq(w.army_size(army[0]), size0 + 2, "size")
	eq(float(w.factions["WEST"]["stock"]["supply"]), before - 80.0, "paid")
	eq(s.recruit("WEST", "moscow", {"rifles": 1}), "", "cannot recruit in enemy land")

func test_strong_attacker_takes_neutral_region() -> void:
	var ws = make()
	var w = ws[0]; var s = ws[1]
	var a: Array = w.armies_in("pomerania", "WEST")
	var rep: Dictionary = s.run_turn([{"kind": "move", "army": a[0]["id"], "to": "poland_n"}])
	eq(rep["battles"].size(), 1, "one battle")
	eq(rep["battles"][0]["winner"], "WEST", "winner")
	eq(w.regions["poland_n"]["owner"], "WEST", "captured")
	eq(w.turn, 2, "turn advanced")

func test_weak_attacker_is_repelled() -> void:
	var ws = make()
	var w = ws[0]; var s = ws[1]
	var id: String = w.add_army("WEST", "silesia", {"recon": 1})
	w.regions["silesia"]["owner"] = "WEST"
	s.run_turn([{"kind": "move", "army": id, "to": "poland_s"}])
	eq(w.regions["poland_s"]["owner"], "", "still neutral")

func test_out_of_supply_army_wears_down() -> void:
	var ws = make()
	var w = ws[0]; var s = ws[1]
	var id: String = w.add_army("WEST", "greece", {"rifles": 3})
	w.regions["greece"]["owner"] = "WEST"
	w.armies_in("greece", "")[0]["region"] = "balkans_e"
	for i in 3:
		s.run_turn([])
	check(float(w.armies[id]["strength"]) < 1.0, "lost strength")

func test_move_must_be_adjacent() -> void:
	var ws = make()
	var w = ws[0]; var s = ws[1]
	var a: Array = w.armies_in("rhineland", "WEST")
	check(not s.order_move(a[0]["id"], "moscow"), "far move refused")
	check(s.order_move(a[0]["id"], "benelux"), "adjacent move ok")

func test_the_depots_of_the_player_hold_so_much() -> void:
	var c = load("res://core/gc_campaign.gd").new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", 3, "UKR")
	var st: Dictionary = c.world.factions["UKR"]["stock"]
	var cap: float = c.sim.store_cap("UKR")
	check(cap >= 4000.0 and cap < 20000.0, "room for a big offensive: %d" % cap)
	st["supply"] = cap - 10.0
	c.sim.economy()
	check(st["supply"] <= c.sim.store_cap("UKR") + 1.0, "a week does not overfill them: %d" % st["supply"])
	st["supply"] = 3.0 * cap
	c.sim.economy()
	eq(st["supply"], 3.0 * cap, "what is there already stays")
	check(is_inf(c.sim.store_cap("RUS")), "the others are not counted")

func test_the_staff_keeps_supplies_for_the_battles() -> void:
	var c = load("res://core/gc_campaign.gd").new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", 3, "UKR")
	var st: Dictionary = c.world.factions["UKR"]["stock"]
	st["manpower"] = 50000.0
	st["supply"] = 1900.0
	check(c.ai.recruit_orders("UKR").is_empty(), "no new army out of the last supplies")
	st["supply"] = 9000.0
	check(not c.ai.recruit_orders("UKR").is_empty(), "but there is one out of full depots")
