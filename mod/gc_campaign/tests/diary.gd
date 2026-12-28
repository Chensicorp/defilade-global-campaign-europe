extends SceneTree
## Not a test: the diary of one whole campaign for Ukraine as its player reads it. Every week: the state of the country, what the log says,
## the battles with the staff's word before them, every event with the answer given and what came of it, then the end and the gaps.
## godot --headless --path mod/gc_campaign --script res://tests/diary.gd -- key=value ...
##   seed=1 weeks=80 lang=ru|en   level by GC_LEVEL=recruit|officer|general
##   save=40@FILE   stop in week 40 and write a save there; load=FILE goes on from one (an old one, too)
##   skill=0.1      the stand-in wins a battle with the staff's chance + skill; skill=auto leaves every battle to the commanders;
##                  skill=leave gives every field up without a battle
##   then=12:0.2    from week 12 on it plays with this skill instead
##   ops=2          operations at once (0: only defends); min=1.3 the superiority it wants before it plans one
##   plan=staff     operations as the staff proposes them, or plan=own: the best superiority on paper
##   answers=rand|first|last|ai   and want=flag+flag: an answer that sets one of these flags (or has this effect "fate:strike") goes first; "peace" is
##                  an answer that ends the war; shun=flag+flag: never when there is another
##   govern=1       trips, deals, reforms, elections (player_report.gd)
##   log=1          the lines of the log too
const Campaign := preload("res://core/gc_campaign.gd")
const Losses := preload("res://tests/field_losses.gd")
const Report := preload("res://tests/player_report.gd")
const Tx := preload("res://core/gc_text.gd")
const Words := preload("res://core/gc_staff_words.gd")
const WHO := "UKR"

var c
var a := {"seed": "1", "weeks": "80", "lang": "ru", "skill": "0.1", "then": "", "ops": "2", "min": "1.3", "plan": "staff", "answers": "rand", "want": "", "shun": "peace", "govern": "1", "log": "0", "save": "", "load": ""}
var rng := RandomNumberGenerator.new()
var fights := {}
var said := {}            # the staff's word -> [times, won]: battles, and "op " operations
var quiet := []           # weeks with neither a battle nor an event
var peaceful := 0         # weeks in a row without a battle
var worst := 0
var launched := {}        # operation id -> the staff's word when it began

func _init() -> void:
	for x in OS.get_cmdline_user_args():
		a[x.get_slice("=", 0)] = x.get_slice("=", 1)
	Tx.lang = a["lang"]
	c = Campaign.new()
	c.Difficulty.chosen = Report.level()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", int(a["seed"]), WHO)
	if a["load"] != "" and not c.load_game(a["load"], WHO, "res://data"):
		print("END the save does not open")
		quit()
		return
	c.tactical_battles = true
	rng.seed = 7 + int(a["seed"])
	print("DIARY ", a, " ", Report.level())
	for t in int(a["weeks"]):
		var from: int = c.world.log.size()
		var turn: int = c.world.turn
		if a["save"] != "" and turn == int(a["save"].get_slice("@", 0)):        # save=40@D:/x.json: write a save in week 40 and stop
			print("SAVED ", c.world.save_json(a["save"].get_slice("@", 1)), " due ", c.world.scheduled.map(func(x): return x["id"]))
			quit()
			return
		state()
		_week()
		var fought: int = _battles()
		var read: int = _pages(from)
		_lines(from)
		if fought == 0 and read == 0:
			quiet.append(turn)
		peaceful = 0 if fought > 0 else peaceful + 1
		worst = maxi(worst, peaceful)
		if str(c.sim.outcome.aim(WHO).get("verdict", "")) != "":
			break
	state()
	var aim: Dictionary = c.sim.outcome.aim(WHO)
	var G = c.sim.giant
	print("END seed=%s verdict=%s fate=%s week=%d have=%d need=%d of=%d back=%.2f falls=%d" % [a["seed"], aim.get("verdict", ""), G.fate(), c.world.turn, c.sim.outcome.have(WHO), int(aim["need"]), int(aim["own"]),
		float(G.of().get("back", G.back())), int(c.world.factions[WHO].get("falls", 0))])
	print("EPILOGUE ", G.epilogue())
	print("PARTS ", G.parts(), " flags ", c.world.flags.keys().filter(func(k): return str(k).begins_with("mem_")))
	print("FIGHTS ", fights, " longest without a battle ", worst, " empty weeks ", quiet)
	print("SAID ", said)
	quit()

func state() -> void:
	var fd: Dictionary = c.world.factions[WHO]
	var H: Dictionary = c.sim.home.of(WHO)
	var G = c.sim.giant
	print("\n=== W%d %s | cities %d/%d taken %.1f | stab %d sup %d weary %d maj %d | supply %d men %d armies %d | giant %.0f>%.0f st %d slide %.1f %s | RUS %d/%d" % [c.world.turn, c.world.date_key(),
		c.sim.outcome.have(WHO), int(c.sim.outcome.aim(WHO)["own"]), G.taken(), fd["stability"], fd["war_support"], H["weary"], H["majority"], fd["stock"]["supply"], fd["stock"]["manpower"], c.world.armies_of(WHO).size(),
		float(G.of().get("strain", 0)), G.pressure(), G.stage(), float(G.of().get("slide", 0.0)), G.fate(), c.world.factions["RUS"]["stability"], c.world.factions["RUS"]["war_support"]])

func _tell(word: String, won: bool) -> void:
	var x: Array = said.get_or_add(word, [0, 0])
	x[0] += 1
	x[1] += int(won)

func _week() -> void:
	## The orders of a week: the operations, what is known of the enemy's, the country, everything else as the staff advises.
	var ops = c.sim.offensives
	var fi = c.sim.field
	if a["govern"] == "1":
		Report.govern(c, WHO)
	for op in ops.ops_of(WHO):            # the last word of the staff before the blow, also for what starts by itself
		if op["stage"] == "prep":
			launched[op["id"]] = Words.chance(float(ops.estimate(op)["odds"]))
	var busy := true
	while busy:
		busy = false
		for op in ops.ops_of(WHO).duplicate():
			var ask := str(op["ask"])
			if ask == "":
				continue
			busy = true
			match ask:
				"incident":
					var inc: Dictionary = fi.incident_of(op)
					var i: int = rng.randi() % inc["options"].size()
					if not fi.can_answer(op, i)["ok"] or not fi.answer(op["id"], i)["ok"]:
						i = 0
						fi.answer(op["id"], 0)
					print("  INCIDENT %s | %s | -> %s" % [fi.fill(op, fi.say(inc.get("title", ""))), fi.fill(op, fi.say(inc.get("text", ""))), fi.fill(op, fi.say(inc["options"][i].get("text", "")))])
					op["ask"] = ""
				"week", "failed":
					if ask == "failed" and int(op["failed"]) >= 3:
						ops.cancel(op["id"])
					elif ops._troops(op).any(func(x): return float(x["org"]) < 0.35):
						fi.set_order(op["id"], "regroup")
					elif not fi.set_order(op["id"], "barrage")["ok"]:
						fi.set_order(op["id"], "careful")
					op["ask"] = ""
				_:
					if ops.advice(op) == "go":
						launched[op["id"]] = Words.chance(float(ops.estimate(op)["odds"]))
						ops.launch(op["id"])
					else:
						ops.postpone(op["id"])
		var d: Dictionary = fi.debriefing(WHO)
		if not d.is_empty():
			busy = true
			print("  OPERATION %s at %s: %s, the staff said: %s" % [d["name"], c.world.regions[d["target"]]["name"], d["result"], launched.get(d["id"], "-")])
			if launched.has(d["id"]):
				_tell("op " + str(launched[d["id"]]), str(d["result"]) == "success")
			fi.conclude(d["id"], "fortify")
	if ops.ops_of(WHO).size() < int(a["ops"]) and a["plan"] == "staff":
		var own: Dictionary = ops.proposal(WHO)
		if not own.is_empty():
			ops.plan({"faction": WHO, "target": own["target"], "armies": own["armies"], "plan": own["plan"], "turns": own["turns"], "camouflage": true})
	elif ops.ops_of(WHO).size() < int(a["ops"]):
		var best := {}
		var score := 0.0
		for t in ops.targets(WHO):
			if ops.ops_of(WHO).any(func(o): return o["target"] == t):
				continue
			var near: Array = ops.free_armies(WHO, t, 1).slice(0, 4).map(func(x): return x[0])
			if near.is_empty():
				continue
			var o := {"faction": WHO, "target": t, "armies": near, "plan": "fires", "turns": 3, "camouflage": true}
			var e: Dictionary = ops.preview(o)
			var worth: float = float(e["ratio"]) * (3.0 if c.world.regions[t].get("core", "") == WHO else 1.0) * (1.5 if c.world.hub(t) else 1.0)
			if float(e["ratio"]) > float(a["min"]) and worth > score:
				score = worth
				best = o
		if not best.is_empty():
			ops.plan(best)
	for v in ops.known(WHO):
		if not v["assault"]:
			fi.spoil(v["id"], WHO)
		fi.set_stand(v["id"], "elastic", WHO)
	c.step(c.advisor_orders().filter(func(o): return o["kind"] != "offensive"))

func _battles() -> int:
	var n := 0
	while c.phase == c.Phase.BATTLES:
		n += 1
		var b: Dictionary = c.world.pending_battles[0]
		var odds: float = c.sim.showdown.odds(b, WHO)
		var att: bool = b["attacker"] == WHO
		var what := "%s %s" % ["attack" if att else "defence", c.world.regions[b["region"]]["name"]]
		if a["then"] != "" and c.world.turn >= int(a["then"].get_slice(":", 0)):
			a["skill"] = a["then"].get_slice(":", 1)
		if a["skill"] in ["auto", "leave"]:
			c.settle(b["region"], "commander" if a["skill"] == "auto" else "withdraw")
			var won: bool = b.get("winner", "") == WHO
			print("  BATTLE %s | staff: %s | %s" % [what, Words.chance(odds), "won" if won else "lost"])
			_tell(Words.chance(odds), won)
			fights["won" if won else "lost"] = int(fights.get("won" if won else "lost", 0)) + 1
			continue
		var wins: bool = rng.randf() < clampf(odds + float(a["skill"]), 0.02, 0.98)
		c.submit_result(b["region"], Losses.result(b, WHO, wins, rng))
		var g := str(c.sim.showdown.last["grade"])
		print("  BATTLE %s | staff: %s | %s" % [what, Words.chance(odds), g])
		fights[g] = int(fights.get(g, 0)) + 1
	return n

func _answer(e: Dictionary) -> int:
	var opts: Array = e["options"]
	var id := str(e["id"])
	if id == "ally_deal":
		return 0 if a["govern"] == "1" else opts.size() - 1
	if id.begins_with("home_") and a["govern"] == "1":
		return Report.wise(c, WHO)
	var does := func(o: Dictionary, list: String) -> bool:
		var all: Array = o.get("effects", []).duplicate()
		for x in o.get("outcomes", []):
			all.append_array(x.get("effects", []))
		return all.any(func(ef): return ("peace" in list.split("+", false) and ef["do"] == "peace") or (str(ef.get("set", "")) in list.split("+", false)) or ("fate:" + str(ef.get("id", "")) in list.split("+", false) and ef["do"] == "fate") \
			or ("event:" + str(ef.get("id", "")) in list.split("+", false) and ef["do"] == "event"))
	var good: Array = range(opts.size()).filter(func(i): return does.call(opts[i], a["want"]))
	if not good.is_empty():
		return good[0]
	var fine: Array = range(opts.size()).filter(func(i): return not does.call(opts[i], a["shun"]))
	if fine.is_empty():
		fine = range(opts.size())
	match a["answers"]:
		"first": return fine[0]
		"last": return fine[-1]
		"ai": return c.sim.events.best_option(e)
	return fine[rng.randi() % fine.size()]

func _pages(from: int) -> int:
	## News first, as the screen shows them, then the pages that wait for an answer.
	var n := 0
	var ev = c.sim.events
	for x in c.world.log.slice(from):
		if x["kind"] == "event" and str(ev.events.get(x["event"], {}).get("style", "")) == "news":
			var e: Dictionary = ev.card(x["event"])
			print("  NEWS [%s] %s" % [x["event"], e["title"]])
			n += 1
	var guard := 0
	while not c.world.player_events.is_empty() and guard < 30:
		guard += 1
		n += 1
		var p: Dictionary = c.world.player_events[0]
		var e: Dictionary = ev.card(p["id"])
		var i := mini(_answer(e), e["options"].size() - 1)
		var rad: bool = ev.events[p["id"]].get("radiant", false)
		var where := str(c.world.regions.get(p["region"], {}).get("name", "-"))
		var head := "  PAGE [%s] <%s> @%s %s" % [p["id"], e.get("image", ""), where, e["title"]]
		if rad:
			head += "\n      " + str(e["text"]).replace("\n\n", " ¶ ")
		var told: String = ev.choose(p["id"], i)
		print("%s\n      > %s\n      = %s" % [head, e["options"][i]["text"], told])
	return n

func _lines(from: int) -> void:
	if a["log"] != "1":
		return
	for x in c.world.log.slice(from):
		if x["kind"] in ["event", "decision"] or (x["kind"] == "recruit" and x.get("faction", "") != WHO):
			continue
		if x.get("faction", WHO) in [WHO, "RUS", ""] and c.sim.offensives.visible_to(x, WHO):
			print("  . %s: %s" % [x["kind"], x["text"]])
