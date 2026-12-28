extends "res://tests/gc_test.gd"
## The campaign "Europe" (core/gc_europe.gd): one book for every European country of the alliance.

const Campaign := preload("res://core/gc_campaign.gd")
const Tx := preload("res://core/gc_text.gd")
const CRISIS := "world2026/scenario_crisis2027.json"

func _new(who := "POL", seed := 1):
	var c = Campaign.new()
	c.new_game("res://data", CRISIS, seed, who, "", "europe")
	c.tactical_battles = false
	return c

func test_every_country_can_be_played_and_every_word_is_there() -> void:
	var c = _new()
	var e = c.sim.europe
	eq(e.words.size(), 26, "countries of the book")
	for f in e.words:
		check(f in e.countries(), "%s can be played" % f)
		var b: Dictionary = e.words[f]
		for k in ["hot_region", "gate_region"]:
			eq(str(c.world.regions[b[k]].get("core", "")), f, "%s: %s is its own land" % [f, k])
		check(e.words.has(b["ally"]) and b["ally"] != f, f + ": the ally")
	for f in ["HUN", "SVK", "TUR", "AUT", "SRB", "CHE", "UKR", "RUS"]:
		check(not f in e.countries(), "%s is not in the book" % f)
	var was: String = Tx.lang
	var slot := RegEx.create_from_string("\\{([a-z_]+)(?:\\.([a-z]+))?\\}")
	var wanted := {}
	for id in c.sim.events.events:
		if c.sim.events.events[id].get("book", false):
			for m in slot.search_all(JSON.stringify(c.sim.events.events[id])):
				wanted[[m.get_string(1), m.get_string(2)]] = id
	check(wanted.size() > 20, "the texts have gaps: %d" % wanted.size())
	for lang in Tx.LANGS:
		Tx.lang = lang
		for f in e.words:
			for x in wanted:
				check(e.word(x[0], x[1], f) != "", "%s %s: no word for %s.%s (%s)" % [f, lang, x[0], x[1], wanted[x]])
			for r in e.TEAM + e.AROUND:
				check(e.word(r, "full", f) != "", "%s %s: %s has a name" % [f, lang, r])
		for id in c.sim.events.events:
			if c.sim.events.events[id].get("book", false):
				check(not "{" in JSON.stringify(c.sim.events.card(id)["text"]), id + " is filled in " + lang)
	Tx.lang = was

func test_the_start() -> void:
	var c = _new()
	var e = c.sim.europe
	check(e.on() and e.act() == 1, "the campaign is on")
	eq(e.members().size(), 26, "the whole alliance under one staff")
	check(c.world.at_war("RUS", "UKR") and not c.world.at_war("RUS", "POL"), "the war is in Ukraine only")
	eq(c.sim.outcome.aim("POL")["kind"], "europe")
	var plain = Campaign.new()
	plain.new_game("res://data", CRISIS, 1, "POL")
	check(not plain.sim.europe.on() and plain.world.frozen.is_empty(), "the free game has none of it")
	check(not plain.sim.events.events.has("ea_command"), "nor its events")

func test_the_front_in_ukraine_stands_and_cannot_be_ended() -> void:
	var c = _new("ESP", 2)
	var held := {}
	for id in c.world.regions:
		if str(c.world.regions[id].get("core", "")) in ["UKR"]:
			held[id] = c.world.regions[id]["owner"]
	c.world.make_peace("RUS", "UKR")
	check(c.world.at_war("RUS", "UKR"), "no peace by the way")
	for i in 14:
		c.step(c.advisor_orders())
	for id in held:
		eq(c.world.regions[id]["owner"], held[id], id + " has not changed hands")
	check(c.world.at_war("RUS", "UKR"), "it goes on")
	check(c.sim.nation.aid_targets("ESP").has("UKR"), "the convoys can go on")

func test_a_saved_campaign_goes_on() -> void:
	var c = _new("EST", 3)
	for i in 8:
		c.step(c.advisor_orders())
	var d = JSON.parse_string(JSON.stringify(c.world.to_dict()))
	var path := "user://test_europe.json"
	c.world.save_json(path)
	var c2 = Campaign.new()
	check(c2.load_game(path, "EST"), "loads")
	check(c2.sim.europe.on() and c2.sim.events.events.has("ea_command"), "the book is open again")
	eq(c2.world.frozen, c.world.frozen, "the standing front is saved")
	eq(c2.sim.europe.week(), c.sim.europe.week(), "the week")
	check(d is Dictionary, "a plain save")
	DirAccess.remove_absolute(path)

func test_blows_and_the_great_war() -> void:
	var c = _new("POL", 1)
	var e = c.sim.europe
	c.world.turn += 24
	e.end_turn()
	eq(e.act(), 3, "the third act")
	for f in e.members():
		check(c.world.at_war("RUS", f), f + " is at war with Russia")
	e.of()["blow"] = {"region": "pol_podlasie", "due": c.world.turn, "home": true, "seen": true}
	e._blows()
	check(c.world.armies_in("pol_podlasie", "RUS").size() > 0, "the blow has fallen")
	eq(e.of()["blows"].size(), 1)
	for a in c.world.armies_in("pol_podlasie", "RUS"):
		c.sim.dissolve(a)
	if c.world.regions["pol_podlasie"]["owner"] != "POL":
		c.world.set_owner("pol_podlasie", "POL")
	var before: float = e.of()["drive"]
	e._count_blows()
	check(e.of()["blows"][0]["beaten"] and e.of()["drive"] < before, "a blow beaten off costs the invader")

func test_an_ally_lends_an_army_and_takes_it_back() -> void:
	var c = _new("POL", 1)
	var e = c.sim.europe
	check(not e.can_ask("DEU")["ok"], "not before Europe is attacked")
	c.step([])                       # the books are opened with the first week
	c.world.turn += 12
	e.of()["act"] = 2
	var mine: int = c.world.armies_of("POL").size()
	var r: Dictionary = e.ask("DEU")
	check(r["ok"], str(r["text"]))
	eq(c.world.armies_of("POL").size(), mine + 1, "it takes our orders")
	check(not e.can_ask("FRA")["ok"], "one request at a time")
	e.give_back(r["army"])
	eq(c.world.armies[r["army"]]["faction"], "DEU", "home again")
	for f in ["POL", "DEU"]:
		var n: Dictionary = c.sim.machines.park(f)["now"]
		check(float(n.get("men_passed", 0.0)) > 0.0 and float(n.get("men_lent" if f == "POL" else "men_gift", 0.0)) > 0.0, f + ": the books know who left and who came")
		eq(float(n.get("men_gift" if f == "POL" else "men_lent", 0.0)), 0.0, f + ": an army on loan is no new formation")
		# Nobody was beaten and nobody came to the reserve: the week said "escaped broken armies +N, government decisions -N".
		eq(float(n.get("men_away", 0.0)), 0.0, f + ": no broken army")
		for k in c.sim.machines.KINDS:
			eq(float(n.get(k + "_lost", 0.0)), 0.0, f + ": no lost " + k)
	c.sim.machines.close_week()
	var week: Dictionary = c.sim.machines.park("POL")["weeks"][-1]
	var known := float(week["men_start"]) + float(week.get("men_call", 0.0)) + float(week.get("men_aid", 0.0)) + float(week.get("men_healed", 0.0)) - float(week.get("men_new", 0.0)) - float(week.get("men_fill", 0.0))
	eq(float(week["men_other"]), float(week["men_stock"]) - known, "the government decided nothing about them")
	eq(float(week["men_other"]), 0.0, "and the reserve did not move")

func test_errands() -> void:
	var c = _new("POL", 1)
	var e = c.sim.europe
	for who in e.TEAM:
		e.of()["errand"] = -99
		var r: Dictionary = e.send(who)
		check(r["ok"] and str(r["text"]) != "", who + " does something")
		check(not e.can_send("spy")["ok"], "one errand in four weeks")

func test_the_end_waits_for_its_page() -> void:
	var c = _new("POL", 1)
	var e = c.sim.europe
	e.of()["act"] = 3
	e.of()["drive"] = 0.0
	for id in e.taken():
		c.world.set_owner(id, c.world.regions[id]["core"])
	eq(e.verdict(), "", "the page first")
	eq(e.of()["ending"], "victory")
	c.sim.events.choose("ge_victory", 0)
	eq(e.verdict(), "victory")
	check(e.epilogue() != "", "and what became of everybody")

func test_a_rising_does_not_end_the_campaign_in_a_week() -> void:
	var c = _new("FIN", 4)
	var e = c.sim.europe
	c.world.turn += 6
	e.end_turn()
	if c.world.regions["fin_central"]["owner"] == e.RISING:
		eq(e.verdict(), "", "there is time to put it down")
		c.world.set_owner("fin_lapland", e.RISING)
		eq(e.verdict(), "", "even with most of the land in rebel hands")
		e.of()["torn"] = e.TORN_WEEKS
		e.verdict()
		eq(e.of()["ending"], "torn", "but not for ever")
	else:
		check(false, "the rising has begun")

func test_the_first_battle_of_a_blow_is_the_players() -> void:
	var c = _new("NOR", 7)
	var e = c.sim.europe
	var b := {"attacker": e.GREY, "defender": "NOR", "region": "nor_trondheim", "attackers": ["X1"], "defenders": []}
	check(not e.leads(b), "no blow, an ordinary skirmish")
	e.of()["blows"].append({"region": "nor_trondheim", "t": c.world.turn, "home": true, "ids": ["X1"], "power": 3.0, "through": false, "beaten": false})
	check(e.leads(b), "the first battle is his")
	c.world.turn += 1
	check(not e.leads(b), "what is left of the landing is for the commanders on the spot")

func test_allies_finish_a_band_in_its_last_stronghold() -> void:
	var c = _new("NOR", 7)
	var w = c.world
	c.sim.events.ensure_movement(c.sim.europe.GREY)
	w.set_owner("nor_north", c.sim.europe.GREY)
	var ally: String = w.add_army("SWE", "nor_north", {"rifles": 4})
	var b := {"region": "nor_north", "attacker": "SWE", "defender": c.sim.europe.GREY, "winner": "SWE", "attackers": [ally], "defenders": []}
	for i in 3:
		c.sim._last_stand(b)
	eq(int(w.regions["nor_north"].get("stands", 0)), 3, "their victories count")

func test_a_rising_does_not_outgrow_the_country() -> void:
	var c = _new("FIN", 7)
	var e = c.sim.europe
	c.sim.events.rise(e.RISING, "fin_central", {"rifles": 3})
	var orders := [{"kind": "recruit", "region": "fin_central", "units": {"rifles": 40}}, {"kind": "move", "army": "A1", "to": "fin_lapland"}]
	eq(e.command(e.RISING, orders).map(func(o): return o["kind"]), ["recruit"], "a small band gathers men and sits in its town")
	e.of()["act"] = 3
	eq(e.command(e.RISING, orders).size(), 2, "in the great war it marches")
	check(e.command(e.RISING, orders)[0]["units"]["rifles"] < 20, "but not a whole army in a week")
	c.world.add_army(e.RISING, "fin_central", {"rifles": 60})
	eq(e.command(e.RISING, orders).map(func(o): return o["kind"]), ["move"], "a large one has nobody left to call")

func test_the_staff_keeps_the_place_of_the_blow() -> void:
	var c = _new("LTU", 21)
	var w = c.world
	var e = c.sim.europe
	e.of()["act"] = 2
	e.of()["blow"] = {"region": "ltu_lithuania", "due": w.turn + 2, "home": true, "seen": true}
	var a: Dictionary = w.armies_of("LTU")[0]
	var out: Array = e.command("LTU", [{"kind": "move", "army": a["id"], "to": "pol_podlasie"}])
	eq(out.filter(func(o): return str(o.get("army", "")) == a["id"]).size(), 0, "it stays")
	a["region"] = "pol_podlasie"
	out = e.command("LTU", [])
	check(out.any(func(o): return str(o.get("army", "")) == a["id"] and o["to"] == "ltu_lithuania"), "it comes home")

func test_a_small_country_can_be_won_back() -> void:
	var c = _new("LTU", 21)
	var w = c.world
	var e = c.sim.europe
	c.sim.events.ensure_movement(e.GREY)
	w.open_war(e.GREY, "LTU")
	w.set_owner("ltu_lithuania", e.GREY)
	c.sim.check_victory()
	check(w.factions["LTU"]["alive"], "the government is abroad, the country lives")
	eq(e.verdict(), "", "and the campaign goes on")
	e.of()["fell"] = e.HOPE_WEEKS + 1
	e.verdict()
	eq(e.of()["ending"], "fallen", "but not for ever")

func test_a_lent_army_is_fed_by_its_own_country() -> void:
	var c = _new("LTU", 21)
	var e = c.sim.europe
	e.of()["act"] = 2
	var mine: float = c.sim.upkeep("LTU")
	var theirs: float = c.sim.upkeep("DEU")
	check(e.ask("DEU")["ok"], "Germany lends")
	eq(snappedf(c.sim.upkeep("LTU"), 0.1), snappedf(mine, 0.1), "nothing new to pay for")
	check(c.sim.upkeep("DEU") > theirs * 0.8, "Germany pays")

func test_a_small_country_loses_one_town_to_a_revolt() -> void:
	var c = _new("FIN", 7)
	var e = c.sim.europe
	check(c.sim.events.rise(e.RISING, "fin_central", {"rifles": 3}), "the first town")
	check(not c.sim.events.rise(e.RISING, "fin_lapland", {"rifles": 3}), "not the second")
	var d = _new("POL", 7)
	check(d.sim.events.rise(e.RISING, "pol_silesia", {"rifles": 3}) and d.sim.events.rise(e.RISING, "pol_poznan", {"rifles": 3}), "a large country may lose more")

func test_a_shore_freed_by_an_ally_goes_back() -> void:
	var c = _new("FIN", 7)
	var w = c.world
	var e = c.sim.europe
	c.sim.events.rise(e.RISING, "fin_central", {"rifles": 1})
	w.open_war(e.RISING, "GBR")
	for a in w.armies_in("fin_central"):
		c.sim.dissolve(a)
	check(c.sim.events.landing("GBR", "fin_central", {"rifles": 3}), "the British land")
	eq(w.regions["fin_central"]["owner"], "FIN", "and the town is Finnish again")

func test_the_staff_frees_its_own_country_first() -> void:
	var c = _new("LVA", 4)
	var e = c.sim.europe
	c.sim.events.ensure_movement(e.GREY)
	c.world.set_owner(c.world.factions["LVA"]["capital"], e.GREY)
	e.of()["fell"] = 1
	e.of()["blow"] = {"region": "esp_andalusia", "due": c.world.turn + 2, "home": false, "seen": true}
	check(e.main() in c.world.regions[c.world.factions["LVA"]["capital"]]["neighbors"], "the allies gather next door")

func test_an_occupied_country_did_not_stand() -> void:
	var c = _new("EST", 63)
	var w = c.world
	var e = c.sim.europe
	w.open_war("RUS", "EST")
	for id in c.sim.outcome.home("EST"):
		w.set_owner(id, "RUS")
	w.turn = int(c.sim.outcome.aim("EST")["until"])
	e.of()["fell"] = 2
	e.verdict()
	eq(e.of()["ending"], "fallen", "Europe stands, Estonia does not")

func test_a_truce_stops_the_weeks_of_hope() -> void:
	var c = _new("LTU", 21)
	var w = c.world
	var e = c.sim.europe
	w.open_war("RUS", "LTU")
	for id in c.sim.outcome.home("LTU"):
		w.set_owner(id, "RUS")
	e.end_turn()
	eq(int(e.of()["fell"]), 1, "a week of war counts")
	w.make_peace("RUS", "LTU")
	e.end_turn()
	eq(int(e.of()["fell"]), 1, "a week of truce does not")

func test_the_alliance_begins_whole() -> void:
	for f in ["NOR", "POL"]:
		var c = _new(f, 3)
		eq(c.sim.europe.taken(), [], "no strangers in the alliance before the first strike")
		eq(c.world.regions["nor_north"]["owner"], "NOR")
		check(not c.world.at_war("grey", "NOR"), "and no war")

func test_the_town_does_not_rise_during_the_talks() -> void:
	var c = _new("POL", 5)
	var w = c.world
	var e = c.sim.europe
	w.turn += e.RISE_WEEK + 1
	w.scheduled.append({"id": "ea_guard", "turn": w.turn + 3})
	e._hotbed()
	check(not e.of()["risen"], "the agreement holds")
	w.scheduled.clear()
	e._hotbed()
	check(e.of()["risen"], "and then it does not")

func test_generals_have_names_of_their_country() -> void:
	var c = _new("NLD", 5)
	for f in c.sim.europe.countries():
		var names: Dictionary = c.sim.europe.surnames(f)
		check(names.size() >= 6, f)
		var g: Dictionary = c.sim.nation._fictional(f)
		eq(g["name_ru"], names.get(g["name"]), f)
	eq(c.sim.europe.surnames(c.sim.europe.RISING), c.sim.europe.surnames("NLD"), "the rebels are from the same country")
	check(c.sim.europe.surnames("NLD").has("De Vries"), "a name of two words")

func test_the_first_strike_goes_on_fighting() -> void:
	for f in ["LUX", "DNK", "LTU"]:
		var c = _new(f, 66)
		var w = c.world
		var e = c.sim.europe
		var id: String = e.place("GATE")
		w.turn += 17
		e.of()["act"] = 2
		w.add_army(f, id, {"rifles": 30})
		e._strike({"region": id, "home": true, "seen": true})
		check(w.armies_of(e.GREY).size() > 0, f + ": they are ashore")
		c.sim._victory_world()
		check(w.factions[e.GREY]["alive"] and w.at_war(e.GREY, f), f + ": and the war goes on without land of their own")
		check(not w.log.any(func(n): return str(n.get("kind", "")) == "defeat"), f + ": nobody writes that they are wiped off the map")

func test_the_last_page_counts_the_enemy() -> void:
	var c = _new("NOR", 77)
	var w = c.world
	var e = c.sim.europe
	e._standing_front()
	check(float(w.factions["RUS"]["losses"]["infantry"]) > 0.0, "men die in Ukraine")
	eq(float(e.enemy_losses().get("infantry", 0.0)), 0.0, "but not in this war")
	c.sim.machines._lost_men("RUS", 100, 0)
	c.sim.machines._lost_men("BLR", 20, 0)
	e.of()["ending"] = "stood"
	w.player_events.clear()
	c.sim.outcome.check("NOR")
	eq(float(c.sim.outcome.aim("NOR")["card"]["theirs"]["infantry"]), 120.0, "the page has the enemy's losses")

func test_a_country_that_began_in_peace_counts_later_enemies() -> void:
	var c = Campaign.new()
	c.new_game("res://data", CRISIS, 1, "ESP")
	c.world.open_war("MAR", "ESP")
	c.sim.outcome.check("ESP")
	eq(c.sim.outcome.aim("ESP")["met"], ["MAR"])

func test_sea_news_comes_from_the_sea() -> void:
	var c = _new("DEU")
	check(c.world.seaside("deu_hamburg"), "Hamburg has a sea port")
	for r in c.world.RIVER_PORTS:
		check(c.world.regions.has(r) and not c.world.seaside(r), r + " is far from the sea")

func test_a_photograph_waits_before_it_is_seen_again() -> void:
	var c = _new("DEU")
	var ev = c.sim.events
	var a: Dictionary = ev.events["ea_captain"]
	var b: Dictionary = ev.events["ed_hot_good"]
	eq(a["image"], b["image"], "two events with one photograph")
	c.world.turn = 10
	c.world.events_done["ea_captain"] = 9
	check(ev.photo_again(b, "DEU"), "a week later it waits")
	check(not ev.photo_again(a, "DEU"), "an event does not wait for itself")
	check(not ev.photo_again(b, "FRA"), "other countries do not read the player's news")
	c.world.turn = 9 + ev.PHOTO_AGAIN
	check(not ev.photo_again(b, "DEU"), "then it may come")

func test_a_round_up_grows_out_of_the_story() -> void:
	for who in ["LUX", "ALB", "POL"]:
		var c = Campaign.new()
		c.new_game("res://data", "world2026/scenario_crisis2027.json", 3, who, "", "europe")
		c.tactical_battles = true
		var eu = c.sim.europe
		eu.of()["hot"] = 60.0
		c.world.turn += 6
		check(eu.hunt().is_empty(), "a quiet country has no reason")
		c.world.events_done["ea_hot"] = 1
		c.world.scheduled.clear()
		c.world.player_events.clear()
		var b: Dictionary = eu.hunt()
		check(not b.is_empty(), "%s: the town is restless" % who)
		check(int(b["why"]) < 3, "nobody has seen the men without insignia")
		check(eu.hunt().is_empty(), "not two in a row")
		check(c._is_tactical(b), "for the player")
		eq(b["order"]["type"], "raid")
		check(not "{" in eu.hunt_text(int(b["why"])), eu.hunt_text(int(b["why"])))
		c.world.pending_battles = [b]
		c._sync_phase()
		var hot: float = eu.of()["hot"]
		var t: int = c.world.turn
		check(c.submit_result(b["region"], {"outcome": "won", "men_left": {"BLUE": 25, "RED": 0}, "men_start": {"BLUE": 30, "RED": 15}}), "fought")
		eq(c.world.turn, t + 1, "the week is over")
		check(float(eu.of()["hot"]) < hot, "the rebels lose support")
		check(not c.sim.showdown.last["news"].is_empty(), "the card says what it changed")
		# Every reason is used once.
		var seen := [int(b["why"])]
		c.world.events_done["eb_rails"] = 1
		for i in 12:
			c.world.turn += 8
			c.world.scheduled.clear()
			c.world.player_events.clear()
			eu.of()["act"] = 2
			var x: Dictionary = eu.hunt()
			if not x.is_empty():
				check(not int(x["why"]) in seen, "again the same")
				seen.append(int(x["why"]))
		check(seen.size() <= 6 and seen.any(func(i): return i >= 3), "%s" % [seen])

func test_the_great_war_has_small_battles_too() -> void:
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", 3, "LUX", "", "europe")
	c.tactical_battles = true
	var eu = c.sim.europe
	eu.of()["act"] = 3
	eu.of()["hot"] = 0.0
	c.world.turn = 30
	c.world.scheduled.clear()
	c.world.player_events.clear()
	check(eu._war_spots().keys() == [6, 7], "scouts at the gate need nothing else")
	eu.of()["blows"] = [{"region": "ltu_lithuania", "t": 27, "home": false, "ids": [], "power": 10.0, "through": false, "beaten": true}]
	eq(eu._war_spots().get(8, ""), "ltu_lithuania", "stragglers of a beaten attack")
	check(not eu._war_spots().has(10), "nothing to raid there")
	c.world.turn = 27 + eu.HUNT_BLOW + 1
	check(not eu._war_spots().has(8), "by now they are caught")
	for f in eu.members():
		c.world.open_war("RUS", f)
	var owner: String = c.world.regions["ltu_lithuania"]["owner"]
	c.world.set_owner("ltu_lithuania", "RUS")
	check(not [8, 10, 11, 12].any(func(i): return eu._war_spots().has(i)), "a district the enemy has left empty has nobody to raid")
	c.world.set_owner("ltu_lithuania", owner)
	var foe: String = c.world.add_army("RUS", "ltu_lithuania", {"rifles": 4})
	eq(eu._war_spots().get(12, ""), "ltu_lithuania", "the ally needs help")
	eu.of()["hunts"] = [6, 7]
	var kinds := {}
	for i in 3:
		c.world.turn += eu.HUNT_WAR
		var b: Dictionary = eu.hunt()
		check(not b.is_empty(), "every few weeks")
		if b.is_empty():
			return
		var kind: String = b["as"]
		kinds[int(b["why"])] = true
		check(c._is_tactical(b), "for the player")
		eq(b["order"]["type"], kind)
		check(not "{" in eu.hunt_text(int(b["why"])) and not "{" in eu.hunt_stake(int(b["why"])), "words")
		if kind == "raid":
			eq(b["order"]["enemy"], eu.HUNT_CAMP[int(b["why"])])
		else:
			check("ammo_truck" in b["order"]["enemy"], "a convoy")
		var a: Dictionary = c.world.armies[foe]
		a["org"] = 0.9
		a["sup"] = 1.0
		check(eu.hunted(b, false) != "", "a line for the card")
		eq(float(a["org"]), 0.9, "a failure changes nothing for them")
		check(eu.hunted(b, true, 0.5) != "", "a line for the card")
		check(is_equal_approx(float(a["org"]), 0.9 - eu.HUNT_ORDER / 2) if kind == "raid" else is_equal_approx(float(a["sup"]), 1.0 - eu.HUNT_SUPPLY / 2), "half the effect without the player")
	eq(kinds.size(), 3, "never the same twice")
	eu.of()["foiled"] = false
	var whole: float = eu.strength(true)
	eu.of()["foiled"] = 0.5
	check(is_equal_approx(eu.strength(true), whole * (1.0 + eu.FOILED) / 2.0), "half the effect here as well")

func test_the_story_of_the_town_always_begins() -> void:
	for i in 8:
		var c = Campaign.new()
		c.new_game("res://data", "world2026/scenario_crisis2027.json", 3 + i, "LUX", "", "europe")
		for t in 4:
			c.step([])
			for p in c.world.player_events.duplicate():
				c.sim.events.choose(str(p["id"]), 0)
		check(c.world.events_done.has("ea_hot"), "game %d, week %d" % [3 + i, c.world.turn])

func test_ships_do_not_land_where_there_is_no_sea() -> void:
	for f in ["DEU", "POL", "HRV", "FRA", "ITA"]:
		var c = _new(f, 4)
		var w = c.world
		var e = c.sim.europe
		e.of()["act"] = 3
		for home in [true, false]:
			for id in e._targets(home):
				check(w.seaside(id) or e.way_to(id) == "land", "%s: %s is on the coast or on the border" % [f, id])
		for n in 40:
			var id: String = e._pick(n % 2 == 0, n)
			check(not id in w.RIVER_PORTS or e.way_to(id) == "land", "%s: no blow from the sea at %s" % [f, id])

func test_a_fleet_needs_a_harbour_on_the_same_sea() -> void:
	var c = _new("POL", 4)
	var w = c.world
	var e = c.sim.europe
	eq([e.reached("swe_skane"), e.reached("bgr_varna"), e.reached("esp_galicia"), e.reached("deu_berlin")], [true, true, true, false])
	for id in ["rus_petersburg", "rus_kaliningrad"]:
		w.set_owner(id, "POL")
	check(not e.reached("swe_skane"), "the Baltic is closed")
	check(e.reached("esp_galicia"), "the ocean is not")

func test_russia_and_its_enemies_land_only_on_a_coast() -> void:
	var c = _new("DEU", 4)
	var w = c.world
	c.sim.europe._war()
	w.op_last.clear()
	var op: Dictionary = c.sim.ops.data_op("op_landing")
	for f in ["RUS", "GBR"]:
		w.factions[f]["stock"]["supply"] = 9999.0
		w.factions[f]["stock"]["manpower"] = 9999.0
		var ts: Array = c.sim.ops.data_targets(op, f)
		check(not ts.is_empty(), f + " can land somewhere")
		check(ts.all(func(id): return w.seaside(id)), f + ": only on a coast")

func test_help_for_a_town_far_from_the_sea_goes_through_a_port() -> void:
	var c = _new("DEU", 4)
	var w = c.world
	var e = c.sim.europe
	var a: String = w.add_army("GBR", "gbr_london", {"rifles": 4})
	w.factions["GBR"]["stock"]["supply"] = 9999.0
	check(not c.sim.can_sail(a, "deu_berlin")["ok"], "no ships in Berlin")
	check(c.sim.can_sail(a, "deu_hamburg")["ok"], "but in Hamburg")
	var quay: Array = e._quay({"gbr_london": [0.0, ""]}, "deu_berlin", "GBR")
	eq(quay[0], "gbr_london")
	check(w.seaside(quay[1]) and w.roads(quay[1], "GBR").has("deu_berlin"), "to a port, then by road")

func test_a_country_without_a_sea_is_told_the_truth() -> void:
	var c = _new("CZE", 4)
	var w = c.world
	var e = c.sim.europe
	e.of()["act"] = 3
	e._war()
	e._strike({"region": "cze_moravia", "home": true, "seen": true})
	check(w.log.any(func(n): return str(n.get("kind", "")) == "landing" and ("airborne" in str(n["text"]) or "воздушный" in str(n["text"]))), "troops come by air")

func test_a_small_country_raises_an_army_again() -> void:
	var c = _new("MNE", 4)
	var w = c.world
	c.sim.europe.of()["act"] = 3
	c.sim.europe._war()
	for a in w.armies_of("MNE"):
		w.armies.erase(a["id"])
	w.factions["MNE"]["stock"]["supply"] = 400.0
	w.factions["MNE"]["stock"]["manpower"] = 700.0
	check(c.advisor_orders().any(func(o): return o["kind"] == "recruit"), "the staff calls up men")

func test_allies_free_a_town_together() -> void:
	var c = _new("MNE", 4)
	var w = c.world
	var id := "mne_montenegro"
	c.sim.europe.of()["act"] = 3
	c.sim.europe._war()
	for a in w.armies_in(id):
		w.armies.erase(a["id"])
	w.regions[id]["owner"] = "RUS"
	var first: String = w.add_army("HRV", id, {"rifles": 12, "tank": 2})
	c.sim.capture()
	if w.regions[id]["owner"] == "RUS":          # the siege has begun: next week another ally is the strongest there
		w.armies.erase(first)
		w.add_army("BGR", id, {"rifles": 14, "tank": 2})
		w.regions[id]["siege_left"] = 0
		c.sim.capture()
	eq(w.regions[id]["owner"], "MNE")

func test_a_country_has_news_of_its_own() -> void:
	## An event may name the kinds of countries it belongs to, and the codes of single countries.
	var own := func(c) -> Array:
		var out := []
		for id in c.sim.events.events:
			for x in c.sim.events.events[id].get("when", []):
				if x.has("type") and c.sim.europe.condition(x):
					out.append(id)
		out.sort()
		return out
	var deu: Array = own.call(_new("DEU"))
	var pol: Array = own.call(_new("POL"))
	var ltu: Array = own.call(_new("LTU"))
	var gbr: Array = own.call(_new("GBR"))
	var cze: Array = own.call(_new("CZE"))
	check("ea_deu_bunkers" in deu and "ea_road" in deu, "Germany: news of the rear and of its own")
	check("ea_pol_rails" in pol and "ea_ditch" in pol, "Poland: news of the border and of its own")
	for id in ltu + gbr + cze:
		check(not "_deu_" in id and not "_pol_" in id, id + " belongs to one country")
	for pair in [[ltu, gbr], [gbr, cze], [cze, ltu], [deu, pol]]:
		check(not pair[0].any(func(id): return id in pair[1]), "different kinds of countries have no such news in common")
	for list in [ltu, gbr, cze]:
		check(list.size() >= 6, "at least six events of its kind")

func test_a_general_has_a_name_of_his_people() -> void:
	## "Rojhelat: general Taylor", in Latin letters on a Russian screen; the Bread Committees of France had a Yilmaz.
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", 3, "DEU")
	var was: String = Tx.lang
	Tx.lang = "ru"
	for x in [["kurd_iran", "IRN"], ["committees", "FRA"], ["patrols", "DEU"], ["corsica", "FRA"], ["rebels_fra", "FRA"], ["sep_rus_pol", "POL"]]:
		if not c.world.factions.has(x[0]):
			c.world.factions[x[0]] = {"name": x[0], "stock": {}, "alive": true}
		var g: Dictionary = c.sim.nation._fictional(x[0])
		var Names = preload("res://core/gc_names.gd")
		check(Names.surnames(x[1]).has(g["name"]), "%s: %s" % [x[0], g["name"]])
	var a: Dictionary = c.world.armies_of("patrols")[0] if not c.world.armies_of("patrols").is_empty() else {}
	check(not a.is_empty(), "somebody has risen")
	for i in 60:
		if c.world.log.any(func(e): return e["kind"] == "general"):
			break
		a.erase("general")
		c.sim.nation.assign_generals("patrols")
		c.sim.nation.on_army_destroyed(a)
	var told: Array = c.world.log.filter(func(e): return e["kind"] == "general")
	check(not told.is_empty() and RegEx.create_from_string("[A-Za-z]").search(str(told[0]["text"])) == null, str(told))
	Tx.lang = was

func test_a_rising_has_a_name_before_it_rises() -> void:
	## Lyon, week 6: the card after a raid on a cache said "Lyon · eu_rising".
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", 3, "FRA", "", "europe")
	check(not c.world.factions.has("eu_rising"), "nobody has risen yet")
	var was: String = Tx.lang
	for l in ["ru", "en", "es", "uk"]:
		Tx.lang = l
		check(not "_" in c.world._fname("eu_rising"), "%s: %s" % [l, c.world._fname("eu_rising")])
	Tx.lang = was
