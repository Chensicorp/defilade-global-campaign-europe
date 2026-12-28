extends SceneTree
## Not a test: a year of operations led by a simple stand-in for the player, with weekly orders, incidents, reserves and follow-ups.
## Shows whether the player's tools are worth using and how many cards they mean.
## godot --headless --path mod/gc_campaign --script res://tests/player_report.gd -- [turns] [seed] [country] [verbose | fight SKILL | auto 0] [COURSE] [sorties | -] [govern]
## govern: the stand-in also runs the country: trips, deals, reforms, bargains, elections when the polls are good. The courses are set once.
## sorties: a raid or an ambush every week it is possible, six of ten succeed.
## fight SKILL: the battles go to Defilade; a stand-in wins them with the chance on paper + SKILL (0.0 average, 0.2 good).
## noops: plans no operation of its own. The level of difficulty comes from the environment: GC_LEVEL=recruit|officer|general.
## COURSE: a set of political courses kept all year (COURSES below), or one line as "call:1"; squads and guns they add count in the fights.
const COURSES := {"quiet": {}, "cost": {"lives": 1, "call": 1, "works": 1, "word": 1, "friends": 1}, "allies": {"lives": -1, "word": -1, "friends": -1},
	"mixed": {"call": 1, "works": 1, "word": -1, "friends": -1}}
const Campaign := preload("res://core/gc_campaign.gd")
const Losses := preload("res://tests/field_losses.gd")      # what real battles of Defilade cost

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var turns: int = int(args[0]) if args.size() > 0 else 48
	var who: String = args[2] if args.size() > 2 else "UKR"
	var c = Campaign.new()
	c.Difficulty.chosen = level()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", int(args[1]) if args.size() > 1 else 1, who)
	var fights: bool = args.size() > 4 and args[3] == "fight"
	var skill := float(args[4]) if fights else 0.0
	var grades := {}
	c.tactical_battles = fights
	var kept := {}
	var politics: bool = args.size() > 5
	if politics:
		kept = COURSES.get(args[5], {}) if not args[5].contains(":") else {args[5].get_slice(":", 0): int(args[5].get_slice(":", 1))}
	var fd: Dictionary = c.world.factions[who]
	var P = c.sim.politics
	var aid := 0.0
	var low := 100.0
	var cracks := []      # gc_giant: strain/what the map says, every six weeks; then the parts of it at the end
	var track := []       # stability/support/weariness/majority every nine weeks
	var governs: bool = "govern" in args
	var ops = c.sim.offensives
	var fi = c.sim.field
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var cards := {}
	var results := {}
	for t in turns:
		if politics and (not governs or t == 0):
			fd["courses"] = kept.duplicate()
		if governs:
			govern(c, who)
		aid += maxf(0.0, float(fd.get("aid_last", 0.0)))
		low = minf(low, float(fd["stability"]))
		if t % 9 == 0 and not c.sim.home.of(who).is_empty():
			track.append("%d/%d/%d/%d" % [int(fd["stability"]), int(fd["war_support"]), int(c.sim.home.of(who)["weary"]), int(c.sim.home.of(who)["majority"])])
		if t % 6 == 0 and c.sim.giant.on() and not c.sim.giant.over():
			cracks.append("%d/%d" % [int(c.sim.giant.value("strain")), int(c.sim.giant.pressure())])
		var busy := true
		while busy:
			busy = false
			for op in ops.ops_of(who).duplicate():
				var ask: String = str(op["ask"])
				if ask == "":
					continue
				cards[ask] = int(cards.get(ask, 0)) + 1
				busy = true
				match ask:
					"incident":
						var n: int = fi.incident_of(op)["options"].size()
						var i := rng.randi() % n
						if not fi.can_answer(op, i)["ok"] or not fi.answer(op["id"], i)["ok"]:
							fi.answer(op["id"], 0)
						op["ask"] = ""
					"week", "failed":
						var tired: bool = ops._troops(op).any(func(a): return float(a["org"]) < 0.35)
						if ask == "failed" and int(op["failed"]) >= 3:
							ops.cancel(op["id"])
						elif tired:
							fi.set_order(op["id"], "regroup")
						elif not fi.set_order(op["id"], "barrage")["ok"]:
							fi.set_order(op["id"], "careful")
						op["ask"] = ""
						if ask == "failed" and op in c.world.offensives and not fi.reserves(op).is_empty():
							fi.reinforce(op["id"], fi.reserves(op)[0][0])
					_:
						if ops.advice(op) == "go":
							ops.launch(op["id"])
						else:
							ops.postpone(op["id"])
			var d: Dictionary = fi.debriefing(who)
			if not d.is_empty():
				busy = true
				cards["debrief"] = int(cards.get("debrief", 0)) + 1
				results[d["result"]] = int(results.get(d["result"], 0)) + 1
				var next: Array = fi.next_targets(d)
				if next.is_empty() or not fi.conclude(d["id"], "exploit", next[0])["ok"]:
					fi.conclude(d["id"], "fortify")
		if ops.ops_of(who).size() < 2 and not "noops" in args:
			var best := {}
			var score := 0.0
			for t2 in ops.targets(who):
				if ops.ops_of(who).any(func(o): return o["target"] == t2):
					continue
				var near: Array = ops.free_armies(who, t2, 1).slice(0, 4).map(func(x): return x[0])
				if near.is_empty():
					continue
				var o := {"faction": who, "target": t2, "armies": near, "plan": "fires", "turns": 3, "camouflage": true}
				var e: Dictionary = ops.preview(o)
				var worth: float = float(e["ratio"]) * (3.0 if c.world.regions[t2].get("core", "") == who else 1.0) * (1.5 if c.world.hub(t2) else 1.0)     # the aim: its own land first, the key towns above all
				if float(e["ratio"]) > 1.3 and worth > score:
					score = worth
					best = o
			if not best.is_empty():
				ops.plan(best)
		for v in ops.known(who):
			if not v["assault"]:
				fi.spoil(v["id"], who)
			fi.set_stand(v["id"], "elastic", who)
		# Everything else as the AI would do it: recruits and the moves of armies outside operations.
		var orders: Array = c.advisor_orders().filter(func(o): return o["kind"] != "offensive")
		if fights and "sorties" in args and c.phase == c.Phase.ORDERS:
			var goals := []
			for v in ops.known(who):
				goals.append(["raid", v["staging"], v["id"]])
			for e in c.world.enemies_of(who):
				if c.sim.nation.active(e):
					for j in c.sim.logistics.junctions(who, e):
						goals.append(["ambush", j[0], ""])
			for q in goals:
				if c.start_sortie(q[0], q[1], q[2])["ok"]:
					var ok := rng.randf() < 0.6
					c.submit_result(q[1], {"outcome": "won" if ok else "lost", "men_start": {"BLUE": 100, "RED": 100}, "units_left": {},
						"men_left": {"BLUE": 75 if ok else 40, "RED": 20 if ok else 70}})
					grades["%s %s" % [q[0], "won" if ok else "lost"]] = int(grades.get("%s %s" % [q[0], "won" if ok else "lost"], 0)) + 1
					break
		c.step(orders)
		while c.phase == c.Phase.BATTLES:
			var b: Dictionary = c.world.pending_battles[0]
			if b.has("sortie"):          # no odds of the staff there: the commander takes the party out
				c.settle(b["region"], "commander")
				continue
			var won: bool = rng.randf() < clampf(c.sim.showdown.odds(b, who) + fewer(c) + skill + 0.6 * log(field_force(P, who) / field_force(P, b["defender"] if b["attacker"] == who else b["attacker"])), 0.02, 0.98)
			c.submit_result(b["region"], Losses.result(b, who, won, rng))
			var g := "%s %s" % ["attack" if c.sim.showdown.last["attack"] else "defence", c.sim.showdown.last["grade"]]
			grades[g] = int(grades.get(g, 0)) + 1
		for e in c.world.player_events.duplicate():
			if str(e["id"]).begins_with("home_") or str(e["id"]) == "ally_deal":
				c.sim.events.choose(e["id"], (0 if str(e["id"]) == "ally_deal" else wise(c, who)) if governs else c.sim.events.best_option(c.sim.events.events[e["id"]]))
				continue
			# Any answer but the one that ends the war: the year is the measure.
			var opts: Array = c.sim.events.events[e["id"]]["options"]
			var fine: Array = range(opts.size()).filter(func(i): return not opts[i].get("effects", []).any(func(x): return str(x.get("do", "")) == "peace"))
			c.sim.events.choose(e["id"], fine[rng.randi() % fine.size()] if not fine.is_empty() else 0)
	var held: float = c.world.land_in(c.world.regions.keys().filter(func(id): return c.world.regions[id]["core"] == who and c.world.regions[id]["owner"] == who))
	print("%s holds %.1f of its own, %.1f in all; operations %s; cards %s" % [who, held, c.world.land(who), results, cards])
	var flow := {}
	for e in c.world.log:
		if e["kind"] in ["capture", "surrender"] and c.world.regions.get(e.get("region", ""), {}).has("area"):
			var k := "%s from %s" % [e["kind"], e.get("from", e.get("faction", ""))]
			flow[k] = float(flow.get(k, 0.0)) + 1.0
			if e["kind"] == "capture" and c.world.hub(e["region"]):
				flow[k + " key"] = float(flow.get(k + " key", 0.0)) + 1.0
	var by := {}
	for e in c.world.log:
		if e["kind"] == "offensive" and "succeeds" in str(e["text"]) or "удалась" in str(e.get("text", "")):
			by[e.get("faction", "?")] = int(by.get(e.get("faction", "?"), 0)) + 1
	print("FLOW ", flow, " won operations ", by)
	if politics:
		var aim: Dictionary = c.sim.outcome.aim(who)
		print("END %s: %s on turn %s, %d of %d" % [" ".join(args.slice(1)), aim.get("verdict", ""), str(aim.get("card", {}).get("turn", "-")), c.sim.outcome.have(who), int(aim.get("need", 0))])
		print("SUM %s | held %.1f all %.1f | support %.0f stability %.0f (lowest %.0f) | aid %.0f | infantry lost %.0f | stock %.0f men %.0f | war %s" % [" ".join(args.slice(1)), held, c.world.land(who),
			fd["war_support"], fd["stability"], low, aid, float(fd.get("losses", {}).get("infantry", 0.0)), fd["stock"]["supply"], fd["stock"]["manpower"], str(c.world.at_war("RUS", "UKR"))])
	if c.sim.giant.on():
		var G = c.sim.giant
		print("GIANT %s week %s | %s | %s | back %.2f taken %.1f men lost %d of %d risings %d rus %d/%d falls %d" % [G.fate(), str(G.of().get("ended", "-")), " ".join(cracks), G.parts(), float(G.of().get("back", G.back())), G.taken(), int(G.lost_men()), int(G.of()["men0"]),
			G.risings(), int(c.world.factions["RUS"]["stability"]), int(c.world.factions["RUS"]["war_support"]), int(c.world.factions["RUS"].get("falls", 0))])
	var H: Dictionary = c.sim.home.of(who)
	if not H.is_empty():
		print("TRACK ", " ".join(track))
		print("HOME weary %.0f majority %.0f falls %d voted %d (%.0f%%) delays %d | trust %s" % [H["weary"], H["majority"], int(fd.get("falls", 0)), int(H["voted"]), float(H.get("result", 0.0)), int(H["delays"]),
			", ".join(c.sim.allies.of(who).keys().map(func(a): return "%s %.0f" % [a, c.sim.allies.trust(who, a)]))])
	if fights:
		print("battles fought: ", grades)
	elif args.size() > 3:
		for d in c.world.offensives_done:
			if d["faction"] == who:
				print("== %s %s %s" % [d["name"], d["target"], d["result"]])
				for l in d["log"]:
					print("   ", l)
	quit()

static func field_force(P, f: String) -> float:
	## What politics adds to a side on the Defilade battlefield (gc_battle_state), guessed as one number.
	var x: Dictionary = P.w.factions.get(f, {})
	return maxf(0.5, 1.0 + P.sum(x, "b_squads") + 0.3 * (P.sum(x, "b_armour") + P.sum(x, "b_guns")))

static func level() -> String:
	return OS.get_environment("GC_LEVEL") if OS.has_environment("GC_LEVEL") else "officer"

static func fewer(c) -> float:
	## Fewer enemies on the field at the easy level (gc_showdown.odds knows only the armies on the map).
	return -0.35 * log(c.Difficulty.foe_on_field(c.world))

static func wise(c, who: String) -> int:
	## The vote on martial law: elections when they can be won, a bargain when the votes are missing.
	if c.sim.home.can_call(who)["ok"] and c.sim.home.forecast(who) >= 55.0:
		return 2
	return 0 if float(c.sim.home.of(who)["majority"]) >= c.sim.home.VOTES else 1

static func govern(c, who: String) -> void:
	var fd: Dictionary = c.world.factions[who]
	var H = c.sim.home
	var A = c.sim.allies
	if H.of(who).is_empty():
		return
	if float(fd["stability"]) < 55.0 and float(fd["stock"]["supply"]) > 250.0:
		c.sim.diplomacy.reforms(who)
	if float(H.of(who)["majority"]) < 52.0 and float(fd["stock"]["supply"]) > 250.0:
		H.talk(who)
	if float(H.of(who)["weary"]) > 40.0 and float(fd["stock"]["manpower"]) > 1000.0:
		H.rest(who)
	if H.can_call(who)["ok"] and H.forecast(who) >= 57.0:
		H.call_election(who)
	var best := ""
	for a in A.of(who):
		if A.can_trip(who, a)["ok"] and A.trust(who, a) < 80.0 and who in c.sim.nation.aid_targets(a) and (best == "" or A.help(a)["supply"] > A.help(best)["supply"]):
			best = a
	if best != "":
		A.trip(who, best)
