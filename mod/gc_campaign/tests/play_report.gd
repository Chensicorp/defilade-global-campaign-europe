extends SceneTree
## Not a test: whole campaigns played by the AI advisor for several countries; prints how each ends and
## any problem the run turned up. godot --headless --path mod/gc_campaign --script res://tests/play_report.gd -- [turns]
const Campaign := preload("res://core/gc_campaign.gd")

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var turns: int = int(args[0]) if args.size() > 0 else 104
	for p in [["FRA", 1], ["POL", 2], ["TUR", 3], ["DEU", 4], ["RUS", 5], ["UKR", 6]]:
		var c = Campaign.new()
		c.new_game("res://data", "world2026/scenario_crisis2027.json", p[1], p[0])
		var start: int = c.world.regions_of(p[0]).size()
		var answered := 0
		for t in turns:
			# The player's events: the advisor answers with the AI's weights.
			for e in c.world.player_events.duplicate():
				c.sim.events.choose(str(e["id"]), c.sim.events.ai_option(c.sim.events.events[str(e["id"])]))
				answered += 1
			c.step(c.advisor_orders())
			c.auto_resolve_pending()
			if c.world.winner != "" or not c.world.factions[p[0]]["alive"]:
				break
		var w = c.world
		var fd: Dictionary = w.factions[p[0]]
		var risings := 0
		var sides := 0
		for f in w.factions:
			if str(w.factions[f].get("movement", "")) != "" and w.factions[f]["alive"]:
				sides += 1
				risings += w.regions_of(f).size()
		var wars := []
		for k in w.wars:
			if not ("|" in k):
				continue
			var ab: PackedStringArray = k.split("|")
			if str(w.factions[ab[0]].get("movement", "")) == "" and str(w.factions[ab[1]].get("movement", "")) == "":
				wars.append(k)
		print("%s seed %d: turn %d %s %d · alive %s · regions %d -> %d · stab %.0f ws %.0f · events answered %d · movements %d holding %d · state wars %s · flags %s" % [
			p[0], p[1], w.turn, ["", "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][w.month], w.year, fd["alive"],
			start, w.regions_of(p[0]).size(), float(fd["stability"]), float(fd["war_support"]), answered, sides, risings, wars, w.flags.keys()])
	quit()
