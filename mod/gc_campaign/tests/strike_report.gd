extends SceneTree
## Not a test: the war in Ukraine with and without the AI's strikes, for one seed.
## godot --headless --path mod/gc_campaign --script res://tests/strike_report.gd -- <seed> <turns> <on|off>
const Campaign := preload("res://core/gc_campaign.gd")

func _init() -> void:
	var a := OS.get_cmdline_user_args()
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", int(a[0]), "")
	c.sim.strikes.ai_enabled = a[2] == "on"
	for t in int(a[1]):
		c.step([])
	var by := {}
	var stopped := 0
	for e in c.world.log:
		if e["kind"] == "strike":
			by[e["faction"]] = int(by.get(e["faction"], 0)) + 1
			stopped += int(e["stopped"])
	var L := func(f): return "%s regions, inf lost %.0f" % [c.world.regions_of(f).size(), float(c.world.factions[f].get("losses", {}).get("infantry", 0))]
	print("seed %s %s: RUS %s | UKR %s | strikes %s, stopped %d" % [a[0], a[2], L.call("RUS"), L.call("UKR"), by, stopped])
	quit()
