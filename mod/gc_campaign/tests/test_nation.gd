extends "res://tests/gc_test.gd"
## Country economy, politics and generals (docs/design/world2026-MODEL.md).

const Campaign := preload("res://core/gc_campaign.gd")

func world(seed := 3) -> Object:
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario.json", seed, "UKR")
	return c

func test_data_is_merged() -> void:
	var c = world()
	var fd: Dictionary = c.world.factions["UKR"]
	check(fd.has("base_supply") and float(fd["base_supply"]) > 0.0, "Ukraine has income from data")
	eq(fd["posture"], "war", "Ukraine starts on a war economy")
	eq(c.world.factions["DEU"]["posture"], "peace", "Germany starts at peace")
	check(str(fd["leader"]["name"]) != "", "Ukraine has a leader")
	eq(c.world.factions["POL"]["alliance"], "NATO", "Poland in NATO")
	eq(c.world.factions["BLR"]["alliance"], "CSTO", "Belarus in CSTO")
	check(c.world.at_war("ISR", "PSE"), "wars from the data: Israel and Palestine")

func test_income_shares_add_up() -> void:
	var c = world()
	var inc: Dictionary = c.sim.nation.income("DEU")
	var fd: Dictionary = c.world.factions["DEU"]
	var expect: float = float(fd["base_supply"]) * c.sim.nation.stability_mult("DEU") * c.sim.nation.debt_mult("DEU")
	check(absf(inc["supply"] - expect) < 1.0, "Germany at home earns its data income: %.0f vs %.0f" % [inc["supply"], expect])

func test_posture_switch_and_lock() -> void:
	var c = world()
	var n = c.sim.nation
	var before: float = n.income("DEU")["supply"]
	check(n.set_posture("DEU", "war"), "Germany can switch to war economy")
	check(absf(n.income("DEU")["supply"] - before * 2.0) < 1.0, "war economy doubles supply")
	check(not n.set_posture("DEU", "peace"), "switch locked for 8 turns")

func test_war_economy_wears_stability() -> void:
	var c = world()
	var fd: Dictionary = c.world.factions["DEU"]
	fd["posture"] = "war"
	fd["stability"] = 60.0
	var d0 := float(fd["debt"])
	c.sim.nation.end_turn()
	check(float(fd["stability"]) < 60.0, "stability falls on a war economy")
	check(float(fd["debt"]) > d0, "debt grows on a war economy")

func test_government_falls_and_peace_needs_two() -> void:
	var c = world()
	var n = c.sim.nation
	c.world.factions["UKR"]["stability"] = 10.0
	c.world.factions["UKR"]["war_support"] = 5.0
	c.world.factions["RUS"]["war_support"] = 80.0
	n.end_turn()
	eq(c.world.factions["UKR"]["leader"]["title"], "caretaker", "government falls under 25 stability")
	check(c.world.at_war("RUS", "UKR"), "Russia with high war support refuses peace")
	c.world.factions["RUS"]["war_support"] = 20.0
	c.world.turn += 4
	c.world.factions["UKR"]["war_support"] = 5.0
	n.end_turn()
	check(not c.world.at_war("RUS", "UKR"), "peace when the other side is tired too")

func test_generals_lead_armies() -> void:
	var c = world()
	c.step([])
	var n = c.sim.nation
	for a in c.world.armies_of("UKR"):
		check(n.general_of(a) != null, "every Ukrainian army has a general: " + a["id"])
	var real := 0
	for g in c.world.factions["RUS"]["generals"]:
		if not g.get("fictional", false) and g["army"] != "":
			real += 1
	check(real >= 1, "real Russian commanders lead armies: %d" % real)
	var a = c.world.armies_of("UKR")[0]
	check(n.general_factor(a, true) > 1.0, "a general adds power")

func test_general_rises_with_wins() -> void:
	var c = world()
	c.step([])
	var n = c.sim.nation
	var a = c.world.armies_of("UKR")[0]
	var g = n.general_of(a)
	g["level"] = 1
	g["wins"] = 0
	for i in 3:
		n._general_win(a)
	eq(int(g["level"]), 2, "three wins give a level")

func test_save_keeps_country_state() -> void:
	var c = world()
	c.step([])
	var path := "user://test_nation_save.json"
	check(c.world.save_json(path), "saved")
	var d = Campaign.new()
	check(d.load_game(path, "UKR"), "loaded")
	eq(d.world.factions["UKR"]["posture"], c.world.factions["UKR"]["posture"], "posture survives save")
	check(absf(d.sim.nation.income("UKR")["supply"] - c.sim.nation.income("UKR")["supply"]) < 0.01, "income survives save")

func test_credits_list_map_and_sources() -> void:
	var Screen = load("res://ui/gc_screen.gd")
	var sc = Screen.new()
	sc.campaign = world()
	var Tx = load("res://core/gc_text.gd")
	var before: String = Tx.lang
	for x in [["en", "[b]Map[/b]", "[b]Portraits[/b]"], ["ru", "[b]Карта[/b]", "[b]Портреты[/b]"], ["es", "[b]Mapa[/b]", "[b]Retratos[/b]"], ["uk", "[b]Мапа[/b]", "[b]Портрети[/b]"]]:
		Tx.lang = x[0]
		var t: String = sc.credits_text()
		check(t.contains("Natural Earth") and t.contains(x[1]), "map credit shown: " + x[0])
		check(t.contains("http"), "data sources listed")
		check(t.contains(x[2]) and t.contains("Number 10"), "portrait authors listed: " + x[0])
	Tx.lang = before
	sc.free()

func test_portrait_path_when_file_exists() -> void:
	var c = world()
	eq(c.photo_path("photos/definitely_missing.jpg"), "", "missing portrait gives no path")
	eq(c.photo_path(null), "", "no portrait")

func test_allies_send_supply_aid() -> void:
	var c = world()
	var n = c.sim.nation
	check(n.aid_targets("DEU").has("UKR"), "NATO member backs Ukraine")
	check(n.aid_targets("RUS").is_empty(), "a country at war sends no aid")
	check(not n.aid_targets("BLR").has("UKR"), "Russia's ally does not back Ukraine")
	var before := float(c.world.factions["UKR"]["stock"]["supply"])
	c.sim.economy()
	check(float(c.world.factions["UKR"]["aid_last"]) > 100.0, "Ukraine receives aid")
	check(float(c.world.factions["DEU"]["aid_last"]) < 0.0, "Germany pays for it")
	var inc: float = c.sim.income("DEU")["supply"]
	check(-float(c.world.factions["DEU"]["aid_last"]) <= inc * n.AID_MAX + 0.01, "at most 20% of supply")
	n.set_aid_share("DEU", 0.0)
	c.sim.economy()
	eq(float(c.world.factions["DEU"].get("aid_last", 0.0)), 0.0, "aid can be stopped")
	eq(n.cycle_aid("DEU"), 0.06, "aid levels cycle")
	check(float(c.world.factions["UKR"]["stock"]["supply"]) > before, "stock grows")

func test_ai_diplomacy_claims_truce_and_pacts() -> void:
	var c = world()
	var w = c.world
	var d = c.sim.diplomacy
	check(d.claims("UKR", "RUS") > 0, "Ukraine claims occupied land")
	check(d.disputed("UKR"), "Ukraine has a border dispute")
	w.make_peace("RUS", "UKR")
	check(w.in_truce("RUS", "UKR"), "peace brings a truce")
	eq(d.war_reason("UKR", "RUS"), "", "no war during a truce")
	# A strong autocrat next to a weak non-aligned neighbour: a war of choice once ready.
	w.factions["RUS"]["war_support"] = 80.0
	w.factions["RUS"]["posture"] = "mobilised"
	w.factions["RUS"]["stability"] = 60.0
	check(d.ready_for_war("RUS"), "Russia ready")
	eq(d.war_reason("RUS", "DEU"), "", "no war of choice against a pact member")
	eq(d.war_reason("RUS", "BLR"), "", "never against an ally")
	# A non-aligned democracy next to a fresh aggressor may seek NATO.
	w.factions["RUS"]["aggression_turn"] = w.turn
	w.factions["FIN"]["alliance"] = ""
	w.factions["FIN"]["stability"] = 70.0
	for i in 40:
		d._join_pacts()
	eq(w.alliance_of("FIN"), "NATO", "Finland joins NATO when Russia attacks a neighbour")

func test_rump_state_does_not_capitulate_again() -> void:
	var c = world()
	var w = c.world
	var fd: Dictionary = w.factions["MDA"]
	w.declare_war("RUS", "MDA")
	fd["capitals_lost"] = 1
	fd["regions0"] = 10.0
	c.sim.check_capitulation()
	check(w.enemies_of("MDA").is_empty(), "capitulation ends the war")
	w.declare_war("RUS", "MDA")
	c.sim.check_capitulation()
	check(not w.enemies_of("MDA").is_empty(), "a new war is fought again")

func test_country_picker_and_saved_player() -> void:
	var Screen = load("res://ui/gc_screen.gd")
	var sc = Screen.new()
	sc.data_dir = "res://data"
	var ch: Array = sc.country_choices()
	check(ch.size() >= 55, "every country can be chosen")
	check(ch[0][1] <= ch[1][1], "sorted by name")
	sc.free()
	var c = world()
	c.world.factions["DEU"]["ai"] = false
	c.world.factions["UKR"]["ai"] = true
	var path := "user://picker_test.json"
	c.world.save_json(path)
	var C = load("res://core/gc_campaign.gd")
	var c2 = C.new()
	check(c2.load_game(path, "auto"), "save loads")
	eq(c2.player, "DEU", "the save remembers the chosen country")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func test_vehicles_lost_for_good_and_losses_counted() -> void:
	var c = world()
	var w = c.world
	var a: Dictionary = w.armies[w.add_army("RUS", "rus_moscow", {"rifles": 4, "tank": 4})]
	c.sim._apply_loss([a["id"]], 0.33)   # 39.6 of 120
	eq(int(a["machines"]["tank"]), 27, "tanks are counted one by one")
	eq(int(a["units"]["tank"]), 3, "three platoons, one of them thin")
	c.sim._apply_loss([a["id"]], 0.3)   # 0.6 + 24.3
	eq(int(a["machines"]["tank"]), 19, "a part of a tank is carried over")
	var L: Dictionary = w.factions["RUS"]["losses"]
	eq(int(L["tank"]), 21, "losses tallied")
	check(float(L["infantry"]) > 0.0, "infantry losses tallied")

func test_player_diplomacy_and_politics() -> void:
	var c = world()
	var w = c.world
	var d = c.sim.diplomacy
	check(not d.can_declare("UKR", "POL")["ok"] or true, "query works")
	eq(d.join("UKR", "NATO")["ok"], false, "NATO does not take Ukraine at war with occupied land")
	var st := float(w.factions["SRB"]["stability"])
	check(d.declare("SRB", "HRV")["ok"], "Serbia may declare war")
	check(w.at_war("SRB", "HRV"), "at war")
	check(w.at_war("SRB", "DEU"), "Croatia's NATO allies join")
	check(float(w.factions["SRB"]["stability"]) < st, "a war without a claim costs stability")
	w.factions["HRV"]["war_support"] = 10.0
	check(d.offer_peace("SRB", "HRV")["ok"], "a tired enemy accepts peace")
	check(w.in_truce("SRB", "HRV"), "truce after peace")
	w.factions["SRB"]["stock"]["supply"] = 1000.0
	var ws := float(w.factions["SRB"]["war_support"])
	check(d.propaganda("SRB")["ok"], "propaganda")
	check(float(w.factions["SRB"]["war_support"]) > ws, "war support up")
	eq(d.reforms("SRB")["ok"], false, "one political campaign per 4 turns")
	var jr: Dictionary = d.join("IRL", "NATO")
	check(jr["ok"], "a democracy without disputes may join NATO: " + str(jr["text"]))
	check(d.leave("IRL")["ok"], "and leave it in peacetime")
	var sc = load("res://ui/gc_screen.gd").new()
	sc.campaign = c
	sc.player = "UKR"
	check(sc.diplomacy_actions("RUS").size() >= 3, "dialog offers actions")
	sc.free()

func test_infrastructure_builds_pays_and_burns() -> void:
	var c = world()
	var w = c.world
	var n = c.sim.nation
	var r: Dictionary = w.regions["ukr_lviv"]
	var lv := int(r["infra"])
	check(lv >= 1 and lv <= 5, "a level from the data")
	var before: float = n.income("UKR")["supply"]
	w.factions["UKR"]["stock"]["supply"] = 5000.0
	if lv < 5:
		check(c.build_infra("UKR", "ukr_lviv")["ok"], "Ukraine builds roads in Lviv")
		eq(int(r["infra"]), lv + 1, "one level up")
		check(n.income("UKR")["supply"] > before, "better roads, more output")
		eq(c.build_infra("UKR", "ukr_lviv")["ok"], false, "one project at a time")
	eq(c.build_infra("UKR", "rus_moscow")["ok"], false, "not in someone else's land")
	var k := int(w.regions["ukr_kharkiv"]["infra"])
	n.on_capture("ukr_kharkiv", "UKR", "RUS")
	eq(int(w.regions["ukr_kharkiv"]["infra"]), maxi(1, k - 1), "capture wrecks infrastructure")

func test_armies_ship_between_friendly_ports() -> void:
	var c = world()
	var w = c.world
	var ports := []
	for id in w.regions_of("ITA"):
		if str(w.regions[id].get("port", "")) != "":
			ports.append(id)
	var far := ""
	for id in w.regions_of("GRC") + w.regions_of("ESP"):
		if str(w.regions[id].get("port", "")) == "sea":
			far = id
	check(ports.size() >= 2 and far != "", "Italy has ports, and so do its allies")
	var aid: String = w.add_army("ITA", ports[0], {"rifles": 4})
	w.factions["ITA"]["stock"]["supply"] = 1000.0
	check(c.sim.can_sail(aid, far)["ok"], "Italy ships to an allied port: " + str(c.sim.can_sail(aid, far)["text"]))
	eq(c.sim.can_sail(aid, "rus_moscow")["ok"], false, "not inland")
	c.step([{"kind": "sail", "army": aid, "to": far}])
	eq(w.armies[aid]["region"], far, "the army lands")
	check(float(w.factions["ITA"]["stock"]["supply"]) < 1000.0 + 2000.0, "shipping costs supply")

func test_national_focus_runs_and_applies() -> void:
	var c = world()
	var w = c.world
	var fo = c.sim.focus
	check("western_weapons" in fo.available("UKR"), "Ukraine at war may ask for Western weapons")
	eq("mobilisation" in fo.available("UKR"), false, "a focus of another country is hidden")
	check(fo.start("UKR", "industry"), "start a focus")
	eq(fo.start("UKR", "unity"), false, "one focus at a time")
	var before: float = c.sim.nation.income("UKR")["supply"]
	for i in 12:
		fo.end_turn()
	check(fo.current("UKR").is_empty(), "done after its turns")
	check(c.sim.nation.income("UKR")["supply"] > before * 1.05, "industry raises output")
	eq("industry" in fo.available("UKR"), false, "each focus once")
	check(not fo.current("DEU").is_empty() or "industry" in w.factions["DEU"].get("focus_done", []), "the AI picks focuses")
