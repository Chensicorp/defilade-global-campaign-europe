extends SceneTree
## A year of the 2027 crisis with every side on AI: risings, operations, landings, events, wars.
## Not a test. godot --headless --path mod/gc_campaign --script res://tests/crisis_report.gd [-- turns]
const Campaign := preload("res://core/gc_campaign.gd")
const KINDS := ["war", "peace", "alliance", "capitulation", "rising", "landing", "operation", "event", "defeat", "riot"]

func _init() -> void:
	var turns := 52
	for seed in [1, 2]:
		var c = Campaign.new()
		c.new_game("res://data", "world2026/scenario_crisis2027.json", seed, "")
		var t0 := Time.get_ticks_msec()
		for i in turns:
			c.step()
			c.auto_resolve_pending()
		var w = c.world
		var count := {}
		for n in w.log:
			var k: String = n.get("kind", "")
			count[k] = int(count.get(k, 0)) + 1
			if k in KINDS and k != "riot":
				print("   T%d %s" % [int(n.get("turn", 0)), n.get("text", "")])
		var sides := []
		for f in w.factions:
			if str(w.factions[f].get("movement", "")) != "":
				sides.append("%s %s %d regions" % [f, "alive" if w.factions[f]["alive"] else "gone", w.regions_of(f).size()])
		print("seed %d: %d ms/turn, %s, UKR %d/18, movements %s" % [seed, (Time.get_ticks_msec() - t0) / turns, w.date_key(),
			w.regions_of("UKR").size(), str(sides)])
		print("   counts ", count)
	quit()
