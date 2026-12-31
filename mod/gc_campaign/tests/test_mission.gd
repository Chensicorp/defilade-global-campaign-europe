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
	check(m["groups"].all(func(g): return g["side"] != "ENEMY" or g["order"].get("play", "") == "TRENCH ASSAULT"), "the waves storm the trench")
	eq(m["triggers"][0]["when"], {"after": "1:30"}, "an order of an older save: no time to prepare")
	var delay: Dictionary = Mission.from_order({"name": "d", "type": "delay", "defenders": ["mg"], "attackers": [["rifles"], ["tanks"]]})
	eq(delay["triggers"][1]["when"], {"after": "6:45"}, "time to walk to the rear")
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
	var here := func(g): return 0 if g.begins_with("OUR SECOND") else 5
	var did := func(list: Array) -> Dictionary:
		var out := {}
		for s in list:
			out[s["group"]] = s["order"]["do"]
		return out
	var steps: Array = Lead.plan(m)
	eq(Lead.due(steps, 4.0, here, 680.0), [], "a moment to look around")
	for side in 4:
		order["side"] = side
		var turned: Dictionary = Mission.from_order(order)["names"]
		var line: Array = turned["FIRE LINE"]["zone"]
		var town: Array = turned["BELGOROD"]["zone"]
		var off := Vector2(line[0], line[1]).distance_to(Vector2(town[0], town[1]))
		check(off > 350.0 and off < 450.0, "the armour waits out of reach of the missiles: %.0f m" % off)
	order.erase("side")
	var foot: Dictionary = did.call(Lead.due(steps, 20.0, here, 640.0))
	eq(foot, {"OUR ASSAULT": "ATTACK", "OUR LEFT": "ATTACK", "OUR RIGHT": "MOVE"}, "the men first, one section goes round, the armour does not drive ahead alone")
	eq(did.call(Lead.due(steps, 80.0, here, 440.0)), {"OUR GUNS": "FIRE MISSION"}, "shells while they cross the open")
	eq(did.call(Lead.due(steps, 100.0, here, 400.0)), {"OUR ARMOUR": "SUPPORT BY FIRE"}, "the armour to its line")
	eq(did.call(Lead.due(steps, 140.0, here, 290.0)), {"OUR GUNS": "FIRE MISSION"}, "once more before they are there")
	eq(did.call(Lead.due(steps, 160.0, here, 180.0)), {"OUR ARMOUR": "ATTACK", "OUR RIGHT": "ATTACK"}, "the men are level with the armour: in together, from two sides")
	eq(did.call(Lead.due(steps, 170.0, func(_g): return 5, 100.0)), {"OUR SECOND ECHELON": "ATTACK", "OUR SECOND ARMOUR": "ATTACK"}, "each order is given once")
	check(did.call(Lead.due(steps, 200.0, func(g): return 2 if g == "ENEMY HOLDING FORCE" else 5)).values().has("PURSUE"), "the last two defenders do not hold the town for ever")
	var last := func(g): return 2 if g == "ENEMY HOLDING FORCE" else 5
	check(did.call(Lead.due(steps, 245.0, last)).keys().filter(func(g): return g != "OUR GUNS").size() == 1, "after a while the next group joins")
	check(Lead.due(steps, 250.0, last).is_empty(), "not every second")
	check(did.call(Lead.due(steps, 295.0, last)).size() >= 2, "and the word is repeated")
	steps = Lead.plan(m)
	Lead.due(steps, 20.0, here, 640.0)
	Lead.due(steps, 210.0, here, 250.0)
	eq(did.call(Lead.due(steps, 331.0, here, 250.0)), {"OUR ARMOUR": "ATTACK", "OUR RIGHT": "ATTACK", "OUR GUNS": "FIRE MISSION"}, "the men are pinned down: the armour comes to them")
	steps = Lead.plan(m)
	eq(did.call(Lead.due(steps, 600.0, here, 680.0, 590.0)), {"OUR ASSAULT": "ATTACK", "OUR LEFT": "ATTACK", "OUR RIGHT": "MOVE"}, "handed over after ten minutes: the attack begins from its first step")
	steps = Lead.plan(m)
	check(not did.call(Lead.due(steps, 900.0, here, 60.0, 500.0)).has("OUR GUNS"), "nobody shells his own men")
	steps = Lead.plan(m)
	Lead.due(steps, 200.0, here, 180.0)
	check(not did.call(Lead.due(steps, 240.0, here, 150.0)).has("OUR GUNS") and did.call(Lead.due(steps, 285.0, here, 150.0)).has("OUR GUNS"), "the guns go on while the foot lies in front of the trench")
	order["field"] = {"dug": 1}
	order["player"] = ["rifles", "mg", "tanks"]
	eq(did.call(Lead.due(Lead.plan(Mission.from_order(order)), 100.0, here, 400.0)), {"OUR ASSAULT": "ATTACK", "OUR ARMOUR": "SUPPORT BY FIRE"}, "a small attack too")
	order["player"] = ["rifles", "rifles"]
	check(Lead.plan(Mission.from_order(order)).all(func(s): return s.get("at", 0.0) == 0.0), "no armour: nobody waits")

func test_our_guns_stop_when_our_machines_are_there() -> void:
	# Svatove and Volnovakha, played in Defilade: howitzers shell a place until they are told something else; their shells burnt the tanks that had taken it.
	var Lead = load("res://core/gc_lead.gd")
	var m: Dictionary = Mission.from_order({"name": "a", "type": "take", "place": "Belgorod", "player": ["rifles", "rifles", "rifles", "tanks", "artillery"], "enemy": ["rifles", "rifles", "tanks", "tanks"], "field": {"dug": 3}})
	var steps: Array = Lead.plan(m)
	var all := func(_g): return 20
	var guns := func(list: Array) -> Array: return list.filter(func(s): return s["group"] == "OUR GUNS").map(func(s): return s["order"]["do"])
	var foot: Array = Lead.plan(Mission.from_order({"name": "a", "type": "take", "place": "Belgorod", "player": ["rifles", "rifles", "rifles", "tanks", "artillery"], "enemy": ["rifles", "rifles"], "field": {"dug": 3}}))
	check(not foot.any(func(s): return s.has("lift")), "against foot alone the guns go on")
	eq(guns.call(Lead.due(foot, 130.0, all, 440.0, 0.0, true)), ["FIRE MISSION"], "also with a machine of ours in front of the trench")
	eq(guns.call(Lead.due(steps, 10.0, all, 600.0, 0.0, true)), [], "nothing to stop yet")
	eq(guns.call(Lead.due(steps, 130.0, all, 440.0)), ["FIRE MISSION"])
	eq(guns.call(Lead.due(steps, 210.0, all, 150.0)), ["FIRE MISSION"])
	eq(guns.call(Lead.due(steps, 295.0, all, 150.0, 0.0, true)), ["HOLD"], "our tanks drive in")
	check(m["names"].has(steps.filter(func(s): return s.has("lift"))[0]["order"]["place"]), "the place of the order exists")
	eq(guns.call(Lead.due(steps, 296.0, all, 150.0, 0.0, true)), [], "said once")
	eq(guns.call(Lead.due(steps, 400.0, all, 150.0)), ["FIRE MISSION"], "the tanks are gone and the foot still lies there")
	var car := func(kind, d, n := 1): return {"id": 1, "side": 0, "kind": kind, "pos": Vector2(1400, 1400 + d), "hulls": range(n), "men": []}
	check(Lead.near_the_shells([car.call(5, 150.0)], Vector2(1400, 1400)))
	check(not Lead.near_the_shells([car.call(5, 250.0), car.call(6, 50.0, 0), car.call(8, 50.0)], Vector2(1400, 1400)), "far away, burnt, a gun")

func test_machines_come_up_side_by_side_against_tanks() -> void:
	var Lead = load("res://core/gc_lead.gd")
	var o := {"name": "a", "type": "take", "place": "Belgorod", "player": ["rifles", "rifles", "rifles", "tanks", "ifv"], "enemy": ["rifles", "rifles"], "field": {"dug": 3}}
	check(not Lead.plan(Mission.from_order(o)).any(func(s): return s.has("abreast")), "no tanks there: as before")
	o["enemy"] = ["rifles", "rifles", "tanks", "tanks"]
	check(Lead.plan(Mission.from_order(o)).any(func(s): return s.has("abreast") and s["order"]["do"] == "SUPPORT BY FIRE"), "dug-in tanks")
	var goal := Vector2(1400, 1640)
	var line := Vector2(1400, 1240)
	var car := func(id, x, y): return {"id": id, "side": 0, "kind": 5, "pos": Vector2(x, y), "hulls": [1], "men": []}
	var units := [car.call(1, 1400, 1000), car.call(2, 1404, 980), car.call(3, 1396, 960), car.call(9, 1400, 1500)]
	var memory := {}
	var told: Array = Lead.abreast(memory, units, [1, 2, 3], goal, line, 130.0)
	eq(told.size(), 3, "all of them, nobody else")
	for x in told:
		check(x[1].distance_to(goal) >= 479.0, "out of reach")
	eq(Lead.abreast(memory, units, [1, 2, 3], goal, line, 135.0), [], "they are on their way")
	for i in 2:
		units[i]["pos"] = told.filter(func(x): return x[0] == units[i]["id"])[0][1]
	eq(Lead.abreast(memory, units, [1, 2, 3], goal, line, 146.0).size(), 1, "the last one is told again, the others wait")
	units[2]["pos"] = told.filter(func(x): return x[0] == 3)[0][1]
	var go: Array = Lead.abreast(memory, units, [1, 2, 3], goal, line, 150.0)
	eq(go.size(), 3, "all at once")
	var xs: Array = go.map(func(x): return x[1].x)
	xs.sort()
	check(xs[1] - xs[0] > 25.0 and xs[2] - xs[1] > 25.0 and go.all(func(x): return absf(x[1].y - 1270.0) < 1.0), "side by side: %s" % [go])
	eq(Lead.abreast(memory, units, [1, 2, 3], goal, line, 200.0), [], "then the plan has the word")
	memory = {}
	Lead.abreast(memory, [car.call(1, 1400, 900), car.call(2, 1400, 1150)], [1, 2], goal, line, 130.0)
	eq(Lead.abreast(memory, [car.call(1, 1400, 900), car.call(2, 1400, 1150)], [1, 2], goal, line, 195.0).size(), 2, "nobody waits for ever for the last one")

func test_the_called_machines_go_in_together() -> void:
	# Volnovakha, played in Defilade: three carriers were called one by one, and one by one they burnt in front of the trench.
	var Lead = load("res://core/gc_lead.gd")
	var goal := Vector2(1400, 1100)
	var line := Vector2(1417, 700)
	var one := func(id, kind, y): return {"id": id, "kind": kind, "pos": Vector2(1417, y), "hulls": [1] if kind == 6 else [], "men": [] if kind == 6 else [1]}
	var memory := {}
	var to: Dictionary = Lead.called(memory, [one.call(20, 6, 380), one.call(21, 0, 380), one.call(9, 0, 480)], goal, line, 300.0, true)
	check(to[20].distance_to(line) < 40.0 and to[21] == to[20], "the machine gathers and the squad on board with it: %s" % [to])
	eq(to[9], goal, "foot does not wait")
	var three := [one.call(20, 6, 695), one.call(21, 0, 695), one.call(22, 6, 600), one.call(23, 0, 600)]
	to = Lead.called(memory, three, goal, line, 360.0, false)
	check(to[20] != goal and to[22] != goal and to[20].distance_to(to[22]) > 25.0, "the first one waits for the second, not on the same spot")
	three[2]["pos"].y = 690.0
	to = Lead.called(memory, three, goal, line, 372.0, false)
	eq(to.values(), [goal, goal, goal, goal], "now all of them")
	eq(Lead.called(memory, [one.call(24, 6, 400)], goal, line, 380.0, false)[24], goal, "a late one follows")
	eq(Lead.called(memory, [one.call(21, 0, 900)], goal, line, 400.0, false)[21], goal, "no machine is left")
	check(Lead.called(memory, [one.call(26, 6, 400)], goal, line, 500.0, false)[26] != goal, "the next wave gathers anew")
	memory = {}
	Lead.called(memory, [one.call(20, 6, 690), one.call(22, 6, 400)], goal, line, 300.0, true)
	eq(Lead.called(memory, [one.call(20, 6, 690), one.call(22, 6, 400)], goal, line, 376.0, true)[20], goal, "nobody waits for ever")
	eq(Lead.called({}, [one.call(20, 6, 900)], goal, line, 300.0, true)[20], goal, "nobody drives back")
	eq(Lead.called({}, [one.call(20, 6, 400)], goal, Vector2.INF, 300.0, true)[20], goal, "no line of fire there")

func test_new_machines_are_called_at_once_when_all_are_burnt() -> void:
	const Officers := preload("res://ui/gc_officers.gd")
	var rear := FakeRear.new()
	var o = Officers.new()
	eq(o.call_up(rear, 290.0, 44, 44, "take"), "", "nobody is missing")
	eq(o.call_up(rear, 291.0, 44, 44, "take", true), "ifv", "but every machine is")
	eq(o.call_up(rear, 293.0, 44, 44, "take"), "", "one after the other")
	eq([o.call_up(rear, 296.0, 44, 44, "take"), o.call_up(rear, 301.0, 44, 44, "take")], ["ifv", "ifv"], "the wave is completed while the first is already there")
	eq(o.call_up(rear, 330.0, 20, 44, "take"), "", "then a minute's rest")
	eq(o.call_up(rear, 362.0, 20, 44, "take"), "ifv", "and as before")
	rear = FakeRear.new()
	rear.dear = true
	o = Officers.new()
	eq(o.call_up(rear, 291.0, 44, 44, "take", true), "", "no money for machines: the foot is called when it melts")
	eq(o.call_up(rear, 292.0, 20, 44, "take", true), "rifles")
	eq(Officers.new().call_up(FakeRear.new(), 291.0, 20, 44, "delay", true), "", "nobody is called to a place that is given up")

class FakeRear:
	var purse := {"supply": 1000.0}
	var dear := false
	var spent := 0.0
	func points() -> float: return spent
	func price(id: String) -> float: return 100.0 if id == "ifv" and not dear else 900.0 if id in ["ifv", "tanks"] else 50.0
	func can_send(_id: String) -> bool: return true
	func send_for(id: String) -> bool:
		spent += price(id)
		return true

func test_a_defence_can_be_handed_over() -> void:
	var Lead = load("res://core/gc_lead.gd")
	for side in 4:
		var m: Dictionary = Mission.from_order({"name": "h", "type": "hold", "place": "Izium", "side": side, "defenders": ["mg", "rifles", "rifles", "tanks", "mortar"], "attackers": [["rifles"], ["tanks"]], "field": {"dug": 2}})
		var steps: Array = Lead.plan(m)
		eq(steps.filter(func(s): return s["order"]["do"] == "HOLD").size(), 4, "everybody holds his own place")
		for s in steps:
			check(m["names"].has(s["order"]["place"]), "the place is on the map: %s" % s["order"]["place"])
			if s["order"]["do"] == "HOLD":
				var g: Dictionary = m["groups"].filter(func(x): return x["name"] == s["group"])[0]
				eq(m["names"][s["order"]["place"]]["zone"], g["at"], "turned together with the field")
		check(steps.filter(func(s): return s["order"]["do"] == "FIRE MISSION").size() == 2, "the mortar fires at the start of their way and in front of the trench")
	var delay: Array = Lead.plan(Mission.from_order({"name": "d", "type": "delay", "defenders": ["mg", "rifles"], "attackers": [["rifles"], ["tanks"]], "field": {"dug": 1}}))
	eq(delay.filter(func(s): return s["order"] == {"do": "WITHDRAW", "place": "THE REAR"}).size(), 6, "a withdrawal ends in the rear, both groups are told three times")
	var heavy: Dictionary = Mission.from_order({"name": "d", "type": "delay", "defenders": ["mg", "rifles", "rifles", "tanks", "ifv", "ifv", "ifv"], "attackers": [["rifles"], ["tanks"]]})
	eq(int(heavy["objectives"][1]["count"]), 6, "machines are not counted among those who have to come back")

func test_a_raid_is_over_when_only_the_mortar_is_left() -> void:
	var F = load("res://core/gc_finish.gd")
	var m: Dictionary = Mission.from_order({"name": "r", "type": "raid", "player": ["rifles", "rifles"], "enemy": ["rifles"], "cover": ["mortar"]})
	var alive := func(_g): return 5
	var mem := {}
	eq(F.judge(mem, m, [_u(0, 0, 10), _u(0, 3, 4), _u(1, 0, 10)], 100.0, alive, false)["end"], "")
	eq(F.judge(mem, m, [_u(0, 3, 4), _u(1, 0, 10)], 200.0, alive, false)["end"], "", "not at once: somebody may be helped up")
	eq(F.judge(mem, m, [_u(0, 3, 4), _u(1, 0, 10)], 216.0, alive, false)["end"], "lost")

func test_the_escort_walks_behind_the_convoy() -> void:
	var m: Dictionary = Mission.from_order({"name": "a", "type": "ambush", "player": ["rifles", "at", "mg", "at"], "enemy": ["apc", "ammo_truck", "rifles", "mg"], "late": ["rifles"]})
	eq(m["groups"].map(func(g): return g["name"]), ["OUR AMBUSH", "THE CONVOY", "THEIR ESCORT", "THEIR RESERVE"])
	eq(m["groups"][1]["units"], ["apc", "ammo_truck"], "the escort is no part of what has to burn")
	eq(m["objectives"].map(func(o): return o["do"]), ["STOP THE CONVOY", "HOLD"])
	var Lead = load("res://core/gc_lead.gd")
	var steps: Array = Lead.plan(m)
	var told := func(t, left): return Lead.due(steps, t, func(g): return left if g == "THE CONVOY" else 5).map(func(s): return s["order"]["do"])
	eq(told.call(10.0, 0), ["HOLD"], "the convoy has not come yet")
	eq(told.call(100.0, 3), [])
	eq(told.call(150.0, 0), ["HOLD"], "it burns")
	eq(told.call(400.0, 0), [], "and nobody leaves the road any more")
	var sent := {}
	for t in m["triggers"]:
		for x in t["then"]:
			if x.has("send"):
				sent[x["send"]] = t["when"].get("after", "the convoy burns or 3:30")
	eq(sent, {"THE CONVOY": "1:00", "THEIR ESCORT": "1:25", "THEIR RESERVE": "the convoy burns or 3:30"})
	eq(Mission.from_order({"name": "a", "type": "ambush", "player": ["rifles", "at"], "enemy": ["apc", "ammo_truck", "rifles"]})["groups"].size(), 3, "an ambush of an older save has no relief")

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

func test_a_stuck_attack_is_called_off() -> void:
	var F = load("res://core/gc_finish.gd")
	var m := {"groups": [], "objectives": [{"name": "TAKE", "do": "TAKE", "place": "X"}]}
	var alive := func(_g): return 1
	eq(F.judge({}, m, [_u(0, 0, 25), _u(1, 0, 13)], 1000.0, alive, true)["end"], "")
	eq(F.judge({}, m, [_u(0, 0, 25), _u(1, 0, 13)], 1081.0, alive, true)["end"], "lost")
	eq(F.judge({"since": 900.0}, m, [_u(0, 0, 25), _u(1, 0, 13)], 1081.0, alive, true)["end"], "", "they have only just taken over")
	eq(F.judge({}, m, [_u(0, 0, 25), _u(1, 0, 13)], 1081.0, alive, false)["end"], "", "the player may go on")
	eq(F.judge({}, m, [_u(0, 0, 45), _u(1, 0, 13)], 1081.0, alive, true)["end"], "", "nearly there")

func test_a_garrison_on_foot_strikes_back_in_time() -> void:
	var when := func(units: Array, doubt: bool):
		var order := {"name": "a", "type": "take", "place": "Opole", "player": ["rifles", "rifles", "rifles", "mg"], "enemy": units, "field": {"dug": 1, "doubt": doubt, "recon": 0.0, "weather": "clear"}}
		return Mission.from_order(order)["triggers"].filter(func(t): return t["name"] == "THEIR COUNTERATTACK")[0]["when"]
	eq(when.call(["rifles", "rifles", "rifles", "mg"], true).has("any"), true)
	eq(when.call(["rifles", "rifles", "rifles", "mg"], false).has("any"), false, "not when the staff is sure")
	eq(when.call(["rifles", "rifles", "rifles", "tanks"], true).has("any"), false)

func test_the_general_of_defilade_leads_the_enemy_of_a_raid_and_not_of_an_ambush() -> void:
	var led := func(type: String) -> Array:
		var m: Dictionary = Mission.from_order({"name": "g", "type": type, "player": ["rifles", "at"], "enemy": ["apc", "rifles"] if type == "ambush" else ["rifles"], "late": ["mg"]})
		check(m["triggers"].any(func(t): return t["then"].any(func(x): return x.get("send") == "THEIR RESERVE")), type + ": the reserve sets out")
		return [m["rules"]["general"], m["groups"].filter(func(g): return g["side"] == "ENEMY" and not g.has("order")).map(func(g): return g["name"])]
	eq(led.call("raid"), ["COUNTERATTACKS", ["THEIR RESERVE"]], "the guards hold the camp, the rest is his")
	eq(led.call("ambush"), ["OFF", []], "he would lead the escort away from the road")

func test_a_raid_goes_home_before_their_reserve() -> void:
	var Lead = load("res://core/gc_lead.gd")
	var m: Dictionary = Mission.from_order({"name": "r", "type": "raid", "player": ["rifles", "rifles"], "enemy": ["rifles"], "cover": ["mortar"], "late": ["rifles"]})
	var steps: Array = Lead.plan(m)
	var all := func(_g): return 5
	eq(Lead.due(steps, 10.0, all).map(func(s): return s["order"]["do"]), ["FIRE MISSION"])
	eq(Lead.due(steps, 60.0, all).map(func(s): return s["order"]["do"]), ["ATTACK"])
	eq(Lead.due(steps, 100.0, all, 100.0).map(func(s): return s["order"]["do"]), ["FIRE MISSION"], "the mortar goes on while they lie in front of the camp")
	eq(Lead.due(steps, 100.0, func(g): return 2 if g == "GUARDS" else 5).map(func(s): return s["order"]), [{"do": "PURSUE", "target": "GUARDS"}], "two guards in a hole are looked for")
	eq(Lead.due(steps, 120.0, func(g): return 0 if g == "GUARDS" else 5).map(func(s): return s["order"]), [{"do": "WITHDRAW", "place": "HOME"}], "the camp is empty: home at once")
	var late: Array = Lead.plan(Mission.from_order({"name": "r", "type": "raid", "player": ["rifles", "at"], "enemy": ["mg"], "cover": ["mortar"]}))
	var told: Array = Lead.due(late, 400.0, func(g): return 5) + Lead.due(late, 460.0, func(g): return 2 if g == "GUARDS" else 5)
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
	for x in [[85, true], [25, false]]:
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

func test_an_attack_without_machines_is_called_off_in_time() -> void:
	# Saxony, played in Defilade: 98 men went in, one squad after another, and six were left when the officers gave up.
	var F = load("res://core/gc_finish.gd")
	var m: Dictionary = Mission.from_order({"name": "h", "type": "take", "defenders": ["mg"], "player": ["rifles"], "enemy": ["rifles"]})
	var alive := func(_g): return 5
	for x in [["lost", true, true, 24, 33], ["", false, true, 24, 33], ["", true, false, 24, 33], ["", true, true, 24, 20], ["", true, true, 40, 45]]:
		var mem := {"spent": x[1]}
		F.judge(mem, m, [_u(0, 0, 62), _u(1, 0, 39)], 100.0, alive, x[2])
		eq(F.judge(mem, m, [_u(0, 0, x[3]), _u(1, 0, x[4])], 460.0, alive, x[2])["end"], "", "not at once")
		eq(mem.has("beaten"), x[0] == "lost", "and nobody is sent for meanwhile")
		eq(F.judge(mem, m, [_u(0, 0, x[3]), _u(1, 0, x[4])], 506.0, alive, x[2])["end"], x[0], str(x))
	var mem := {"spent": true}
	F.judge(mem, m, [_u(0, 0, 62), _u(1, 0, 39)], 100.0, alive, true)
	F.judge(mem, m, [_u(0, 0, 24), _u(1, 0, 33)], 460.0, alive, true)
	F.judge(mem, m, [_u(0, 0, 24), _u(1, 0, 20)], 480.0, alive, true)
	eq(F.judge(mem, m, [_u(0, 0, 18), _u(1, 0, 20)], 506.0, alive, true)["end"], "", "they had the upper hand in between")

func test_the_officers_know_when_no_machine_can_come() -> void:
	const Officers := preload("res://ui/gc_officers.gd")
	var rear := FakeRear.new()
	check(not Officers.no_cars_to_call(rear), "there is one")
	rear.dear = true
	check(Officers.no_cars_to_call(rear), "none to be had")
	check(Officers.no_cars_to_call(null), "no rear at all")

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

func test_a_wave_that_stands_still_is_sent_on() -> void:
	const Lead := preload("res://core/gc_lead.gd")
	var memory := {}
	var goal := Vector2(1417, 1640)
	var at := func(y): return [{"id": 27, "side": 1, "men": [1, 2], "hulls": [], "pos": Vector2(1417, y)}]
	var groups := {"ENEMY WAVE 1": [27], "OUR POSITION": [1]}
	eq(Lead.press(memory, groups, at.call(1330), goal, 95.0), [], "just arrived")
	eq(Lead.press(memory, groups, at.call(1360), goal, 130.0), [], "on the march")
	eq(Lead.press(memory, groups, at.call(1200), goal, 150.0), [], "he hesitates")
	eq(Lead.press(memory, groups, at.call(1070), goal, 172.0), ["ENEMY WAVE 1"], "he goes back: told to attack")
	eq(Lead.press(memory, groups, at.call(1070), goal, 214.0), [], "one word a minute")
	eq(Lead.press(memory, groups, at.call(1070), goal, 250.0), ["ENEMY WAVE 1"], "and again")
	eq(Lead.press(memory, groups, at.call(1560), goal, 400.0), [], "in the fight nobody disturbs them")

func test_raiders_who_are_home_do_not_wait_for_the_clock() -> void:
	var Finish = load("res://core/gc_finish.gd")
	var m: Dictionary = Mission.from_order({"name": "r", "type": "raid", "player": ["rifles", "rifles"], "enemy": ["rifles"]})
	var units := [{"side": 0, "kind": 0, "men": 10, "hulls": 0}, {"side": 1, "kind": 0, "men": 5, "hulls": 0}]
	var memory := {"home": 1.0}
	var alive := func(_g): return 5
	eq(Finish.judge(memory, m, units, 100.0, alive, true)["end"], "", "they have not set out yet")
	eq(Finish.judge(memory, m, units, 400.0, alive, true)["end"], "")
	eq(Finish.judge(memory, m, units, 420.0, alive, true)["end"], "lost")
	eq(Finish.judge({"home": 1.0, "back": 100.0}, m, units, 420.0, alive, false)["end"], "", "the player may go in again")

func test_a_destroyed_camp_is_a_raid_won_though_their_reserve_came() -> void:
	var Finish = load("res://core/gc_finish.gd")
	var m: Dictionary = Mission.from_order({"name": "r", "type": "raid", "player": ["rifles", "rifles"], "enemy": ["rifles"], "late": ["rifles"]})
	var ours := {"side": 0, "kind": 0, "men": 10, "hulls": 0}
	var theirs := {"side": 1, "kind": 0, "men": 5, "hulls": 0}
	var alive := func(_g): return 5
	for officers in [true, false]:
		var memory := {"home": 0.0}
		Finish.judge(memory, m, [ours, theirs], 100.0, alive, officers)
		eq(Finish.judge(memory, m, [ours], 260.0, alive, officers)["end"], "", "the camp is empty, but nobody is home yet")
		eq(Finish.judge(memory, m, [ours, theirs], 350.0, alive, officers)["end"], "", "their reserve is here")
		memory["home"] = 0.9
		eq(Finish.judge(memory, m, [ours, theirs], 420.0, alive, officers)["end"], "")
		eq(Finish.judge(memory, m, [ours, theirs], 424.0, alive, officers)["end"], "won")
		memory = {"home": 0.9}          # the reserve came first, the last guard fell after that
		var guards := func(g): return 0 if g == "GUARDS" else 5
		Finish.judge(memory, m, [ours, theirs], 460.0, guards, officers)
		eq(Finish.judge(memory, m, [ours, theirs], 464.0, guards, officers)["end"], "won")

func test_raiders_who_are_many_go_in_and_the_mortar_keeps_its_last_shells() -> void:
	var Lead = load("res://core/gc_lead.gd")
	var steps: Array = Lead.plan(Mission.from_order({"name": "r", "type": "raid", "player": ["rifles", "rifles"], "enemy": ["rifles"], "cover": ["mortar"], "late": ["rifles"]}))
	var at := func(ours: int, theirs: int): return func(g): return theirs if g == "GUARDS" else ours
	var rush := func(told): return told.any(func(s): return s["order"]["do"] == "PURSUE")
	check(not rush.call(Lead.due(steps, 100.0, at.call(25, 16), 110.0)), "too many guards")
	check(not rush.call(Lead.due(steps, 110.0, at.call(25, 10), 300.0)), "too far")
	check(rush.call(Lead.due(steps, 120.0, at.call(25, 10), 110.0)), "now they go in")
	check(not rush.call(Lead.due(steps, 130.0, at.call(25, 10), 110.0)), "said a moment ago")
	check(rush.call(Lead.due(steps, 165.0, at.call(25, 10), 110.0)) or rush.call(Lead.due(steps, 196.0, at.call(25, 10), 110.0)), "said again")
	var slow: Array = Lead.plan(Mission.from_order({"name": "r", "type": "raid", "player": ["rifles", "rifles"], "enemy": ["rifles"], "cover": ["mortar"], "late": ["rifles"]}))
	check(not rush.call(Lead.due(slow, 190.0, at.call(25, 16), 110.0)))
	check(rush.call(Lead.due(slow, 205.0, at.call(25, 16), 110.0)), "their reserve is near: three against two is enough")
	var fired := 0
	steps = Lead.plan(Mission.from_order({"name": "r", "type": "raid", "player": ["rifles"], "enemy": ["rifles"], "cover": ["mortar"]}))
	for t in range(0, 900, 5):
		fired += Lead.due(steps, float(t), at.call(10, 10), 110.0).filter(func(s): return s["order"]["do"] == "FIRE MISSION").size()
	eq(fired, 3)

func test_the_last_men_in_the_place_do_not_hold_up_their_own_reserve() -> void:
	var Finish = load("res://core/gc_finish.gd")
	var m := {"objectives": [{"do": "TAKE", "name": "T"}], "groups": [{"name": "A", "side": "ENEMY"}, {"name": "THEIR RESERVE", "side": "ENEMY", "arrive": {}}],
		"triggers": [{"when": {"done": "T"}, "then": [{"send": "THEIR RESERVE"}]}]}
	var alive := func(g): return 0 if g == "THEIR RESERVE" else 3
	var memory := {}
	Finish.judge(memory, m, [_u(0, 0, 40), _u(1, 0, 24)], 100.0, alive, true)
	eq(Finish.judge(memory, m, [_u(0, 0, 22), _u(1, 0, 3)], 800.0, alive, true)["hands_up"], false)
	var f: Dictionary = Finish.judge(memory, m, [_u(0, 0, 22), _u(1, 0, 3)], 816.0, alive, true)
	eq([f["hands_up"], f["end"]], [true, ""], "they give up, the reserve is still expected")
	eq(Finish.judge(memory, m, [_u(0, 0, 22), _u(1, 0, 3)], 820.0, alive, true)["hands_up"], false, "once")
	eq(Finish.judge(memory, m, [_u(0, 0, 22), _u(1, 0, 3)], 910.0, alive, true)["end"], "won", "nothing came of it: over")
	memory = {}
	Finish.judge(memory, m, [_u(0, 0, 40), _u(1, 0, 24)], 100.0, alive, true)
	Finish.judge(memory, m, [_u(0, 0, 9), _u(1, 0, 3)], 800.0, alive, true)
	eq(Finish.judge(memory, m, [_u(0, 0, 9), _u(1, 0, 3)], 830.0, alive, true)["hands_up"], false, "nine are no crowd")
