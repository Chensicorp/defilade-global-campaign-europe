extends "res://tests/gc_test.gd"

const Campaign := preload("res://core/gc_campaign.gd")

func run(seed: int, turns: int) -> Object:
	var c = Campaign.new()
	c.new_game("res://data", "scenario_europe.json", seed)
	for i in turns:
		if c.world.winner != "":
			break
		c.step([])
	return c

func test_ai_war_is_deterministic() -> void:
	var a = run(42, 30)
	var b = run(42, 30)
	eq(JSON.stringify(a.world.to_dict()), JSON.stringify(b.world.to_dict()), "same seed, same war")

func test_ai_war_moves_the_front() -> void:
	var c = run(42, 40)
	var captures := 0
	var battles := 0
	for e in c.world.log:
		if e["kind"] == "capture":
			captures += 1
		if e["kind"] == "battle":
			battles += 1
	check(captures >= 5, "regions change hands: %d" % captures)
	check(battles >= 3, "battles happen: %d" % battles)
	print("    after %d turns: %s" % [c.world.turn - 1, JSON.stringify(c.summary()["factions"])])

func test_economy_stays_sane() -> void:
	var c = run(9, 40)
	for f in c.world.factions:
		var st: Dictionary = c.world.factions[f]["stock"]
		check(float(st["supply"]) >= 0.0 and float(st["manpower"]) >= 0.0, "no negative stock for " + f)

func test_phase_machine_guards_transitions() -> void:
	var c = Campaign.new()
	c.new_game("res://data", "scenario_europe.json", 5, "WEST")
	c.tactical_battles = true
	c.every_skirmish = true
	eq(c.phase_name(), "ORDERS", "a new campaign waits for orders")
	var seen := []
	c.phase_changed.connect(func(a, b): seen.append([a, b]))
	for i in 40:
		if c.phase != c.Phase.ORDERS:
			break
		c.step(c.advisor_orders())
	if c.phase == c.Phase.BATTLES:
		eq(c.step([]), {}, "no new turn while battles wait")
		check(not c.submit_result("no_such_region", {}), "unknown battle refused")
		c.auto_resolve_pending()
		check(c.phase != c.Phase.BATTLES, "auto-resolve closes the turn")
		check(seen.size() >= 2, "transitions signalled: %s" % [seen])
	else:
		check(c.phase == c.Phase.OVER, "war ended without player battles")
	eq(c.summary()["phase"], c.phase_name(), "summary reports the phase")
