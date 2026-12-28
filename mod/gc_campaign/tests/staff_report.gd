extends SceneTree
## Not a test: the campaign of the Russian General Staff played by a simple stand-in, to see that both paths can be won and lost.
## godot --headless --path mod/gc_campaign --script res://tests/staff_report.gd -- STYLE SEED [SKILL] [verbose]
## STYLE: shy | sly | greedy | patient (hydra; patient counts the money and spares the front), liar | honest (reform). SKILL as in player_report: 0.0 average, 0.2 good; "auto": the commanders fight.
const Campaign := preload("res://core/gc_campaign.gd")
const Player := preload("res://tests/player_report.gd")
const Losses := preload("res://tests/field_losses.gd")
const STYLES := {
	"shy": {"path": "hydra", "levels": 1, "tribute": 1, "tone": 1, "report": "truth"},
	"sly": {"path": "hydra", "levels": 2, "tribute": 1, "tone": 2, "report": "lie"},
	"greedy": {"path": "hydra", "levels": 3, "tribute": 2, "tone": 2, "report": "lie"},
	"patient": {"path": "hydra", "levels": 3, "tribute": 1, "tone": 2, "report": "lie"},
	"liar": {"path": "reform", "tone": 2, "report": "lie"},
	"honest": {"path": "peace", "tone": 1, "report": "truth"},
	"conqueror": {"path": "europe", "tone": 1, "report": "truth"}}

var c = null
var S = null
var st := {}
var rng := RandomNumberGenerator.new()

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var style: Dictionary = STYLES[args[0]]
	c = Campaign.new()
	c.Difficulty.chosen = Player.level()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", int(args[1]), "RUS")
	S = c.sim.staff
	S.choose(style["path"])
	st = S.s()
	rng.seed = int(args[1]) * 13 + 5
	var fights: bool = args.size() > 2 and args[2] != "auto"
	var skill := float(args[2]) if fights else 0.0
	c.tactical_battles = fights
	var won := 0
	var fought := 0
	var reports := {}
	var picks := [1, 0]
	var windows := 0
	var pages := 0
	while st["ending"] == "" and c.world.turn < 260:
		S.set_tone(int(style["tone"]))
		if S.hydra():
			if args[0] == "patient":
				_thrifty()
			else:
				_hydra(style)
		elif not S.in_power():
			_reform()
		elif S.goal() == "europe":
			_europe()
		else:
			S.set_goal("peace")
			S.stop_war()
			if not S.over() and not S.foreign_land().is_empty() and float(st["army"]) > 45.0 and float(st["talks"]) < 80.0:
				S.give_back(S.foreign_land()[0])
		if st["ending"] != "":
			break
		windows += int(not st["ask"].is_empty())
		pages += int(S.Stories.is_page(str(st["ask"].get("card", ""))))
		if S.can_report():
			var ids: Array = S.report_options().filter(func(x): return x["ok"]).map(func(x): return x["id"])
			var id: String = "done" if "done" in ids else ("lie" if style["report"] == "lie" and "lie" in ids and st["lies"].size() < 3 else ("blame" if "blame" in ids and S.order_left() == 0 and float(st["trust"]) < 35.0 else ("truth" if "truth" in ids else "")))
			if id != "":
				S.report(id)
				reports[id] = int(reports.get(id, 0)) + 1
		if st["ask"].get("kind", "") == "card":
			var opts: Array = S.card(st["ask"]["card"])["options"]
			var best := 0
			var score := -999.0
			for i in opts.size():
				var x := 0.0
				if not S.can_answer(opts[i]):
					continue
				for k in opts[i]["fx"]:
					if S.FX.has(k):
						x += float(opts[i]["fx"][k]) * int(S.FX[k][1]) * (0.02 if k == "supply" else 1.0)
					elif k == "cash":
						x += float(opts[i]["fx"][k]) * 0.1
				if x > score:
					score = x
					best = i
			S.answer(best)
		st["ask"] = {}
		c.step(c.advisor_orders())
		while c.phase == c.Phase.BATTLES:
			var b: Dictionary = c.world.pending_battles[0]
			if b.has("sortie"):
				c.settle(b["region"], "commander")      # a raid or an ambush has odds and losses of its own (gc_sortie)
				continue
			var ok: bool = rng.randf() < clampf(c.sim.showdown.odds(b, "RUS") + Player.fewer(c) + skill + 0.6 * log(_force("RUS") / _force(b["defender"] if b["attacker"] == "RUS" else b["attacker"])), 0.02, 0.98)
			c.submit_result(b["region"], Losses.result(b, "RUS", ok, rng))
			fought += 1
			won += int(ok)
		for e in c.world.player_events.duplicate():
			var o: Array = c.sim.events.events[e["id"]]["options"]
			var fine: Array = range(o.size()).filter(func(i): return not o[i].get("effects", []).any(func(x): return str(x.get("do", "")) in ["peace", "coup"]))
			c.sim.events.choose(e["id"], fine[rng.randi() % fine.size()] if not fine.is_empty() else 0)
		if args.size() > 3 and c.world.turn % 6 == 0:
			_line()
	if args.size() > 3:
		_line()
		for l in st["log"]:
			print("   %d %s" % [int(l["turn"]), l["text"]])
	print("STAFF %s seed %s %s: %s (%s) turn %d | land %.1f of %.1f | trust %.0f knows %.0f army %.0f dirty %.2f | cash %.0f abroad %.0f talks %.0f %s | fought %d won %d | %s | europe %.2f clients %d | stab %.0f" % [args[0], args[1], args[2] if args.size() > 2 else "auto",
		st["ending"], c.sim.outcome.aim("RUS")["verdict"], c.world.turn, c.world.land("RUS"), st["land0"], st["trust"], st["knows"], st["army"], S.dirty(), st["cash"], st["abroad"], st["talks"], str(st["earned"].values().map(func(x): return int(x))),
		fought, won, str(reports), S.europe_share(), st["clients"].size(), c.world.factions["RUS"]["stability"]])
	print("TALES %s %s: weeks %d, windows %d, pages %d: %s" % [args[0], args[1], S.war_weeks(), windows, pages, " ".join(S.stories.tales().keys())])
	quit()

func _force(f: String) -> float:
	return Player.field_force(c.sim.politics, f)

func _line() -> void:
	print("  t%d land %.1f trust %.0f knows %.0f army %.0f dirty %.2f cash %.0f abroad %.0f talks %.0f week %.0f lies %d | stab %.0f ws %.0f supply %.0f men %.0f | eu %.2f wars %d" % [c.world.turn, c.world.land("RUS"), st["trust"], st["knows"], st["army"], S.dirty(), st["cash"], st["abroad"], st["talks"], st["week"], st["lies"].size(),
		c.world.factions["RUS"]["stability"], c.world.factions["RUS"]["war_support"], c.world.factions["RUS"]["stock"]["supply"], c.world.factions["RUS"]["stock"]["manpower"], S.europe_share(), c.world.enemies_of("RUS").size()])

func _thrifty() -> void:
	## Gerasimov with a head for figures: no money on presents before they are needed, no theft from the trenches, supplies bought for a hungry front.
	var knows := float(st["knows"])
	var cash := func() -> float: return float(st["cash"])
	for b in S.BRANCHES:
		S.set_level(b, 3 if knows < 35.0 else (2 if knows < 75.0 else 1))
	S.set_level("build", 0)
	S.set_level("arms", 1 if c.world.land("RUS") < float(st["land0"]) - 1.5 else 2)
	S.set_tribute(1)
	for p in S.present():
		if float(p["loyalty"]) < 24.0 and S.can("bonus", p["id"])["ok"]:
			S.act("bonus", p["id"])
		elif float(p["loyalty"]) > 50.0 and float(p["account"]) > 50.0 and S.can("squeeze", p["id"])["ok"]:
			S.act("squeeze", p["id"])
	if knows > 35.0:
		S.gift()
	if float(st["trust"]) < 45.0:
		S.parade()
	if float(c.world.factions["RUS"]["stock"]["supply"]) < 400.0 and cash.call() > 80.0:
		S.help()
	S.move("crypto")
	if cash.call() > 90.0:
		S.move("gold")
	S.set_talking(float(st["abroad"]) >= S.TALKS_FROM and float(st["talks"]) < 100.0)
	if S.can_sign()["ok"]:
		S.persuade()
	elif S.can_run()["ok"] and (knows > 96.0 or float(st["trust"]) < 4.0):
		S.run_away()

func _hydra(style: Dictionary) -> void:
	for b in S.BRANCHES:
		S.set_level(b, int(style["levels"]) if float(st["knows"]) < 75.0 else 1)
	S.set_tribute(int(style["tribute"]))
	for p in S.present():
		if float(p["loyalty"]) < 25.0 and S.can("bonus", p["id"])["ok"]:
			S.act("bonus", p["id"])
		elif float(p["loyalty"]) > 55.0 and float(p["account"]) > 60.0 and S.can("squeeze", p["id"])["ok"]:
			S.act("squeeze", p["id"])
	if float(st["knows"]) > 35.0:
		S.gift()
	if float(st["trust"]) < 60.0:
		S.parade()
	for l in st["lies"]:
		if float(st["cash"]) > 60.0:
			S.film(l["region"])
	S.move("crypto")
	if float(st["cash"]) > 100.0:
		S.move("gold")
	if float(st["cash"]) > 200.0 and float(st["knows"]) < 60.0:
		S.move("bank")
	S.set_talking(float(st["talks"]) < 100.0)
	if S.can_sign()["ok"]:
		S.persuade()
	elif S.can_run()["ok"] and (float(st["knows"]) > 92.0 or float(st["trust"]) < 6.0):
		S.run_away()

func _reform() -> void:
	for p in S.present():
		if S.can("jail", p["id"])["ok"] and float(st["trust"]) > 35.0:
			S.act("jail", p["id"])
		elif S.can("turn", p["id"])["ok"] and not p["head"] and float(st["trust"]) <= 35.0:
			S.act("turn", p["id"])
	for p in S.present():
		if not p["case"] and p["state"] == "in" and S.can("case", p["id"])["ok"] and float(p["dossier"]) < 60.0:
			S.act("case", p["id"])
	if S.can_take_power()["ok"] and S.power_chance() > 0.8:
		S.take_power()

func _europe() -> void:
	for f in S.candidates():
		var busy: bool = c.sim.outcome.wars("RUS").size() > 2
		var x: float = S.yield_chance(f)
		if S.can_ultimatum(f)["ok"] and (x > 0.5 or (c.world.at_war("RUS", f) and x > 0.2) or (not busy and x >= 0.25) or (c.sim.outcome.wars("RUS").is_empty() and x >= 0.05)):
			S.ultimatum(f)
			return
