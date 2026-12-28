extends "res://tests/gc_test.gd"
## One source of truth for the armies: men and machines are neither doubled nor lost, an army has one order, every window reads the same (gc_command.gd).
const Campaign := preload("res://core/gc_campaign.gd")

func _new(player := "UKR"):
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", 3, player)
	c.sim.nation.assign_generals(player)
	return c

func _at(c, region: String) -> Dictionary:
	return c.world.armies_in(region, c.player)[0]

func _foe(c, region: String) -> String:
	for n in c.world.regions[region]["neighbors"]:
		if c.world.regions[n]["owner"] == "RUS":
			return n
	return ""

func _sum(c, ids: Array) -> Dictionary:
	var out := {"people": c.sim.machines.people(ids)}
	for k in c.sim.Machines.KINDS:
		out[k] = c.sim.machines.count(ids, k)
	return out

func test_men_and_machines_add_up_in_every_army() -> void:
	## Battles in Defilade and without it, offers, recruits, advice, splits and unions: what is in the field is what was there, came and went.
	for who in ["UKR", "RUS"]:
		var c = _new(who)
		var M = c.sim.machines
		c.tactical_battles = true
		c.world.factions[who]["stock"]["manpower"] = 3000.0
		c.step([])
		c.auto_resolve_pending()
		for t in 24:
			var had: Dictionary = M.park(who)["weeks"][-1].duplicate()
			for e in c.world.player_events.duplicate():
				c.sim.events.choose(e["id"], t % 2)
			c.advise()
			var mine: Array = c.world.armies_of(who)
			var big: Dictionary = mine[t % mine.size()]
			if t % 3 == 0:
				c.sim.command.split(big["id"], {"people": M.men_of(big) / 2, "tank": 7, "artillery": 5})
			var pair: Array = c.world.armies_in(big["region"], who).map(func(a): return a["id"])
			if t % 4 == 1 and pair.size() > 1:
				c.sim.command.join(pair)
			var orders: Array = c.queue().duplicate()
			c.queue().clear()
			c.step(orders)
			while c.phase == c.Phase.BATTLES:
				var b: Dictionary = c.world.pending_battles[0]
				if b.has("sortie"):
					c.settle(b["region"], "commander")
					continue
				var men: Dictionary = b["order"]["men"]
				c.submit_result(b["region"], {"outcome": "won" if t % 2 else "lost", "men_start": {"BLUE": men["player"], "RED": men["enemy"]},
					"men_left": {"BLUE": int(men["player"] * 0.6), "RED": int(men["enemy"] * 0.4)}})
			if c.world.winner != "" or not c.world.factions[who]["alive"]:
				break
			var n: Dictionary = M.park(who)["weeks"][-1]
			var g := func(k: String) -> int: return int(n.get(k, 0))
			eq(g.call("men_field"), int(had["men_field"]) + g.call("men_new") + g.call("men_fill") + g.call("men_gift") + g.call("men_lent") + g.call("men_guard") - g.call("men_lost") - g.call("men_away"), "%s week %d: men" % [who, t])
			for k in M.KINDS:
				var came := 0
				for s in ["works", "allies", "stores", "repair", "gift"]:
					came += g.call("%s_%s" % [k, s])
				eq(g.call(k + "_field") + g.call(k + "_depot"), int(had[k + "_field"]) + int(had[k + "_depot"]) + came - g.call(k + "_lost"), "%s week %d: %s" % [who, t, k])
			for a in c.world.armies.values():
				check(c.world.offensives.filter(func(o): return a["id"] in o["armies"]).size() <= 1, "an army fights in one operation")
				check(not a.has("goal") or c.sim.offensives.op_of_army(a["id"]).is_empty(), "an army has one order")

func test_a_long_march_takes_as_long_as_promised() -> void:
	var c = _new()
	var a := _at(c, "ukr_kyiv")
	var way: Dictionary = c.sim.command.way_to(a, "ukr_kharkiv")
	eq(way["kind"], "march")
	check(int(way["weeks"]) >= 2, "a road of several weeks: %d" % int(way["weeks"]))
	check(c.sim.command.march(a["id"], "ukr_kharkiv")["ok"])
	for i in int(way["weeks"]):
		check(a["region"] != "ukr_kharkiv", "not there yet")
		eq(int(c.sim.command.duty(a)["weeks"]), int(way["weeks"]) - i)
		eq(a["region"], ([a["region"]] if i == 0 else [c.sim.command.route({"id": a["id"], "faction": "UKR", "region": "ukr_kyiv"}, "ukr_kharkiv")["stops"][i - 1]])[0], "where the map showed it")
		c.step([])
		c.auto_resolve_pending()
	eq(a["region"], "ukr_kharkiv")
	eq(c.sim.command.duty(a)["kind"], "idle", "it has arrived and waits")

func test_orders_are_saved_with_the_campaign() -> void:
	var c = _new()
	var a := _at(c, "ukr_kyiv")
	c.sim.command.march(a["id"], "ukr_kharkiv")
	var b := _at(c, "ukr_kharkiv")
	c.sim.command.attack([b["id"]], _foe(c, "ukr_kharkiv"))
	var d := _at(c, "ukr_sumy")
	c.sim.command.assign([d["id"]], "ukr_sumy")
	c.queue().append({"kind": "recruit", "faction": "UKR", "region": "ukr_kyiv", "units": c.recruit_package("ukr_kyiv"), "into": "new"})
	var names: Array = [a, b, d].map(func(x): return c.sim.command.title(x))
	c.world.save_json("user://orders.json")
	var e = Campaign.new()
	check(e.load_game("user://orders.json", "UKR", "res://data"))
	for i in 3:
		var x: Dictionary = [a, b, d][i]
		var y: Dictionary = e.world.armies[x["id"]]
		eq(e.sim.command.duty(y), c.sim.command.duty(x))
		eq(e.sim.command.title(y), names[i])
	eq(e.queue().size(), 1)
	var n: int = e.world.armies_of("UKR").size()
	e.step(e.queue())
	check(e.world.armies_of("UKR").size() > n, "the recruits are an army of their own when told so")
	DirAccess.remove_absolute("user://orders.json")

func test_an_army_has_one_order() -> void:
	var c = _new()
	var K = c.sim.command
	var a := _at(c, "ukr_kharkiv")
	var foe := _foe(c, "ukr_kharkiv")
	K.march(a["id"], "ukr_kyiv")
	eq(K.duty(a)["kind"], "march")
	var r: Dictionary = c.sim.offensives.plan({"faction": "UKR", "target": foe, "armies": [a["id"]], "plan": "fires", "turns": 3})
	check(r["ok"], r["text"])
	eq(K.duty(a)["kind"], "operation", "the operation ends the march")
	check(not a.has("goal"))
	K.march(a["id"], "ukr_kyiv")
	eq(K.duty(a)["kind"], "march", "an order of march takes the army out of the operation")
	check(c.world.offensives.is_empty(), "an operation without troops is over")
	K.assign([a["id"]], "ukr_kharkiv")
	eq(K.duty(a)["kind"], "front")
	K.halt(a["id"])
	eq(K.duty(a)["kind"], "idle")
	c.queue().clear()
	K.march(a["id"], "ukr_kyiv")
	c.advise()
	eq(K.duty(a)["to"], "ukr_kyiv", "the adviser leaves the player's orders alone")

func test_an_enemy_district_is_entered_by_an_operation() -> void:
	var c = _new()
	var K = c.sim.command
	var ops = c.sim.offensives
	var a := _at(c, "ukr_kharkiv")
	var foe := _foe(c, "ukr_kharkiv")
	eq(K.way_to(a, foe)["kind"], "attack")
	check(not K.march(a["id"], foe)["ok"], "an army is not marched into the enemy by accident")
	c.world.regions[foe]["dug_t"] = 9
	var est: Dictionary = ops.preview_hasty("UKR", foe, [a["id"]])
	check(est["odds"] > 0.0 and est["odds"] < 1.0)
	check(K.attack([a["id"]], foe)["ok"])
	var op: Dictionary = ops.op_of_army(a["id"])
	eq(op["plan"], "hasty")
	eq(K.duty(a)["kind"], "attack")
	eq(ops.prepared_of("UKR"), [], "the headquarters does not count it among its operations")
	K.halt(a["id"])
	check(c.world.offensives.is_empty(), "it can be taken back before the week ends")
	K.attack([a["id"]], foe)
	op = ops.op_of_army(a["id"])
	c.world.armies["X"] = c.world.armies[c.world.add_army("RUS", foe, {"rifles": 9, "mg": 3, "at": 3})]
	c.world.armies.erase("X")
	ops.before_moves()
	c.sim.movement()
	eq(a["region"], foe)
	var b: Dictionary = c.sim.make_battle(foe)
	check(absf(float(b["factor"]) - ops._weather_factor(b["attackers"], b["weather"]) * ops.UNPLANNED) < 0.001, "weaker against trenches, and no worse than that")
	check(not b.has("op") and not c.sim.showdown.can_storm(b), "dug-in lines are not stormed off the march")
	b["winner"] = "RUS"
	b["attacker_loss"] = 0.1
	b["defender_loss"] = 0.05
	c.sim.apply_battle(b)
	ops.end_turn()
	check(c.world.offensives.is_empty(), "one blow: beaten off, the army is free")
	eq(a["region"], "ukr_kharkiv")
	eq(c.sim.field.debriefing("UKR"), {}, "no debriefing for it")

func test_an_operation_takes_reinforcements_from_the_map() -> void:
	var c = _new()
	var K = c.sim.command
	var a := _at(c, "ukr_kharkiv")
	var foe := _foe(c, "ukr_kharkiv")
	var r: Dictionary = c.sim.offensives.plan({"faction": "UKR", "target": foe, "armies": [a["id"]], "plan": "fires", "turns": 3})
	var b: Dictionary = c.world.armies[c.world.add_army("UKR", "ukr_kharkiv", {"rifles": 4})]
	check(K.attack([b["id"]], foe)["ok"])
	check(b["id"] in c.sim.offensives.find(r["id"])["armies"], "it joins the operation that is there")

func test_split_and_join_lose_nobody() -> void:
	var c = _new()
	var K = c.sim.command
	for a in c.world.armies_of("UKR").duplicate():
		var was := _sum(c, [a["id"]])
		if was["people"] < 200:
			continue
		var power: float = c.world.army_power(a)
		var squads: Dictionary = a["units"].duplicate()
		var r: Dictionary = K.split(a["id"], {"people": was["people"] / 3, "tank": was["tank"] / 2, "ifv": was["ifv"], "artillery": 1})
		check(r["ok"], r["text"])
		var both := [a["id"], r["id"]]
		eq(_sum(c, both), was)
		var two := _sum(c, [r["id"]])
		check(absi(two["people"] - was["people"] / 3) <= 50, "about as many as asked: %d of %d" % [two["people"], was["people"] / 3])
		eq(two["ifv"], was["ifv"])
		check(absf(c.world.army_power(a) + c.world.army_power(c.world.armies[r["id"]]) - power) < 0.01, "nobody is stronger for it")
		check(K.title(a) != K.title(c.world.armies[r["id"]]))
		check(c.sim.nation.general_of(c.world.armies[r["id"]]) != null, "the new army has a commander")
		check(K.join(both)["ok"])
		eq(_sum(c, [a["id"]]), was)
		for k in ["rifles", "mg", "at", "mortar"]:
			eq(int(a["units"].get(k, 0)), int(squads.get(k, 0)), k)
	var x := _at(c, "ukr_kyiv")
	check(not K.split(x["id"], {"people": 20})["ok"], "twenty men are not an army")
	check(not K.join([x["id"], _at(c, "ukr_kharkiv")["id"]])["ok"], "only in one place")

func test_armies_of_one_district_stay_apart() -> void:
	var c = _new()
	var a := _at(c, "ukr_kharkiv")
	var b: Dictionary = c.world.armies[c.world.add_army("UKR", "ukr_kharkiv", {"rifles": 4})]
	c.sim.command.march(b["id"], "ukr_poltava")
	c.step([])
	c.auto_resolve_pending()
	check(c.world.armies.has(a["id"]) and c.world.armies.has(b["id"]), "nobody joins them without an order")
	check(b["region"] != a["region"], "one goes, the other stays")

func test_a_front_covers_its_districts() -> void:
	var c = _new()
	var w = c.world
	var K = c.sim.command
	var line: Array = K.fronts("UKR")
	check(line.size() >= 4, "Ukraine has several fronts: %d" % line.size())
	for x in line:
		check(not x["name"].is_empty() and not x["districts"].is_empty())
	var x: Dictionary = line.filter(func(f): return f["key"] == "ukr_kharkiv")[0]
	var ids: Array = w.armies_of("UKR").filter(func(a): return w.regions[a["region"]].get("area", "") in ["ukr_kharkiv", "ukr_kyiv"]).map(func(a): return a["id"])
	for i in 3:
		ids.append(w.add_army("UKR", "ukr_kharkiv", {"rifles": 4}))
	K.assign(ids, "ukr_kharkiv")
	for i in 4:
		K.before_moves()
		c.sim.movement()
	x = K.fronts("UKR").filter(func(f): return f["key"] == "ukr_kharkiv")[0]
	check(x["bare"].size() <= maxi(0, x["districts"].size() - ids.size()), "the staff leaves no district empty while it has armies: %s" % [x["bare"]])
	var spots: Array = ids.map(func(id): return w.armies[id]["region"])
	for i in 2:
		K.before_moves()
		c.sim.movement()
	eq(ids.map(func(id): return w.armies[id]["region"]), spots, "and then they stand")
	K.march(ids[0], "ukr_kyiv")
	check(not w.armies[ids[0]].has("front"), "the player's own order takes an army off the front")

func test_a_cut_road_stops_the_march_and_says_so() -> void:
	var c = _new()
	var a := _at(c, "ukr_kyiv")
	c.sim.command.march(a["id"], "ukr_kharkiv")
	c.world.regions["ukr_kharkiv"]["owner"] = "RUS"
	for n in c.world.armies_in("ukr_kharkiv", "UKR"):
		n["region"] = "ukr_kyiv"
	c.sim.command.before_moves()
	check(not a.has("goal"))
	eq(c.world.log[-1]["kind"], "army")

func test_a_save_from_before_the_orders_goes_on() -> void:
	var c = _new()
	c.step([])
	c.auto_resolve_pending()
	c.world.save_json("user://before.json")
	var d: Dictionary = c.world.read_json("user://before.json")
	for a in d["armies"].values():
		for k in ["no", "goal", "front"]:
			a.erase(k)
	d["factions"]["UKR"].erase("queue")
	d["factions"]["UKR"].erase("army_no")
	var out := FileAccess.open("user://before.json", FileAccess.WRITE)
	out.store_string(JSON.stringify(d))
	out.close()
	var e = Campaign.new()
	check(e.load_game("user://before.json", "UKR", "res://data"))
	eq(_sum(e, e.world.armies_of("UKR").map(func(a): return a["id"])), _sum(c, c.world.armies_of("UKR").map(func(a): return a["id"])))
	var titles := {}
	for a in e.world.armies_of("UKR"):
		titles[e.sim.command.title(a)] = true
	eq(titles.size(), e.world.armies_of("UKR").size(), "every army has a name of its own")
	e.step(e.queue())
	DirAccess.remove_absolute("user://before.json")

func test_the_words_about_both_sides_are_honest() -> void:
	## "The enemy has more men" is said only of men; what else holds a district is named, and it is what the odds count.
	const Say := preload("res://ui/gc_say.gd")
	const Tx := preload("res://core/gc_text.gd")
	var c = _new("RUS")
	var ops = c.sim.offensives
	var w = c.world
	var t := "rus_caucasus"
	for a in w.armies_in(t):
		w.armies.erase(a["id"])
	var foe := ""
	for f in w.factions:
		if foe == "" and str(w.factions[f].get("movement", "")) != "":
			foe = f
	if not w.at_war("RUS", foe):
		w.wars.append(w.war_key("RUS", foe))
	w.regions[t]["owner"] = foe
	w.add_army(foe, t, {"rifles": 8})
	var mine: Array = [w.add_army("RUS", w.regions[t]["neighbors"][0], {"rifles": 30})]
	var b: Dictionary = ops.balance("RUS", t, mine)
	eq([b["theirs"], b["ours"]], [400, 1500])
	check(absf(float(b["edge"]) - ops._defence(t, "RUS") / w.army_power(w.armies[mine[0]])) < 0.001, "measured as the odds measure it")
	eq(b["why"], "guard" if c.sim.guard_at(t) >= w.hostile_power_in(t, "RUS") * c.sim.cover_at(t) else "ground")
	var was: String = Tx.lang
	for l in Tx.LANGS:
		Tx.lang = l
		var s: String = Say.balance(b)
		check("400" in s and "1500" in s, s)
		check(({"ru": "Но ", "en": "But ", "es": "Pero ", "uk": "Але "}[l] in s), "and why it is hard all the same: " + s)
	Tx.lang = was
