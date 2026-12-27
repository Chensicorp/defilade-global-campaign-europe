extends "res://tests/gc_test.gd"

const Mission := preload("res://core/gc_mission.gd")

func test_take_order_builds_take_then_hold() -> void:
	var m: Dictionary = Mission.from_order({"name": "gc_t1_x", "type": "take", "player": ["rifles", "tanks"], "enemy": ["mg"]})
	eq(m["objectives"][0]["do"], "TAKE")
	eq(m["objectives"][1]["after"], "TAKE THE OBJECTIVE")
	eq(m["groups"][0]["units"], ["rifles", "tanks"])
	eq(m["map"]["from"], Mission.DEFAULT_MAP)

func test_hold_order_builds_waves() -> void:
	var m: Dictionary = Mission.from_order({"name": "h", "defenders": ["mg"], "attackers": [["rifles"], ["rifles", "at"]]})
	eq(m["groups"].size(), 3)
	eq(m["rules"]["general"], "FULL")
	eq(Mission.from_order({"name": "t", "type": "take", "player": ["rifles"], "enemy": ["rifles"]})["rules"]["general"], "OFF", "our attack: as in the game's own missions")
	check(m["groups"].all(func(g): return g["side"] != "ENEMY" or not g.has("order")), "the game's own general leads the waves")
	eq(m["triggers"][0]["when"], {"after": "1:30"})
	var delay: Dictionary = Mission.from_order({"name": "d", "type": "delay", "defenders": ["mg"], "attackers": [["rifles"], ["tanks"]]})
	eq(delay["triggers"][1]["when"], {"after": "5:30"}, "time to walk to the rear")
	eq(m["triggers"][1]["when"], {"any": [{"half": "ENEMY WAVE 1"}, {"after": "4:00"}]})

func test_our_squads_go_in_by_themselves() -> void:
	var order := {"name": "a", "type": "take", "place": "Belgorod", "player": ["rifles", "rifles", "rifles", "rifles", "rifles", "rifles", "mg", "mg", "tanks", "tanks", "ifv", "artillery"], "enemy": ["rifles", "mg"],
		"field": {"dug": 1, "reserve": true, "weather": "clear"}}
	for side in 4:
		order["side"] = side
		var ours: Array = Mission.from_order(order)["groups"].filter(func(g): return g["side"] == "PLAYER")
		check(ours.size() >= 4)
		for g in ours:
			if g["name"] == "OUR GUNS":
				check(not g.has("auto"), "the guns stay in their pit")
			else:
				eq(g["auto"], {"do": "ATTACK", "place": "BELGOROD"}, g["name"])

func test_the_armour_covers_the_foot_and_they_go_in_together() -> void:
	var Lead = load("res://core/gc_lead.gd")
	var order := {"name": "a", "type": "take", "place": "Belgorod", "player": ["rifles", "rifles", "rifles", "rifles", "rifles", "rifles", "mg", "mg", "tanks", "tanks", "ifv", "artillery"], "enemy": ["rifles", "mg"], "field": {"dug": 1, "reserve": true}}
	var m: Dictionary = Mission.from_order(order)
	check(not Lead.player_leads_first(m), "an attack starts under the officers")
	var here := func(g): return 0 if g.begins_with("OUR SECOND") else 5
	var did := func(list: Array) -> Dictionary:
		var out := {}
		for s in list:
			out[s["group"]] = s["order"]["do"]
		return out
	var steps: Array = Lead.plan(m)
	eq(did.call(Lead.due(steps, 4.0, here, 350.0)), {"OUR ARMOUR": "SUPPORT BY FIRE"}, "first the armour, to its line")
	for side in 4:
		order["side"] = side
		var turned: Dictionary = Mission.from_order(order)["names"]
		var line: Array = turned["FIRE LINE"]["zone"]
		var town: Array = turned["BELGOROD"]["zone"]
		var off := Vector2(line[0], line[1]).distance_to(Vector2(town[0], town[1]))
		check(off > 150.0 and off < 250.0, "the armour shoots from afar: %.0f m" % off)
	order.erase("side")
	var foot: Dictionary = did.call(Lead.due(steps, 20.0, here, 340.0))
	check(foot.has("OUR ASSAULT") and foot.has("OUR LEFT") and not foot.has("OUR ARMOUR"), "then the men, the armour stays and shoots")
	eq(Lead.due(steps, 60.0, here, 250.0), [], "still on their way")
	eq(did.call(Lead.due(steps, 90.0, here, 130.0)), {"OUR ARMOUR": "ATTACK"}, "the men are level with the armour: in together")
	eq(did.call(Lead.due(steps, 130.0, func(_g): return 5, 100.0)), {"OUR SECOND ECHELON": "ATTACK", "OUR SECOND ARMOUR": "ATTACK"}, "each order is given once")
	check(did.call(Lead.due(steps, 200.0, func(g): return 2 if g == "ENEMY HOLDING FORCE" else 5)).values().has("PURSUE"), "the last two defenders do not hold the town for ever")
	var last := func(g): return 2 if g == "ENEMY HOLDING FORCE" else 5
	check(did.call(Lead.due(steps, 245.0, last)).size() == 1, "after a while the next group joins")
	check(Lead.due(steps, 250.0, last).is_empty(), "not every second")
	check(did.call(Lead.due(steps, 295.0, last)).size() >= 2, "and the word is repeated")
	steps = Lead.plan(m)
	Lead.due(steps, 20.0, here, 340.0)
	eq(did.call(Lead.due(steps, 211.0, here, 250.0)), {"OUR ARMOUR": "ATTACK"}, "the men are pinned down: the armour comes to them")
	order["field"] = {"dug": 1}
	order["player"] = ["rifles", "mg", "tanks"]
	eq(did.call(Lead.due(Lead.plan(Mission.from_order(order)), 4.0, here, 350.0)), {"OUR ARMOUR": "SUPPORT BY FIRE"}, "a small attack too")
	order["player"] = ["rifles", "rifles"]
	check(Lead.plan(Mission.from_order(order)).all(func(s): return s.get("at", 0.0) == 0.0), "no armour: nobody waits")

func test_a_defence_can_be_handed_over() -> void:
	var Lead = load("res://core/gc_lead.gd")
	for side in 4:
		var m: Dictionary = Mission.from_order({"name": "h", "type": "hold", "place": "Izium", "side": side, "defenders": ["mg", "rifles", "rifles", "tanks", "mortar"], "attackers": [["rifles"], ["tanks"]], "field": {"dug": 2}})
		check(Lead.player_leads_first(m), "the player starts in command")
		var steps: Array = Lead.plan(m)
		eq(steps.filter(func(s): return s["order"]["do"] == "HOLD").size(), 4, "everybody holds his own place")
		for s in steps:
			check(m["names"].has(s["order"]["place"]), "the place is on the map: %s" % s["order"]["place"])
			if s["order"]["do"] == "HOLD":
				var g: Dictionary = m["groups"].filter(func(x): return x["name"] == s["group"])[0]
				eq(m["names"][s["order"]["place"]]["zone"], g["at"], "turned together with the field")
		check(steps.any(func(s): return s["order"]["do"] == "FIRE MISSION"), "the mortar fires")
	var delay: Array = Lead.plan(Mission.from_order({"name": "d", "type": "delay", "defenders": ["mg", "rifles"], "attackers": [["rifles"], ["tanks"]], "field": {"dug": 1}}))
	eq(delay.filter(func(s): return s["order"] == {"do": "WITHDRAW", "place": "THE REAR"}).size(), 6, "a withdrawal ends in the rear, both groups are told three times")
	var heavy: Dictionary = Mission.from_order({"name": "d", "type": "delay", "defenders": ["mg", "rifles", "rifles", "tanks", "ifv", "ifv", "ifv"], "attackers": [["rifles"], ["tanks"]]})
	eq(int(heavy["objectives"][1]["count"]), 6, "machines are not counted among those who have to come back")

func test_every_kind_of_battle_can_be_led_by_the_officers() -> void:
	var Lead = load("res://core/gc_lead.gd")
	for o in [{"type": "take", "player": ["rifles"], "enemy": ["mg"]}, {"type": "hold", "defenders": ["mg"], "attackers": [["rifles"]]}, {"type": "delay", "defenders": ["mg"], "attackers": [["rifles"], ["tanks"]]},
			{"type": "raid", "player": ["rifles"], "enemy": ["mg"]}, {"type": "ambush", "player": ["rifles", "at"], "enemy": ["tanks"]}]:
		o.merge({"name": "x", "field": {"dug": 1}})
		var m: Dictionary = Mission.from_order(o)
		var steps: Array = Lead.plan(m)
		check(not steps.is_empty(), "%s: the button has something to give" % o["type"])
		for s in steps:
			check(m["groups"].any(func(g): return g["name"] == s["group"]), "%s: the group exists" % o["type"])
			check(not s["order"].has("place") or m["names"].has(s["order"]["place"]), "%s: %s is on the map" % [o["type"], s["order"].get("place", "")])

func test_the_kit_goes_by_country() -> void:
	var Kit = load("res://core/gc_kit.gd")
	eq(Kit.factions("RUS", "UKR"), [1, 0], "a Russian player has Russian tanks")
	eq(Kit.factions("UKR", "RUS"), [0, 1])
	eq(Kit.factions("POL", "BLR"), [0, 1])
	eq(Kit.factions("RUS", "bashkir"), [1, 0], "two alike must differ: the player's is right")

func test_a_raid_goes_home_before_their_reserve() -> void:
	var Lead = load("res://core/gc_lead.gd")
	var m: Dictionary = Mission.from_order({"name": "r", "type": "raid", "player": ["rifles", "rifles"], "enemy": ["rifles"], "cover": ["mortar"], "late": ["rifles"]})
	var steps: Array = Lead.plan(m)
	var all := func(_g): return 5
	eq(Lead.due(steps, 10.0, all).map(func(s): return s["order"]["do"]), ["FIRE MISSION"])
	eq(Lead.due(steps, 60.0, all).map(func(s): return s["order"]["do"]), ["ATTACK"])
	eq(Lead.due(steps, 100.0, all), [])
	eq(Lead.due(steps, 100.0, func(g): return 2 if g == "GUARDS" else 5).map(func(s): return s["order"]), [{"do": "PURSUE", "target": "GUARDS"}], "two guards in a hole are looked for")
	eq(Lead.due(steps, 120.0, func(g): return 0 if g == "GUARDS" else 5).map(func(s): return s["order"]), [{"do": "WITHDRAW", "place": "HOME"}], "the camp is empty: home at once")
	var late: Array = Lead.plan(Mission.from_order({"name": "r", "type": "raid", "player": ["rifles", "at"], "enemy": ["mg"], "cover": ["mortar"]}))
	var told: Array = Lead.due(late, 300.0, func(g): return 5) + Lead.due(late, 400.0, func(g): return 2 if g == "GUARDS" else 5)
	check(not told.any(func(s): return s["order"]["do"] == "PURSUE"), "after the word to go home nobody hunts the last guards")

func _u(side: int, kind: int, men: int, hulls := 0) -> Dictionary:
	return {"side": side, "kind": kind, "men": men, "hulls": hulls}

func test_nobody_left_and_nobody_expected() -> void:
	var F = load("res://core/gc_finish.gd")
	var m: Dictionary = Mission.from_order({"name": "h", "defenders": ["mg"], "attackers": [["rifles"], ["rifles", "at"]]})
	var here := {}
	var alive := func(g): return int(here.get(g, 0))
	var mem := {}
	var first: Dictionary = F.judge(mem, m, [_u(0, 0, 30)], 20.0, alive, true)
	eq([first["coming"], first["first"]], [70, true], "the first wave after a minute and a half")
	here["ENEMY WAVE 1"] = 5
	F.judge(mem, m, [_u(0, 0, 30), _u(1, 0, 20)], 95.0, alive, true)
	here.clear()
	var now: Dictionary = F.judge(mem, m, [_u(0, 0, 30)], 150.0, alive, true)
	eq([now["end"], now["coming"]], ["", 90], "the second wave is still to come, and the player is told")
	here["ENEMY WAVE 2"] = 5
	F.judge(mem, m, [_u(0, 0, 30), _u(1, 0, 10)], 200.0, alive, true)
	here.clear()
	eq(F.judge(mem, m, [_u(0, 0, 30), _u(1, 9, 4, 2)], 300.0, alive, true)["end"], "")
	eq(F.judge(mem, m, [_u(0, 0, 30), _u(1, 9, 4, 2)], 303.0, alive, true)["end"], "won", "guns far behind hold nothing")

func test_a_handful_surrenders() -> void:
	var F = load("res://core/gc_finish.gd")
	for type in ["hold", "take", "delay", "ambush", "raid"]:
		var m: Dictionary = Mission.from_order({"name": "h", "type": type, "defenders": ["mg"], "attackers": [["rifles"]], "player": ["rifles"], "enemy": ["rifles"]})
		var alive := func(_g): return 5
		var mem := {}
		F.judge(mem, m, [_u(0, 0, 30), _u(1, 0, 40)], 100.0, alive, true)
		check(not F.judge(mem, m, [_u(0, 0, 30), _u(1, 0, 5)], 200.0, alive, true)["hands_up"], type)
		check(F.judge(mem, m, [_u(0, 0, 30), _u(1, 0, 5)], 215.0, alive, true)["hands_up"], type + ": five of forty against thirty")
		eq(F.judge(mem, m, [_u(0, 0, 30), _u(1, 0, 5)], 220.0, alive, true)["end"], "", type)
		eq(F.judge(mem, m, [_u(0, 0, 30)], 224.0, alive, true)["end"], "won", type)
		mem = {}
		F.judge(mem, m, [_u(0, 0, 30), _u(1, 0, 40)], 100.0, alive, true)
		for t in [200.0, 230.0]:
			check(not F.judge(mem, m, [_u(0, 0, 9), _u(1, 0, 5)], t, alive, true)["hands_up"], type + ": we are few as well, they fight")
			check(not F.judge(mem, m, [_u(0, 0, 30), _u(1, 0, 1), _u(1, 5, 3, 1)], t, alive, true)["hands_up"], type + ": a tank does not raise its hands")

func test_one_tank_does_not_hold_a_town_against_eighty_men() -> void:
	var F = load("res://core/gc_finish.gd")
	var m: Dictionary = Mission.from_order({"name": "h", "type": "take", "player": ["rifles"], "enemy": ["rifles", "tanks"]})
	for x in [[85, true], [30, false]]:
		var mem := {}
		var alive := func(_g): return 5
		F.judge(mem, m, [_u(0, 0, 85), _u(1, 0, 17)], 100.0, alive, true)
		var left := [_u(0, 0, x[0]), _u(1, 0, 1), _u(1, 5, 1, 1)]
		check(not F.judge(mem, m, left, 300.0, alive, true)["hands_up"], "not at once")
		check(not F.judge(mem, m, left, 400.0, alive, true)["hands_up"], "the men have two minutes to burn it themselves")
		eq(F.judge(mem, m, left, 421.0, alive, true)["hands_up"], x[1], "%d men" % x[0])

func test_the_officers_call_off_a_lost_attack() -> void:
	var F = load("res://core/gc_finish.gd")
	for x in [["take", true, "lost"], ["take", false, ""], ["hold", true, ""]]:
		var m: Dictionary = Mission.from_order({"name": "h", "type": x[0], "defenders": ["mg"], "attackers": [["rifles"]], "player": ["rifles"], "enemy": ["rifles"]})
		var mem := {}
		var out := {}
		for y in [[10.0, 40], [200.0, 4], [216.0, 4]]:
			out = F.judge(mem, m, [_u(0, 0, y[1]), _u(1, 0, 30)], y[0], func(_g): return 5, x[1])
		eq(out["end"], x[2], str(x))

func test_the_task_card_names_the_place() -> void:
	for type in ["take", "hold", "delay"]:
		var m: Dictionary = Mission.from_order({"name": "h", "type": type, "place": "Belgorod", "player": ["rifles"], "enemy": ["rifles"], "defenders": ["mg"],
			"attackers": [["rifles"], ["tanks"]], "field": {"dug": 2, "barrage": true, "weather": "mud"}})
		check(m["names"].has("BELGOROD") and not JSON.stringify(m).contains("\"OBJECTIVE\""), "%s: no OBJECTIVE is left" % type)
		eq(m["objectives"][0]["place"], "BELGOROD")

func test_result_counts_living_squads_and_men() -> void:
	var r: Dictionary = Mission.battle_result({"mission": "m", "ended": "won", "t": 12.34,
		"objectives": [{"name": "A", "state": "done", "optional": false}],
		"groups": {"G": {"alive": 3}},
		"units": [{"side": 0, "men": 5}, {"side": 0, "men": 0}, {"side": 1, "men": 2}]}, {"BLUE": 10, "RED": 6})
	eq(r["units_left"], {"BLUE": 1, "RED": 1})
	eq(r["men_left"], {"BLUE": 5, "RED": 2})
	check(r["required_done"], "objectives done")

func test_men_shares_drive_losses() -> void:
	var Campaign = load("res://core/gc_campaign.gd")
	var c = Campaign.new()
	c.new_game("res://data", "scenario_europe.json", 5, "WEST")
	c.tactical_battles = true
	c.every_skirmish = true
	c.world.factions["EAST"]["ai"] = false
	var a: Array = c.world.armies_in("pomerania", "WEST")
	c.step([{"kind": "move", "army": a[0]["id"], "to": "poland_n"}])
	var b: Dictionary = c.world.pending_battles[0]
	c.bridge.apply_result(b, {"outcome": "won", "men_left": {"BLUE": 15, "RED": 0}, "units_left": {"BLUE": 3, "RED": 0},
		"men_start": {"BLUE": 20, "RED": 8}})
	check(absf(float(b["attacker_loss"]) - 0.25) < 0.001, "attacker lost a quarter: %s" % b["attacker_loss"])
	eq(float(b["defender_loss"]), 1.0)

func test_mod_scripts_compile() -> void:
	# main.gd and the UI only run inside Defilade; here we just make sure they parse and compile.
	check(load("res://main.gd") != null, "main.gd compiles")
	check(load("res://ui/gc_map_view.gd") != null, "map view compiles")
	check(load("res://ui/gc_screen.gd") != null, "screen compiles")


func test_an_empty_field_ends_the_battle() -> void:
	var raw := {"started": true, "t": 400.0, "units": [{"side": 0, "men": 0, "hulls": 1}, {"side": 1, "men": 5, "hulls": 0}]}
	check(Mission.nobody_left(raw), "an empty gun of ours fights no more")
	raw["t"] = 100.0
	check(not Mission.nobody_left(raw), "the second echelon is still on its way")
	raw["t"] = 400.0
	raw["units"][0]["men"] = 1
	check(not Mission.nobody_left(raw))

func test_every_battle_can_show_where_its_goal_is() -> void:
	for o in [{"name": "a", "type": "take", "place": "Днепр", "side": 1}, {"name": "b", "place": "Kyiv"}, {"name": "c", "type": "raid", "player": ["rifles"], "enemy": ["mg"]}]:
		var m: Dictionary = Mission.from_order(o)
		var g: Dictionary = Mission.goals(m)
		check(not g.is_empty(), "the goal has a place: %s" % o["name"])
		for place in g:
			check(m["names"].has(place), "the same word as on the task card: %s" % place)
