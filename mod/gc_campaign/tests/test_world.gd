extends "res://tests/gc_test.gd"

const World := preload("res://core/gc_world.gd")

func make() -> Object:
	var w = World.new()
	w.setup(World.read_json("res://data/units.json"), World.read_json("res://data/regions.json"),
		World.read_json("res://data/scenario_europe.json"), 7)
	return w

func test_map_is_symmetric_and_connected() -> void:
	var w = make()
	eq(w.regions.size(), 37, "regions")
	for id in w.regions:
		for n in w.regions[id]["neighbors"]:
			check(w.regions.has(n), "unknown neighbour %s of %s" % [n, id])
			check(id in w.regions[n]["neighbors"], "one-way link %s -> %s" % [id, n])
	for id in w.regions:
		check(w.distance("iberia", id) >= 0, "unreachable " + id)

func test_scenario_loaded() -> void:
	var w = make()
	eq(w.regions["moscow"]["owner"], "EAST")
	eq(w.regions["france_n"]["owner"], "WEST")
	eq(w.regions["poland_n"]["owner"], "", "neutral")
	check(w.armies_in("poland_n").size() == 1, "neutral garrison")
	check(w.armies_of("WEST").size() == 3 and w.armies_of("EAST").size() == 4, "starting armies")

func test_next_step_moves_closer() -> void:
	var w = make()
	var step: String = w.next_step("rhineland", "moscow", "WEST")
	check(w.distance(step, "moscow") < w.distance("rhineland", "moscow"), "step closer")

func test_save_load_roundtrip() -> void:
	var w = make()
	w.rng.randf()
	var path := "user://gc_test_save.json"
	check(w.save_json(path), "save")
	var v = World.new()
	check(v.load_json(path), "load")
	eq(JSON.stringify(v.to_dict()), JSON.stringify(w.to_dict()), "same state")
	eq(v.rng.randf(), w.rng.randf(), "rng continues identically")
