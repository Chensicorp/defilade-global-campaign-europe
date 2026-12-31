extends "res://tests/gc_test.gd"
## Construction in the districts (core/gc_works.gd): price, time, siege, capture, AI, old saves, and what it puts on the battlefield.

const Campaign := preload("res://core/gc_campaign.gd")
const Works := preload("res://core/gc_works.gd")
const Strong := preload("res://core/gc_strongpoint.gd")
const Site := preload("res://core/gc_site.gd")
const GMission := preload("res://core/gc_mission.gd")
const World := preload("res://core/gc_world.gd")

func _game(who := "UKR", seed := 5):
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", seed, who)
	kept.append(c)
	return c

func _quiet(c) -> String:
	## A supplied district of ours far from the enemy.
	for id in c.world.regions_of(c.player):
		if c.world.threat_at(id, c.player) == 0.0 and c.world.regions[id]["supplied"] and not c.world.regions[id].has("siege"):
			return id
	return ""

func test_a_fortress_is_built_step_by_step() -> void:
	var c = _game()
	var k = c.sim.works
	var id := _quiet(c)
	k.set_fort(id, 0)
	for n in Works.FORT_MAX:
		var st: Dictionary = c.world.factions["UKR"]["stock"]
		st["supply"] = 1000.0
		var s: Dictionary = k.next_step(id)
		check(c.build("UKR", id)["ok"], "step %d begins" % (n + 1))
		eq(float(st["supply"]), 1000.0 - float(s["supply"]), "paid at once")
		eq(k.can_build("UKR", id)["ok"], false, "one work at a time")
		for i in int(s["weeks"]):
			eq(k.level(id), n, "not before its time")
			eq(k.weeks_left(id), int(s["weeks"]) - i)
			k.end_turn()
			c.world.turn += 1
		eq(k.level(id), n + 1)
		check(k.project(id).is_empty(), "the builders are free")
	eq(k.can_build("UKR", id)["ok"], false, "nothing above the bunkers")
	eq(k.strongpoints(id), 2)

func test_who_may_build_and_where() -> void:
	var c = _game()
	var k = c.sim.works
	var id := _quiet(c)
	k.set_fort(id, 0)
	var st: Dictionary = c.world.factions["UKR"]["stock"]
	eq(k.can_build("UKR", "rus_moscow")["ok"], false, "not in someone else's land")
	st["supply"] = 10.0
	eq(k.can_build("UKR", id)["ok"], false, "not without supplies")
	st["supply"] = 9000.0
	c.world.regions[id]["siege"] = "RUS"
	eq(k.can_build("UKR", id)["ok"], false, "not under siege")
	c.world.regions[id].erase("siege")
	var n := 0
	for r in c.world.regions_of("UKR"):
		n += 1 if k.build("UKR", r)["ok"] else 0
	eq(n, Works.SITES, "three sites for a big country")
	eq(_game("LTU").sim.works.sites_max("LTU"), 1, "one for a small")

func test_calling_off_returns_half() -> void:
	var c = _game()
	var k = c.sim.works
	var id := _quiet(c)
	k.set_fort(id, 3)
	var st: Dictionary = c.world.factions["UKR"]["stock"]
	st["supply"] = 1000.0
	k.build("UKR", id)
	check(k.call_off("UKR", id)["ok"])
	eq(float(st["supply"]), 875.0)
	eq(k.call_off("UKR", id)["ok"], false)
	eq(k.level(id), 3)

func test_a_siege_stops_the_work_and_capture_ends_it() -> void:
	var c = _game()
	var k = c.sim.works
	var id := _quiet(c)
	k.set_fort(id, 5)
	c.world.regions[id]["build"] = {"kind": "fort", "step": 5, "until": int(c.world.turn) + 1, "paid": 400.0, "by": "UKR"}
	c.world.regions[id]["siege"] = "RUS"
	k.end_turn()
	eq(int(k.project(id)["until"]), int(c.world.turn) + 2, "a week later")
	c.sim.hand_over(id, "RUS")
	check(k.project(id).is_empty(), "nothing is built for the enemy")
	eq(k.level(id), Works.EARTH, "the nests and bunkers are gone, the trenches are not")

func test_events_never_wreck_what_was_built() -> void:
	var c = _game()
	var k = c.sim.works
	var id := _quiet(c)
	k.set_fort(id, 5)
	k.raise_fort(id, 1)
	eq(k.level(id), 5, "a programme for trenches leaves the bunkers alone")
	k.set_fort(id, 2)
	k.raise_fort(id, 3)
	eq(k.level(id), 3, "and builds none")
	k.raise_fort(id, -9)
	eq(k.level(id), 0)

func test_a_save_keeps_the_work_and_an_old_one_opens() -> void:
	var c = _game()
	var k = c.sim.works
	var id := _quiet(c)
	k.set_fort(id, 3)
	c.world.factions["UKR"]["stock"]["supply"] = 1000.0
	k.build("UKR", id)
	var d: Dictionary = JSON.parse_string(JSON.stringify(c.world.to_dict()))
	var w = World.new()
	w.from_dict(d)
	eq(int(w.regions[id]["build"]["until"]), int(c.world.turn) + 3)
	c.world = w
	c._wire("UKR")
	for i in 3:
		c.sim.works.end_turn()
		w.turn += 1
	eq(c.sim.works.level(id), 4, "finished after loading")
	for r in d["regions"]:
		d["regions"][r].erase("build")       # as version 1.2.1 wrote it
	w = World.new()
	w.from_dict(d)
	c.world = w
	c._wire("UKR")
	eq(c.sim.works.sites("UKR").size(), 0)
	c.step(c.advisor_orders())
	c.auto_resolve_pending()
	check(c.world.turn > int(d["turn"]), "the campaign goes on")

func test_the_ai_builds_at_the_front_and_keeps_its_supplies() -> void:
	var c = _game("UKR")
	var k = c.sim.works
	var st: Dictionary = c.world.factions["RUS"]["stock"]
	st["supply"] = Works.AI_KEEPS + 50.0
	k.ai_build("RUS")
	eq(k.sites("RUS").size(), 0, "no supplies to spare")
	st["supply"] = 6000.0
	k.ai_build("RUS")
	k.ai_build("RUS")
	eq(k.sites("RUS").size(), 1, "one site at a time")
	check(c.world.threat_at(k.sites("RUS")[0], "RUS") > 0.0, "where the enemy stands")
	c.world.factions["UKR"]["stock"]["supply"] = 6000.0
	k.ai_build("UKR")
	eq(k.sites("UKR").size(), 0, "the player's supplies are his own")

# ------------------------------------------------------------------ on the battlefield

func test_the_field_knows_the_builders() -> void:
	var c = _game()
	var id := _quiet(c)
	c.sim.works.set_fort(id, 5)
	var b := {"region": id, "attacker": "RUS", "defender": "UKR", "attackers": [], "defenders": [], "dug": 0, "order": {}}
	c.sim.showdown.dress(b, "UKR")
	eq([b["order"]["field"]["dug"], b["order"]["field"]["built"]], [3, 2])
	var said: Array = c.sim.showdown.field_lines(b, "UKR").map(func(x): return x[1])
	check(said.any(func(s): return s.contains("4")) and said.any(func(s): return s.contains("3")), "the card tells: %s" % str(said))
	b["forward"] = true
	c.sim.showdown.dress(b, "UKR")
	eq(b["order"]["field"]["built"], 0, "the forward trench has none")
	b.erase("forward")
	b["defender"] = "RUS"
	b["attacker"] = "UKR"
	eq(c.sim.showdown.strongpoints(b), 0, "whoever holds out in our land has not built there")

func test_nests_mines_and_bunkers_lie_where_they_should() -> void:
	for name in Site.PLANS:
		var plan: Dictionary = Site.PLANS[name]
		for side in ["PLAYER", "ENEMY"]:
			var m := {"works": [], "names": {}}
			Strong.dress(m, side, "APPROACH", 0, plan)
			eq([m["works"].size(), m["names"].size()], [0, 0], "nothing built, nothing there")
			Strong.dress(m, side, "APPROACH", 2, plan)
			var of := func(kind: String) -> Array: return m["works"].filter(func(x): return x["kind"] == kind)
			eq(of.call("mg nest").size(), Works.NESTS)
			eq(m["names"].size(), Works.BUNKERS)
			var gap: float = Strong.GAP if side == "PLAYER" else Strong.GAP_ATTACK
			for kind in ["mines", "teeth"]:
				check(of.call(kind).size() >= 2, "%s %s: %d" % [name, kind, of.call(kind).size()])
				var left := -INF
				var right := INF
				for x in of.call(kind):
					var xs: Array = x["points"].map(func(p): return p[0])
					if xs.max() < 1424.0:
						left = maxf(left, xs.max())
					if xs.min() > 1410.0:
						right = minf(right, xs.min())
					for p in x["points"]:
						check(p[1] < Site.behind(plan["wire"], p[0]), "%s: %s before the wire" % [name, kind])
				check(right - left >= gap - 0.5, "%s: a way through the %s of %.1f m" % [name, kind, right - left])

class Field extends RefCounted:
	func build_bunker(_f, _team) -> Object:
		return null

func test_without_bunkers_in_the_game_the_battle_goes_on() -> void:
	var m := {"works": [], "names": {}}
	Strong.dress(m, "PLAYER", "APPROACH", 2, Site.PLANS["line"])
	eq(Strong.raise(Field.new(), m), {"asked": 3, "stand": 0})
	eq(Strong.raise(RefCounted.new(), {"works": [], "names": {}}), {"asked": 0, "stand": 0})

func test_a_whole_mission_with_a_fortress() -> void:
	## Turned to every side of the world the works keep their places: a bunker in a trench, nobody of the defenders on the mines.
	for type in ["hold", "take"]:
		for side in 4:
			for built in [1, 2]:
				var order := {"name": "a", "type": type, "place": "Izium", "side": side, "field": {"dug": 3, "built": built}}
				if type == "hold":
					order.merge({"defenders": ["mg", "rifles", "rifles", "rifles", "tanks", "mortar"], "attackers": [["rifles", "rifles"], ["tanks"]]})
				else:
					order.merge({"player": ["rifles", "rifles", "rifles", "tanks", "artillery"], "enemy": ["rifles", "rifles", "mg", "tanks"]})
				var m: Dictionary = GMission.from_order(order)
				var of := func(kind: String) -> Array: return m["works"].filter(func(x): return x["kind"] == kind)
				eq(of.call("mg nest").size(), Works.NESTS)
				var trenches: Array = of.call("trench")
				for x in of.call("mg nest"):
					check(_from(x["points"][0], trenches) < 0.6, "%s %d: a nest in a trench, %.1f m" % [type, side, _from(x["points"][0], trenches)])
				var bunkers: Array = m["names"].keys().filter(func(n): return n.begins_with(Strong.NAME))
				eq(bunkers.size(), Works.BUNKERS if built == 2 else 0)
				for n in bunkers:
					check(_from(m["names"][n]["zone"], trenches) < 0.6, "%s %d: %s in a trench" % [type, side, n])
				for g in m["groups"]:
					var at = g.get("at")
					if at is Array and at.size() == 2 and (at[0] is float or at[0] is int):
						check(_from(at, of.call("mines")) > 6.0, "%s %d: %s stands on mines" % [type, side, g["name"]])

func _from(p: Array, works: Array) -> float:
	var best := INF
	var v := Vector2(p[0], p[1])
	for x in works:
		for i in range(1, x["points"].size()):
			var a: Array = x["points"][i - 1]
			var b: Array = x["points"][i]
			best = minf(best, v.distance_to(Geometry2D.get_closest_point_to_segment(v, Vector2(a[0], a[1]), Vector2(b[0], b[1]))))
	return best
