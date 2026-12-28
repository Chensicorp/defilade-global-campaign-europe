extends "res://tests/gc_test.gd"

const Campaign := preload("res://core/gc_campaign.gd")
const Tx := preload("res://core/gc_text.gd")

func _new(player := "UKR", seed := 3):
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", seed, player)
	c.sim.update_supply()
	return c

func _plan(c, f: String, plan := "fires", turns := 3) -> Dictionary:
	## An operation of f with every army that can reach its first target.
	var ops = c.sim.offensives
	var t: String = ops.targets(f)[0]
	var r: Dictionary = ops.plan({"faction": f, "target": t, "armies": ops.free_armies(f, t).slice(0, 3).map(func(x): return x[0]), "plan": plan, "turns": turns})
	check(r["ok"], "planned: " + r["text"])
	return ops.find(r["id"])

func test_preparation_grows_and_takes_stores() -> void:
	var c = _new()
	var ops = c.sim.offensives
	var op := _plan(c, "UKR")
	c.world.factions["UKR"]["stock"]["supply"] = 5000.0
	var before: float = ops.readiness(op)
	ops._prep_turn(op)
	check(ops.readiness(op) > before, "readiness grows")
	check(float(op["stores"]) > 0.0 and float(c.world.factions["UKR"]["stock"]["supply"]) < 5000.0, "stores come out of the stock")
	check(not ops.check({"faction": "UKR", "target": op["target"], "armies": op["armies"], "plan": "fires"})["ok"], "no second operation on the target")

func test_the_staff_counts_the_reserves_and_speaks_one_scale() -> void:
	var c = _new()
	var ops = c.sim.offensives
	var t := "rus_belgorod"
	var arm: Array = ops.free_armies("UKR", t).slice(0, 4).map(func(x): return x[0])
	var rush: Dictionary = ops.preview({"kind": "offensive", "faction": "UKR", "target": t, "armies": arm, "plan": "breakthrough", "turns": 1})
	var long: Dictionary = ops.preview({"kind": "offensive", "faction": "UKR", "target": t, "armies": arm, "plan": "breakthrough", "turns": 3})
	check(long["ratio"] > rush["ratio"], "three weeks make a stronger blow")
	check(long["odds"] < 0.9, "but not a sure thing: their reserve will be there (%.2f)" % long["odds"])
	var b := {"region": t, "attacker": "UKR", "defender": "RUS", "attackers": arm, "defenders": c.world.armies_in(t).map(func(a): return a["id"]), "terrain": c.world.regions[t]["terrain"],
		"fort": c.sim.fort(t), "season": "autumn", "factor": 1.2}
	var p: Array = c.sim.showdown.powers(b)
	check(absf(ops._odds(p[0], t, "UKR", 0.0) - c.sim.showdown.odds(b, "UKR")) < 0.02, "the plan and the card before the battle say the same")

func test_the_staff_proposes_what_can_succeed() -> void:
	for who in ["UKR", "RUS"]:
		var c = _new(who)
		var ops = c.sim.offensives
		var p: Dictionary = ops.proposal(who)
		check(not p.is_empty(), who + ": there is a proposal in the first week")
		check(p["odds"] >= 0.6, "%s: with a real chance (%.2f)" % [who, p["odds"]])
		check(p["target"] in ops.targets(who), "an enemy district next to ours")
		var cap: String = c.world.factions[who]["capital"]
		check(p["armies"].all(func(a): return c.world.armies[a]["region"] != cap), "the garrison of the capital stays")
		check(ops._left_empty(who, p["target"], p["armies"]) <= 2, who + ": the front is not stripped for it")
		var same: Dictionary = ops.proposal(who, ops.targets(who)[0])
		eq(same["target"], ops.targets(who)[0], "a target of the player's is respected")
		var ordered: Dictionary = ops.plan(p.merged({"kind": "offensive"}))
		check(ordered["ok"], "and it can be approved as it is: " + ordered["text"])

func test_reconnaissance_uncovers_step_by_step() -> void:
	var c = _new("UKR")
	var ops = c.sim.offensives
	var op := _plan(c, "RUS")
	eq(ops.known("UKR").size(), 0, "nothing known at first")
	op["intel"]["UKR"] = 40.0
	var v: Dictionary = ops.known("UKR")[0]
	eq(v["target"], "", "troops seen, target unknown")
	op["intel"]["UKR"] = 70.0
	op["decoy"] = "somewhere"
	eq(ops.known("UKR")[0]["target"], "somewhere", "a decoy fools until the whole plan is out")
	op["intel"]["UKR"] = 95.0
	eq(ops.known("UKR")[0]["target"], op["target"])
	check(ops.intel_rating("UKR") > ops.intel_rating("BLR"), "better services and officers see more")

func test_strikes_wreck_the_preparation() -> void:
	var c = _new()
	var ops = c.sim.offensives
	var st = c.sim.strikes
	var op := _plan(c, "RUS")
	op["prep"] = 100.0
	op["stores"] = op["stores_need"]
	op["intel"]["UKR"] = 95.0
	for spot in ["staging", "depot"]:
		var landed := false
		for a in op["armies"]:
			c.world.armies[a]["region"] = op["staging"]
		var strength := float(c.world.armies[op["armies"][0]]["strength"])
		for i in 15:
			c.world.factions["UKR"]["stock"]["supply"] = 1000.0
			for tier in ["mid", "deep"]:
				st.charges("UKR")[tier] = 2.0
			var prep := float(op["prep"])
			var stores := float(op["stores"])
			var weapon := ""
			for k in st.WEAPONS:
				if st.can_strike("UKR", k, op[spot])["ok"]:
					weapon = k
			check(weapon != "", "a weapon reaches the " + spot)
			if weapon == "":
				break
			var r: Dictionary = st.strike("UKR", weapon, op[spot])
			if not r["entry"]["stopped"]:
				check(float(op["prep"]) < prep, "readiness thrown back")
				check(float(op["stores"]) < stores, "stores burn")
				landed = true
				break
		check(landed, "a strike lands on the " + spot)
		if spot == "staging":
			check(float(c.world.armies[op["armies"][0]]["strength"]) < strength, "gathered troops take real losses")

func test_the_adviser_never_plans_waves_for_a_player() -> void:
	var waves := {"RUS": 0, "UKR": 0}
	for player in waves:
		for seed in 40:
			var c = _new(player, seed + 1)
			var t: String = c.sim.offensives.targets("RUS")[0]
			waves[player] += int(c.sim.offensives.ai_plan("RUS", t, c.sim.offensives.free_armies("RUS", t).map(func(x): return x[0]))["plan"] == "waves")
	eq(waves["RUS"], 0, "a player of Russia gives this order himself")
	check(waves["UKR"] > 0, "Russia led by the machine does it: %d of 40" % waves["UKR"])

func test_character_decides_over_a_broken_operation() -> void:
	# Russia never calls a broken operation off, it sends infantry; a Western command calls it off.
	for seed in 12:
		var c = _new("", seed + 1)
		var ops = c.sim.offensives
		var op := _plan(c, "RUS")
		op["prep"] = 20.0
		op["damage"] = 70.0
		op["due"] = c.world.turn
		eq(ops.advice(op), "waves", "Russia attacks on foot")
		ops._decide(op)
		eq(op["stage"], "assault")
		eq(op["plan"], "waves")
	var c2 = _new("")
	c2.world.declare_war("RUS", "POL")
	c2.world.factions["POL"]["war_support"] = 30.0
	for id in c2.sim.offensives.targets("POL").slice(0, 1):
		var ops2 = c2.sim.offensives
		var near: Array = ops2.free_armies("POL", id)
		var r: Dictionary = ops2.plan({"faction": "POL", "target": id, "armies": [near[0][0]], "plan": "breakthrough", "turns": 3})
		var op2: Dictionary = ops2.find(r["id"])
		op2["prep"] = 15.0
		op2["damage"] = 70.0
		op2["due"] = c2.world.turn
		var called_off := 0
		for t in 20:
			c2.world.turn += 1
			called_off += int(ops2.advice(op2) == "cancel")
			check(ops2.advice(op2) != "waves", "no infantry waves from a Western command")
		check(called_off >= 12, "called off in most cases: %d of 20" % called_off)

func test_waves_cost_men_not_armour() -> void:
	var c = _new("")
	var ops = c.sim.offensives
	var op := _plan(c, "RUS", "waves", 1)
	var a: Dictionary = c.world.armies[op["armies"][0]]
	a["units"]["tank"] = 6
	var b := {"region": op["target"], "attacker": "RUS", "defender": "UKR", "attackers": [a["id"]], "defenders": [], "dug": 0, "op": op["id"], "waves": true,
		"attacker_loss": 0.28, "defender_loss": 0.1, "winner": "UKR"}
	c.world.regions[op["target"]]["dug_t"] = 6
	var s := float(a["strength"])
	c.sim.apply_battle(b)
	eq(int(a["units"]["tank"]), 6, "tanks stayed behind")
	check(float(a["strength"]) < s - 0.2, "men did not")
	eq(int(c.world.regions[op["target"]]["dug_t"]), 5, "the trenches wear down")
	eq(int(op["failed"]), 1)

func test_players_operation_asks_and_obeys() -> void:
	var c = _new("UKR")
	var ops = c.sim.offensives
	var op := _plan(c, "UKR", "infiltration", 2)
	op["damage"] = 25.0
	ops._decide(op)
	eq(op["ask"], "damage", "strikes bring the decision to the player")
	eq(op["stage"], "prep", "nothing happens without the player's word")
	check(ops.postpone(op["id"]), "postponed")
	eq(op["ask"], "")
	c.world.factions["UKR"]["stock"]["supply"] = 1000.0
	for k in ops.ACTIONS:
		check(ops.act(op["id"], k)["ok"], k + " works")
		check(not ops.act(op["id"], k)["ok"], k + " once a turn")
	op["stores"] = 100.0
	var supply := float(c.world.factions["UKR"]["stock"]["supply"])
	check(ops.cancel(op["id"]), "called off")
	eq(float(c.world.factions["UKR"]["stock"]["supply"]), supply + 70.0, "stores go back")
	eq(c.world.offensives_done[-1]["result"], "cancelled")

func test_preparation_beats_a_rushed_attack() -> void:
	var c = _new()
	var ops = c.sim.offensives
	var op := _plan(c, "UKR", "fires")
	check(ops._factor(op, 110.0, "clear") > ops._factor(op, 30.0, "clear") + 0.25, "readiness pays")
	op["plan"] = "breakthrough"
	for a in op["armies"]:
		c.world.armies[a]["units"]["tank"] = 10
	check(ops._factor(op, 100.0, "clear") > ops._factor(op, 100.0, "mud") + 0.15, "armour drowns in mud")
	op["plan"] = "infiltration"
	check(ops._factor(op, 60.0, "fog") > ops._factor(op, 60.0, "overcast"), "fog hides small groups")

func test_ai_wages_operations_and_state_saves() -> void:
	var c = _new("")
	for t in 8:
		c.step([])
	var w = c.world
	check(w.offensives.size() + w.offensives_done.size() > 0, "AI countries plan operations")
	var w2 = w.get_script().new()
	w2.from_dict(JSON.parse_string(JSON.stringify(w.to_dict())))
	eq(w2.offensives.size(), w.offensives.size(), "saved")
	eq(w2.next_offensive, w.next_offensive)
	c.world = w2
	c._wire("")
	for t in 4:
		c.step([])
	check(w2.turn == w.turn + 4, "a loaded campaign goes on")

func test_politics_hook() -> void:
	var c = _new()
	var ops = c.sim.offensives
	var was := float(ops.doctrine("RUS")["persist"])
	c.sim.events.effect({"do": "doctrine", "of": "THIS", "key": "persist", "add": -0.6}, "RUS", "")
	check(is_equal_approx(float(ops.doctrine("RUS")["persist"]), was - 0.6), "a decision shifts the doctrine")

func test_weather_is_steady_and_forecast_mostly_right() -> void:
	var c = _new()
	var wx = c.sim.weather
	var right := 0
	var n := 0
	for id in c.world.regions:
		eq(wx.at(id), wx.at(id))
		right += int(wx.forecast(id, 1)[0]["kind"] == wx.at(id, c.world.turn + 1))
		n += 1
	check(right > n * 0.7, "next week's forecast holds in %d of %d" % [right, n])

# ------------------------------------------------------------------ the player's hand (gc_field.gd)

func _assault(c) -> Dictionary:
	var op := _plan(c, "UKR")
	op["prep"] = 100.0
	op["stores"] = op["stores_need"]
	c.sim.offensives.launch(op["id"])
	return op

func test_weekly_orders_change_the_attack() -> void:
	var c = _new()
	var op := _assault(c)
	var fi = c.sim.field
	var b0 := {"attacker": "UKR", "defender": "RUS", "region": op["target"], "attackers": op["armies"], "defenders": [], "dug": 1}
	var got := {}
	for k in ["press", "main", "careful"]:
		check(fi.set_order(op["id"], k)["ok"], "order " + k)
		var b := b0.duplicate()
		c.sim.offensives.tag_battle(b)
		fi.tag_battle(b)
		got[k] = b
	check(got["main"]["factor"] > got["press"]["factor"] and got["main"]["loss_mult"] > got["press"]["loss_mult"], "one blow: stronger and bloodier")
	check(got["careful"]["factor"] < got["press"]["factor"] and got["careful"]["loss_mult"] < got["press"]["loss_mult"], "step by step: weaker and cheaper")
	fi.set_order(op["id"], "barrage")
	var st := float(op["stores"])
	fi.before_moves(op)
	check(float(op["stores"]) < st, "a barrage eats the stores")

func test_a_pause_holds_the_troops() -> void:
	var c = _new()
	var op := _assault(c)
	c.sim.field.set_order(op["id"], "regroup")
	c.sim.offensives.before_moves()
	for id in op["armies"]:
		check(str(c.world.armies[id].get("move_to", "")) != op["target"], "nobody attacks in a pause")

func test_player_operation_is_not_closed_over_his_head() -> void:
	var c = _new()
	var op := _assault(c)
	op["failed"] = 5
	c.sim.offensives._assault_turn(op)
	eq(op["ask"], "failed", "the player is asked")
	check(op in c.world.offensives, "and the operation goes on")

func test_every_incident_option_works() -> void:
	var c = _new()
	var fi = c.sim.field
	check(fi.incidents.size() >= 12, "incidents are loaded")
	var op := _plan(c, "UKR")
	c.world.factions["UKR"]["stock"] = {"supply": 90000.0, "manpower": 9000.0}
	for k in fi.incidents:
		for i in fi.incidents[k]["options"].size():
			op["incident"] = k
			op["ask"] = "incident"
			check(not "{" in fi.fill(op, fi.say(fi.incidents[k]["text"])), "names filled in " + k)
			var r: Dictionary = fi.answer(op["id"], i)
			check(r["ok"] and r["text"] != "", "%s option %d answers" % [k, i])
			eq(op["ask"], "", "the card is gone")
	check(op["log"].size() > 10, "all in the chronicle")

func test_an_incident_is_not_told_twice_while_others_wait() -> void:
	var c = _new()
	var fi = c.sim.field
	var op := _assault(c)
	var fit: Array = fi.incidents.keys().filter(func(k): return fi._fits(fi.incidents[k].get("when", {}), op))
	var came := []
	for t in 60:
		if came.size() == fit.size():
			break
		c.world.turn += 1
		op["incidents"] = []
		op["ask"] = ""
		fi.roll_incident(op)
		if op["ask"] == "incident":
			came.append(op["incident"])
	check(fit.size() >= 4, "there is something to tell")
	came.sort()
	fit.sort()
	eq(came, fit, "each comes once before any comes again")

func test_an_incident_names_the_town_properly() -> void:
	var c = _new()
	var fi = c.sim.field
	var op := _plan(c, "UKR")
	op["target"] = "ukr_volnovakha"
	var was: String = Tx.lang
	for x in [["ru", "под Волновахой"], ["uk", "під Волновахою"]]:
		Tx.lang = x[0]
		check(x[1] in fi.fill(op, fi.say(fi.incidents["wounded"]["text"])), "%s: %s" % x)
	Tx.lang = "ru"
	op["target"] = c.world.regions.keys().filter(func(r): return not c.sim.events.radiant.words["places"].has(r))[0]
	check("в регионе " in fi.fill(op, fi.say(fi.incidents["wounded"]["text"])), "a place without forms")
	Tx.lang = was

func test_success_can_be_exploited() -> void:
	var c = _new()
	var op := _assault(c)
	c.world.regions[op["target"]]["owner"] = "UKR"
	for id in op["armies"]:
		c.world.armies[id]["region"] = op["target"]
	c.sim.offensives.end_turn()
	var d: Dictionary = c.sim.field.debriefing("UKR")
	eq(d.get("result", ""), "success", "debriefing waits")
	var next: Array = c.sim.field.next_targets(d)
	check(not next.is_empty(), "there is land behind")
	var r: Dictionary = c.sim.field.conclude(d["id"], "exploit", next[0])
	check(r["ok"], "follow-up: " + r["text"])
	check(float(c.sim.offensives.op_on("UKR", next[0])["prep"]) >= 60.0, "with a running start")
	check(c.sim.field.debriefing("UKR").is_empty(), "debriefing closed")

func test_stand_changes_the_defence() -> void:
	var c = _new()
	var op := _plan(c, "RUS")
	op["intel"]["UKR"] = 70.0
	check(c.sim.field.set_stand(op["id"], "elastic", "UKR")["ok"], "stand ordered")
	c.sim.offensives.launch(op["id"])
	var b := {"attacker": "RUS", "defender": "UKR", "region": op["target"], "attackers": op["armies"], "defenders": [], "dug": 1}
	c.sim.offensives.tag_battle(b)
	c.sim.field.tag_battle(b)
	check(float(b["def_loss"]) < 1.0 and float(b["def_mult"]) < 1.0, "fewer losses, weaker hold")

func test_spoiling_attack_sets_back() -> void:
	var c = _new()
	var op := _plan(c, "RUS")
	op["intel"]["UKR"] = 70.0
	c.world.factions["UKR"]["stock"]["supply"] = 5000.0
	var before := float(op["prep"])
	var r: Dictionary = c.sim.field.spoil(op["id"], "UKR")
	check(r["ok"], r["text"])
	check(float(op["prep"]) < before, "preparation thrown back")
	check(not c.sim.field.can_spoil(op, "UKR")["ok"], "once a turn")

func test_field_state_survives_a_save() -> void:
	var c = _new()
	var op := _plan(c, "UKR")
	op["incident"] = "leak"
	op["ask"] = "incident"
	var p := "user://gc_field_test.json"
	c.world.save_json(p)
	var d = Campaign.new()
	check(d.load_game(p, "auto"), "loaded")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	var o2: Dictionary = d.sim.offensives.find(op["id"])
	check(d.sim.field.answer(op["id"], 0)["ok"], "the card still works")
	eq(o2["ask"], "", "answered")

func test_a_lost_staging_area_is_still_named_in_the_report() -> void:
	## The operation is called off when its last staging area falls; the report draws the place and calls it by name.
	var c = _new()
	var op := _plan(c, "UKR")
	var at: String = op["staging"]
	for n in c.world.regions[op["target"]]["neighbors"]:
		if c.world.regions[n]["owner"] == "UKR":
			c.world.set_owner(n, "RUS")
	c.sim.offensives._prep_turn(op)
	check(not c.sim.offensives.ops_of("UKR").has(op), "there is nowhere left to attack from")
	eq(op["staging"], at)

func test_the_archive_keeps_the_players_operations() -> void:
	## Twenty operations for all countries together: in a long war the others' pushed the player's out.
	var c = _new()
	var ops = c.sim.offensives
	var first := _plan(c, "UKR")
	ops.cancel(first["id"])
	for i in 30:
		ops.cancel(_plan(c, "RUS")["id"])
	check(c.world.offensives_done.any(func(d): return d["id"] == first["id"]), "ours is still there")
	eq(c.world.offensives_done.size(), ops.KEEP_DONE + 1, "theirs are not kept for ever")

func test_an_assault_that_can_reach_nobody_frees_its_armies() -> void:
	var c = _new()
	var ops = c.sim.offensives
	var op := _plan(c, "UKR")
	ops.launch(op["id"])
	for id in op["armies"]:
		c.world.armies[id]["region"] = c.world.factions["UKR"]["capital"]
	for n in c.world.regions[op["target"]]["neighbors"]:
		if c.world.regions[n]["owner"] == "UKR":
			c.world.set_owner(n, "RUS")
	ops.end_turn()
	check(ops.find(op["id"]).is_empty(), "called off")

func test_peace_calls_an_assault_off() -> void:
	## The armistice left the assault on Valuyki running: Russia, no longer an enemy, held its own land, and that counted as a liberated town.
	var c = _new()
	var ops = c.sim.offensives
	var op := _plan(c, "UKR")
	var t: String = op["target"]
	c.world.set_owner(t, "RUS")
	c.world.regions[t]["core"] = "RUS"
	ops.launch(op["id"])
	var land: int = c.world.regions_of("UKR").size()
	c.world.make_peace("RUS", "UKR")
	ops.end_turn()
	eq(str(c.world.offensives_done[-1]["result"]), "cancelled")
	eq(c.world.regions_of("UKR").size(), land, "nothing is taken after the peace")
