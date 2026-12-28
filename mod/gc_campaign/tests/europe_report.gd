extends SceneTree
## Not a test: the campaign "Europe" played by the staff's adviser, battles settled on the map or with a set share of victories.
## godot --headless --path mod/gc_campaign --script res://tests/europe_report.gd -- POL 1 [aid 0..0.2] [share of battles won 0..1, -1 = settled on the map]
const Campaign := preload("res://core/gc_campaign.gd")
const Losses := preload("res://tests/field_losses.gd")

func _init() -> void:
	var a := OS.get_cmdline_user_args()
	var who: String = a[0] if a.size() > 0 else "POL"
	var seed := int(a[1]) if a.size() > 1 else 1
	var aid := float(a[2]) if a.size() > 2 else 0.06
	var skill := float(a[3]) if a.size() > 3 else -1.0
	var dice := RandomNumberGenerator.new()
	dice.seed = hash("dice%d" % seed)
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", seed, who, "", "europe")
	var e = c.sim.europe
	c.sim.nation.set_aid_share(who, aid)
	c.tactical_battles = skill >= 0.0
	var fights := [0, 0, 0]
	var weeks := []
	var grades := {}
	var t0 := Time.get_ticks_msec()
	var way := int(a[4]) if a.size() > 4 else 0       # which answers are preferred: -1, 0, 1
	for t in 74:
		for p in c.world.player_events.duplicate():
			c.sim.events.choose(str(p["id"]), _answer(c.sim.events.events[str(p["id"])], way, dice))
		if t % 8 == 0:
			print("    %d s" % ((Time.get_ticks_msec() - t0) / 1000))
		c.step(c.advisor_orders())
		while c.phase == c.Phase.BATTLES:
			var b: Dictionary = c.world.pending_battles[0]
			dice.seed = hash("%d|%d|%s" % [seed, c.world.turn, b["region"]])       # without the seed every campaign of a one-town country lost the same battles
			var won := dice.randf() < skill
			fights[0] += 1
			if not c.world.turn in weeks:
				weeks.append(c.world.turn)
			if fights[0] == 1:
				print("  first battle T%d %s against %s" % [c.world.turn, b["region"], b["attacker"]])
			fights[1] += int(won)
			fights[2] += int(str(c.world.regions[b["region"]]["core"]) != who)
			c.submit_result(b["region"], Losses.result(b, who, won, dice))
			var g := str(c.sim.showdown.last.get("grade", ""))
			grades[g] = int(grades.get(g, 0)) + 1
			if skill > 1.0 and e.act() >= 3 and str(e.of()["ending"]) == "":       # 2 = a master: every battle ends as the best of victories
				e.of()["drive"] = maxf(0.0, float(e.of()["drive"]) - float(e.GRADES["heroic"]) + float(e.GRADES.get(g, 0.0)))
		var s: Dictionary = e.of()
		if t % 8 == 7 or str(s["ending"]) != "":
			print("  T%d act %d east %.0f x%.2f council %.0f drive %.0f | taken %s | own %d/%d army %.0f(%d) | RUS %.0f, pact %.0f" % [c.world.turn, s["act"], s["east"], e.force(), s["council"], s["drive"],
				e.taken(), c.sim.outcome.have(who), c.sim.outcome.aim(who)["need"], c.sim.diplomacy.power(who), c.world.armies_of(who).size(), c.sim.diplomacy.power("RUS"),
				e.members().reduce(func(x, f): return x + c.sim.diplomacy.power(f), 0.0)])
		if str(s["ending"]) != "":
			break
	var s: Dictionary = e.of()
	print("%s seed %d aid %.2f skill %.2f way %d: %s T%d, drive %.0f, blows %d beaten %d, battles %d won %d abroad %d, UKR %.2f war %s" % [who, seed, aid, skill, way, s["ending"], c.world.turn, s["drive"], s["blows"].size(),
		s["blows"].filter(func(b): return b["beaten"]).size(), fights[0], fights[1], fights[2], c.world.land("UKR"), c.world.at_war("RUS", "UKR")])
	print("  grades ", grades)
	print("  battle weeks ", weeks)
	print("  taken: ", e.taken(), " own ", c.sim.outcome.have(who), "/", c.sim.outcome.aim(who)["need"])
	print("  blows: ", s["blows"].map(func(b): return "%s%s@%d p%.0f %s" % ["*" if b["home"] else "", b["region"], b["t"], b["power"], "beaten" if b["beaten"] else ("THROUGH" if b["through"] else "-")]))
	quit()

func _answer(e: Dictionary, way: int, dice: RandomNumberGenerator) -> int:
	var best := 0
	var top := -INF
	for i in e.get("options", []).size():
		var o: Dictionary = e["options"][i]
		var all: Array = o.get("effects", []).duplicate()
		for x in o.get("outcomes", []):
			all.append_array(x.get("effects", []))
		var v := dice.randf() * float(o.get("ai", 1))
		for ef in all:
			v += 100.0 * way * float(ef.get("add", 0)) * float(str(ef.get("do", "")) == "east")
		if v > top:
			top = v
			best = i
	return best
