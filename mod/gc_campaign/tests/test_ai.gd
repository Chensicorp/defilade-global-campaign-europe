extends "res://tests/gc_test.gd"

const World := preload("res://core/gc_world.gd")
const Sim := preload("res://core/gc_sim.gd")
const AI := preload("res://core/gc_ai.gd")

func make() -> Array:
	var w = World.new()
	w.setup(World.read_json("res://data/units.json"), World.read_json("res://data/regions.json"),
		World.read_json("res://data/scenario_europe.json"), 3)
	var s = Sim.new(w)
	s.update_supply()
	return [w, s, AI.new(w, s)]

func test_ai_attacks_weak_neighbour() -> void:
	var x = make()
	var w = x[0]; var ai = x[2]
	var moves := []
	for o in ai.move_orders("WEST"):
		if o["kind"] == "move":
			moves.append(o["to"])
	check("poland_n" in moves or "silesia" in moves, "WEST goes for weak neutral land: %s" % str(moves))

func test_ai_holds_under_threat() -> void:
	var x = make()
	var w = x[0]; var ai = x[2]
	# A huge EAST army next to a small WEST one in Pomerania.
	w.regions["poland_n"]["owner"] = "EAST"
	for a in w.armies_in("poland_n"):
		w.armies.erase(a["id"])
	w.add_army("EAST", "poland_n", {"tank": 10, "rifles": 20})
	var pom: Array = w.armies_in("pomerania", "WEST")
	for o in ai.move_orders("WEST"):
		check(not (o["kind"] == "move" and o["army"] == pom[0]["id"] and o["to"] == "poland_n"), "no suicidal attack")

func test_ai_recruits_within_budget() -> void:
	var x = make()
	var w = x[0]; var s = x[1]; var ai = x[2]
	var o: Array = ai.recruit_orders("EAST")
	eq(o.size(), 1, "one recruit order")
	check(s.can_recruit("EAST", o[0]["region"], o[0]["units"]), "affordable and legal")
