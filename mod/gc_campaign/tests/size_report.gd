extends SceneTree
## Not a test: how big the battles are that wait for the player, and what makes them so: his armies, or a limit.
## godot --headless --path mod/gc_campaign --script res://tests/size_report.gd -- [turns] [seed] [country] [scenario]
## One line a battle: BATTLE turn kind | men ours: on the spot, on the field | theirs | machines the same way | whole battle on the map.
const Campaign := preload("res://core/gc_campaign.gd")
const Losses := preload("res://tests/field_losses.gd")

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var who: String = args[2] if args.size() > 2 else "UKR"
	var c = Campaign.new()
	c.new_game("res://data", args[3] if args.size() > 3 else "world2026/scenario_crisis2027.json", int(args[1]) if args.size() > 1 else 1, who)
	c.tactical_battles = true
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var State = c.bridge.State
	for t in int(args[0]) if args.size() > 0 else 30:
		c.step(c.advisor_orders())
		while c.phase == c.Phase.BATTLES:
			var b: Dictionary = c.world.pending_battles[0]
			if b.has("sortie"):
				c.settle(b["region"], "commander")
				continue
			var att: bool = b["attacker"] == who
			var ids := [b["attackers" if att else "defenders"], b["defenders" if att else "attackers"]]
			var o: Dictionary = b["order"]
			var hulls := func(x: Dictionary) -> int: return int(x.get("tank", 0)) + int(x.get("ifv", 0))
			var said := []
			for i in 2:
				var have: Dictionary = State.available(c.world, ids[i])
				var f: Dictionary = o["force"][["player", "enemy"][i]]
				said.append("%s men %d/%d hulls %d/%d guns %d/%d" % [["ours", "theirs"][i], State.men_in(f), State.men_in(have), hulls.call(f), hulls.call(have), int(f.get("artillery", 0)), int(have.get("artillery", 0))])
			print("BATTLE t%d %s%s armies %d v %d | %s | %s | odds %.2f" % [t, "attack" if att else "defence", " local" if b.get("local", false) else "", ids[0].size(), ids[1].size(), said[0], said[1], c.sim.showdown.odds(b, who)])
			c.submit_result(b["region"], Losses.result(b, who, rng.randf() < c.sim.showdown.odds(b, who), rng))
	var all := []
	for id in c.world.armies:
		all.append(c.sim.Machines.men_of(c.world.armies[id]))
	all.sort()
	print("ARMIES %d: men median %d, most %d" % [all.size(), all[all.size() / 2], all[-1]])
	quit()
