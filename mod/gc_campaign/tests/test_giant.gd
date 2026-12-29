extends "res://tests/gc_test.gd"
## The fall of the giant (gc_giant): Russia cracks as it is beaten, the front decides how its master loses power, and Kyiv lost is a defeat.

const Campaign := preload("res://core/gc_campaign.gd")

func _new(player := "UKR", seed := 3):
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", seed, player)
	kept.append(c)
	return c

func _g(c) -> Dictionary:
	return c.world.factions["RUS"]["giant"]

func _free(c, share: float) -> void:
	## Ukraine takes back this share of its lost land.
	for id in c.sim.outcome.home("UKR"):
		if c.sim.giant.back() < share and c.world.regions[id]["owner"] == "RUS":
			c.world.set_owner(id, "UKR")

func _at(c, strain: float) -> void:
	_g(c)["strain"] = 0.0
	_g(c)["stage"] = 0
	c.sim.giant._strain(strain)

func _read(c) -> void:
	for p in c.world.player_events.duplicate():
		if str(p["id"]).begins_with("gf_"):
			c.sim.events.choose(p["id"], 0)

func test_only_in_the_campaign_for_ukraine() -> void:
	for who in ["RUS", "POL"]:
		var c = _new(who)
		check(not c.sim.giant.on(), who)
		check(not c.world.factions["RUS"].has("giant"), who)
		for x in [{"giant": "stage", "op": ">=", "value": 0}, {"fate": "none"}, {"near": "ukr_kyiv", "not": true}]:
			check(not c.sim.events.condition(x, who, "ukr_kyiv"), "%s %s" % [who, x])
		check(not c.sim.giant.muted("p_russia_coup"), "the old events live on elsewhere")
	check(_new().sim.giant.on())

func test_the_front_presses() -> void:
	var c = _new()
	var G = c.sim.giant
	var was: float = G.pressure()
	check(was < 25.0, "Russia holds at the start: %.0f" % was)
	eq(G.risings(), 0, "the risings of before the war do not count")
	_free(c, 0.5)
	check(G.pressure() > was + 20.0, "land taken back presses")
	var land: float = G.pressure()
	c.world.set_owner("rus_belgorod", "UKR")
	check(G.pressure() > land, "so does Russian land")
	c = _new()
	c.world.factions["RUS"]["losses"] = {"infantry": 1e6}
	c.sim.outcome.aim("UKR")["fights"] = {"decisive": 50}
	check(c.sim.giant.pressure() < 65.0, "a passive defence alone does not split Russia: %.0f" % c.sim.giant.pressure())

func test_stages_go_up_and_down() -> void:
	var c = _new()
	_at(c, 46.0)
	eq(c.sim.giant.stage(), 2)
	c.sim.giant._strain(-3.0)
	eq(c.sim.giant.stage(), 2, "a stage does not flicker")
	c.sim.giant._strain(-9.0)
	eq(c.sim.giant.stage(), 1)
	c.sim.events.effect({"do": "giant", "add": 50}, "UKR", "ukr_kyiv")
	check(float(_g(c)["strain"]) <= 34.1, "events do not run ahead of the front")
	_at(c, 0.0)
	c.sim.events.effect({"do": "giant", "add": 50}, "UKR", "ukr_kyiv")
	check(is_equal_approx(float(_g(c)["strain"]), 6.0), "an event moves only a little")

func test_the_choice_follows_the_front() -> void:
	# [strain, land back, new risings, flags, last week, fate]
	for x in [[90.0, 0.95, 0, [], false, "abdication"], [90.0, 0.5, 7, [], false, "civil_war"], [90.0, 0.5, 3, ["mem_regions"], false, "civil_war"], [90.0, 0.5, 2, [], false, "treaty"],
			[90.0, 0.7, 0, ["mem_plot"], false, "palace"], [90.0, 0.7, 3, ["mem_regions"], false, "civil_war"], [90.0, 0.7, 0, ["mem_regions"], false, "abdication"], [90.0, 0.7, 0, ["mem_talks"], false, "abdication"], [90.0, 0.5, 0, ["mem_plot"], false, "palace"], [90.0, 0.5, 0, ["mem_talks"], false, "treaty"], [72.0, 0.5, 0, [], true, "treaty"], [67.0, 0.5, 0, [], true, "retirement"], [50.0, 0.3, 0, [], true, "retirement"],
			[10.0, 0.0, 0, [], true, "stood"], [50.0, 0.3, 0, [], false, ""], [72.0, 0.5, 5, [], false, ""]]:
		var c = _new()
		_free(c, x[1])
		_at(c, x[0])
		for i in x[2]:
			c.sim.events.rise(c.sim.giant.RISINGS[i + 1][0], c.sim.giant.RISINGS[i + 1][1], {"rifles": 3})
		for f in x[3]:
			c.world.flags[f] = true
		var got := "accident"
		while got == "accident":          # the rare one is tried apart
			c.world.turn += 1
			got = c.sim.giant._choose(false, x[4], false)
		eq(got, x[5], str(x))

func test_blood_makes_a_plot() -> void:
	var c = _new()
	_free(c, 0.5)
	_at(c, 90.0)
	c.world.factions["RUS"]["losses"] = {"infantry": 1e6}
	eq(c.sim.giant._choose(false, false, false).replace("accident", "palace"), "palace")

func test_accident_is_rare() -> void:
	var c = _new()
	_free(c, 0.4)
	_at(c, 72.0)
	var n := 0
	for i in 2000:
		c.world.turn = i
		n += int(c.sim.giant._choose(false, false, false) == "accident")
	check(n > 2 and n < 30, "%d of 2000 weeks" % n)
	_at(c, 50.0)
	for i in 500:
		c.world.turn = i
		check(c.sim.giant._choose(false, false, false) != "accident")

func test_a_fate_ends_the_war() -> void:
	for id in ["treaty", "civil_war", "palace", "abdication", "accident", "retirement", "strike"]:
		var c = _new()
		_free(c, 0.5)
		var line: Array = c.world.regions_of("UKR")
		c.world.set_owner("rus_belgorod", "UKR")
		c.world.turn = int(c.sim.outcome.aim("UKR")["until"])
		c.sim.events.effect({"do": "fate", "id": id}, "UKR", "ukr_kyiv")
		eq(c.sim.giant.fate(), id)
		check(not c.world.at_war("UKR", "RUS"), id)
		if id == "retirement":
			eq(c.world.regions_of("UKR").size(), line.size() + 1, "the front stays where it is")
		else:
			eq(c.world.regions["rus_belgorod"]["owner"], "RUS", id)
			eq(c.world.regions["ukr_mariupol"]["owner"], "UKR", id)
			eq(c.world.regions["ukr_simferopol"]["owner"], "UKR", id)
		for a in c.world.armies.values():
			var o: String = c.world.regions[a["region"]]["owner"]
			check(o == a["faction"] or c.world.allied(o, a["faction"]) or c.world.at_war(o, a["faction"]), "%s: nobody stays on foreign land: %s" % [id, a["region"]])
		eq(c.sim.giant.risings() >= 4, id == "civil_war", id)
		_read(c)
		c.sim.outcome.check("UKR")
		check(c.sim.outcome.aim("UKR")["verdict"] in (["stood", "lost"] if id == "retirement" else ["victory", "stood"]), id)
		c.sim.events.effect({"do": "fate", "id": "palace"}, "UKR", "ukr_kyiv")
		eq(c.sim.giant.fate(), id, "one end is enough")

func test_kyiv_lost_is_a_defeat() -> void:
	var c = _new()
	check(c.sim.events.condition({"near": "ukr_kyiv", "not": true}, "UKR", "ukr_kyiv"))
	var next: String = c.world.regions["ukr_kyiv"]["neighbors"].filter(func(n): return c.world.regions[n]["owner"] == "UKR")[0]
	c.world.set_owner(next, "RUS")
	check(c.sim.events.condition({"near": "ukr_kyiv"}, "UKR", "ukr_kyiv"))
	eq(c.sim.outcome.verdict("UKR"), "", "next door is not the end")
	c.world.set_owner("ukr_kyiv", "RUS")
	c.sim.giant.end_turn()
	eq(c.sim.giant.fate(), "kyiv")
	_read(c)
	c.sim.outcome.check("UKR")
	eq(c.sim.outcome.aim("UKR")["verdict"], "defeat")

func test_a_collapse_opens_the_road_to_kyiv() -> void:
	var c = _new()
	c.world.factions["UKR"]["falls"] = 3
	c.sim.giant.end_turn()
	eq(c.sim.giant.fate(), "", "not while the front stands where it was")
	c = _new()
	c.world.factions["UKR"]["falls"] = 3
	c.world.set_owner("ukr_kramatorsk", "RUS")
	c.sim.giant.end_turn()
	eq(c.world.regions["ukr_kyiv"]["owner"], "RUS")
	eq(c.sim.giant.fate(), "kyiv")
	check(c.world.armies_in("ukr_kyiv", "UKR").is_empty())
	eq(c.sim.outcome.verdict("UKR"), "", "the page first")
	_read(c)
	eq(c.sim.outcome.aim("UKR")["verdict"], "defeat")

func _lose(c, region: String, grade := "defeat") -> void:
	c.sim.giant.fought({"attacker": "RUS", "defender": "UKR", "region": region, "grade": grade})

func test_lost_battles_open_the_road_to_kyiv() -> void:
	var c = _new()
	c.world.turn = 10
	for i in 4:
		_lose(c, "ukr_kramatorsk")
	c.sim.giant.end_turn()
	eq(c.world.regions["ukr_kramatorsk"]["owner"], "UKR", "four lost battles are not a catastrophe")
	_lose(c, "ukr_kramatorsk")
	_lose(c, "ukr_kramatorsk", "decisive")
	c.sim.giant.end_turn()
	eq(c.world.regions["ukr_kramatorsk"]["owner"], "UKR", "a great victory stops the slide")
	var was: int = c.sim.giant._road().size()
	var weeks := 0
	while c.sim.giant.fate() == "" and weeks < 72:
		weeks += 1
		c.world.turn += 1
		_lose(c, "ukr_kramatorsk")
		c.sim.giant.end_turn()
		if weeks == 8:
			eq(c.world.regions["ukr_kramatorsk"]["owner"], "RUS", "the district of the lost battles falls")
			check(c.sim.giant._road().size() < was, "and Kyiv is nearer")
			for a in c.world.armies.values():
				var o: String = c.world.regions[a["region"]]["owner"]
				check(a["faction"] != "UKR" or o != "RUS", "nobody is left behind")
	eq(c.sim.giant.fate(), "kyiv")
	check(weeks > 15, "not at once: %d" % weeks)

func test_giving_up_the_field_is_a_lost_battle() -> void:
	for how in ["withdraw", "commander"]:
		var c = _new()
		c.tactical_battles = true
		var guard := 0
		while c.world.pending_battles.is_empty() and guard < 10:
			guard += 1
			_read(c)
			c.step(c.advisor_orders())
		check(not c.world.pending_battles.is_empty(), "a battle waits")
		var b: Dictionary = c.world.pending_battles[0]
		c.sim.giant.of()["slide"] = 2.0
		c.settle(b["region"], how)
		var d: float = float(c.sim.giant.of()["slide"]) - 2.0
		if not "RUS" in [b["attacker"], b["defender"]]:
			eq(d, 0.0)
		elif how == "withdraw":
			eq(d, 1.0)
		else:
			eq(d, -0.5 if b["winner"] == "UKR" else 0.5)

func test_a_new_army_can_surrender() -> void:
	var c = _new()
	var a: Dictionary = c.world.armies_of("UKR")[0]
	a.erase("no")
	a.erase("from")
	for n in c.world.regions[a["region"]]["neighbors"]:
		c.world.set_owner(n, "RUS")
	c.sim._retreat(a, a["region"])
	check(not c.world.armies.has(a["id"]))
	eq(c.world.log[-1]["kind"], "surrender", "it has a name in the report")

func test_the_last_week_of_a_lost_war_has_its_page() -> void:
	var c = _new()
	for id in c.sim.outcome.hubs(c.world.regions_of("UKR")).filter(func(x): return x != "ukr_kyiv").slice(0, 15):
		c.world.set_owner(id, "RUS")
	c.world.turn = int(c.sim.outcome.aim("UKR")["until"])
	c.sim.giant.end_turn()
	eq(c.sim.giant.fate(), "lost")
	check(not c.sim.events.waiting("gf_lost").is_empty())
	_read(c)
	eq(c.sim.outcome.aim("UKR")["verdict"], "lost")

func test_the_verdict_waits_for_the_last_page() -> void:
	var c = _new()
	c.sim.events.events["gf_palace"] = {"id": "gf_palace", "country": "UKR", "chain_only": true, "title": "t", "text": "t", "epilogue": "common",
		"options": [{"text": "a", "epilogue": "own"}, {"text": "b"}]}
	c.sim.giant._end("palace")
	eq(c.sim.outcome.verdict("UKR"), "")
	c.sim.events.choose("gf_palace", 0)
	check(not c.sim.outcome.aim("UKR")["card"].is_empty(), "the card is ready at once")
	eq(c.sim.giant.epilogue(), "own")

func test_life_after_stood() -> void:
	var c = _new()
	c.world.turn = int(c.sim.outcome.aim("UKR")["until"]) - 1
	c.sim.giant._end("stood")
	_read(c)
	check(c.world.at_war("UKR", "RUS") and not c.sim.giant.over())
	_at(c, 60.0)
	eq(c.sim.giant._choose(false, false, false), "", "the last week does not come twice")
	c.sim.giant._end("abdication")
	eq(c.sim.giant.fate(), "abdication")

func test_russia_shakes() -> void:
	var c = _new()
	_free(c, 0.6)
	_at(c, 72.0)
	c.world.turn = 20
	c.sim.giant._shake()
	check(c.world.log.any(func(e): return e["kind"] == "mutiny"), "troops refuse")
	eq(c.sim.giant.risings(), 1, "a region rises")
	c.sim.giant._shake()
	eq(c.sim.giant.risings(), 1, "not every week")

func test_no_common_government_for_the_giant() -> void:
	## A state that breaks down or asks for peace does it through its fate.
	var c = _new()
	c.world.factions["RUS"]["stability"] = 1.0
	c.world.factions["RUS"]["war_support"] = 1.0
	c.sim.nation._crises("RUS")
	eq(int(c.world.factions["RUS"].get("falls", 0)), 0)
	check(bool(_g(c).get("riots", false)) and bool(_g(c).get("sues", false)))
	check(c.world.at_war("RUS", "UKR"))

func test_old_events_wait() -> void:
	var c = _new()
	check(c.sim.giant.muted("p_russia_coup") and c.sim.giant.muted("s_kazan"))
	check(not c.sim.giant.muted("m_ukr_offer"), "Moscow dictates its terms while it holds")
	_at(c, 50.0)
	check(c.sim.giant.muted("m_ukr_offer"), "... and not when its troops refuse to fight")
	check(not c.sim.giant.muted("p_russia_coup"))
	_g(c)["fate"] = "treaty"
	check(c.sim.giant.muted("p_russia_coup"))

func test_the_hill_is_told_while_the_front_is_there() -> void:
	var c = _new()
	var w = c.world
	var ev = c.sim.events
	var here := "ukr_kramatorsk"
	var enemy: Array = w.regions[here]["neighbors"].filter(func(n): return w.regions[n]["owner"] == "RUS")
	check(not enemy.is_empty() and ev.condition({"front": here}, "UKR", ""), "the front is at the hill")
	w.scheduled = [{"turn": w.turn, "id": "cf_truce"}]
	for r in enemy:
		w.set_owner(r, "UKR")
	check(not ev.condition({"front": here}, "UKR", ""), "the front has gone")
	ev.end_turn()
	check(not w.events_done.has("cf_truce") and w.events_done.has("cf_grechka"), "nobody is left to call a truce: the commander comes for his award")
	c = _new()
	w = c.world
	w.scheduled = [{"turn": w.turn, "id": "cf_truce"}]
	w.set_owner(here, "RUS")
	c.sim.events.end_turn()
	check(not w.events_done.has("cf_truce") and not w.events_done.has("cf_grechka"), "a lost hill brings no award")

func test_the_strike_is_offered_late() -> void:
	## A way out of the war by one decision is for those who have already broken the giant at the front.
	var c = _new()
	var ev = c.sim.events
	var when: Array = ev.events["mk_offer"]["when"]
	c.world.flags["mem_wm_guard"] = 1
	_free(c, 0.35)
	_at(c, 72.0)
	check(not ev.conditions(when, "UKR", "ukr_kyiv"), "a third of the land is too little")
	_free(c, 0.55)
	check(ev.conditions(when, "UKR", "ukr_kyiv"), "half of the land and a broken front")
	_at(c, 40.0)
	check(not ev.conditions(when, "UKR", "ukr_kyiv"), "the giant still holds")
	check(ev.conditions(ev.events["mk_eve"]["when"], "UKR", "ukr_kyiv"), "a plan signed earlier goes on")

func test_a_step_of_a_chain_waits_for_its_season() -> void:
	var c = _new()
	var w = c.world
	w.month = 1
	w.scheduled = [{"turn": w.turn, "id": "fb_wedding"}]
	c.sim.events.end_turn()
	check(not w.events_done.has("fb_wedding") and w.scheduled.size() >= 1, "nobody ploughs in January")
	w.month = 4
	c.sim.events.end_turn()
	check(w.events_done.has("fb_wedding"), "in April the tractors come")

func test_the_end_overtakes_the_pages_of_its_week() -> void:
	var c = _new()
	c.sim.events.fire(c.sim.events.events["ks_letter"], "UKR", "ukr_kyiv")
	c.sim.events.fire(c.sim.events.events["cw_field"], "UKR", "ukr_kyiv")
	c.sim.giant._end("kyiv")
	var ids: Array = c.world.player_events.map(func(p): return str(p["id"]))
	eq(ids, ["cw_field", "gf_kyiv"])

func test_a_bitter_peace_and_a_hollow_victory() -> void:
	## The two ends campaigns rarely reach: Kyiv stands and most of the country does not; the land is back and the state is not.
	var c = _new()
	var aim: Dictionary = c.sim.outcome.aim("UKR")
	for id in c.sim.outcome.home("UKR"):
		if id != "ukr_kyiv" and c.sim.outcome.have("UKR") >= int(c.sim.outcome.stand_at("UKR")):
			c.world.set_owner(id, "RUS")
	c.world.turn = int(aim["until"])
	eq(c.sim.giant._choose(false, true, false), "lost")
	c.sim.giant._end("lost")
	_read(c)
	eq(str(aim["verdict"]), "lost")
	c = _new()
	_free(c, 1.0)
	c.world.factions["UKR"]["stability"] = 5.0
	c.sim.giant._end("treaty")
	_read(c)
	eq(c.sim.giant.verdict(), "hollow")

func test_all_the_land_back_is_an_abdication() -> void:
	## Whatever was decided before: nothing is left to bargain for.
	for flag in ["", "mem_plot", "mem_regions", "mem_talks"]:
		var c = _new()
		_free(c, 1.0)
		_at(c, 50.0)
		if flag != "":
			c.world.flags[flag] = 1
		eq(c.sim.giant._choose(true, false, false), "abdication", flag)

func test_a_defeat_at_home_is_told_apart() -> void:
	## Three governments fall while the army advances: the card must not speak of victors.
	var c = _new()
	_free(c, 0.8)
	check(not c.sim.outcome.fell_at_home("UKR"))
	c.world.factions["UKR"]["falls"] = 3
	eq(c.sim.outcome.verdict("UKR"), "defeat")
	check(c.sim.outcome.fell_at_home("UKR"), "the front holds")
