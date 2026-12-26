extends SceneTree
## Long run of the whole world with every country on AI: which wars start, who joins pacts, who falls.
## Not a test. godot --headless --path mod/gc_campaign --script res://tests/world_report.gd
const Campaign := preload("res://core/gc_campaign.gd")

func _init() -> void:
	for seed in [1, 2, 3]:
		var c = Campaign.new()
		c.new_game("res://data", "world2026/scenario.json", seed, "")
		var t0 := Time.get_ticks_msec()
		for i in 208:
			c.step()
			c.auto_resolve_pending()
		var w = c.world
		var ev := []
		for n in w.log:
			if n.get("kind", "") in ["war", "peace", "alliance", "capitulation", "government"]:
				ev.append("T%d %s" % [int(n.get("turn", 0)), n.get("text", "")])
		var dead := []
		for f in w.factions:
			if not w.factions[f]["alive"]:
				dead.append(f)
		print("seed %d: %d ms/turn, wars now %s, fallen %s" % [seed, (Time.get_ticks_msec() - t0) / 208, str(w.wars), str(dead)])
		for e in ev:
			print("   ", e)
	quit()
