extends RefCounted
## Drone crews: who they are, where they stand, what the scout drones of ours tell the officers.

const World := preload("res://core/gc_world.gd")
const State := preload("res://core/gc_battle_state.gd")
const Drones := preload("res://core/gc_drones.gd")
const Mission := preload("res://core/gc_mission.gd")
const Lead := preload("res://core/gc_lead.gd")
const Machines := preload("res://core/gc_machines.gd")
const Purse := preload("res://core/gc_purse.gd")

var runner

func _group(m: Dictionary, name: String) -> Dictionary:
	for g in m["groups"]:
		if g["name"] == name:
			return g
	return {}

func test_the_crews_come_out_of_the_riflemen() -> void:
	for x in [[0, 0], [3, 0], [4, 1], [8, 2], [16, 2], [24, 3], [40, 5]]:
		_ok(Drones.crews(x[0]) == x[1], "%d squads of rifles: %d crews, not %d" % [x[0], x[1], Drones.crews(x[0])])
	var w = World.new()
	w.setup(World.read_json("res://data/units.json"), World.read_json("res://data/regions.json"),
		World.read_json("res://data/scenario_europe.json"), 11)
	var id: String = w.add_army("WEST", "silesia", {"rifles": 2, "mg": 1})          # a squad of the map is four of the field
	var a: Dictionary = w.armies[id]
	var before := [Machines.men_of(a), Machines.establishment(a), a["units"].duplicate()]
	var have: Dictionary = State.available(w, [id])
	_ok(have == {"rifles": 6, "mg": 4, "recon": 2}, "two of eight squads serve the drones: %s" % have)
	_ok(before == [Machines.men_of(a), Machines.establishment(a), a["units"]], "the army itself is the same as before")
	_ok(int(State.force(have, {"men": 100, "tank": 0, "ifv": 0, "artillery": 0})["recon"]) == 2, "both crews go to the field")
	_ok(not State.force(have, {"men": 12, "tank": 0, "ifv": 0, "artillery": 0}).has("recon"), "a dozen men need every rifle")
	var big := {"rifles": 60, "mg": 10, "at": 10, "recon": 8}
	var who: Dictionary = State.force(big, {"men": 100, "tank": 0, "ifv": 0, "artillery": 0})
	_ok(int(who["recon"]) in [2, 3] and State.men_in(who) <= 100, "a hundred men bring two or three crews: %s" % who)
	_ok(Purse.can({"recon": 1}, "recon") and Purse.can({"recon": 1}, "snipers"), "more of them can be called from the rear")

func test_a_crew_is_four_men_in_defilade() -> void:
	_ok(Drones.units(3) == ["recon", "snipers", "snipers", "recon"], "strike, look, strike")

func test_they_have_a_place_of_their_own_on_both_sides() -> void:
	var foot := ["rifles", "rifles", "rifles", "mg", "recon", "snipers", "snipers"]
	for type in ["take", "hold", "delay"]:
		for side in 4:
			var order := {"name": "x", "type": type, "side": side, "player": foot, "enemy": foot, "defenders": foot, "attackers": [foot, ["rifles", "tanks"]],
				"field": {"dug": 2, "reserve": true, "recon": 1.0}}
			var m: Dictionary = Mission.from_order(order)
			for name in [Drones.OURS, Drones.THEIRS]:
				var g := _group(m, name)
				_ok(g.get("units", []) == ["recon", "snipers", "snipers"], "%s in %s: %s" % [name, type, g])
				_ok(m["names"].has(name + " POST"), "their place is named")
			_ok(not m["groups"].any(func(g): return not g["name"] in [Drones.OURS, Drones.THEIRS] and g["units"].any(func(u): return u in Drones.CREW)), "nobody of them storms a trench")
			if type != "take":
				_ok(m["triggers"].any(func(t): return t["then"].any(func(x): return x.get("send", "") == Drones.THEIRS)), "theirs are sent for")
			var steps: Array = Lead.plan(m).filter(func(s): return s["group"] == Drones.OURS)
			_ok(not steps.is_empty() and steps[0]["order"] == {"do": "HOLD", "place": Drones.OURS + " POST"}, "the officers send them to their post: %s" % [steps])
	_ok(foot.size() == 7, "the order stays as it was")

func test_where_the_scout_drones_fly() -> void:
	var memory := {}
	var places := [Vector2(1417, 1600), Vector2(1300, 1610)]
	var pair := {"id": 1, "pos": Vector2(1300, 1310), "up": false, "can": true}
	var out: Array = Drones.fly(memory, [pair], places, 10.0)
	_ok(out.size() == 1 and out[0][1].distance_to(places[0]) < 1.0, "the first place: %s" % [out])
	pair["up"] = true
	_ok(Drones.fly(memory, [pair], places, 20.0).is_empty(), "it stays there for a while")
	_ok(Drones.fly(memory, [pair], places, 41.0)[0][1] == places[1], "then the next one")
	pair["pos"] = Vector2(1300, 900)
	_ok(Drones.fly(memory, [pair], places, 75.0).is_empty(), "too far to see anything: it saves its battery")
	pair["pos"] = Vector2(1300, 1240)
	out = Drones.fly(memory, [pair], places, 80.0)
	_ok(absf(out[0][1].distance_to(pair["pos"]) - Drones.REACH) < 0.1, "no farther than its reach")
	pair["can"] = false
	_ok(Drones.fly(memory, [pair], places, 200.0).is_empty(), "a flat battery flies nowhere")

func test_only_what_was_seen_is_known() -> void:
	var memory := {}
	Drones.remember(memory, [{"id": 1, "kind": 14, "pos": Vector2(10, 10), "alive": true}, {"id": 2, "kind": 15, "pos": Vector2(13, 10), "alive": true},
		{"id": 3, "kind": 0, "pos": Vector2(90, 90), "alive": true}, {"id": 4, "kind": 5, "pos": Vector2(60, 10), "alive": true}], 10.0)
	_ok(Drones.posts(memory, 20.0).size() == 2, "a crew is one post, a rifleman none: %s" % [Drones.posts(memory, 20.0)])
	Drones.remember(memory, [{"id": 4, "kind": 5, "pos": Vector2(60, 10), "alive": false}], 30.0)
	_ok(Drones.posts(memory, 31.0).size() == 1, "the dead shoot at nobody")
	_ok(Drones.posts(memory, 10.0 + Drones.FORGET + 1.0).is_empty(), "old news is no news")

func test_who_goes_for_what() -> void:
	var memory := {}
	var crews := [{"id": 1, "side": 0, "pos": Vector2(0, 0)}, {"id": 2, "side": 0, "pos": Vector2(10, 0)}, {"id": 3, "side": 1, "pos": Vector2(0, 300)}]
	var marks := [{"id": 11, "side": 1, "pos": Vector2(0, 200), "car": false}, {"id": 12, "side": 1, "pos": Vector2(0, 400), "car": true}, {"id": 13, "side": 0, "pos": Vector2(0, 50), "car": true}]
	_ok(Drones.strike(memory, crews, marks, 10.0) == [[1, 12], [2, 11], [3, 13]], "the machine first, nobody goes for his own")
	_ok(Drones.strike(memory, crews, marks, 20.0).is_empty(), "an operator takes his time")
	_ok(Drones.strike(memory, crews, marks, 55.0).is_empty(), "one drone at a time for one target")
	_ok(Drones.strike(memory, crews, marks, 71.0).size() == 3, "then the next one")
	_ok(Drones.strike({}, crews, [{"id": 14, "side": 1, "pos": Vector2(0, 700), "car": true}], 10.0).is_empty(), "too far")

func _ok(cond: bool, msg: String) -> void:
	if not cond:
		runner.fail(msg)
