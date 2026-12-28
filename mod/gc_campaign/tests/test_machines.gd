extends "res://tests/gc_test.gd"
## Tanks, IFVs and guns one by one: gc_machines.gd.
const Machines := preload("res://core/gc_machines.gd")
const Campaign := preload("res://core/gc_campaign.gd")

func _new(player := "UKR"):
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", 3, player)
	c.tactical_battles = false
	c.sim.machines.park(player)
	return c

func _army(c, tanks: int) -> Dictionary:
	var a: Dictionary = c.world.armies_of("UKR")[1]
	c.sim.Machines.put(a, "tank", tanks)
	return a

func test_fifty_minus_ten_is_forty() -> void:
	var c = _new()
	var a := _army(c, 50)
	eq(int(a["units"]["tank"]), 2, "two platoons, one of them thin")
	var b := {"attacker": "UKR", "defender": "RUS", "winner": "RUS", "attackers": [a["id"]], "defenders": [], "attacker_machines_lost": {"tank": 10}}
	c.sim.machines.battle(b, "attacker", 0.0)
	eq(int(a["machines"]["tank"]), 40)
	eq(int(c.world.factions["UKR"]["losses"]["tank"]), 10)
	eq(c.sim.machines.write_off([a["id"]], "tank", 99), 40, "no more than there are")
	check(not a["units"].has("tank"))

func test_an_automatic_battle_keeps_the_limit() -> void:
	var c = _new()
	var a := _army(c, 60)
	var b := {"attacker": "UKR", "defender": "RUS", "winner": "RUS", "attackers": [a["id"]], "defenders": []}
	c.sim.machines.battle(b, "attacker", 1.0)
	eq(int(a["machines"]["tank"]), 60 - int(c.sim.Machines.LIMIT["tank"]))

func test_the_forecast_comes_true() -> void:
	var c = _new()
	var M = c.sim.machines
	var a := _army(c, 50)
	M.write_off([a["id"]], "tank", 10, true)
	var p: Dictionary = M.park("UKR")
	eq(p["repair"], [{"kind": "tank", "n": 4, "due": c.world.turn + M.REPAIR_WEEKS}])
	eq(int(a["machines"]["tank"]), 40, "gone at once, repaired later")
	var plan: Array = M.forecast("UKR", 6)
	eq(plan[M.REPAIR_WEEKS]["repair"], {"tank": 4})
	for i in 6:
		var before: Dictionary = p["now"].duplicate()
		M.arrive()
		for s in plan[i]:
			for k in M.KINDS:
				eq(int(p["now"].get("%s_%s" % [k, s], 0)), int(plan[i][s].get(k, 0)), "week %d %s %s" % [i, s, k])
		c.world.turn += 1
		M.open_week()

func test_every_week_adds_up() -> void:
	var c = _new()
	var M = c.sim.machines
	for t in 14:
		var had := {}
		for k in M.KINDS:
			had[k] = M.field("UKR", k) + int(M.park("UKR")["depot"][k])
		c.step(c.advisor_orders())
		for e in c.world.player_events.duplicate():
			c.sim.events.choose(e["id"], 0)
		var n: Dictionary = M.park("UKR")["weeks"][-1]
		for k in M.KINDS:
			var came := 0
			for s in ["works", "allies", "stores", "repair"]:
				came += int(n.get("%s_%s" % [k, s], 0))
			eq(int(n[k + "_field"]) + int(n[k + "_depot"]), int(had[k]) + came - int(n.get(k + "_lost", 0)), "week %d: %s" % [t, k])
		check(absf(float(n["men_start"]) + float(n.get("men_call", 0)) + float(n.get("men_aid", 0)) + float(n["men_other"]) + float(n.get("men_healed", 0)) + float(n.get("men_away", 0)) - float(n.get("men_new", 0)) - float(n.get("men_fill", 0)) - float(n["men_stock"])) < 0.01, "men add up")
		check(float(n["men_call"]) > 10.0, "men are called up every week")

func test_strikes_and_politics_reach_the_works() -> void:
	var c = _new()
	var M = c.sim.machines
	var all: float = M.flow("UKR")["works"]["ifv"]
	check(all > 0.0)
	check(M.strike_works("ukr_kyiv"))
	var less: float = M.flow("UKR")["works"]["ifv"]
	check(less < all, "a struck factory stands still")
	c.world.turn += M.STRUCK
	check(absf(float(M.flow("UKR")["works"]["ifv"]) - all) < 0.001, "and works again")
	c.world.factions["UKR"]["stability"] = 10.0
	check(float(M.flow("UKR")["works"]["ifv"]) < all, "unrest slows the works")

func test_peace_does_not_pile_up_tanks() -> void:
	var c = _new("POL")
	for i in 60:
		c.sim.machines.arrive()
	check(int(c.sim.machines.park("POL")["depot"]["ifv"]) <= c.sim.machines.PEACE_DEPOT + 1)

func test_an_old_save_gets_its_machines() -> void:
	var c = _new()
	c.step([])
	for f in c.world.factions:
		c.world.factions[f].erase("park")
	for a in c.world.armies.values():
		a.erase("machines")
	c.world.factions["UKR"]["losses"] = {"tank": 2.0, "infantry": 5.0}
	c.world.save_json("user://old_machines.json")
	var old: Dictionary = c.world.read_json("user://old_machines.json")
	old.erase("scale")
	old["factions"]["UKR"]["stock"]["manpower"] = 35.0
	var out := FileAccess.open("user://old_machines.json", FileAccess.WRITE)
	out.store_string(JSON.stringify(old))
	out.close()
	var d = Campaign.new()
	check(d.load_game("user://old_machines.json", "UKR", "res://data"))
	var a: Dictionary = d.world.armies_of("UKR")[1]
	eq(int(d.sim.Machines.of(a)["ifv"]), int(a["units"].get("ifv", 0)) * 30)
	eq(d.sim.Machines.men_of(a), d.sim.Machines.establishment(a))
	eq(float(d.world.factions["UKR"]["stock"]["manpower"]), 350.0, "men by heads")
	d.sim.machines.park("UKR")
	eq(int(d.world.factions["UKR"]["losses"]["tank"]), 60, "platoons lost before are counted as machines")
	d.step([])
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://old_machines.json"))

func test_a_hundred_went_and_fifty_came_back() -> void:
	var c = _new()
	var M = c.sim.machines
	var a: Dictionary = c.world.armies_of("UKR")[1]
	a["units"] = {"rifles": 40}
	eq(M.people([a["id"]]), 2000)
	var b := {"attacker": "UKR", "defender": "RUS", "winner": "RUS", "attackers": [a["id"]], "defenders": [], "attacker_people_lost": M.to_map("people", 50, 100, 1000), "attacker_people_wounded": 200}
	M.battle(b, "attacker", 0.9)
	eq(M.people([a["id"]]), 1500, "half of the field fell: half of the thousand sent to the battle is missing")
	eq(int(c.world.factions["UKR"]["losses"]["infantry"]), 500)
	var had := float(c.world.factions["UKR"]["stock"]["manpower"])
	c.world.turn += M.HEAL_WEEKS
	M.arrive()
	eq(float(c.world.factions["UKR"]["stock"]["manpower"]), had + 200, "the wounded return to the reserve")

func test_losses_are_shared_and_exact() -> void:
	var c = _new()
	var M = c.sim.machines
	var ids: Array = c.world.armies_of("UKR").map(func(a): return a["id"])
	for n in [1, 7, 33, 100]:
		var had: int = M.people(ids)
		eq(M.write_off_people(ids, n), n)
		eq(M.people(ids), had - n)

func test_the_player_hands_men_and_machines_out() -> void:
	var c = _new()
	var M = c.sim.machines
	var p: Dictionary = M.park("UKR")
	var st: Dictionary = c.world.factions["UKR"]["stock"]
	st["supply"] = 2000.0
	st["manpower"] = 300.0
	p["depot"]["tank"] = 7
	var a: Dictionary = c.world.armies_of("UKR")[1]
	var id: String = a["id"]
	var men: int = M.people([id])
	var tanks: int = M.count([id], "tank")
	eq(M.transfer("UKR", "", id, "tank", 5)["n"], 5)
	eq(M.count([id], "tank"), tanks + 5)
	eq(int(p["depot"]["tank"]), 2)
	eq(M.transfer("UKR", "", id, "people", 20)["n"], 20)
	eq(M.people([id]), men + 20)
	eq(float(st["manpower"]), 280.0)
	eq(M.transfer("UKR", id, "", "people", 10)["n"], 10)
	eq(M.people([id]), men + 10)
	eq(M.transfer("UKR", id, "", "tank", 99)["n"], tanks + 5, "no more than there are")
	var near: Array = c.world.armies_of("UKR").filter(func(x): return x["region"] in c.world.regions[a["region"]]["neighbors"])
	var far: Array = c.world.armies_of("UKR").filter(func(x): return x["region"] != a["region"] and not x["region"] in c.world.regions[a["region"]]["neighbors"])
	check(not near.is_empty() and not far.is_empty())
	var all: int = M.men("UKR")
	check(M.transfer("UKR", id, near[0]["id"], "people", 5)["ok"])
	eq(M.men("UKR"), all, "nobody is lost on the way")
	check(not M.transfer("UKR", id, far[0]["id"], "people", 5)["ok"], "too far")
	check(not M.transfer("UKR", "", c.world.armies_of("RUS")[0]["id"], "tank", 1)["ok"], "not ours")

func test_an_army_too_big_to_feed_can_be_cut() -> void:
	## A player's Germany after its war: the bill goes by squads, and there was no way to have fewer of them.
	var c = _new("DEU")
	var w = c.world
	var a: Dictionary = w.armies_of("DEU")[0]
	a["units"]["rifles"] = 48
	a["units"]["mg"] = 16
	Machines.set_men(a, Machines.establishment(a))
	c.sim.logistics.update()
	w.factions["DEU"]["posture"] = "peace"
	var was: float = c.sim.logistics.army_need(a)
	var before: float = c.sim.week_balance("DEU")
	var men: int = Machines.men_of(a) + int(w.factions["DEU"]["stock"]["manpower"])
	var saves: float = c.sim.machines.trimmed_need(a["id"])
	check(c.sim.machines.trim("DEU", a["id"])["ok"])
	check(absf(was - c.sim.logistics.army_need(a) - saves) < 0.01 and saves >= 40.0, "it eats less: %.0f of %.0f" % [saves, was])
	check(absf(c.sim.week_balance("DEU") - before - saves) < 0.01, "and so does the country")
	eq(Machines.men_of(a) + int(w.factions["DEU"]["stock"]["manpower"]), men, "nobody is lost")
	Machines.set_men(a, roundi(0.4 * Machines.establishment(a)))
	men = Machines.men_of(a)
	eq(int(c.sim.machines.trim("DEU", a["id"])["n"]), 0, "empty squads go first")
	eq(Machines.men_of(a), men)
	for i in 30:
		c.sim.machines.trim("DEU", a["id"])
	check(w.armies.has(a["id"]) and int(a["units"]["rifles"]) == 1, "the last squad stays")
	check(c.sim.machines.can_trim("DEU", a["id"]) != "" and c.sim.machines.can_trim("DEU", w.armies_of("FRA")[0]["id"]) != "")

func test_all_the_armies_are_cut_at_once_as_promised() -> void:
	var c = _new("UKR")
	var w = c.world
	c.sim.logistics.update()
	var armies: Array = w.armies_of("UKR")
	Machines.set_men(armies[0], roundi(0.5 * Machines.establishment(armies[0])))       # half empty: fewer men go home, the bill falls the same
	var stock := int(w.factions["UKR"]["stock"]["manpower"])
	var before: float = c.sim.week_balance("UKR")
	var others: Array = w.armies_of("RUS").map(func(a): return a["units"].duplicate())
	for i in 3:
		var plan: Dictionary = c.sim.machines.trim_all_plan("UKR")
		check(plan["armies"].size() > 1 and plan["supply"] > 0.0)
		eq(c.sim.machines.trim_all("UKR"), int(plan["men"]), "as many men as the button said")
		stock += int(plan["men"])
		eq(int(w.factions["UKR"]["stock"]["manpower"]), stock)
		check(absf(c.sim.week_balance("UKR") - before - float(plan["supply"])) < 0.01, "and as many supplies")
		before = c.sim.week_balance("UKR")
	eq(w.armies_of("UKR").size(), armies.size(), "no army is lost")
	eq(w.armies_of("RUS").map(func(a): return a["units"]), others, "nobody else is cut")

func test_the_works_listen() -> void:
	var c = _new()
	var M = c.sim.machines
	var was: Dictionary = M.flow("UKR")["works"]
	M.park("UKR")["favour"] = "tank"
	var now: Dictionary = M.flow("UKR")["works"]
	check(now["tank"] > was["tank"] and now["ifv"] < was["ifv"])
	check(absf(now["tank"] + now["ifv"] + now["artillery"] - was["tank"] - was["ifv"] - was["artillery"]) < 0.01, "not more in all")

func test_what_was_promised_comes() -> void:
	## Six weeks promised in advance, then lived through with no battles, strikes or decisions in between.
	for who in ["UKR", "RUS"]:
		var c = _new(who)
		var M = c.sim.machines
		c.step([])
		c.sim.update_supply()
		M.write_off(c.world.armies_of(who).map(func(a): return a["id"]), "ifv", 12, true)
		M.write_off_people(c.world.armies_of(who).map(func(a): return a["id"]), 300, 90)
		var machines: Array = M.forecast(who, 6)
		var men: Array = M.recruits_ahead(who, 6)
		var aid := float(c.world.factions[who].get("aid_last", 0.0))
		for i in 6:
			c.sim.update_supply()
			M.arrive()
			c.sim.economy()
			c.world.factions[who]["aid_last"] = aid      # the allies send as much as before
			var now: Dictionary = M.park(who)["now"]
			eq(int(now.get("men_call", 0)), int(men[i]["call"]), "%s, week %d: called up" % [who, i])
			eq(int(now.get("men_aid", 0)), int(men[i]["aid"]), "%s, week %d: from the allies" % [who, i])
			eq(int(now.get("men_healed", 0)), int(machines[i]["repair"].get("people", 0)), "%s, week %d: healed" % [who, i])
			for s in ["works", "allies", "stores", "repair"]:
				for k in M.KINDS:
					eq(int(now.get("%s_%s" % [k, s], 0)), int(machines[i][s].get(k, 0)), "%s, week %d: %s %s" % [who, i, k, s])
			c.world.turn += 1
			M.open_week()
