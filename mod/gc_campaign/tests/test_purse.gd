extends "res://tests/gc_test.gd"
## What stands behind the player in a battle, and what of it leaves the map.

const Campaign := preload("res://core/gc_campaign.gd")
const Purse := preload("res://core/gc_purse.gd")
const Mission := preload("res://core/gc_mission.gd")
const State := preload("res://core/gc_battle_state.gd")
const Machines := preload("res://core/gc_machines.gd")

func _battle() -> Array:
	var c = Campaign.new()
	c.new_game("res://data", "scenario_europe.json", 5, "WEST")
	c.tactical_battles = true
	c.every_skirmish = true
	var a: Dictionary = c.world.armies_in("pomerania", "WEST")[0]
	a["units"] = {"rifles": 40, "mg": 6, "at": 6}
	a["strength"] = 1.0
	a.erase("people")
	Machines.put(a, "tank", 60)
	Machines.put(a, "ifv", 60)
	c.world.factions["EAST"]["ai"] = false
	c.world.factions["WEST"]["stock"]["supply"] = 4000.0
	c.step([{"kind": "move", "army": a["id"], "to": "poland_n"}])
	return [c, c.world.pending_battles[0], a]

func test_the_purse_is_what_the_map_has() -> void:
	var x := _battle()
	var c = x[0]
	var p := Purse.of(c.world, x[1], "WEST")
	eq(p["supply"], Purse.MOST, "a full store fills the purse")
	eq(p["strikes"], 3, "two middle strikes and a deep one")
	var have := State.available(c.world, x[1]["attackers"])
	var sent: Dictionary = x[1]["order"]["force"]["player"]
	for k in have:
		eq(int(p["behind"].get(k, 0)) + int(sent.get(k, 0)), int(have[k]), "nobody is counted twice: " + k)
	c.world.factions["WEST"]["stock"]["supply"] = 60.0
	p = Purse.of(c.world, x[1], "WEST")
	eq(p["strikes"], 1, "one strike is all the stores can pay")
	eq(p["supply"], 300.0, "and ten supplies are left")

func test_only_what_is_there_can_be_called() -> void:
	var behind := {"rifles": 2, "tank": 1, "ifv": 3}
	var rest := Purse.left(behind, ["ifv", "tanks"])
	eq(rest, {"rifles": 1, "tank": 0, "ifv": 2}, "the riders are ours too")
	check(Purse.can(rest, "ifv") and not Purse.can(rest, "tanks") and not Purse.can(rest, "mg"), "the panel follows")
	check(Purse.can({}, "digger") and not Purse.can(behind, "heli"), "a digger is no arm, a gunship nobody has")

func test_a_big_attack_leaves_room_for_the_reserve() -> void:
	eq(Purse.room(120, 75), 200, "the biggest army of Defilade's own lobby")
	eq(Purse.room(30, 20), 200, "a small battle has it too")
	eq(Purse.room(180, 100), 240, "and always some squads more than what came")
	eq(Purse.room(190, 240), 210, "but both sides together no more than the game allows on a map")
	eq(Purse.room(260, 240), 260, "an army is never bigger than its limit")

func test_a_battle_with_a_rear_has_the_economy() -> void:
	var x := _battle()
	var order: Dictionary = x[1]["order"]
	check(Mission.from_order(order)["rules"]["leave_out"].has("economy"), "no purse, no economy")
	order["purse"] = Purse.of(x[0].world, x[1], "WEST")
	var out: Array = Mission.from_order(order)["rules"]["leave_out"]
	check(not out.has("economy") and not out.has("reserve") and out.has("air"), "economy and reserve on")

func test_the_called_and_the_spent_leave_the_map() -> void:
	var x := _battle()
	var c = x[0]
	var b: Dictionary = x[1]
	var order: Dictionary = b["order"]
	var tanks := int(Machines.of(x[2])["tank"])
	var men := int(order["men"]["player"])
	var sent := int(order["battle"]["player"].get("tank", 0))
	var field := int(order["force"]["player"].get("tank", 0))
	c.submit_result("poland_n", {"outcome": "won", "men_left": {"BLUE": men, "RED": 0}, "men_start": {"BLUE": men + 10, "RED": 5},
		"gear": {"BLUE": {"tank": [field + 2, field]}, "RED": {}}, "called": ["rifles", "rifles", "tanks", "tanks"], "points": 3500.0, "strikes": 3})
	eq(int(order["men"]["player"]), men + 10, "two squads more in the battle")
	eq(int(order["battle"]["player"]["tank"]), mini(tanks, sent + 6), "two tanks of the field are six of the map")
	eq(b["spent"], {"supply": 117 + 150, "strikes": 3}, "points and strikes in supplies")
	eq(int(b["attacker_machines_lost"]["tank"]), 6, "both burnt")
	eq(int(b["attacker_people_lost"]), 112, "ten men of the field and the crews of six tanks")
	check(float(c.world.factions["WEST"]["strikes"]["mid"]) < 2.0, "the strikes are gone")

func test_the_card_after_the_battle_quotes_the_staff_as_it_spoke() -> void:
	var x := _battle()
	var c = x[0]
	var b: Dictionary = x[1]
	c.world.factions["WEST"]["stock"]["manpower"] = 1000.0
	b["order"]["force"]["player"] = State.available(c.world, [x[2]["id"]])        # everybody is in already: the called come out of the reserve
	b["def_mult"] = c.sim.showdown.ratio(b, "WEST")
	var said: float = c.sim.showdown.odds(b, "WEST")
	check(absf(said - 0.5) < 0.01, "even odds, got %.2f" % said)
	c.submit_result("poland_n", {"outcome": "won", "men_left": {"BLUE": 60, "RED": 0}, "men_start": {"BLUE": 60, "RED": 5}, "called": ["rifles", "rifles", "rifles", "rifles"], "points": 100.0})
	eq(c.sim.showdown.last["odds"], said, "the reserve called up during the battle was not in the estimate")

func test_who_digs_and_where() -> void:
	const Officers := preload("res://ui/gc_officers.gd")
	eq(Officers.who_digs("hold", true, false), [], "the player digs himself")
	eq(Officers.who_digs("hold", false, false), [["ours", 0, 0]], "his officers do it for him")
	eq(Officers.who_digs("take", true, true), [["theirs", 1, 0]], "the enemy digs in where he stands")
	eq(Officers.who_digs("take", false, true).size(), 2, "and we dig in on what we took")
	eq(Officers.who_digs("delay", false, false), [], "nobody digs who is leaving")
	var north: PackedVector2Array = Officers.lines(0)[0]
	var south: PackedVector2Array = Officers.lines(2)[0]
	check(north[2].y < 1640 - 1400 and south[2].y > 1640 - 1400, "before the place, towards the enemy")
	check(Officers.front(0).is_equal_approx(Vector2(0, -1)) and Officers.front(1).is_equal_approx(Vector2(1, 0)), "it looks at him")

func test_the_reserve_of_the_country_comes_too() -> void:
	var x := _battle()
	var c = x[0]
	var w = c.world
	var a: Dictionary = x[2]
	w.factions["WEST"]["stock"]["manpower"] = 1000.0
	var p := Purse.of(w, x[1], "WEST")
	eq(p["behind"]["fresh"], Purse.FRESH, "men of the reserve, but not all of them")
	eq(Purse.of(w, x[1], "WEST", func(_a): return 0.0)["behind"].get("fresh", 0), 0, "nobody passes a cut road")
	var order: Dictionary = x[1]["order"]
	order["force"]["player"] = State.available(w, [a["id"]])        # everybody is in already
	var before := Machines.men_of(a)
	Purse.spend(w, x[1], "WEST", {"called": ["rifles"], "points": 100.0, "strikes": 0})
	eq(Machines.men_of(a) - before, 1000 - int(w.factions["WEST"]["stock"]["manpower"]), "whoever leaves the reserve is in the army")
	check(Machines.men_of(a) > before, "and somebody did")

func test_a_line_to_a_lost_cursor_is_not_drawn() -> void:
	var Rear = load(get_script().resource_path.get_base_dir() + "/../ui/gc_rear.gd")
	var near := [Vector3(-451.0, 0.0, 901.0), Vector3(20.0, 0.0, 240.0), "1 VEHICLE", false, 1]
	var lost := [Vector3(-451.0, 0.0, 901.0), Vector3(-59470172.0, 0.0, 59470812.0), "1 VEHICLE GETS OUT HERE", true, 1]
	var endless := [Vector3(INF, 0.0, INF), Vector3(20.0, 0.0, 240.0), "", false, 0]
	eq(Rear.near_lines([near, lost, endless]), [near], "only the line on the field is left")

# ------------------------------------------------------------------ the called and the losses (Valencia: 1918 men in the battle, 656 back, both armies gone)

func _narrow(beside: float, all_in := true) -> Array:
	## The battle of _battle() on a narrow sector; nothing else waits to end the week, so the stores stay as the battle left them.
	var x := _battle()
	var c = x[0]
	var b: Dictionary = x[1]
	var a: Dictionary = x[2]
	c.world.factions["WEST"]["stock"]["manpower"] = 1000.0
	c.world.pending_battles.append({"region": "nowhere", "attackers": [], "defenders": [], "attacker": "WEST", "defender": "EAST"})
	var o: Dictionary = b["order"]
	if all_in:
		o["force"]["player"] = State.available(c.world, [a["id"]])
	o["men"]["player"] = State.men_in(o["force"]["player"])
	o["beside"] = beside
	o["battle"]["player"] = State.in_battle(c.world, b["attackers"], o["force"]["player"], beside)
	return [c, b, a]

func _fight(x: Array, called: Array, share: float, won: bool, hulls := {}) -> Dictionary:
	## share: of all who were on the field; hulls: {kind: [came, left]}. Checks that nobody is lost twice and that the card is the map.
	var c = x[0]
	var b: Dictionary = x[1]
	var w = c.world
	var att: bool = b["attacker"] == "WEST"
	var ids: Array = (b["attackers"] if att else b["defenders"]).duplicate()
	var fd: Dictionary = w.factions["WEST"]
	var start := int(b["order"]["men"]["player"]) + State.men_in(Purse.force_of(called))
	var men := {}
	for id in ids:
		men[id] = Machines.men_of(w.armies[id])
	var before: int = c.sim.machines.people(ids) + int(fd["stock"]["manpower"])
	c.submit_result(b["region"], {"outcome": "won" if won else "lost", "men_left": {"BLUE": start - roundi(start * share), "RED": 5}, "men_start": {"BLUE": start, "RED": 10},
		"gear": {"BLUE": hulls, "RED": {}}, "called": called, "points": 10.0, "strikes": 0})
	var side := "attacker" if att else "defender"
	var lost := int(b[side + "_people_lost"])
	check(lost <= int(b[side + "_people_came"]), "no more lost than came")
	eq(c.sim.machines.people(ids) + int(fd["stock"]["manpower"]) + lost, before, "everybody is in the army, in the reserve or among the lost")
	if ids.all(func(id): return w.armies.has(id)):
		eq(int(c.sim.showdown.last["bill"]["ours"]["men"]), lost, "the card says what the map lost")
	return {"came": int(b[side + "_people_came"]), "lost": lost, "machines": b[side + "_machines_lost"], "ids": ids}

func test_the_called_stand_for_themselves_only() -> void:
	var x := _narrow(2.0, false)
	var o: Dictionary = x[1]["order"]
	x[2]["units"] = {"rifles": 60, "mg": 6, "at": 6}
	x[2]["strength"] = 1.0
	x[2].erase("people")
	o["battle"]["player"] = State.in_battle(x[0].world, x[1]["attackers"], {"rifles": 10}, 2.0)
	o["force"]["player"] = {"rifles": 10}
	o["men"]["player"] = 50
	var r := _fight(x, ["rifles", "rifles"], 0.5, true)
	eq(r["came"], 1100, "fifty men twice over and ten called ones")
	eq(r["lost"], 550, "half of them")

func test_no_army_loses_more_than_it_has() -> void:
	for won in [true, false]:
		for share in [0.0, 0.2, 0.6, 1.0]:
			for n in [0, 6, 13]:
				var x := _narrow(2.6)
				var called := []
				for i in n:
					called.append(["rifles", "mg", "mortar", "at"][i % 4])
				var r := _fight(x, called, share, won)
				check(r["came"] <= 2360 + 50 * n, "came %d" % r["came"])
				if share <= 0.6:
					check(x[0].world.armies.has(x[2]["id"]), "an army with four men out of ten left is an army (%s, %s, %d)" % [won, share, n])

func test_called_machines_are_counted_one_by_one() -> void:
	var x := _narrow(3.0)
	var tanks := int(Machines.of(x[2])["tank"])
	x[1]["order"]["force"]["player"]["tank"] = 4
	x[1]["order"]["battle"]["player"]["tank"] = 24
	var r := _fight(x, ["tanks", "tanks"], 0.1, true, {"tank": [6, 0]})
	eq(int(r["machines"]["tank"]), 30, "four stood for twenty-four, two called ones for six")
	eq(int(Machines.of(x[2])["tank"]), tanks - 30, "and the map lost the same")
	x = _narrow(3.0)
	x[1]["order"]["force"]["player"]["tank"] = 20
	x[1]["order"]["battle"]["player"]["tank"] = 60
	r = _fight(x, ["tanks"], 0.1, true, {"tank": [21, 0]})
	check(int(r["machines"]["tank"]) <= tanks + 3, "no more tanks burnt than there were: %d" % int(r["machines"]["tank"]))

func test_called_in_an_attack_of_one_brigade() -> void:
	## An attack for a trench is a small one (gc_bridge.PUSH_PART); calling two squads must not make a big battle of it.
	var x := _narrow(2.0)
	x[1]["local"] = true
	x[1]["order"]["battle"]["player"] = {"people": 480}
	eq(_fight(x, ["rifles", "rifles"], 0.2, false)["came"], 580, "480 and ten called ones")

func test_called_in_a_fighting_withdrawal() -> void:
	for won in [true, false]:
		var x := _narrow(2.0)
		var b: Dictionary = x[1]
		# The same troops defend now and leave.
		for k in [["attacker", "defender"], ["attackers", "defenders"]]:
			var was = b[k[0]]
			b[k[0]] = b[k[1]]
			b[k[1]] = was
		b["delay"] = true
		_fight(x, ["rifles", "rifles", "rifles", "mg"], 0.3, won)
		check(x[0].world.armies.has(x[2]["id"]), "they are out")

func test_a_battle_drawn_up_by_an_older_version() -> void:
	for had in [true, false]:
		var x := _narrow(1.0)
		var o: Dictionary = x[1]["order"]
		o.erase("beside")
		if not had:
			o.erase("battle")
		var r := _fight(x, ["rifles", "rifles"], 0.5, false)
		check(r["came"] <= 2360 + 100 and r["lost"] <= r["came"], "%s" % r)
		check(x[0].world.armies.has(x[2]["id"]), "half of them are left")

func test_an_army_that_shrank_after_the_battle_was_drawn_up() -> void:
	var x := _narrow(2.0)
	Machines.set_men(x[2], 900)
	var r := _fight(x, [], 0.5, true)
	eq(r["came"], 900, "all who are left")
	eq(r["lost"], 450, "half of them")

func test_the_called_join_our_army_and_not_an_ally() -> void:
	var x := _narrow(1.0)
	var w = x[0].world
	var ally: String = w.add_army("EAST", x[2]["region"], {"rifles": 4})
	x[1]["attackers"] = [ally, x[2]["id"]]
	Purse.spend(w, x[1], "WEST", {"called": ["rifles", "rifles", "rifles", "rifles", "rifles", "rifles"], "points": 1.0})
	eq(Machines.men_of(w.armies[ally]), 200, "nobody of ours goes over to them")

func _card_says(c) -> Array:
	## The lines of "The bill" on the card after the battle.
	var card = load("res://ui/gc_battle_card.gd").new()
	var box := VBoxContainer.new()
	card._bill(box, c.sim.showdown.last["bill"], {"wounded": 0})
	var out: Array = box.find_children("*", "Label", true, false).map(func(l): return l.text)
	box.free()
	card.free()
	return out

func test_the_men_to_make_good_are_the_men_lost() -> void:
	## The card asked for men by the price of new squads: 115 where 92 were missing.
	var x := _narrow(1.0)
	var a: Dictionary = x[2]
	var y := _fight(x, [], 0.4, true)
	check(x[0].world.armies.has(a["id"]) and y["lost"] > 0, "the army stands and has losses")
	var need: Dictionary = x[0].sim.showdown.last["bill"]["need"]
	eq(int(need["manpower"]), int(y["lost"]), "as many men as are missing")
	var stock: Dictionary = x[0].world.factions["WEST"]["stock"]
	stock["supply"] = 9000.0
	var men := float(stock["manpower"])
	x[0].sim.machines.fill(a, int(y["lost"]))
	eq(int(men - float(stock["manpower"])), int(need["manpower"]), "and so many really go")
	check(9000.0 - float(stock["supply"]) <= float(need["supply"]) + 0.01, "the supplies are enough for them")

func test_the_card_says_that_the_army_is_disbanded() -> void:
	## It said "the army has left: men 0" and not a word about the end of the army.
	var Tx = load("res://core/gc_text.gd")
	for l in ["ru", "en", "es", "uk"]:
		Tx.lang = l
		var x := _narrow(1.0)
		var a: Dictionary = x[2]
		a["units"] = {"rifles": 60}
		a["strength"] = 0.2
		a.erase("people")
		# a country of the real map has its books of men and machines, those of this small world have none and get nobody back
		x[0].world.factions["WEST"].merge({"base_supply": 1.0, "park": {"depot": {}, "reserve": {}, "repair": [], "part": {}, "now": {}, "weeks": []}}, true)
		var reserve := float(x[0].world.factions["WEST"]["stock"]["manpower"])
		var men := Machines.men_of(a)
		var y := _fight(x, [], 0.9, false)
		check(not x[0].world.armies.has(a["id"]), "%s: the army is gone" % l)
		var bill: Dictionary = x[0].sim.showdown.last["bill"]
		eq(bill.get("dissolved", []).size(), 1, "%s: the bill knows it" % l)
		eq(int(bill["ours"]["men"]), int(y["lost"]), "%s: the survivors are not among the lost" % l)
		var away := men - int(y["lost"])
		eq(int(float(x[0].world.factions["WEST"]["stock"]["manpower"]) - reserve), away, "%s: they are in the reserve" % l)
		var said := _card_says(x[0])
		var word: String = {"ru": "распущена", "en": "disbanded", "es": "disuelve", "uk": "розформовано"}[l]
		check(said.any(func(t): return word in t and str(away) in t), "%s: the card says so: %s" % [l, said])
		check(not said.any(func(t): return t.contains("осталось") or t.contains("has left") or t.contains("le quedan") or t.contains("лишилося")), "%s: no army of nobody: %s" % [l, said])
	Tx.lang = "ru"
