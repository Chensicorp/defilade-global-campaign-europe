extends SceneTree
## Balance report, not a test: AI-vs-AI wars over 8 seeds. Run: godot --headless --path mod/gc_campaign --script res://tests/balance_report.gd
const Campaign := preload("res://core/gc_campaign.gd")
func _init() -> void:
	for seed in [1, 2, 3, 4, 5, 6, 7, 8]:
		var c = Campaign.new()
		c.new_game("res://data", "scenario_europe.json", seed)
		var swings := 0
		var line := ""
		for i in 80:
			if c.world.winner != "":
				break
			c.step([])
			if i % 10 == 9:
				var s = c.summary()["factions"]
				line += " T%d %d:%d" % [i + 1, s["WEST"]["regions"], s["EAST"]["regions"]]
		var caps := 0
		for e in c.world.log:
			if e["kind"] == "capture" and e["from"] != "":
				caps += 1
		print("seed %d winner=%s turn=%d captures_between_blocs=%d%s" % [seed, c.world.winner, c.world.turn - 1, caps, line])
	quit()
