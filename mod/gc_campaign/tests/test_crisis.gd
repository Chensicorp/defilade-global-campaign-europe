extends "res://tests/gc_test.gd"
## The 2027 crisis: events with decisions, flags, chains, risings, landings, special operations.

const Campaign := preload("res://core/gc_campaign.gd")

func crisis(seed := 3, player := "FRA") -> Object:
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", seed, player)
	return c

func test_crisis_opens_in_july_2027_with_hotspots() -> void:
	var c = crisis()
	var w = c.world
	eq(w.date_key(), "2027-07", "the campaign starts in July 2027")
	check(w.flags.has("us_out_of_nato"), "the American line raises its flags")
	check(w.factions.has("bd_levant") and w.factions["bd_levant"]["alive"], "the extremist network is a side")
	eq(w.regions["syr_east"]["owner"], "bd_levant", "it holds eastern Syria")
	check(w.at_war("bd_levant", "SYR"), "at war with the country it rose in")
	eq(w.at_war("bd_levant", "DEU"), false, "but not with the rest")
	check(w.hotspots.size() >= 100, "over a hundred hotspots")
	var countries := {}
	for h in w.hotspots:
		countries[h["country"]] = true
	check(countries.size() >= 55, "a hotspot in nearly every country: %d" % countries.size())
	check(w.factions["FIN"]["alliance"] == "SHIELD", "the Eastern Shield exists")
	check(int(w.regions["fra_paris"].get("unrest", 0)) > 0, "Paris riots")
	check(w.at_war("RUS", "UKR"), "the war in Ukraine goes on")
	check(not c.sim.events.events.is_empty(), "events are loaded")
	var ok := true
	for t in 12:
		c.step([])
		if c.phase == c.Phase.BATTLES:
			c.auto_resolve_pending()
	check(w.turn == 13, "the crisis runs for three months")

func test_event_effects_flags_and_chain() -> void:
	var c = crisis()
	var w = c.world
	var ev = c.sim.events
	ev.events["t_main"] = {"id": "t_main", "country": "DEU", "region": "deu_berlin", "title": "t", "chance": 1.0,
		"from": "2027-01", "to": "2030-12", "when": [{"owner": "HERE", "is": "THIS"}],
		"options": [{"text": "a", "ai": 1, "effects": [{"do": "flag", "set": "t_flag"}, {"do": "stat", "stat": "stability", "of": "THIS", "add": -5},
			{"do": "event", "id": "t_next", "in": 2}]}]}
	ev.events["t_next"] = {"id": "t_next", "country": "DEU", "region": "deu_berlin", "title": "t2", "chain_only": true,
		"when": [{"flag": "t_flag"}], "options": [{"text": "b", "ai": 1, "effects": [{"do": "infra", "region": "HERE", "add": -1}]}]}
	for id in ev.events:            # the only German event that can come: one country gets one a week
		if str(ev.events[id].get("country", "")) == "DEU" and not str(id).begins_with("t_"):
			w.events_done[id] = 0
	var stab := float(w.factions["DEU"]["stability"])
	var infra := int(w.regions["deu_berlin"]["infra"])
	ev.end_turn()
	check(w.events_done.has("t_main") and w.flags.has("t_flag"), "the event fired and raised its flag")
	check(float(w.factions["DEU"]["stability"]) < stab, "stability fell")
	eq(w.events_done.has("t_next"), false, "the chain waits")
	w.turn += 2
	ev.end_turn()
	check(w.events_done.has("t_next"), "the chained event fired on time")
	eq(int(w.regions["deu_berlin"]["infra"]), infra - 1, "and applied its effect")

func test_player_event_waits_then_defaults() -> void:
	var c = crisis()
	var w = c.world
	var ev = c.sim.events
	ev.events["t_p"] = {"id": "t_p", "country": "FRA", "region": null, "title": "p", "chance": 1.0,
		"options": [{"text": "low", "ai": 1, "effects": [{"do": "flag", "set": "low"}]},
			{"text": "high", "ai": 5, "effects": [{"do": "flag", "set": "high"}]}]}
	ev.fire(ev.events["t_p"], "FRA", "")
	eq(w.player_events.size(), 1, "the player's event waits for a decision")
	ev.resolve_waiting()
	check(w.flags.has("high") and w.player_events.is_empty(), "unanswered: the highest AI weight is taken")

func test_rising_creates_a_side_that_can_be_beaten() -> void:
	var c = crisis()
	var w = c.world
	check(c.sim.events.rise("test_rebels", "esp_madrid", {"rifles": 3}), "a rising")
	eq(w.regions["esp_madrid"]["owner"], "test_rebels", "the region goes over")
	eq(w.regions["esp_madrid"]["core"], "ESP", "but stays Spanish at heart")
	eq(c.sim.events.rise("x", "lux_luxembourg", {"rifles": 3}), false, "never a country's last region")
	check(w.at_war("test_rebels", "ESP"), "the movement fights Spain")
	eq(w.at_war("test_rebels", "FRA"), false, "Spain's allies stay out")
	var fd: Dictionary = w.factions["test_rebels"]
	check(fd["color"] != "" and fd["capital"] == "esp_madrid" and fd["ai"], "a new side with colour, capital and AI")
	check(float(w.regions["esp_madrid"]["fort"]) >= 2.0, "a rising digs in")
	eq(w.armies_in("esp_madrid", "ESP").size(), 0, "Spanish troops fall back")

func test_landing_and_sea_landing_order() -> void:
	var c = crisis(3, "TUR")
	var w = c.world
	w.declare_war("TUR", "GRC")
	var aid: String = w.add_army("TUR", "tur_izmir", {"rifles": 6, "tank": 2})
	w.armies[aid]["org"] = 1.0
	w.factions["TUR"]["stock"]["supply"] = 3000.0
	check(c.sim.can_land(aid, "grc_crete")["ok"], "Turkey may land on Crete: " + str(c.sim.can_land(aid, "grc_crete")["text"]))
	eq(c.sim.can_land(aid, "egy_cairo")["ok"], false, "not on a coast it is not at war with")
	check(c.sim.order_land(aid, "grc_crete"), "landing ordered")
	c.sim.movement()
	eq(w.armies[aid]["region"], "grc_crete", "the army is ashore")
	check(c.sim.events.landing("RUS", "est_estonia", {"rifles": 3}), "a scripted landing")
	check(w.at_war("RUS", "EST") and w.at_war("RUS", "FIN"), "a landing is an attack: the victim's alliance joins")

func test_special_operations() -> void:
	var c = crisis(5, "RUS")
	var w = c.world
	var o = c.sim.ops
	w.factions["RUS"]["stock"]["supply"] = 5000.0
	w.factions["RUS"]["stock"]["manpower"] = 500.0
	var stab := float(w.factions["MDA"]["stability"])
	var r: Dictionary = o.run("RUS", "disinfo", "MDA")
	check(r["ok"], "disinformation runs")
	check(float(w.factions["MDA"]["stability"]) < stab, "and shakes the target")
	eq(o.can_run("RUS", "sabotage", "MDA")["ok"], false, "agents need time between operations")
	w.turn += o.COOLDOWN
	r = o.run("RUS", "unmarked", "GEO") if o.can_run("RUS", "unmarked", "GEO")["ok"] else o.run("RUS", "unmarked", "KAZ")
	check(r["ok"], "unmarked soldiers: " + str(r["text"]))
	var seps := 0
	for f in w.factions:
		if str(w.factions[f].get("sponsor", "")) == "RUS" and not w.regions_of(f).is_empty():
			seps += 1
	check(seps >= 1, "a separatist republic backed by Russia appears")
	w.factions["FRA"]["stability"] = 5.0
	for i in 60:
		o._unrest()
	var riots := 0
	for id in w.regions_of("FRA"):
		riots += 1 if int(w.regions[id].get("unrest", 0)) > 0 else 0
	check(riots > 0 or w.factions.has("rebels_fra"), "a collapsing France riots and rises")

func test_crisis_save_round_trip() -> void:
	var c = crisis()
	c.step([])
	var d: Dictionary = c.world.to_dict()
	var c2 = Campaign.new()
	c2.world = load("res://core/gc_world.gd").new()
	c2.world.from_dict(JSON.parse_string(JSON.stringify(d)))
	eq(c2.world.date_key(), c.world.date_key(), "date survives a save")
	eq(c2.world.events_dir, "crisis2027", "events folder survives")
	check(c2.world.flags.has("us_out_of_nato") and c2.world.factions.has("bd_levant"), "flags and movements survive")
	eq(c2.world.hotspots.size(), c.world.hotspots.size(), "hotspots survive")

func test_scenario_operations() -> void:
	var c = crisis(4, "POL")
	var w = c.world
	var o = c.sim.ops
	check(o.data_ops().size() >= 10, "operations are loaded")
	w.factions["POL"]["stock"]["supply"] = 5000.0
	w.factions["POL"]["stock"]["manpower"] = 500.0
	var ran := 0
	for op in o.data_ops():
		var t: Array = o.data_targets(op, "POL")
		if not t.is_empty() and o.run_data(str(op["id"]), "POL", t[0])["ok"]:
			ran += 1
	check(ran >= 2, "Poland can run operations: %d" % ran)

func test_generic_event_picks_a_country() -> void:
	var c = crisis()
	var w = c.world
	var ev = c.sim.events
	ev.events["t_any"] = {"id": "t_any", "country": "ANY", "region": "CAPITAL", "pool": ["DEU", "ITA"], "repeat": 4,
		"title": "any", "chance": 1.0, "when": [], "options": [{"text": "a", "ai": 1, "effects": [{"do": "unrest", "region": "HERE", "turns": 3}]}]}
	w.regions["deu_berlin"]["unrest"] = 0
	w.regions["ita_rome"]["unrest"] = 0
	ev._generic(ev.events["t_any"])
	check(int(w.regions["deu_berlin"].get("unrest", 0)) > 0 or int(w.regions["ita_rome"].get("unrest", 0)) > 0, "a capital of the pool riots")
	eq(w.events_done.has("t_any"), false, "generic events repeat")
	# The player reads the same page once.
	ev.events["t_any"]["pool"] = ["FRA"]
	var seen := [0]
	for t in 40:
		w.turn += 1
		var before = w.event_last.get("t_any|FRA")
		ev._generic(ev.events["t_any"])
		seen[0] += int(w.event_last.get("t_any|FRA") != before)
	eq(seen[0], 1, "once to the player")

func test_who_laid_down_arms_gives_the_town_back() -> void:
	## "The committees handed in their weapons and returned the city to the government", and they held Marseille for ever, behind an armistice.
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", 2, "FRA")
	var w = c.world
	var ev = c.sim.events
	if w.regions["fra_marseille"]["owner"] != "committees":
		ev.rise("committees", "fra_marseille", {"rifles": 5})
	ev.rise("committees", "fra_nord", {"rifles": 5})
	var flour: Dictionary = ev.events["u_marseille"]["options"][0]["outcomes"][0]
	ev.apply_effects(flour["effects"], "FRA", "fra_marseille")
	eq(w.regions["fra_marseille"]["owner"], "FRA", "Marseille is ours")
	eq(w.armies_in("fra_marseille", "committees"), [], "nobody armed is left there")
	eq(w.regions["fra_nord"]["owner"], "committees", "the north made no such promise")
	ev.apply_effects(ev.events["fr_hall"]["options"][0]["outcomes"][0]["effects"], "FRA", "fra_paris")
	eq(w.regions["fra_nord"]["owner"], "FRA", "the constitution brings back the rest")
	check(not w.factions["committees"]["alive"] and not ev.will_return("committees"), "and that is the end of them")

func test_a_band_at_home_does_not_come_back_for_ever() -> void:
	## Reported on 1.1.0: the Iron Watch "somehow returned" to Germany and no army could beat it.
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", 5, "DEU")
	var w = c.world
	var ev = c.sim.events
	if not w.factions.has("patrols") or w.regions_of("patrols").is_empty():
		check(ev.rise("patrols", "deu_berlin", {"rifles": 4}), "they rise in Berlin")
	check(ev.home_rebels("patrols"), "a band in the player's own country")
	var r: String = w.regions_of("patrols")[0]
	var guard: float = c.sim.militia_power(r)
	w.factions["DEU"]["ai"] = true
	check(c.sim.militia_power(r) > 1.9 * guard, "the town stands up for it by half")
	w.factions["DEU"]["ai"] = false
	w.factions["patrols"]["stock"] = {"supply": 5000.0, "manpower": 5000.0}
	for i in 5:
		for o in c.ai.recruit_orders("patrols"):
			c.sim.recruit("patrols", o["region"], o["units"])
	check(ev.room_for_men("patrols") < 10.0, "a small band finds men")
	check(ev.room_for_men("patrols") > -1.0, "but captured stores do not make a corps of it")
	w.add_army("patrols", r, {"rifles": 60})
	eq(c.ai.recruit_orders("patrols"), [], "a big one has all it will find")
	var told := []
	for life in 2:
		ev._underground()            # seen alive this week
		for a in w.armies_of("patrols"):
			w.armies.erase(a["id"])
		for x in w.regions_of("patrols"):
			w.set_owner(x, "DEU")
		c.sim._victory_world()
		told.append(str(w.log[-1]["text"]))
		w.turn += 10
		for i in 400:
			ev._underground()
			if w.factions["patrols"]["alive"]:
				break
		eq(w.factions["patrols"]["alive"], life == 0, "beaten %d times" % (life + 1))
	check(told[0] != told[1], "the player is told whether they may return: %s" % str(told))
	w.factions["patrols"]["lives"] = 1      # a save of 1.1.0 where they have returned twice already
	check(not ev.will_return("patrols"), "an older save is spared the third return")

func test_a_beaten_movement_lays_down_its_arms_to_the_player() -> void:
	## Reported on 1.0.0: Germany beat the Iron Watch in Berlin every week for years and never got the city.
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", 5, "DEU")
	var w = c.world
	for r in w.regions_of("patrols") if w.factions.has("patrols") else []:
		w.set_owner(r, "DEU")
	for a in w.armies_of("patrols") if w.factions.has("patrols") else []:
		w.armies.erase(a["id"])
	check(c.sim.events.rise("patrols", "deu_berlin", {"rifles": 30, "mg": 9, "at": 9}), "they rise in Berlin")
	var ours: String = w.add_army("DEU", "deu_berlin", {"rifles": 60, "tank": 40, "ifv": 40, "artillery": 20})
	var band: String = w.armies_of("patrols")[0]["id"]
	for i in 3:
		check(w.armies.has(band), "still there after %d lost battles" % i)
		c.sim.apply_battle({"region": "deu_berlin", "attacker": "DEU", "defender": "patrols", "attackers": [ours], "defenders": [band],
			"winner": "DEU", "attacker_loss": 0.01, "defender_loss": 0.1, "season": "summer", "terrain": "urban"})
	check(not w.armies.has(band), "the third lost battle ends it")
	for i in 12:
		if w.regions["deu_berlin"]["owner"] == "DEU":
			break
		c.sim.capture()
	eq(w.regions["deu_berlin"]["owner"], "DEU", "and the city is ours")
	check(not w.regions["deu_berlin"].has("stands"), "the count is gone with them")
