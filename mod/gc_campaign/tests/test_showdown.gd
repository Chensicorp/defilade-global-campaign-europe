extends "res://tests/gc_test.gd"
## A battle fought in Defilade decides more than an automatic one.

const Campaign := preload("res://core/gc_campaign.gd")
const Mission := preload("res://core/gc_mission.gd")
const Battlefield := preload("res://core/gc_battlefield.gd")

func _battle(dug := 0, op := false):
	## WEST attacks poland_n, which belongs to EAST and is dug in.
	var c = Campaign.new()
	c.new_game("res://data", "scenario_europe.json", 5, "WEST")
	c.tactical_battles = true
	c.every_skirmish = true
	c.world.factions["EAST"]["ai"] = false
	var r: Dictionary = c.world.regions["poland_n"]
	r["owner"] = "EAST"
	r["core"] = "EAST"
	if dug > 0:
		r["dug_t"] = dug * c.sim.DUG_EVERY
	c.step([{"kind": "move", "army": c.world.armies_in("pomerania", "WEST")[0]["id"], "to": "poland_n"}])
	if op and not c.world.pending_battles.is_empty():
		c.world.pending_battles[0]["op"] = "test"
	return c

func _result(won: bool, ours: int, theirs: int) -> Dictionary:
	return {"outcome": "won" if won else "lost", "men_start": {"BLUE": 40, "RED": 40}, "men_left": {"BLUE": ours, "RED": theirs}, "units_left": {}}

func test_decisive_victory_takes_the_region_at_once() -> void:
	var c = _battle()
	eq(c.world.pending_battles.size(), 1, "the battle waits")
	c.submit_result("poland_n", _result(true, 34, 2))
	check(c.sim.showdown.last["grade"] in ["heroic", "decisive"], str(c.sim.showdown.last))
	eq(c.world.regions["poland_n"]["owner"], "WEST", "taken by storm, no siege")
	check(not c.world.regions["poland_n"].has("stormed"), "the mark is gone")

func test_the_wounded_count() -> void:
	var c = _battle()
	var r: Dictionary = _result(true, 34, 2)
	c.submit_result("poland_n", r.duplicate(true))
	var plain: float = c.sim.showdown.last["own_loss"]
	c = _battle()
	r["wounded"] = {"BLUE": 10, "RED": 0}
	c.submit_result("poland_n", r)
	check(c.sim.showdown.last["own_loss"] > plain + 0.05, "ten men carried off: %.2f > %.2f" % [c.sim.showdown.last["own_loss"], plain])

func test_every_wave_and_every_tank_counts() -> void:
	var roster := {}
	var wave := func(id, men, kind := 0, hulls := 0): return {"id": id, "side": 1, "kind": kind, "men": men.size(), "who": men, "hulls": hulls}
	Mission.enlist(roster, [wave.call(1, [1, 2, 3, 4, 5]), wave.call(7, [20, 21, 22], 5, 2)])
	var end := [wave.call(2, [6, 7, 8, 9, 10]), wave.call(7, [20, 21, 22], 5, 1)]
	Mission.enlist(roster, end)
	eq(Mission.fielded(roster)["RED"], 13, "the first wave is dead, not forgotten")
	eq(Mission.gear(roster, end)["RED"]["tank"], [2, 1])
	var c = _battle()
	var b: Dictionary = c.world.pending_battles[0]
	var r: Dictionary = _result(true, 40, 40)
	r["gear"] = {"BLUE": {}, "RED": {"tank": [2, 1], "ifv": [3, 3]}}
	c.bridge.apply_result(b, r)
	eq(b["defender_field"]["tank"], 1, "one tank burnt though no man was lost")
	eq(b["attacker_machines_lost"], {})

func test_the_player_picks_who_goes() -> void:
	const State := preload("res://core/gc_battle_state.gd")
	var have := {"rifles": 40, "mg": 6, "at": 4, "tank": 50, "ifv": 3, "artillery": 5}
	var full := {"sup": 1.0, "squads": 1.0, "armour": 1.0, "guns": 1.0}
	var most: Dictionary = State.limits(full, have)
	var own: Dictionary = State.force(have, most)
	eq(int(most["all"]), 200, "Defilade's own limit and no other")
	check(State.weight(own) <= 200 and State.weight(own) > 180, "as many as fit: %s" % own)
	check(int(own["tank"]) > 6 and int(own["rifles"]) > 5 and int(own.get("artillery", 0)) % 2 == 0, "the army's own mix, guns in pairs: %s" % own)
	var few := {"rifles": 9, "mg": 1, "tank": 11, "ifv": 4, "artillery": 6}
	eq(State.force(few, State.limits(full, few)), few, "whoever has fewer than fit sends them all")
	eq(int(State.force(few, State.limits({"sup": 0.3, "squads": 0.8, "armour": 0.5, "guns": 1.0}, few))["tank"]), 6, "half of the fuel, half of the tanks")
	eq(State.force(have, most, {"rifles": 4, "mg": 1, "tank": 2}), {"rifles": 4, "mg": 1, "tank": 2}, "the player's word")
	var greedy: Dictionary = State.force(have, most, {"rifles": 20, "tank": 99})
	eq([int(greedy["rifles"]), int(greedy["tank"])], [20, 20], "a hundred men leave room for twenty tanks")
	check(State.weight(State.force(have, most, {"rifles": 99, "tank": 99, "artillery": 99})) <= 200, "the limit holds for him too")
	check(not State.force(have, most, null, true).has("tank"), "on foot")
	check(not State.limits({"sup": 0.1, "squads": 0.6, "armour": 0.0, "guns": 0.1}, have).get("tank", 0) > 0, "no fuel, no tanks")
	var c = _battle()
	var got: Dictionary = c.set_force("poland_n", {"rifles": 2})
	eq(got, {"rifles": 2})
	eq(c.world.pending_battles[0]["order"]["player"], ["rifles", "rifles"], "exactly these squads stand on the field")
	eq(int(c.world.pending_battles[0]["order"]["men"]["player"]), 10)

func test_man_for_man() -> void:
	var c = _battle()
	var b: Dictionary = c.world.pending_battles[0]
	var r: Dictionary = _result(true, 30, 20)
	r["wounded"] = {"BLUE": 4, "RED": 0}
	c.bridge.apply_result(b, r)
	eq(b["attacker_field"], {"came": 40, "dead": 10, "wounded": 4, "caught": 0}, "forty went in, thirty stand, four of them on stretchers")
	eq([b["attacker_people_came"], b["attacker_people_lost"], b["attacker_people_wounded"]], [40, 14, 4], "and the army misses the fourteen, not a man more")

func test_prisoners_are_not_dead() -> void:
	var c = _battle()
	var b: Dictionary = c.world.pending_battles[0]
	var r: Dictionary = _result(true, 30, 8)
	var came := int(r["men_start"]["RED"])
	r["wounded"] = {"BLUE": 0, "RED": 3}
	r["prisoners"] = {"RED": 5}
	c.bridge.apply_result(b, r)
	eq(b["defender_field"], {"came": came, "dead": came - 8, "wounded": 3, "caught": 5}, "eight were left: three on stretchers, five raised their hands")
	check(int(b["defender_people_lost"]) > int(b["defender_people_caught"]) and int(b["defender_people_caught"]) > 0, "their army is without them")

func _man(id: int, team: int, more := {}) -> Dictionary:
	return {"team": team, "record": {"id": id + 100}, "campaign_man": id, "dead": false, "downed": false, "down_count": 0, "surrendered": false}.merged(more, true)

func test_a_captive_is_neither_wounded_nor_dead() -> void:
	## Kupiansk: the last three had all been hit before they raised their hands, and the card called them wounded.
	var caught := {"BLUE": {}, "RED": {}}
	var up := {"surrendered": true, "down_count": 1}
	var field := [_man(1, 1, up), _man(2, 1, up), _man(3, 1, up), _man(4, 1, {"downed": true, "down_count": 1}), _man(5, 1, {"dead": true}), _man(6, 0, {"down_count": 1}), _man(7, 0, up)]
	Mission.captives(caught, field)
	eq([caught["RED"].size(), caught["BLUE"].size()], [3, 1], "both sides")
	eq(Mission.wounded(field), {"BLUE": 1, "RED": 1})
	Mission.captives(caught, [_man(2, 1), _man(3, 1, {"surrendered": true, "dead": true}), _man(7, 0, up)])
	eq([caught["RED"].keys(), caught["BLUE"].size()], [[1], 1], "led away: still a captive; set free or shot: none")

class Body extends Node:
	var team := 1
	var record = {"id": 3}
	var dead := false
	var downed := false
	var down_count := 0
	var surrendered := false

func test_a_captive_keeps_his_number() -> void:
	## Defilade 0.1.275: the unit knows its men by the tag "campaign_man", not by the id of the record; whoever surrenders
	## leaves the unit and loses the tag.
	var caught := {"BLUE": {}, "RED": {}}
	var n := Body.new()
	n.set_meta("campaign_man", 55)
	Mission.captives(caught, [n])
	n.surrendered = true
	n.remove_meta("campaign_man")
	Mission.captives(caught, [n])
	eq(caught["RED"].keys(), [55], "the number he had in his unit")
	Mission.captives(caught, [])
	eq(caught["RED"].size(), 1, "led off the field")
	n.surrendered = false
	n.set_meta("campaign_man", 55)
	Mission.captives(caught, [n])
	eq(caught["RED"].size(), 0, "set free")
	n.free()

func test_dummies_and_old_captives_are_nobody() -> void:
	## Every battle after one with howitzers said "four surrendered": Defilade keeps hidden dummies at the guns, marked as surrendered.
	var caught := {"BLUE": {}, "RED": {}}
	var dummy := Body.new()
	dummy.surrendered = true
	var old := Body.new()
	old.set_meta("campaign_man", 7)
	Mission.captives(caught, [old])
	old.surrendered = true
	Mission.not_ours([dummy, old])
	Mission.captives(caught, [dummy, old])
	eq(caught["RED"].size(), 0)
	dummy.free()
	old.free()

func test_who_surrendered_is_lost_for_good() -> void:
	for ours in [false, true]:
		var c = _battle()
		var b: Dictionary = c.world.pending_battles[0]
		var side := "BLUE" if ours else "RED"
		var who := "attacker" if ours else "defender"
		var r: Dictionary = Mission.battle_result({"mission": "m", "ended": "lost" if ours else "won", "units": [{"side": 0, "men": 0 if ours else 30}, {"side": 1, "men": 30 if ours else 3}],
			"wounded": {side: 3}, "captured": {side: 5}}, {"BLUE": 40, "RED": 40})
		eq(r["men_left"][side], 5 if ours else 8, "the captives are alive")
		if ours:
			r["men_left"][side] = 8
		c.bridge.apply_result(b, r)
		eq(b[who + "_field"], {"came": 40, "dead": 32, "wounded": 3, "caught": 5})
		var x: Dictionary = c.sim.showdown._men(b, true)[0 if ours else 1]
		check(int(x["caught"]) > 0 and int(x["wounded"]) > 0, str(x))
		check(int(x["came"]) - int(x["dead"]) - int(x["wounded"]) - int(x["caught"]) >= 0, "went in = dead, wounded, surrendered and came back: %s" % x)
		eq(int(x["dead"]) + int(x["wounded"]) + int(x["caught"]), int(b[who + "_people_lost"]), "the army is without all of them")
		var f: String = b[who]
		var heal := func() -> int: return c.sim.machines.park(f).get("repair", []).filter(func(q): return q["kind"] == "people").reduce(func(n, q): return n + int(q["n"]), 0)
		var before: int = heal.call()
		b["winner"] = "EAST" if ours else "WEST"
		c.sim.machines.battle(b, who, 0.5, false)
		var back: int = int(heal.call()) - before
		check(back <= int(x["wounded"]), "only the wounded come back from hospital: %d of %s" % [back, x])

func test_all_of_them_surrender() -> void:
	var c = _battle()
	var b: Dictionary = c.world.pending_battles[0]
	var r: Dictionary = _result(true, 40, 19)
	r["prisoners"] = {"RED": 19}
	r["wounded"] = {"BLUE": 0, "RED": 19}        # a file of an older build counts a captive twice
	c.bridge.apply_result(b, r)
	eq(b["defender_field"], {"came": 40, "dead": 21, "wounded": 0, "caught": 19})
	var x: Dictionary = c.sim.showdown._men(b, true)[1]
	eq(int(x["dead"]) + int(x["caught"]), int(x["came"]), "nobody is counted twice: %s" % x)

func test_nobody_came_back() -> void:
	const Words := preload("res://core/gc_staff_words.gd")
	for lang in ["en", "ru", "es", "uk"]:
		Words.Tx.lang = lang
		for alive in [0, 12]:
			for local in [true, false]:
				var c = _battle()
				var b: Dictionary = c.world.pending_battles[0]
				b.merge({"attacker": "EAST", "defender": "WEST", "attackers": b["defenders"], "defenders": b["attackers"], "player": "WEST", "local": local, "fought": "WEST"}, true)
				var r := _result(false, alive, 30)
				r["men_start"]["BLUE"] = maxi(40, int(b["order"]["men"]["player"]))       # everybody was on the field
				c.bridge.apply_result(b, r)
				c.sim.showdown.judge(b, "WEST")
				c.sim.showdown.after(b)
				var news := "; ".join(c.sim.showdown.last["news"])
				var none := "никто не вернулся" in news or "obody came back" in news or "adie volvió" in news or "іхто не повернувся" in news
				eq(none, alive == 0, "%s, %d back, local %s: %s" % [lang, alive, local, news])
				if alive == 0:
					check(not "вторую линию" in news and not "second line" in news and not "got away" in news and not "Уцелевшие" in news and not "другу лінію" in news and not "Уцілілі" in news, news)

func test_costly_victory_does_not_storm() -> void:
	var c = _battle()
	c.submit_result("poland_n", _result(true, 6, 10))
	check(not c.sim.showdown.last["grade"] in ["heroic", "decisive"], "not decisive")
	check(not c.world.regions["poland_n"].has("stormed"))

func test_trenches_need_an_operation() -> void:
	var c = _battle()
	var b: Dictionary = c.world.pending_battles[0]
	b["dug"] = 2
	check(not c.sim.showdown.can_storm(b), "dug in, no operation")
	b["op"] = "x"
	check(c.sim.showdown.can_storm(b), "a prepared operation can")

func test_auto_resolve_gives_no_glory() -> void:
	var c = _battle()
	c.auto_resolve_pending()
	check(c.sim.showdown.last.is_empty(), "no card, no bonus")

func test_rout_and_withdrawal() -> void:
	var c = _battle()
	c.submit_result("poland_n", _result(false, 2, 35))
	eq(c.sim.showdown.last["grade"], "rout")
	eq(c.sim.showdown.last["men"][0], {"came": 40, "dead": 38, "wounded": 0, "caught": 0, "machines": {}}, "the card tells it in men")
	c = _battle()
	var a: String = c.world.pending_battles[0]["attackers"][0]
	var s := float(c.world.armies[a]["strength"])
	c.settle("poland_n", "withdraw")
	eq(c.phase, c.Phase.ORDERS, "the turn is over")
	check(c.world.armies.has(a) and float(c.world.armies[a]["strength"]) > s * 0.9, "the army got away")
	eq(c.world.regions["poland_n"]["owner"], "EAST")

func test_skirmishes_settle_themselves() -> void:
	var c = _battle()
	var b: Dictionary = c.world.pending_battles[0]
	for id in b["defenders"]:
		c.world.armies[id]["strength"] = 0.01
	check(not c.sim.showdown.worth_fighting(b, "WEST"), "nothing to decide")

func test_the_field_shows_the_preparation() -> void:
	var take := {"name": "t", "type": "take", "player": ["rifles", "rifles", "mg", "tanks", "rifles", "artillery"], "enemy": ["rifles", "rifles", "mg", "at", "mortar"],
		"field": {"dug": 3, "plan": "fires", "recon": 0.8, "surprise": true, "barrage": true, "reserve": true, "their_guns": true}}
	var m: Dictionary = Mission.from_order(take)
	eq(m["works"].size(), 3, "two trenches and wire")
	_sound(m)
	var names: Array = m["groups"].map(func(g): return g["name"])
	var there := []
	for g in m["groups"]:
		there.append_array(g["units"])
	there.sort()
	var sent: Array = take["player"] + take["enemy"].map(func(u): return "atgm" if u == "at" else u)
	sent.sort()
	eq(there, sent, "those who were sent and nobody else")
	for n in ["OUR SECOND ECHELON", "OUR GUNS", "THEIR LATE RESERVE", "THEIR MORTARS"]:
		check(n in names, n)
	var hold := {"name": "h", "type": "hold", "defenders": ["rifles", "mg"], "attackers": [["rifles", "tanks", "mortar"], ["ifv", "rifles"]],
		"field": {"dug": 1, "plan": "waves", "barrage": true, "our_guns": true, "reserve": true, "recon": 1.0}}
	m = Mission.from_order(hold)
	_sound(m)
	eq(take["enemy"].size(), 5, "the order itself is not touched")
	_sound(Mission.from_order({"name": "p", "type": "take", "field": {"dug": 0, "recon": 0.0}}))

func test_the_card_says_that_the_armour_stays_behind() -> void:
	var c = _battle()
	var b: Dictionary = c.world.pending_battles[0]
	var said := func() -> bool: return c.sim.showdown.field_lines(b, b["attacker"]).any(func(x): return "stay behind" in x[1] or "остались в тылу" in x[1])
	check(not said.call(), "armour goes along in an ordinary attack")
	b["waves"] = true
	check(said.call(), "a frontal infantry assault is announced as such before the battle")

func test_a_defence_is_shelled_first() -> void:
	var hold := func(field: Dictionary) -> Dictionary:
		var m: Dictionary = Mission.from_order({"name": "d", "type": "hold", "attackers": [["rifles", "mortar"], ["rifles", "mortar"]], "field": field})
		_sound(m)
		return m
	var names := func(m: Dictionary) -> Array: return m["groups"].map(func(g): return g["name"])
	var plain: Dictionary = hold.call({"dug": 0, "barrage": true})
	check(names.call(plain).has("THEIR GUNS") and not names.call(plain).has("THEIR SECOND BATTERY"), "one battery")
	eq(plain["groups"].filter(func(g): return g["name"] == "OUR POSITION")[0]["dug"], 1, "no trenches on the map, shallow holes on the field")
	var heavy: Dictionary = hold.call({"dug": 2, "barrage": true, "heavy": true})
	check(names.call(heavy).has("THEIR SECOND BATTERY"), "an assault by fire brings two")

func test_fighting_withdrawal_saves_the_army() -> void:
	## WEST holds poland_n against EAST.
	var c = _battle()
	var b: Dictionary = c.world.pending_battles[0]
	var x: Array = b["attackers"]
	b["attackers"] = b["defenders"]
	b["defenders"] = x
	b["attacker"] = "EAST"
	b["defender"] = "WEST"
	c.order_delay("poland_n")
	eq(b["order"]["type"], "delay")
	var m: Dictionary = Mission.from_order(b["order"])
	eq(m["objectives"].map(func(o): return o["do"]), ["DELAY", "REACH"])
	_sound(m)
	c.submit_result("poland_n", _result(true, 20, 30))
	eq(c.sim.showdown.last["grade"], "covered")
	eq(c.sim.showdown.last["men"][0]["dead"], 20, "only those who stayed on the field are missing")
	eq(b["winner"], "EAST", "the field is theirs all the same")

func _sortie(kind: String):
	var c = _battle()
	c.auto_resolve_pending()
	for id in c.world.regions["poland_n"]["neighbors"]:
		var r: Dictionary = c.world.regions[id]
		if r["owner"] == "WEST":
			c.world.regions["poland_n"]["owner"] = "EAST"
			for a in c.world.armies.values():
				if a["faction"] == "EAST":
					a["region"] = "poland_n"
				elif a["faction"] == "WEST":
					a["region"] = id
					a["org"] = 1.0
			break
	c.world.factions["WEST"]["stock"]["supply"] = 100.0
	c.sim.update_supply()
	c.sim.logistics.traffic["poland_n"] = 50.0
	var turn: int = c.world.turn
	var chk: Dictionary = c.start_sortie(kind, "poland_n")
	check(chk["ok"], str(chk))
	eq(c.phase, c.Phase.BATTLES)
	_sound(Mission.from_order(c.world.pending_battles[0]["order"]))
	return [c, turn]

func test_ambush_cuts_the_road_and_keeps_the_turn() -> void:
	var x: Array = _sortie("ambush")
	var c = x[0]
	eq(c.world.pending_battles[0]["order"]["player"].count("at"), 2, "one rocket team for the truck, one for the carrier")
	eq(c.world.pending_battles[0]["order"]["men"], {"player": 14, "enemy": 23}, "the men of the list are the men on the field")
	var cut: float = c.sim.logistics.cut("poland_n")
	c.submit_result("poland_n", _result(true, 30, 0))
	eq(c.world.turn, x[1], "a sortie does not end the turn")
	eq(c.phase, c.Phase.ORDERS)
	check(c.sim.logistics.cut("poland_n") > cut, "the road is cut")
	eq(c.sim.showdown.last["grade"], "sortie")
	check(not c.start_sortie("ambush", "poland_n")["ok"], "once a week")

func test_the_card_of_a_raid_names_the_mortar() -> void:
	## Belgorod: the card named six squads, 22 men, and 26 went, with a mortar.
	var Card = load("res://ui/gc_battle_card.gd")
	var SQUAD: Dictionary = load("res://core/gc_battle_state.gd").SQUAD
	for kind in ["raid", "ambush"]:
		var order: Dictionary = _sortie(kind)[0].world.pending_battles[0]["order"]
		var named: Array = Card._party(order)
		eq(named.has("mortar"), kind == "raid", kind)
		eq(named.reduce(func(n, u): return n + int(SQUAD[u]), 0), int(order["men"]["player"]), "%s: the men of the list are the men who go" % kind)

func test_every_raid_brings_two_mortars() -> void:
	## Belgorod in rain: with one, 22 raiders lay 100 m from 18 guards and 18 of 26 died.
	var c = _sortie("raid")[0]
	var b: Dictionary = c.world.pending_battles[0]
	for sky in ["", "clear", "rain", "fog"]:
		b["sky"] = sky
		var order: Dictionary = c.bridge.sortie_order(b)
		eq(order["cover"], ["mortar", "mortar"], sky)
		var crew: Array = Mission.from_order(order)["groups"].filter(func(g): return g["name"] == "OUR MORTAR")
		eq(crew[0]["units"], ["mortar", "mortar"], sky)
	eq(_sortie("ambush")[0].world.pending_battles[0]["order"]["cover"], [], "an ambush is silent")

func test_a_raid_waiting_in_a_save_of_1_2_0_keeps_its_order() -> void:
	## Its order was drawn up with one mortar: the men of the card, of the field and of the result must stay the same.
	var SQUAD: Dictionary = load("res://core/gc_battle_state.gd").SQUAD
	var c = _sortie("raid")[0]
	var old: Dictionary = c.world.pending_battles[0]["order"]
	old["cover"] = ["mortar"]
	old["men"]["player"] = int(old["men"]["player"]) - int(SQUAD["mortar"])
	old["sent"]["player"] = int(old["sent"]["player"]) - 1
	var men: int = old["men"]["player"]
	var p := "user://test_raid_1_2_0.json"
	c.world.save_json(p)
	var d = Campaign.new()
	check(d.load_game(p, "auto", "res://data"), "opens")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	var b: Dictionary = d.world.pending_battles[0]
	eq(b["order"]["cover"], ["mortar"], "not drawn up anew")
	eq(int(b["order"]["men"]["player"]), men)
	var m: Dictionary = Mission.from_order(b["order"])
	_sound(m)
	var sent := 0
	for g in m["groups"]:
		if g["side"] == "PLAYER":
			sent += g["units"].reduce(func(n, u): return n + int(SQUAD[u]), 0)
	eq(sent, men, "the men of the card are on the field")
	var r: Dictionary = _result(true, men - 6, 0)
	r["men_start"]["BLUE"] = men
	d.submit_result("poland_n", r)
	eq(d.sim.showdown.last["men"][0]["came"], men)
	eq(d.sim.showdown.last["men"][0]["dead"], 6)

func test_the_card_of_an_ambush_counts_the_convoy() -> void:
	## Belgorod: a carrier and its trucks burnt, and the card said nothing of them. They belong to no army.
	var unit := func(id, side, kind, hulls): return {"id": id, "side": side, "kind": kind, "men": 0, "who": [], "hulls": hulls}
	var roster := {}
	Mission.enlist(roster, [unit.call(1, 1, 14, 2), unit.call(2, 1, 17, 1), unit.call(3, 1, 17, 1), unit.call(4, 1, 5, 1), unit.call(5, 0, 14, 1), unit.call(6, 1, 0, 0)])
	eq(Mission.convoy(roster, [unit.call(1, 1, 14, 1), unit.call(3, 1, 17, 0), unit.call(4, 1, 5, 1)]), [4, 1], "neither tanks nor our own")
	eq(Mission.convoy({}, []), [0, 0])
	var c = _sortie("ambush")[0]
	var r: Dictionary = _result(true, 30, 0)
	r["convoy"] = [4, 0]
	c.submit_result("poland_n", r)
	eq(c.sim.showdown.last["convoy"], [4, 0])
	eq(c.sim.showdown.last["men"][1]["machines"], {}, "no army loses them")
	var Card = load("res://ui/gc_battle_card.gd")
	var Tx = load("res://core/gc_text.gd")
	var was: String = Tx.lang
	for x in [["ru", "колонна: подбито машин 4 из 4"], ["en", "the convoy: 4 of 4 vehicles knocked out"], ["es", "el convoy: 4 de 4 vehículos destruidos"], ["uk", "колона: підбито машин 4 із 4"]]:
		Tx.lang = x[0]
		eq(Card._convoy([4.0, 0.0]), x[1], x[0])
	Tx.lang = was
	c = _sortie("raid")[0]
	r = _result(true, 30, 0)
	r["convoy"] = [1, 0]
	c.submit_result("poland_n", r)
	check(not c.sim.showdown.last.has("convoy"), "a raid has no convoy")

func test_a_burnt_convoy_counts_though_the_party_is_lost() -> void:
	## last_result.json of the ambush at Belgorod, 2026-12-29: 4 of 4 vehicles burnt, then the road was lost and nobody came back.
	var field := func() -> Dictionary: return {"kind": "mission", "outcome": "lost", "why": "the road is lost", "seconds": 451.7, "required_done": false,
		"convoy": [4, 0], "gear": {"BLUE": {}, "RED": {}}, "men_start": {"BLUE": 14, "RED": 23}, "men_left": {"BLUE": 6, "RED": 18},
		"wounded": {"BLUE": 4, "RED": 5}, "prisoners": {"BLUE": 2, "RED": 0}, "units_left": {"BLUE": 3, "RED": 5},
		"objectives": [{"name": "AMBUSH THE CONVOY", "optional": false, "state": "done"}, {"name": "HOLD THE ROAD", "optional": false, "state": "failed"}]}
	var c = _sortie("ambush")[0]
	var army: String = c.world.pending_battles[0]["attackers"][0]
	var men: int = c.sim.machines.people([army])
	var store := float(c.world.factions["WEST"]["stock"]["supply"])
	var cut: float = c.sim.logistics.cut("poland_n")
	c.submit_result("poland_n", field.call())
	var last: Dictionary = c.sim.showdown.last
	eq(last["grade"], "sortie_burnt")
	eq([last["men"][0]["dead"], last["men"][0]["wounded"], last["men"][0]["caught"]], [8, 4, 2], "nobody came back")
	eq(c.sim.machines.people([army]), men - 14, "the army misses them")
	check(c.sim.logistics.cut("poland_n") > cut, "the road is cut")
	check(float(c.world.factions["WEST"]["stock"]["supply"]) > store, "the load is ours")
	check(not last["news"].any(func(x): return "не удалась" in x), str(last["news"]))
	# One vehicle got away, or the result comes from a version that did not count them: lost, as before.
	for change in [{"convoy": [4, 1]}, {"convoy": [0, 0]}, {"convoy": null}, {"objectives": []}]:
		c = _sortie("ambush")[0]
		cut = c.sim.logistics.cut("poland_n")
		var r: Dictionary = field.call()
		r.merge(change, true)
		if r["convoy"] == null:
			r.erase("convoy")
		c.submit_result("poland_n", r)
		eq(c.sim.showdown.last["grade"], "sortie_lost", str(change))
		eq(c.sim.logistics.cut("poland_n"), cut, str(change))
	var won: Dictionary = field.call()
	won["outcome"] = "won"
	c = _sortie("ambush")[0]
	c.submit_result("poland_n", won)
	eq(c.sim.showdown.last["grade"], "sortie")
	c = _sortie("ambush")[0]
	c.settle("poland_n", "commander")
	check(c.sim.showdown.last.get("grade", "") != "sortie_burnt", "the commander's ambush is as it was")
	var Tx = load("res://core/gc_text.gd")
	var g: Dictionary = c.sim.showdown.GRADES["sortie_burnt"]
	var was: String = Tx.lang
	for x in ["ru", "es", "uk"]:
		Tx.lang = x
		for t in [g["name"], g["text"]]:
			check(Tx.t(t) != t, "%s: %s" % [x, t])
	Tx.lang = was

func test_raid_by_hand_commander_or_called_off() -> void:
	for how in ["fight", "commander", "withdraw"]:
		var x: Array = _sortie("raid")
		var c = x[0]
		var a: String = c.world.pending_battles[0]["defenders"][0]
		var org := float(c.world.armies[a]["org"])
		if how == "fight":
			c.submit_result("poland_n", _result(true, 30, 4))
			check(float(c.world.armies[a]["org"]) < org or org <= 0.05, "shaken")
		else:
			c.settle("poland_n", how)
		eq(c.phase, c.Phase.ORDERS, how)
		eq(c.world.turn, x[1], how)

func test_the_battle_is_paid_for() -> void:
	var c = _battle()
	var a: Dictionary = c.world.armies[c.world.pending_battles[0]["attackers"][0]]
	a["sup"] = 1.0
	var r := _result(true, 20, 30)
	r["seconds"] = 480.0
	c.submit_result("poland_n", r)
	var x: Dictionary = c.sim.showdown.last["bill"]
	check(float(x["ours"]["men"]) > 0.0 and float(x["theirs"]["men"]) > 0.0, str(x))
	check(float(x["sup"][1]) < float(x["sup"][0]), "the army shot its stores")
	check(float(x["need"]["manpower"]) > 0.0, "replacements cost men")

func test_no_men_in_the_pool_no_replacements() -> void:
	var c = _battle()
	c.auto_resolve_pending()
	for abroad in [false, true]:
		var a: Dictionary = c.world.armies_of("WEST")[0]
		a["strength"] = 0.5
		a["sup"] = 1.0
		var st: Dictionary = c.world.factions["WEST"]["stock"]
		st["supply"] = 1000.0
		st["manpower"] = 0.0
		var rate: float = c.sim.STRENGTH_RECOVERY if abroad else c.sim.REPLENISH
		eq(c.sim.replenish(a, rate), 0.0, "the pool is empty")
		st["manpower"] = 1000.0
		check(c.sim.replenish(a, rate) > 0.0)
		check(float(st["manpower"]) < 1000.0, "paid")

func _sound(m: Dictionary) -> void:
	## Every place, group and objective a mission mentions exists in it.
	var places: Array = m["names"].keys()
	var groups: Array = m["groups"].map(func(g): return g["name"])
	var goals: Array = m["objectives"].map(func(o): return o["name"])
	for g in m["groups"]:
		check(not g["units"].is_empty(), "%s has units" % g["name"])
		for p in [g["at"], g.get("arrive", {}).get("from", g["at"]), g.get("order", {}).get("place", g["at"])]:
			check(p is Array or p in places, "%s: place %s" % [g["name"], p])
	for t in m["triggers"]:
		if t["when"].has("done"):
			check(t["when"]["done"] in goals, "goal %s" % t["when"]["done"])
		for x in t["then"]:
			for k in ["send", "reinforce"]:
				if x.has(k):
					check(x[k] in groups, "group %s" % x[k])
			if x.has("order"):
				check(x["order"] in groups, "group %s" % x["order"])
	for b in m["briefing"]:
		for k in ["on", "from", "to"]:
			if b.has(k):
				check(b[k] in places, "briefing place %s" % b[k])
		if b.has("objective"):
			check(b["objective"] in goals, "briefing goal %s" % b["objective"])
	check(JSON.parse_string(JSON.stringify(m)) != null, "valid JSON")


func test_a_big_attack_starts_on_one_line() -> void:
	## A hundred men in one group stood in a ring and half of them started under the guns.
	var foot := []
	for i in 18:
		foot.append("rifles")
	var m: Dictionary = Mission.from_order({"name": "x", "type": "take", "player": foot + ["tanks", "tanks", "ifv"], "enemy": ["mg"], "field": {"dug": 1}})
	var ours: Array = m["groups"].filter(func(g): return g["side"] == "PLAYER")
	eq(ours.map(func(g): return g["name"]), ["OUR ASSAULT", "OUR ARMOUR", "OUR LEFT", "OUR RIGHT"])
	eq(ours.reduce(func(n, g): return n + g["units"].size(), 0), 21, "nobody is lost on the way")
	check(ours.all(func(g): return g["at"][1] <= 1005), "as far from the enemy as the start line")


func test_a_raid_starts_near_the_camp_and_the_mortar_is_ours_to_fire() -> void:
	var m: Dictionary = Mission.from_order({"name": "x", "type": "raid", "player": ["rifles", "mg"], "cover": ["mortar"], "enemy": ["mg"], "late": ["rifles"]})
	var home: Array = m["names"]["HOME"]["zone"]
	var camp: Array = m["names"]["CAMP"]["zone"]
	var far := Vector2(home[0], home[1]).distance_to(Vector2(camp[0], camp[1]))
	check(far > 280.0 and far < 350.0, "close enough to get home before their reserve, too far for their rifles: %d" % far)
	check(not JSON.stringify(m["triggers"]).contains("FIRE MISSION"), "no promise of a shelling that never comes")


func test_the_ground_remembers_its_battles() -> void:
	var G = load("res://core/gc_ground.gd")
	var holes := PackedFloat32Array([17.0, 240.0, 4.3, 0.8, 17.5, 240.5, 4.3, 0.8, 30.0, 200.0, 0.9, 0.2, 1300.0, 0.0, 9.0, 1.0])
	var front := {"front": {"mission": "one"}, "sectors": [{"craters": "", "wrecks": []}, {"craters": Marshalls.raw_to_base64(holes.to_byte_array()), "wrecks": [["LEOPARD", 30.0, 236.0, -0.4, 0]]}]}
	check(G.read(front, "another").is_empty(), "the file of another match says nothing")
	var found: Dictionary = G.read(front, "one")
	eq(found["craters"].size(), 1, "one big hole on our field: not the grenade, not the double, not the one far away")
	eq(found["wrecks"], [["LEOPARD", 1430.0, 1636.0, -0.4]])
	var r := {}
	G.remember(r, found, 2)
	G.remember(r, {}, 0)
	eq([r["ground"]["battles"], r["ground"]["trench"], r["ground"]["craters"].size()], [2, 2, 1], "a quiet battle wipes nothing out")
	var m: Dictionary = Mission.from_order({"name": "x", "type": "raid", "player": ["rifles"], "enemy": ["mg"], "ground": r["ground"]})
	eq(G.holes(m, {"ground": r["ground"]}).size(), 1)


func test_the_attack_comes_from_the_attackers_land() -> void:
	var L = load("res://core/gc_layout.gd")
	eq([L.side_of([35, 48], [35, 50]), L.side_of([35, 48], [38, 48.5]), L.side_of([35, 48], [35, 46]), L.side_of([35, 48], [30, 48])], [0, 1, 2, 3])
	eq(L.at([1417, 1330], 1), [1727.0, 1640.0], "the north start lies in the east")
	eq(L.at([1417, 1330], 3), [1107.0, 1640.0])
	var order := {"name": "x", "type": "hold", "defenders": ["rifles", "rifles"], "attackers": [["rifles"], ["rifles"]], "side": 1, "field": {"dug": 0, "old_trench": 1},
		"ground": {"trench": 1, "faces": 0, "craters": [[1400.0, 1600.0, 4.0]]}}
	var m: Dictionary = Mission.from_order(order)
	eq(m["names"]["APPROACH"]["point"], [2097.0, 1640.0])
	eq(m["names"]["OBJECTIVE"]["zone"], [1417.0, 1640.0], "the place itself does not move")
	eq(load("res://core/gc_ground.gd").holes(m, order)[-1], [1400.0, 1600.0, 4.0], "nor do the old holes")
	eq(m["works"].map(func(x): return x["name"]), ["THE OLD TRENCH"])
	eq(m["works"][0]["points"][0], [1345.0, 1632.0], "the old trench looks where it always looked")
	var c = _battle(1)
	var b: Dictionary = c.world.pending_battles[0]
	eq(b["order"]["look"]["map_seed"], c.bridge.battle_look("poland_n")["map_seed"], "a region is always the same field")
	check(b["order"]["side"] in [0, 1, 2, 3])
	b["dug"] = 1
	c.bridge.apply_result(b, {"outcome": "won", "men_left": {}, "men_start": {}, "ground": {"craters": [[1400.0, 1600.0, 4.0]], "wrecks": []}})
	eq([c.world.regions["poland_n"]["ground"]["trench"], c.world.regions["poland_n"]["ground"]["craters"].size()], [1, 1])
	check(not b["result"].has("ground"), "kept once")


func _side_units(m: Dictionary, side: String) -> Array:
	var out := []
	for g in m["groups"]:
		if g["side"] == side:
			out.append_array(g["units"])
	out.sort()
	return out


func test_the_weather_reaches_the_field() -> void:
	var units := ["rifles", "rifles", "rifles", "mg", "at", "rifles", "tanks", "ifv"]
	for kind in ["clear", "fog", "mud"]:
		var take: Dictionary = Mission.from_order({"name": "x", "type": "take", "player": units, "enemy": ["rifles", "mg"], "field": {"dug": 1, "recon": 1.0, "weather": kind}})
		eq(take["names"]["START"]["point"][1], 1110 if kind == "fog" else 960, kind)
		var own := units.duplicate()
		own.sort()
		eq(_side_units(take, "PLAYER"), own, "nobody gets lost in the " + kind)
		var late: Array = take["groups"].filter(func(g): return g["name"] == "THE ARMOUR IN THE MUD")
		eq(late.size(), 1 if kind == "mud" else 0)
		var hold: Dictionary = Mission.from_order({"name": "x", "type": "hold", "defenders": ["rifles", "mg"], "attackers": [["rifles", "tanks"], ["rifles", "ifv"]], "field": {"dug": 1, "weather": kind}})
		eq(hold["names"]["APPROACH"]["point"][1], 1110 if kind == "fog" else 960)
		eq(_side_units(hold, "ENEMY"), ["ifv", "rifles", "rifles", "tanks"])
		for m in [take, hold]:
			check(m["groups"].all(func(g): return not g["units"].is_empty()), "no empty group: Defilade refuses the mission")
	for kind in load("res://core/gc_weather.gd").KINDS:
		check(load("res://core/gc_sky.gd").SKIES.has(kind), kind)

func test_the_defence_sits_in_its_trench() -> void:
	var o := {"name": "x", "type": "hold", "defenders": ["mg", "mg", "at", "at", "rifles", "rifles", "rifles", "rifles", "tanks", "mortar"], "attackers": [["rifles"], ["rifles"]], "field": {"dug": 2}}
	var m: Dictionary = Mission.from_order(o.duplicate(true))
	var ours: Array = m["groups"].filter(func(g): return str(g["name"]).begins_with("OUR POSITION"))
	eq(ours.size(), 9, "every squad has its own place, the mortar has its pit")
	var foot: Array = ours.filter(func(g): return g["units"] != ["tanks"])
	check(foot.all(func(g): return absf(g["at"][1] - 1631) <= 4 and g["at"][0] >= 1345 and g["at"][0] <= 1500), "in the trench")
	eq(foot.map(func(g): return g["at"][0]).reduce(func(a, b): return b if b > a else 9999.0), foot[-1]["at"][0], "one beside the other")
	o["side"] = 1
	m = Mission.from_order(o)
	var g: Dictionary = m["groups"].filter(func(x): return x["name"] == "OUR POSITION 2")[0]
	eq(g["at"], g["auto"]["place"], "his place turns with the trench")

func test_the_machines_sit_in_pits_and_watch_both_ways() -> void:
	var o := {"name": "x", "type": "hold", "defenders": ["mg", "rifles", "rifles", "ifv", "ifv", "ifv", "ifv", "ifv", "tanks"], "attackers": [["rifles"], ["tanks"]], "field": {"dug": 2}}
	for level in [0, 1, 2, 3]:
		o["field"]["dug"] = level
		var m: Dictionary = Mission.from_order(o.duplicate(true))
		var cars: Array = m["groups"].filter(func(g): return g.has("pit"))
		eq(cars.size(), 6, "every machine")
		eq(cars.filter(func(g): return g["pit"] == "EAST ENTRY").size(), 3, "half of them watch the flank")
		check(cars.all(func(g): return m["names"].has(g["pit"]) and g["at"][1] > 1634), "behind the trench")
		for a in cars:
			for b in cars:
				check(a == b or Vector2(a["at"][0], a["at"][1]).distance_to(Vector2(b["at"][0], b["at"][1])) >= 15.9, "room to dig")
	o["attackers"] = [["rifles"]]
	check(Mission.from_order(o.duplicate(true))["groups"].all(func(g): return g.get("pit", "APPROACH") == "APPROACH"), "one wave, one way")

func test_guns_by_the_set_not_by_the_side() -> void:
	var o := {"name": "x", "type": "take", "player": ["rifles", "rifles", "artillery"], "enemy": ["rifles", "artillery"], "field": {"dug": 1}}
	var kinds := func(kits) -> Array:
		if kits != null:
			o["kits"] = kits
		var out := {}
		for g in Mission.from_order(o.duplicate(true))["groups"]:
			for u in g["units"]:
				if u in ["artillery", "grad"]:
					out[g["side"]] = u
		return [out["PLAYER"], out["ENEMY"]]
	eq(kinds.call(null), ["artillery", "grad"], "Ukraine against Russia")
	eq(kinds.call([1, 0]), ["grad", "artillery"], "Russia against Ukraine: the East has no howitzers in Defilade")

func test_the_fortress_of_the_map_stands_on_the_field() -> void:
	var c = load("res://core/gc_campaign.gd").new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", 1, "RUS")
	var r: Dictionary = c.world.regions["ukr_zaporizhzhia"]
	var b := {"region": "ukr_zaporizhzhia", "defender": "UKR", "dug": 0}
	eq(c.sim.showdown.works(b), int(r["fort"]), "nobody dug lately, the lines are there")
	check(int(r["fort"]) >= 2, "a fortress")
	b["defender"] = "RUS"
	eq(c.sim.showdown.works(b), 0, "they are not the lines of whoever has just come")
	r["fort"] = 0
	b["dug"] = 1
	eq(c.sim.showdown.works(b), 1)

func test_no_pits_in_a_game_without_them() -> void:
	eq(load("res://core/gc_pits.gd").dig(RefCounted.new(), {"groups": [{"pit": "APPROACH"}]}), {"dug": 0, "seated": 0, "left": 0})

func test_the_armour_comes_with_the_second_wave() -> void:
	var Bridge = load("res://core/gc_bridge.gd")
	eq(Bridge.waves_of(["rifles", "rifles", "mg", "at", "tanks", "ifv"]), [["rifles", "rifles", "mg"], ["at", "tanks", "ifv"]])
	eq(Bridge.waves_of(["rifles", "rifles", "mg", "ifv", "ifv", "ifv"]), [["rifles", "rifles", "mg", "ifv", "ifv"], ["ifv"]], "carriers go with their men")
	eq(Bridge.waves_of(["rifles", "tanks"]), [["rifles"], ["tanks"]])
	eq(Bridge.waves_of(["rifles", "rifles", "mg", "at", "tanks", "ifv"], false, true), [["rifles", "rifles", "mg", "tanks", "ifv"], ["at"]], "against as many of ours they come together")
	eq(Bridge.waves_of(["rifles", "rifles", "rifles"], true), [["rifles", "rifles"], ["rifles"]], "nobody is lost")

func test_a_weak_assault_is_warned_about() -> void:
	var S = load("res://core/gc_showdown.gd")
	var few := func(t: int, v: int, foe: Dictionary) -> bool: return S.few_hulls({"force": {"player": {"rifles": 9, "tank": t, "ifv": v}, "enemy": foe}})
	check(few.call(1, 3, {"tank": 6}), "a tank and three IFVs")
	check(not few.call(6, 6, {"tank": 3}), "enough")
	check(not few.call(0, 0, {"rifles": 9}), "nobody has armour")
	check(not S.few_hulls({}), "no order yet")

func test_a_prepared_attack_meets_few_of_them() -> void:
	var State = load("res://core/gc_battle_state.gd")
	check(State.thin(1.4) <= 0.5 and State.thin(1.0) < 0.7 and State.thin(0.5) == 0.8, "the better prepared, the fewer")
	var c = _battle()
	var b: Dictionary = c.world.pending_battles[0]
	c.world.difficulty = "officer"
	for id in b["defenders"]:       # a garrison of thirty men stands together wherever we strike
		c.world.armies[id]["units"]["rifles"] = 40
		c.world.armies[id]["people"] = 1500
	var men := []
	for x in [0.8, 1.4]:
		b["factor"] = x
		men.append(int(c.bridge.battle_order(b, "WEST")["men"]["enemy"]))
	check(b["attacker"] == "WEST" and men[1] < men[0], "fewer men: %s" % [men])

func test_promised_shelling_has_somebody_to_fire_it() -> void:
	var Bridge = load("res://core/gc_bridge.gd")
	var with := func(foe: Dictionary, shells: bool) -> Dictionary:
		Bridge._mortar(foe, shells)
		return foe
	eq(with.call({"rifles": 11, "tank": 1, "ifv": 1}, true), {"rifles": 9, "tank": 1, "ifv": 1, "mortar": 2}, "Lithuania")
	eq(with.call({"rifles": 5, "tank": 1}, true), {"rifles": 4, "tank": 1, "mortar": 1})
	eq(with.call({"rifles": 11, "tank": 1}, false), {"rifles": 11, "tank": 1}, "no shells, no promise")
	eq(with.call({"rifles": 11}, false), {"rifles": 10, "mortar": 1}, "on foot as before")
	eq(with.call({"rifles": 11, "tank": 1, "artillery": 2}, true), {"rifles": 11, "tank": 1, "artillery": 2}, "they have guns")
	eq(with.call({"rifles": 3, "tank": 1}, true), {"rifles": 3, "tank": 1}, "too few to spare one")
	# The whole way from the map: three guns in the brigade, tanks with the foot, and we are the ones attacked.
	var c = _battle()
	var b: Dictionary = c.world.pending_battles[0]
	b["attacker"] = "EAST"
	b["defender"] = "WEST"
	var swap: Array = b["attackers"]
	b["attackers"] = b["defenders"]
	b["defenders"] = swap
	for id in b["attackers"]:
		c.world.armies[id]["units"] = {"rifles": 0, "tank": 0, "artillery": 0}
	var a: Dictionary = c.world.armies[b["attackers"][0]]
	a["units"] = {"rifles": 40, "tank": 3, "artillery": 1}
	a["people"] = 1500
	a["machines"] = {"tank": 9, "ifv": 0, "artillery": 3}       # three guns of the map are one on the field, and Defilade has them in pairs
	var o: Dictionary = c.bridge.battle_order(b, "WEST")
	c.sim.showdown.dress(b, "WEST")
	check(o["field"]["their_guns"] and o["field"]["barrage"], "the shelling is promised")
	check(int(o["force"]["enemy"].get("mortar", 0)) + int(o["force"]["enemy"].get("artillery", 0)) > 0, "and somebody fires it: %s" % [o["force"]["enemy"]])
	check(o["attackers"].any(func(wave): return "mortar" in wave), "in a wave of theirs: %s" % [o["attackers"]])

func test_a_recruit_meets_fewer_of_them() -> void:
	var c = _battle()
	var b: Dictionary = c.world.pending_battles[0]
	for id in b["defenders"]:
		c.world.armies[id]["units"]["rifles"] = 40
		c.world.armies[id]["people"] = 1500
	var foe := func() -> Dictionary: return c.bridge.battle_order(b, "WEST")["men"]
	c.world.difficulty = "officer"
	var full: Dictionary = foe.call()
	c.world.difficulty = "recruit"
	var few: Dictionary = foe.call()
	check(few["enemy"] < full["enemy"] and few["player"] <= full["player"], "%s -> %s" % [full, few])

func test_foot_against_armour_is_relieved_earlier() -> void:
	var Bridge = load("res://core/gc_bridge.gd")
	eq(Bridge.stand("8:00", ["rifles"], ["rifles", "tanks"]), "6:30")
	eq(Bridge.stand("10:00", ["rifles"], ["ifv"]), "8:30")
	eq(Bridge.stand("5:00", ["rifles"], ["ifv"]), "5:00", "never under five minutes")
	eq(Bridge.stand("8:00", ["rifles", "ifv"], ["tanks"]), "8:00", "armour of our own: the usual time")
	eq(Bridge.stand("8:00", ["rifles"], ["rifles"]), "8:00")

func test_a_defender_without_armour_has_missiles() -> void:
	var foot := ["rifles", "at", "at", "at", "mg"]
	var ours: Dictionary = Mission.from_order({"name": "x", "type": "hold", "defenders": foot, "attackers": [["rifles", "at"]], "field": {"dug": 1}})
	eq(_side_units(ours, "PLAYER"), ["at", "atgm", "atgm", "mg", "rifles"])
	eq(_side_units(ours, "ENEMY"), ["at", "rifles"], "the attacker walks with his launchers")
	var theirs: Dictionary = Mission.from_order({"name": "x", "type": "take", "player": ["rifles", "at"], "enemy": foot, "field": {"dug": 1, "recon": 1.0}})
	eq(_side_units(theirs, "ENEMY"), ["at", "atgm", "atgm", "mg", "rifles"], "the same rule for them")
	var armour: Dictionary = Mission.from_order({"name": "x", "type": "hold", "defenders": foot + ["tanks"], "attackers": [["rifles"]], "field": {"dug": 1}})
	check("atgm" in _side_units(armour, "PLAYER"), "our defence has them beside its tanks too")
	armour = Mission.from_order({"name": "x", "type": "take", "player": ["rifles", "at"], "enemy": foot + ["tanks"], "field": {"dug": 1}})
	check(not "atgm" in _side_units(armour, "ENEMY"), "theirs: tanks do that work")

func test_a_quiet_week_brings_a_local_attack() -> void:
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", 5, "UKR")
	c.tactical_battles = true
	var b := {}
	for i in 40:
		b = c.sim.local_attack()
		if not b.is_empty():
			break
	check(not b.is_empty(), "the front is not quiet")
	eq(c.world.regions[b["region"]]["owner"], "UKR", "on our land")
	eq(b["defender"], "UKR")
	var home: String = c.world.armies[b["attackers"][0]]["region"]
	check(home in c.world.regions[b["region"]]["neighbors"], "from next door")
	check(c._is_tactical(b), "the player leads it")
	eq(b["order"]["type"], "hold")
	c.world.regions[b["region"]]["dug_t"] = 2 * c.sim.DUG_EVERY
	b["attacker_loss"] = 0.1
	b["defender_loss"] = 0.2
	b["winner"] = b["attacker"]
	c.sim.apply_battle(b)
	eq(c.sim.dug(b["region"]), 1, "a trench line is gone")
	eq(c.world.regions[b["region"]]["owner"], "UKR", "the district is not")
	check(b["defenders"].all(func(id): return not c.world.armies.has(id) or c.world.armies[id]["region"] == b["region"]), "nobody runs")
	eq(c.world.armies[b["attackers"][0]]["region"], home, "the attackers went home")
	c.world.factions["UKR"]["sortie_t"] = c.world.turn
	for i in 20:
		check(c.sim.local_attack().is_empty(), "the week of a raid is taken")

func _empty_district():
	## An operation of Ukraine goes into a district that only the home guard holds.
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", 5, "UKR")
	c.tactical_battles = true
	var ops = c.sim.offensives
	var t := ""
	for x in ops.targets("UKR"):
		if ops.free_armies("UKR", x).filter(func(y): return y[1] == 0).size() >= 2:
			t = x
			break
	var r: Dictionary = c.world.regions[t]
	r["dug_t"] = c.sim.DUG_EVERY
	var ids: Array = ops.free_armies("UKR", t).slice(0, 2).map(func(x): return x[0])
	ops.plan({"faction": "UKR", "target": t, "armies": ids, "plan": "fires", "turns": 1})
	ops.launch(ops.ops_of("UKR")[0]["id"])
	for a in c.world.armies_in(t):
		c.world.armies.erase(a["id"])
	for id in ids:
		c.world.armies[id]["region"] = t
		c.world.armies[id]["from"] = ops.stagings("UKR", t)[0]
	return [c, t, ids]

func test_the_home_guard_is_met_in_a_battle() -> void:
	var x: Array = _empty_district()
	var c = x[0]
	var t: String = x[1]
	eq(c.sim.guard_battles().size(), 1, "the player leads it")
	c._sync_phase()
	var b: Dictionary = c.world.pending_battles[0]
	eq([b["attacker"], b["defender"], b["order"]["type"]], ["UKR", "RUS", "take"])
	check(b["order"]["enemy"].size() > 2 and not "tanks" in b["order"]["enemy"], "men on foot: %s" % [b["order"]["enemy"]])
	check(absf(float(c.sim.showdown.powers(b)[1]) - c.sim.guard_at(t)) < 0.5, "as strong as the staff's estimate says")
	var p := "user://gc_guard_test.json"
	c.world.save_json(p)
	var d = Campaign.new()
	check(d.load_game(p, "auto", "res://data"), "saved in the middle of it")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	d.tactical_battles = true
	eq(d.phase, d.Phase.BATTLES)
	for k in [c, d]:
		var guard: String = k.world.pending_battles[0]["guard"]
		check(k.submit_result(t, _result(true, 25, 20)), "fought")
		var now: Dictionary = k.sim.machines.park("RUS")["weeks"][-1]        # the turn is over with the battle
		check(float(now.get("men_guard", 0.0)) > 0.0, "the townsfolk who fell have a line of their own")
		eq(float(now.get("men_gift", 0.0)), 0.0, "and are no new formation")
		check(not k.world.armies.has(guard), "the home guard has gone home")
		check(k.world.regions[t]["owner"] == "UKR" or str(k.world.regions[t].get("siege", "")) == "UKR", "the winners stay in the district")
		check(k.world.armies.values().all(func(a): return not a.has("guard")), "nobody is left of it on the map")

func test_a_lost_battle_against_the_home_guard_throws_us_back() -> void:
	var x: Array = _empty_district()
	var c = x[0]
	c.sim.guard_battles()
	c._sync_phase()
	c.submit_result(x[1], _result(false, 10, 35))
	eq(c.world.regions[x[1]]["owner"], "RUS")
	check(x[2].all(func(id): return not c.world.armies.has(id) or c.world.armies[id]["region"] != x[1]), "out of the district")
	check(c.world.armies.values().all(func(a): return not a.has("guard")), "the home guard is no army")

func test_worn_out_brigades_attack_together() -> void:
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", 5, "UKR")
	c.tactical_battles = true
	for a in c.world.armies_of("RUS"):
		a["org"] = 0.45
		a["sup"] = 0.3
		for k in a["units"]:
			a["units"][k] = ceili(a["units"][k] * 0.4)
	var n := 0
	for i in 20:
		n += int(not c.sim.local_attack().is_empty())
	check(n > 10, "a weak enemy does not leave the front dead: %d" % n)

func test_the_crews_of_burnt_tanks_count() -> void:
	var c = _battle()
	var b: Dictionary = c.world.pending_battles[0]
	var r: Dictionary = _result(true, 40, 0)
	r["gear"] = {"BLUE": {"tank": [2, 0], "ifv": [1, 1]}, "RED": {}}
	c.bridge.apply_result(b, r)
	eq([b["attacker_field"]["dead"], b["attacker_field"]["wounded"], b["attacker_field"]["crew"]], [0, 0, [2, 2]], "two tanks burnt: two men killed, two hurt, and none of the foot, who all came back")
	eq([b["attacker_people_lost"], b["attacker_people_wounded"]], [4, 2], "and the army loses these four")

func test_a_battle_is_worth_the_time() -> void:
	## Hamburg: 96 of ours in the trench against 18, and nothing happened for eight minutes.
	const Bridge := preload("res://core/gc_bridge.gd")
	var c = _battle()
	var w = c.world
	var region: String = c.world.pending_battles[0]["region"]
	for units in [{"rifles": 4, "mg": 1}, {"rifles": 1}, {"rifles": 12, "at": 2, "mg": 2}]:
		var few: String = w.add_army("EAST", region, units)
		var many: String = w.add_army("WEST", region, {"rifles": 60, "mg": 10, "at": 10})
		var b := {"region": region, "turn": w.turn, "attacker": "EAST", "defender": "WEST", "attackers": [few], "defenders": [many], "terrain": "plains", "season": "summer", "dug": 0}
		c.bridge.battle_order(b, "WEST")
		var f: Dictionary = b["order"]["force"]
		check(Bridge.worth(f["player"]) <= maxf(Bridge.SECTOR_LEAST, Bridge.STAND * Bridge.worth(f["enemy"])) + 5.0, "a sector, not the whole army: %s" % f)
		eq(c.bridge.is_battle(b), Bridge.worth(f["enemy"]) >= Bridge.WORTH_LEAST, str(f["enemy"]))
		eq(c.sim.showdown.clock_lines(b).size(), 2, "how long and how much of it to dig in")
		b["pick"] = c.bridge.State.available(w, [many])
		var all: Dictionary = c.bridge.battle_order(b, "WEST")
		check(c.bridge.State.weight(all["force"]["player"]) in range(195, 201), "but the player may send as many as Defilade takes")
		eq(all["force"]["enemy"], f["enemy"], "and the enemy is the same, whatever he picks")
		b.erase("pick")
		var again: Dictionary = c.bridge.battle_order(b, "WEST")
		eq(again["force"], f, "the same when the language changes")
		if units["rifles"] == 12:       # poor odds on the card are poor odds on the field
			b["chance"] = 0.1
			check(Bridge.worth(c.bridge.battle_order(b, "WEST")["force"]["player"]) < Bridge.worth(f["player"]), "fewer of ours where the staff expects a defeat")

func test_a_handful_does_not_wait_for_a_company() -> void:
	## Five men of ours in the trench, 42 on their way (General Staff, week 91).
	var c = _battle()
	for x in [[{"rifles": 1}, {"rifles": 8, "mg": 1}, false], [{"rifles": 3}, {"rifles": 4}, true], [{"rifles": 1, "mg": 1, "tank": 1, "ifv": 2}, {"rifles": 8}, true], [{"rifles": 5}, {"rifles": 12}, true]]:
		var b := {"player": "WEST", "attacker": "EAST", "defender": "WEST", "order": {"force": {"player": x[0], "enemy": x[1]}}}
		eq(c.bridge.is_battle(b), x[2], str(x))
		b["region"] = c.world.factions["WEST"]["capital"]
		check(c.bridge.is_battle(b), "the capital is not lost without the player")
		b.erase("region")
		b["attacker"] = "WEST"
		check(c.bridge.is_battle(b), "an attack is the player's own choice")

func test_quiet_weeks_are_not_all_alike() -> void:
	## Seven weeks in a row "hold the line against one brigade" was all a new player saw of Ukraine and the General Staff.
	for who in ["UKR", "RUS"]:
		var c = Campaign.new()
		c.new_game("res://data", "world2026/scenario_crisis2027.json", 5, who)
		c.tactical_battles = true
		var kinds := {}
		for i in 12:
			c.world.factions[who].erase("sortie_t")
			var b: Dictionary = c.sim.quiet_week()
			if not b.is_empty():
				kinds[b["sortie"] if b.has("sortie") else ("push" if b["attacker"] == who else "hold")] = b
		check(kinds.has("hold") and kinds.has("push") and (kinds.has("raid") or kinds.has("ambush")), "%s: %s" % [who, kinds.keys()])
		var b: Dictionary = kinds["push"]
		check(c._is_tactical(b), "the player leads it")
		eq(b["order"]["type"], "take")
		c.world.regions[b["region"]]["dug_t"] = 2 * c.sim.DUG_EVERY
		var owner: String = c.world.regions[b["region"]]["owner"]
		var home: String = c.world.armies[b["attackers"][0]]["region"]
		b["status"] = "pending"
		c.world.pending_battles = [b]
		c._sync_phase()
		var t: int = c.world.turn
		var at: String = b["region"]
		check(c.submit_result(at, _result(true, 30, 5)), "fought")
		eq(c.world.turn, t + 1, "the week is over")
		eq(c.world.regions[at]["owner"], owner, "nobody has marched")
		eq(c.world.armies[b["attackers"][0]]["region"], home, "the brigade is at home")

func test_a_raid_of_the_staff_ends_the_week() -> void:
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", 5, "UKR")
	c.tactical_battles = true
	var b: Dictionary = c.sim._party_out("UKR", "raid")
	check(not b.is_empty() and c._is_tactical(b) and b["order"]["type"] == "raid", "ready to go")
	c.world.pending_battles = [b]
	c._sync_phase()
	var t: int = c.world.turn
	c.settle(b["region"], "commander")
	eq([c.world.turn, c.phase], [t + 1, c.Phase.ORDERS], "the next week")

func test_the_word_about_the_commander_is_honest() -> void:
	## "Rather yes than no" was won 73 times of 73 and "with luck" 0 of 7 when the battle was left to him.
	var c = _battle()
	var b: Dictionary = c.world.pending_battles[0]
	for mult in [0.6, 0.9, 1.0, 1.1, 1.6]:
		b["def_mult"] = mult * float(c.sim.showdown.powers(b)[0]) / float(c.sim.showdown.powers(b)[1]) * float(b.get("def_mult", 1.0))
		var state: int = c.world.rng.state
		var said: float = c.sim.commander_odds(b, b["attacker"])
		eq(c.world.rng.state, state, "the dice of the world are not touched")
		var won := 0
		for i in 200:
			c.sim.resolve_auto(b)
			won += int(b["winner"] == b["attacker"])
		check(absf(said - won / 200.0) < 0.15, "%s: said %.2f, won %.2f" % [mult, said, won / 200.0])

func test_an_attack_of_our_own_is_only_proposed() -> void:
	## Every other quiet week cost a brigade half its men for one trench, and nearly every campaign of the General Staff was lost.
	for seed_ in 12:
		var c = Campaign.new()
		c.new_game("res://data", "world2026/scenario_crisis2027.json", seed_ + 1, "RUS")
		c.tactical_battles = true
		var b: Dictionary = c.sim.local_push("RUS")
		if b.is_empty():
			continue
		check(c.sim.showdown.odds(b, "RUS") >= c.sim.PUSH_ODDS, "a fair chance")
		c.bridge.battle_order(b, "RUS")
		var id: String = b["attackers"][0]
		var before: Dictionary = c.world.armies[id].duplicate(true)
		c.world.pending_battles = [b, b.duplicate(true)]        # the second one keeps the week from ending
		c.world.pending_battles[1]["region"] = "nowhere"
		c._sync_phase()
		c.settle(b["region"], "withdraw")
		eq(c.world.armies[id]["people"], before["people"], "nobody lost")
		eq(c.world.armies[id]["org"], before["org"], "nobody shaken")
		return
	check(false, "no attack of our own in twelve games")

func test_no_snow_in_the_south() -> void:
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", 1, "UKR")
	c.world.month = 1
	var south := ""
	var north := ""
	for id in c.world.regions:
		var p = c.world.regions[id].get("lonlat")
		if p is Array and str(c.world.regions[id]["terrain"]) == "plains":
			if float(p[1]) < 41.0:
				south = id
			elif float(p[1]) > 50.0:
				north = id
	eq(c.bridge.battle_look(south)["style"], 0, south)
	eq(c.bridge.battle_look(north)["style"], 1, north)

func test_every_season_is_fought_on_the_field_the_places_were_measured_on() -> void:
	## With a code of its own Defilade laid 1.5 km for winter and desert regions with a city, and attacks started beyond the edge.
	eq(load("res://core/gc_site.gd").MAPGEN, "")
	check(FileAccess.get_file_as_string("res://main.gd").contains('cfg.set("mapgen", load(MOD_DIR + "core/gc_site.gd").MAPGEN)'), "the order of an old save does not bring its code back")
	var order: Dictionary = _battle(1).world.pending_battles[0]["order"]
	check(not order.has("map"), "no code in an order")
	var now = load("res://core/gc_mission.gd").from_order(order)
	order["map"] = "W2-1C3T-R1H1W1-F-ABCD"      # as a battle of 1.2.0 waits in a save
	eq(load("res://core/gc_mission.gd").from_order(order)["map"], now["map"], "a battle waiting since 1.2.0 gets the same field")

func test_the_card_before_a_match_counts_men_and_machines_only() -> void:
	var Match = load("res://core/gc_match.gd")
	var c = load("res://core/gc_campaign.gd").new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", 3, "UKR")
	c.tactical_battles = true
	c.step([])
	for i in 6:
		if not c.world.pending_battles.is_empty(): break
		c.step([])
	var b: Dictionary = c.world.pending_battles.filter(func(x): return not x.has("sortie"))[0]
	var sd = c.sim.showdown
	var was: float = sd.match_odds(b, "UKR")
	var plain: float = sd.odds(b, "UKR")
	var had: bool = Match.on
	Match.on = true
	eq(sd.view(b, "UKR")["odds"], was, "a match: the armies alone")
	Match.on = false
	eq(sd.view(b, "UKR")["odds"], plain, "a mission: the map's own estimate")
	Match.on = had
	b["fort"] = int(b["fort"]) + 3
	check(sd.odds(b, "UKR") != plain, "works count on the map")
	eq(sd.match_odds(b, "UKR"), was, "and not in the match")
	check(absf(sd.match_odds(b, "UKR") + sd.match_odds(b, "RUS") - 1.0) < 0.001, "both staffs count alike")
	for id in b["attackers"] if b["attacker"] == "UKR" else b["defenders"]:
		load("res://core/gc_machines.gd").put(c.world.armies[id], "tank", 60)
	check(sd.match_odds(b, "UKR") > was, "more tanks, a better chance")
	check(sd.match_odds(b, "UKR") < 0.7 and sd.match_odds(b, "RUS") > 0.3, "a match is never as good as decided")

func test_a_match_offers_no_rearguard() -> void:
	## Synelnykove: a won match gave the trenches away, because "Cover the withdrawal" had been pressed. A match has no clock to hold out for.
	var card := FileAccess.get_file_as_string("res://ui/gc_battle_card.gd").replace("\r\n", "\n")
	check(card.contains("	if not v[\"attack\"] and not real:"), "the button is for the missions only")
	check(card.contains("	if real:\n		b.erase(\"delay\")"), "pressed in an old save: the match is an ordinary one")
