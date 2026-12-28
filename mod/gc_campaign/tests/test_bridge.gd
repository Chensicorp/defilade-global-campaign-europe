extends "res://tests/gc_test.gd"

const Campaign := preload("res://core/gc_campaign.gd")

func make() -> Object:
	var c = Campaign.new()
	c.new_game("res://data", "scenario_europe.json", 5, "WEST")
	c.tactical_battles = true
	c.every_skirmish = true
	return c

func test_player_battle_waits_for_result() -> void:
	var c = make()
	var a: Array = c.world.armies_in("pomerania", "WEST")
	c.world.factions["EAST"]["ai"] = false   # keep EAST still for the test
	c.step([{"kind": "move", "army": a[0]["id"], "to": "poland_n"}])
	var orders: Array = c.pending_orders()
	eq(orders.size(), 1, "one tactical battle")
	var o: Dictionary = orders[0]
	eq(o["type"], "take", "player attacks")
	var foot: Array = o["player"].filter(func(u): return not u in c.bridge.MACHINES)
	check(foot.size() <= 34 and foot.size() >= 2, "player squads scaled")
	eq(c.world.turn, 1, "turn waits for the battle")
	check(c.submit_result("poland_n", {"outcome": "won", "men_left": {"BLUE": 20, "RED": 0},
		"units_left": {"BLUE": o["player"].size() - 1, "RED": 0}}), "result accepted")
	eq(c.world.regions["poland_n"]["owner"], "WEST", "won battle takes the region")
	eq(c.world.turn, 2, "turn finished")

func test_lost_battle_keeps_region() -> void:
	var c = make()
	var a: Array = c.world.armies_in("pomerania", "WEST")
	c.world.factions["EAST"]["ai"] = false
	c.step([{"kind": "move", "army": a[0]["id"], "to": "poland_n"}])
	c.submit_result("poland_n", {"outcome": "lost", "men_left": {"BLUE": 0, "RED": 9}, "units_left": {"BLUE": 0, "RED": 2}})
	eq(c.world.regions["poland_n"]["owner"], "", "still neutral")
	eq(c.world.armies_in("pomerania", "WEST").size() + c.world.armies_in("poland_n", "WEST").size() <= 1, true, "attacker retreated or died")

func test_a_waiting_battle_speaks_the_new_language() -> void:
	var Tx = load("res://core/gc_text.gd")
	Tx.lang = "ru"
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", 3, "UKR")
	c.tactical_battles = true
	for i in 12:
		if c.phase == c.Phase.BATTLES:
			break
		c.step(c.advisor_orders())
	check(c.phase == c.Phase.BATTLES, "a battle waits")
	var o: Dictionary = c.world.pending_battles[0]["order"].duplicate(true)
	Tx.lang = "en"
	c.relabel()
	var now: Dictionary = c.world.pending_battles[0]["order"]
	check(now["title"].begins_with("TAKE") or now["title"].begins_with("HOLD"), now["title"])
	eq(now["force"], o["force"])
	eq(now["type"], o["type"])

func test_a_battle_waiting_in_an_old_save_gets_the_new_field() -> void:
	## 1.1.0 wrote orders without a place and without time to dig in.
	for who in ["UKR", "RUS"]:
		var c = Campaign.new()
		c.new_game("res://data", "world2026/scenario_crisis2027.json", 3, who)
		c.tactical_battles = true
		for i in 20:
			if c.phase == c.Phase.BATTLES and c.world.pending_battles.any(func(b): return b["order"]["type"] == "hold"):
				break
			for b in c.world.pending_battles.duplicate():
				c.submit_result(b["region"], {"outcome": "lost", "men_left": {"BLUE": 5, "RED": 9}, "units_left": {"BLUE": 1, "RED": 2}})
			c.step(c.advisor_orders())
		var was: Array = c.world.pending_battles.map(func(b): return b["order"]["type"])
		check("hold" in was, "a defence waits for " + who)
		var force: Dictionary = c.world.pending_battles[0]["order"]["force"].duplicate(true)
		for b in c.world.pending_battles:
			b["order"].erase("site")
			b["order"].erase("prep")
		var path := "user://old_order.json"
		c.world.save_json(path)
		var d = Campaign.new()
		check(d.load_game(path, "auto", "res://data"), "opens")
		eq(d.phase, d.Phase.BATTLES)
		eq(d.world.pending_battles.map(func(b): return b["order"]["type"]), was)
		eq(d.world.pending_battles[0]["order"]["force"], force, "the same troops")
		for b in d.world.pending_battles:
			check(b["order"].has("site"), "a place")
			eq(b["order"].has("prep"), b["order"]["type"] in ["hold", "delay"], "time to dig in")
