extends "res://tests/gc_test.gd"
## The game of its own for any country (core/gc_power.gd, gc_estate.gd, gc_pacts.gd; docs/design/22-own-power.md).

const Campaign := preload("res://core/gc_campaign.gd")
const Power := preload("res://core/gc_power.gd")
const Estate := preload("res://core/gc_estate.gd")
const Tx := preload("res://core/gc_text.gd")
const Same := preload("res://tests/test_truth_save.gd")
const P := "user://test_power.json"

func _game(who: String, seed := 5):
	var c = Campaign.new()
	c.new_power("res://data", seed, who)
	return c

func _week(c) -> void:
	c.step([])
	c.auto_resolve_pending()

func _rich(c, f: String) -> void:
	c.world.factions[f]["stock"]["supply"] = 100000.0

func test_every_country_can_be_played() -> void:
	var c = _game("DEU")
	var w = c.world
	eq(w.factions.size(), 60)
	eq([w.month, w.year], [3, 2027])
	eq(w.wars.size(), 1, "only Russia and Ukraine are at war")
	check(w.at_war("RUS", "UKR"))
	for f in w.factions:
		var fd: Dictionary = w.factions[f]
		check(c.sim.nation.active(f), f + " has an economy")
		eq(fd["alliance"], "", f + " stands alone")
		check(c.sim.power.about(f).size() > 0, f + " is in the data")
		check(Power.MINDS.has(fd["leader"]["mind"]), f + " has a ruler of the game")
		check(str(fd["leader"]["photo"]) == "" and int(fd["leader"]["face"]) < Power.FACES, f + ": an invented ruler has an invented face")
		check(c.sim.week_balance(f) > 0.0 or f == "UKR", "%s lives on what it earns: %.1f" % [f, c.sim.week_balance(f)])
		check(w.armies_of(f).size() > 0, f + " has an army")
		eq(c.sim.outcome.aim(f).is_empty(), f != "DEU", f + ": the aim is the player's alone")

func test_the_rulers_are_invented() -> void:
	## No ruler bears the name of the leader the data of the world knows for that country, whatever the number of the game.
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario.json", 1, "DEU")
	for f in c.world.factions:
		var l0 = c.world.factions[f].get("leader")
		var real := str(l0.get("name", "")).to_lower() if l0 is Dictionary else ""
		real = real.get_slice(" ", real.count(" "))
		for seed in 12:
			var three: Array = Power.candidates(f, "hybrid", seed)
			eq(three.size(), 3)
			for l in three:
				check(real == "" or not str(l["name"]).to_lower().ends_with(real), "%s: %s" % [f, l["name"]])
			check(three[0]["mind"] != three[1]["mind"] and three[1]["mind"] != three[2]["mind"] and three[0]["mind"] != three[2]["mind"], f + ": three different characters")

func test_the_player_gets_the_ruler_of_the_first_screen() -> void:
	var three: Array = Power.candidates("POL", _game("POL", 9).sim.pacts.regime("POL"), 9)
	var c = Campaign.new()
	c.new_power("res://data", 9, "POL", 2, "short")
	eq(c.world.factions["POL"]["leader"]["name"], three[2]["name"])
	eq(c.sim.power.goal(), 0.25)

func test_forces_follow_the_real_ones() -> void:
	var c = _game("DEU")
	for f in ["RUS", "UKR", "TUR", "POL", "FRA", "EGY"]:
		var real: Dictionary = c.sim.power.about(f)
		var men: int = c.world.armies_of(f).reduce(func(s, a): return s + c.sim.machines.men_of(a), 0)
		var tanks: int = c.sim.machines.field(f, "tank") + int(c.sim.machines.park(f)["depot"].get("tank", 0))
		check(absf(tanks - float(real["tank"]) / Power.CAR_SCALE) <= 2.0, "%s: tanks %d of %d" % [f, tanks, int(real["tank"])])
		var troops := float(real.get("active", c.world.factions[f]["info"].get("military", {}).get("active_personnel", 0)))
		check(troops < 1.0 or absf(men / (troops / Power.MEN_SCALE) - 1.0) < 0.15, "%s: men %d of %d" % [f, men, int(troops)])

func test_a_factory_makes_machines_and_needs_energy() -> void:
	var c = _game("POL")
	_rich(c, "POL")
	var e = c.sim.estate
	var id: String = c.world.factions["POL"]["capital"]
	e._stand(c.world.regions_of("POL").filter(func(x): return x != id)[0], "station", 1)
	var before := float(e.machines("POL")["tank"])
	var r: Dictionary = c.build("POL", id, "plant")
	check(r["ok"], r["text"])
	check(e.set_making("POL", id, "tank") or e.making(id) == "tank")
	for i in Estate.KINDS["plant"]["weeks"]:
		_week(c)
	eq(e.level(id, "plant"), 1, "the factory stands")
	e.set_making("POL", id, "tank")
	var now := float(e.machines("POL")["tank"])
	check(now > before, "tanks a week: %.2f, then %.2f" % [before, now])
	e._stand(c.world.regions_of("POL").filter(func(x): return x != id)[0], "station", 0)
	check(e.energy("POL") < 0, "the energy is short")
	check(absf(float(e.machines("POL")["tank"]) - now * Estate.SHORT) < 0.01, "and the factories work at half strength")

func test_buildings_take_plots() -> void:
	var c = _game("POL")
	_rich(c, "POL")
	var e = c.sim.estate
	var id: String = c.world.factions["POL"]["capital"]
	e._stand(id, "admin", 3)
	for kind in ["base", "industry", "trade"]:
		e._stand(id, kind, 1)
	check(not c.build("POL", id, "station")["ok"], "no plot is left")
	var r: Dictionary = c.build("POL", id, "admin")
	check(r["ok"], "but the administration opens one: %s" % r["text"])

func test_captured_land_grows_into_the_country() -> void:
	var c = _game("POL")
	var w = c.world
	var e = c.sim.estate
	var id: String = w.regions_of("LTU")[0]
	var full := float(e.yields(id)["money"])
	w.open_war("POL", "LTU")
	w.set_owner(id, "POL")
	e.on_capture(id)
	eq(e.stage(id), 0)
	check(float(e.yields(id)["money"]) < full * 0.5, "a commandant gets little: %.1f of %.1f" % [e.yields(id)["money"], full])
	eq(int(e.yields(id)["men"]), 0)
	w.make_peace("POL", "LTU")
	w.regions[id]["order"] = 30.0
	_rich(c, "POL")
	check(not c.build("POL", id, "admin")["ok"], "order comes first")
	w.regions[id]["order"] = 60.0
	var r: Dictionary = c.build("POL", id, "admin")
	check(r["ok"], r["text"])
	e._stand(id, "admin", 1)
	e.built(id, "admin")
	eq(e.stage(id), 1)
	check(e.calm_left(id) > 0)
	e._own(id, "POL")
	eq(e.stage(id), 2)
	eq(w.regions[id]["core"], "POL")

func test_a_treaty_does_what_the_window_says() -> void:
	var c = _game("POL")
	var p = c.sim.pacts
	var o := {"kind": "trade"}
	var said: Dictionary = p.weigh("POL", "CZE", o)
	check(said["ok"], "the Czechs trade: %s" % [said])
	var sum := 0.0
	for x in said["why"]:
		sum += float(x[1])
	check(absf(sum - float(said["sum"])) < 0.6, "the reasons add up: %.1f, %.1f" % [sum, said["sum"]])
	var before := float(c.sim.estate.books("POL")["trade"])
	check(p.offer("POL", "CZE", o)["ok"])
	check(float(c.sim.estate.books("POL")["trade"]) > before, "money comes in")
	check(not p.offer("POL", "CZE", o)["ok"], "one treaty of a kind")
	var liked: float = p.feeling("CZE", "POL")
	p.break_deal("POL", p.deal("trade", "POL", "CZE"))
	check(p.feeling("CZE", "POL") < liked, "a broken treaty is not forgotten")

func test_a_union_fights_together() -> void:
	var c = _game("POL")
	var p = c.sim.pacts
	p.conclude("SVK", "CZE", {"kind": "union"})
	check(c.world.allied("SVK", "CZE"))
	check(c.world._fname("CZE") in p.can_declare("POL", "SVK")["text"], "the window warns of the ally")
	var r: Dictionary = p.declare("POL", "SVK")
	check(r["ok"], r["text"])
	check(c.world.at_war("POL", "SVK") and c.world.at_war("POL", "CZE"), "the ally is in the war as well")

func test_a_vassal_pays_and_counts() -> void:
	var c = _game("POL")
	var w = c.world
	var before: float = c.sim.power.share("POL")
	w.open_war("POL", "LTU")
	var id: String = w.regions_of("LTU")[0]
	w.set_owner(id, "POL")
	c.sim.estate.on_capture(id)
	c.sim.pacts._settle("POL", "LTU", "obey")
	eq(w.regions[id]["owner"], "LTU", "a vassal rules its own land")
	eq(c.sim.pacts.overlord("LTU"), "POL")
	check(not w.at_war("POL", "LTU"))
	_week(c)
	check(float(c.sim.estate.books("POL")["tribute"]) > 0.0, "it pays")
	check(c.sim.power.share("POL") > before, "and counts for the victory")

func test_victory_and_defeat() -> void:
	var c = _game("DEU")
	eq(c.sim.power.verdict("DEU"), "")
	for id in c.world.regions:
		if c.world.regions[id]["owner"] in ["FRA", "GBR", "ITA", "ESP", "RUS", "TUR", "POL", "NLD"]:
			c.world.set_owner(id, "DEU")
	eq(c.sim.power.verdict("DEU"), "victory", "%.2f of %.2f" % [c.sim.power.share("DEU"), c.sim.power.goal()])
	c.world.factions["DEU"]["alive"] = false
	eq(c.sim.power.verdict("DEU"), "defeat")

func test_a_saved_game_goes_on_the_same() -> void:
	## Nothing of this mode lives outside the save.
	var c = _game("TUR", 3)
	for i in 6:
		_week(c)
	check(c.world.save_json(P))
	var d = Campaign.new()
	check(d.load_game(P, "auto", "res://data"))
	eq(d.player, "TUR")
	check(d.sim.power.on())
	for i in 2:
		_week(c)
		_week(d)
	eq(Same.new()._differs(c.world.to_dict(), d.world.to_dict()).slice(0, 6), [], "the same two weeks later")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(P))

func test_the_campaigns_do_not_know_of_it() -> void:
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", 4, "DEU")
	check(not c.sim.power.on() and not c.sim.estate.on() and not c.sim.pacts.on())
	eq(c.world.power, {})
	eq(c.sim.power.pay("DEU"), 1.0)
	eq(c.sim.power.gift("DEU", "recruit"), 1.0)

func test_money_has_its_own_word() -> void:
	var was := Tx.lang
	Tx.Coin.open = true
	Tx.lang = "en"
	eq(Tx.pick("Нужно припасов: %d", "Supplies needed: %d"), "Funds needed: %d")
	eq(Tx.pick("припасы: %s", "supplies: %s"), "supplies: %s", "an army still carries supplies")
	Tx.lang = "ru"
	eq(Tx.pick("Нужно припасов: %d", "Supplies needed: %d"), "Нужно средств: %d")
	Tx.lang = "en"
	Tx.Coin.open = false
	eq(Tx.pick("Нужно припасов: %d", "Supplies needed: %d"), "Supplies needed: %d")
	Tx.lang = was
