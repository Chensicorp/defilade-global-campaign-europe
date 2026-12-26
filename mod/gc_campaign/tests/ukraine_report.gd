extends SceneTree
## Not a test: how the war in Ukraine goes over two years on several seeds.
## godot --headless --path mod/gc_campaign --script res://tests/ukraine_report.gd
const Campaign := preload("res://core/gc_campaign.gd")

func _init() -> void:
	## Extra args after --: scenario file and turns, e.g. -- world2026/scenario.json 52
	var args := OS.get_cmdline_user_args()
	var scen: String = args[0] if args.size() > 0 else "world2026/scenario_crisis2027.json"
	var turns: int = int(args[1]) if args.size() > 1 else 24
	# A third argument runs one seed only, so the seeds can run side by side.
	for seed in ([int(args[2])] if args.size() > 2 else [1, 2, 3, 4, 5, 6]):
		var c = Campaign.new()
		c.new_game("res://data", scen, seed, "")
		var line := "seed %d: T0 UKR %.1f" % [seed, _held(c)]
		for t in turns:
			c.step([])
			c.auto_resolve_pending()
			if t % (turns / 4) == turns / 4 - 1:
				line += " T%d UKR %.1f RUS %.1f pow %.0f, UKR pow %.0f |" % [t + 1, _held(c),
					c.world.land("RUS"), _pow(c, "RUS"), _pow(c, "UKR")]
		var peace_note := ""
		for e in c.world.log:
			if e["kind"] == "peace" and ("Украин" in str(e["text"]) or "Ukrain" in str(e["text"])):
				peace_note = "T%d %s" % [e["turn"], e["text"]]
				break
		var start_held := 0
		var n := {}
		for e in c.world.log:
			n[e["kind"]] = n.get(e["kind"], 0) + 1
		var ops := {}
		for o in c.world.offensives_done:
			var k := "%s %s" % [o["faction"], o["result"]]
			ops[k] = ops.get(k, 0) + 1
		print("   ", ops, " captures ", n.get("capture", 0), " pockets ", n.get("pocket", 0), " surrendered ", n.get("surrender", 0))
		print(line, " winner=", c.world.winner, " at_war=", c.world.at_war("RUS", "UKR"), " ", peace_note)
	quit()

func _held(c) -> float:
	## In old regions: a district counts as its share of one.
	return c.world.land_in(c.world.regions.keys().filter(func(id): return c.world.regions[id]["core"] == "UKR" and c.world.regions[id]["owner"] == "UKR"))

func _pow(c, f) -> float:
	var p := 0.0
	for a in c.world.armies_of(f):
		p += c.world.army_power(a)
	return p
