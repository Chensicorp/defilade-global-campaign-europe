extends "res://tests/gc_test.gd"
## One source of truth (docs/design/18-one-truth.md): every man and machine is accounted for, the windows' figures come from the same functions as the turn's, and nobody writes past the one owner of a fact.
## A loaded save is the same campaign: test_truth_save.gd.

const Campaign := preload("res://core/gc_campaign.gd")
const Outcome := preload("res://core/gc_outcome.gd")
const Losses := preload("res://tests/field_losses.gd")
const KINDS := ["tank", "ifv", "artillery"]

var dice := RandomNumberGenerator.new()
var fought := 0

func _game(who: String, seed: int):
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", seed, who)
	return c

func _week(c, tactical := false) -> void:
	## tactical: the player's battles come back from Defilade with a result, as submit_result() gets it.
	c.tactical_battles = tactical
	c.step(c.advisor_orders())
	while tactical and c.phase == c.Phase.BATTLES:
		var b: Dictionary = c.world.pending_battles[0]
		dice.seed = hash("%d|%s" % [c.world.turn, b["region"]])
		check(c.submit_result(b["region"], Losses.result(b, c.player, dice.randf() < 0.5, dice)), "the result is taken")
		fought += 1
	c.auto_resolve_pending()

func _count(c, f: String) -> Dictionary:
	var m = c.sim.machines
	var out := {"men": m.men(f), "stock": float(c.world.factions[f]["stock"]["manpower"])}
	for k in KINDS:
		out[k] = m.field(f, k) + int(m.park(f)["depot"].get(k, 0))
	return out

func _sides(c) -> Array:
	return c.world.factions.keys().filter(func(f): return c.world.factions[f]["alive"] and not c.sim.machines.park(f).is_empty())

# ------------------------------------------------------------------ men and machines

func test_every_man_and_machine_is_accounted_for() -> void:
	## What an army or a depot has gained or lost in a week stands in the week's ledger, line by line.
	## Every third week the battles are fought in Defilade.
	for who in ["UKR", "RUS"]:
		fought = 0
		var c = _game(who, 5)
		for i in 12:
			var was := {}
			for f in _sides(c):
				was[f] = _count(c, f)
			_week(c, i % 3 == 0)
			for f in was:
				if not c.world.factions[f]["alive"]:
					continue
				var n: Dictionary = c.sim.machines.park(f)["weeks"][-1]
				var g := func(k: String) -> float: return float(n.get(k, 0.0))
				var now := _count(c, f)
				var men: float = was[f]["men"] + g.call("men_new") + g.call("men_fill") + g.call("men_gift") + g.call("men_lent") + g.call("men_guard") - g.call("men_away") - g.call("men_passed") - g.call("men_lost")
				check(absf(men - now["men"]) < 0.5, "%s week %d: men by the ledger %d, in the armies %d" % [f, i + 1, men, now["men"]])
				for k in KINDS:
					var x: float = was[f][k] + g.call(k + "_works") + g.call(k + "_allies") + g.call(k + "_stores") + g.call(k + "_repair") + g.call(k + "_gift") + g.call(k + "_lent") + g.call(k + "_taken") - g.call(k + "_lost") - g.call(k + "_passed")
					check(absf(x - now[k]) < 0.5, "%s week %d: %s by the ledger %d, really %d" % [f, i + 1, k, x, now[k]])

		check(fought > 0, "%s: some battles came from Defilade" % who)

func test_the_week_brings_what_the_window_says() -> void:
	## The supply desk's figures (gc_supply_desk) are the turn's own: income, convoys, the bill of the troops.
	for who in ["UKR", "RUS"]:
		var c = _game(who, 5)
		_week(c)
		var s = c.sim
		s.update_supply()
		var st: Dictionary = c.world.factions[who]["stock"]
		var was := float(st["supply"])
		var due: float = s.week_supply(who) - s.upkeep(who)
		var men: Dictionary = s.machines.recruits_ahead(who, 1)[0]
		var had := float(st["manpower"])
		s.economy()
		check(absf(maxf(0.0, was + due + float(c.world.factions[who]["aid_last"])) - float(st["supply"])) < 0.01, "%s: supply %.1f" % [who, float(st["supply"])])
		check(absf(had + men["call"] + men["aid"] - float(st["manpower"])) <= 1.0, "%s: men %d" % [who, int(st["manpower"])])

func test_a_region_changes_hands_whole() -> void:
	## Whoever takes or gives back a district, nothing of the old master is left on it.
	var c = _game("UKR", 5)
	var w = c.world
	var id := "ukr_sumy"
	w.regions[id].merge({"dug_t": 9, "siege": "RUS", "siege_left": 2, "pocket_t": 1, "guard_t": 99, "depot": {"owner": "UKR", "store": 100.0}, "build": {"kind": "fort"}}, true)
	w.set_owner(id, "RUS")
	for k in ["dug_t", "siege", "siege_left", "pocket_t", "guard_t", "depot", "build"]:
		check(not w.regions[id].has(k), k)
	eq([w.regions[id]["owner"], w.regions[id]["taken_from"], int(w.regions[id]["taken_t"])], ["RUS", "UKR", int(w.turn)])

func test_the_calendar_is_one() -> void:
	## The date a window promises is the date the game reaches.
	var c = _game("UKR", 5)
	var w = c.world
	var said := []
	for i in 80:
		said.append([w.date_at(w.turn + i), w.season(w.turn + i)])
	for i in 80:
		eq([said[i][0]["month"], said[i][0]["year"], said[i][1]], [w.month, w.year, w.season()], "week %d" % i)
		w.next_week()

# ------------------------------------------------------------------ the owners of the facts

const OWNERS := [
	# [what is written or defined, the files that may, how many times]
	["\\[\"owner\"\\] = ", {"gc_world.gd": 2}],                              # set_owner and the start of the campaign
	["\\bwars\\.(append|erase)\\(", {"gc_world.gd": 4}],                      # open_war, make_peace, the start
	["\\barmies\\.erase\\(", {"gc_sim.gd": 3}],                              # dissolve, merge, disband_guard
	["\\[\"people\"\\] [-+]?= ", {"gc_machines.gd": 2, "gc_world.gd": 1}],    # set_men; whole numbers after loading
	["\\[\"(taken_t|taken_from)\"\\] = ", {"gc_world.gd": 2}],
	["const MONTHS\\b", {"gc_lang.gd": 1}],
	["ru not in \\[\"\", \"<null>\"\\]", {"gc_lang.gd": 1}],                  # Lang.person
	["\\[\"fort\"\\] = ", {"gc_works.gd": 1, "gc_world.gd": 1, "gc_sim.gd": 1}],    # set_fort; the start of the campaign; a battle for the forward trench
	["TERRAIN_DEFENCE", {"gc_sim.gd": 2}],                                   # sim.cover
	["WINTER_ATTACK", {"gc_sim.gd": 2}],                                     # sim.season_factor
	["const TRUCE_TURNS\\b", {"gc_world.gd": 1}],
	["const PROVOCATION_TURNS\\b", {"gc_diplomacy.gd": 1}],
	["const EMPTY_FIGHTS\\b", {"gc_world.gd": 1}],
	["const WEEKS\\b", {"gc_outcome.gd": 1}],
	["\\bturn \\+= ", {"gc_world.gd": 1, "gc_standalone.gd": 2}],              # next_week; the screenshot stand
]

func test_nobody_writes_past_the_owner() -> void:
	## A new copy of a fact or a formula fails here: ask the owner instead, or enter the new owner with its reason.
	var files := {"main.gd": "res://main.gd"}
	for d in ["core", "ui"]:
		for f in DirAccess.get_files_at("res://" + d):
			if f.ends_with(".gd"):
				files[f] = "res://%s/%s" % [d, f]
	for rule in OWNERS:
		var re := RegEx.create_from_string(rule[0])
		check(re.is_valid(), rule[0])
		var found := {}
		for f in files:
			var n := 0
			for line in FileAccess.get_file_as_string(files[f]).split("\n"):
				if not line.strip_edges().begins_with("#"):
					n += re.search_all(line).size()
			if n > 0:
				found[f] = n
		eq(found, rule[1], rule[0])

# ------------------------------------------------------------------ deadlines

func test_one_length_of_the_campaign() -> void:
	for who in ["UKR", "RUS", "POL"]:
		var c = _game(who, 3)
		var a: Dictionary = c.sim.outcome.aim(who)
		eq(int(a["until"]), int(c.world.turn) + Outcome.WEEKS, who)
		eq(c.sim.outcome.weeks_left(who), Outcome.WEEKS, who)
