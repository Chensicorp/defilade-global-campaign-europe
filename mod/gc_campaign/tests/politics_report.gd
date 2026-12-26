extends SceneTree
## Not a test: what a course of Ukraine does to its war, all sides run by the AI. One seed per process.
## godot --headless --path mod/gc_campaign --script res://tests/politics_report.gd -- [turns] [seed]
const Campaign := preload("res://core/gc_campaign.gd")
const SETS := {"quiet": {}, "any cost": {"lives": 1, "call": 1, "word": 1, "friends": 1}, "with allies": {"lives": -1, "word": -1, "friends": -1}}

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var turns: int = int(args[0]) if args.size() > 0 else 40
	var game_seed: int = int(args[1]) if args.size() > 1 else 1
	for name in SETS:
		var c = Campaign.new()
		c.new_game("res://data", "world2026/scenario_crisis2027.json", game_seed, "")
		var fd: Dictionary = c.world.factions["UKR"]
		fd["courses"] = SETS[name].duplicate()
		fd["course_turn"] = {"lives": 9999, "call": 9999, "word": 9999, "works": 9999, "friends": 9999}   # locked for the AI
		var ops := {}
		var aid := 0.0
		for t in turns:
			c.step([])
			aid += maxf(0.0, float(fd.get("aid_last", 0.0)))
		for d in c.world.offensives_done:
			if d["faction"] == "UKR":
				ops[d["result"]] = int(ops.get(d["result"], 0)) + 1
		var held: int = c.world.regions_of("UKR").filter(func(r): return c.world.regions[r]["core"] == "UKR").size()
		print("seed %d %-12s regions %d, support %.0f, stability %.0f, aid %.0f, infantry lost %.0f, last operations %s, at war %s" % [game_seed, name, held,
			fd["war_support"], fd["stability"], aid, float(fd.get("losses", {}).get("infantry", 0.0)), str(ops), str(c.world.at_war("RUS", "UKR"))])
	quit()
