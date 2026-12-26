extends "res://tests/gc_test.gd"
## One source of truth (docs/design/18-one-truth.md): a loaded save is the same campaign to the last figure.

const Campaign := preload("res://core/gc_campaign.gd")
const P := "user://test_truth.json"

func _game(who: String, seed: int):
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", seed, who)
	return c

func _week(c) -> void:
	c.step(c.advisor_orders())
	c.auto_resolve_pending()

func _differs(a, b, at := "") -> Array:
	## Where two states part: numbers by value, as JSON knows no whole ones.
	if (a is int or a is float) and (b is int or b is float):
		return [] if is_equal_approx(float(a), float(b)) or absf(float(a) - float(b)) < 0.000001 else ["%s: %s / %s" % [at, a, b]]
	if a is Dictionary and b is Dictionary:
		var out := []
		for k in a:
			out.append_array(_differs(a[k], b[k], at + "/" + str(k)) if b.has(k) else [at + "/" + str(k) + " is missing after"])
		for k in b:
			if not a.has(k):
				out.append(at + "/" + str(k) + " is new after")
		return out
	if a is Array and b is Array:
		if a.size() != b.size():
			return ["%s: %d / %d entries" % [at, a.size(), b.size()]]
		var out := []
		for i in a.size():
			out.append_array(_differs(a[i], b[i], "%s[%d]" % [at, i]))
		return out
	return [] if str(a) == str(b) else ["%s: %s / %s" % [at, str(a).left(80), str(b).left(80)]]

func _loaded(c):
	check(c.world.save_json(P))
	var d = Campaign.new()
	check(d.load_game(P, "auto", "res://data"))
	return d

func _shown(c) -> Dictionary:
	## The figures of the windows.
	var f: String = c.player
	var s = c.sim
	var out := {"level": s.logistics.level.duplicate(), "traffic": s.logistics.traffic.duplicate(), "income": s.income(f), "upkeep": s.upkeep(f),
		"machines": s.machines.forecast(f, 6), "men": s.machines.recruits_ahead(f, 6), "summary": c.summary(), "weeks_left": s.outcome.weeks_left(f),
		"have": s.outcome.have(f), "targets": s.offensives.targets(f), "aim": s.outcome.aim(f).duplicate(true), "enemies": c.world.enemies_of(f)}
	if s.staff.on(f):
		out["staff"] = [s.staff.facts(), s.staff.dirty(), s.staff.forecast(), s.staff.europe_share()]
	return out

func test_a_loaded_save_is_the_same_campaign() -> void:
	## Nothing that decides anything lives outside the save: the state, the windows and the week after are the same.
	for who in ["UKR", "RUS", "POL"]:
		var c = _game(who, 11)
		for i in 9:
			_week(c)
			if i % 4 != 0:
				continue
			var d = _loaded(c)
			c.sim.logistics.ready()
			d.sim.logistics.ready()
			for x in _differs(c.world.to_dict(), d.world.to_dict()).slice(0, 6):
				check(false, "%s week %d, state %s" % [who, i + 1, x])
			for x in _differs(_shown(c), _shown(d)).slice(0, 6):
				check(false, "%s week %d, window %s" % [who, i + 1, x])
			_week(c)
			_week(d)
			for x in _differs(c.world.to_dict(), d.world.to_dict()).slice(0, 6):
				check(false, "%s, the week after week %d: %s" % [who, i + 1, x])
