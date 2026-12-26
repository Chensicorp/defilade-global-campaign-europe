extends "res://tests/gc_test.gd"

const Campaign := preload("res://core/gc_campaign.gd")
const Strikes := preload("res://core/gc_strikes.gd")

func _new(player := "UKR"):
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", 3, player)
	return c

func _first(c, tier: String, with_army := true) -> Array:
	for o in c.sim.strikes.options("UKR", tier):
		if with_army == (not c.sim.strikes.enemy_armies("UKR", o[1]).is_empty()):
			return o
	return []

func test_strike_costs_a_charge_and_supply_and_hurts_the_army() -> void:
	var c = _new()
	var st = c.sim.strikes
	for tier in ["mid", "deep"]:
		var o := _first(c, tier)
		check(not o.is_empty(), "a %s target with an army" % tier)
		if o.is_empty():
			continue
		var landed := false
		for i in 12:   # air defence stops some of them
			st.charges("UKR")[tier] = 1.0
			c.world.factions["UKR"]["stock"]["supply"] = 1000.0
			var a: Dictionary = {}
			for x in st.enemy_armies("UKR", o[1]):
				if a.is_empty() or c.world.army_power(x) > c.world.army_power(a):
					a = x
			var before := float(a["strength"])
			var r: Dictionary = st.strike("UKR", o[0], o[1])
			check(r["ok"], "strike runs: " + r["text"])
			eq(float(st.charges("UKR")[tier]), 0.0, "charge spent")
			eq(float(c.world.factions["UKR"]["stock"]["supply"]), 1000.0 - float(st.WEAPONS[o[0]]["supply"]), "supply spent")
			eq(str(r["entry"]["kind"]), "strike")
			if r["entry"]["stopped"]:
				eq(float(a["strength"]), before, "a stopped strike does no harm")
			else:
				check(float(a["strength"]) < before, "the army loses strength")
				landed = true
				break
		check(landed, "one of 12 strikes lands")

func test_strike_rules() -> void:
	var c = _new()
	var st = c.sim.strikes
	check(not st.can_strike("UKR", "missile", "nowhere")["ok"], "unknown region")
	check(not st.can_strike("UKR", "missile", c.world.factions["POL"]["capital"])["ok"], "not a country at peace with us")
	var hops: Dictionary = st._hops("UKR")
	for o in st.options("UKR", "mid"):
		check(int(hops[o[1]]) <= st.MID_REACH, "middle strike stays near the line")
	for o in st.options("UKR", "deep"):
		check(int(hops.get(o[1], 99)) >= 2, "deep strike goes behind the line")
	var o := _first(c, "mid")
	st.charges("UKR")["mid"] = 0.0
	check(not st.can_strike("UKR", o[0], o[1])["ok"], "no charge, no strike")
	for i in 60:
		st.end_turn()
	eq(float(st.charges("UKR")["mid"]), 4.0, "refills up to the cap")

func test_same_seed_same_strikes_and_save() -> void:
	var logs := []
	for i in 2:
		var c = _new("")
		for t in 6:
			c.step([])
		logs.append(c.world.log.filter(func(e): return e["kind"] == "strike").map(func(e): return e["text"]))
	check(not logs[0].is_empty(), "AI countries strike")
	eq(logs[0], logs[1], "deterministic")
	var c2 = _new()
	c2.sim.strikes.charges("UKR")["deep"] = 2.5
	var d = JSON.parse_string(JSON.stringify(c2.world.to_dict()))
	eq(float(d["factions"]["UKR"]["strikes"]["deep"]), 2.5, "charges are saved")

func test_every_strike_finds_a_clip_name() -> void:
	var ids: Array = Strikes.clip_ids({"weapon": "bomb", "scene": "village", "side": "blue", "look": "desert"})
	eq(ids[0], "desert_bomb_village_blue")
	eq(ids.size(), 12)
	check("summer_bomb_column_red" in ids, "falls back to other footage")
