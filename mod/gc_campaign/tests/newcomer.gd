extends SceneTree
## Not a test: the first weeks as a newcomer meets them. How many battles come, with what forces, how many cards and weeks with nothing to decide.
## godot --headless --path mod/gc_campaign --script res://tests/newcomer.gd -- COUNTRY SEED HABIT [WEEKS] [PATH]
## HABIT: idle (only END TURN), adviser (ADVISOR, then END TURN), staff (approves the operation the staff proposes whenever none is under way). Level from GC_LEVEL. Battles are won with the chance on paper.
const Campaign := preload("res://core/gc_campaign.gd")
const Losses := preload("res://tests/field_losses.gd")

func _init() -> void:
	var a := OS.get_cmdline_user_args()
	var who: String = a[0]
	var weeks := int(a[3]) if a.size() > 3 else 12
	var c = Campaign.new()
	c.Difficulty.chosen = OS.get_environment("GC_LEVEL") if OS.has_environment("GC_LEVEL") else "recruit"
	c.new_game("res://data", "world2026/scenario_crisis2027.json", int(a[1]), who)
	c.tactical_battles = true
	if who == "RUS":
		c.sim.staff.choose(a[4] if a.size() > 4 else "hydra")
	var rng := RandomNumberGenerator.new()
	rng.seed = int(a[1])
	var sum := {"fights": 0, "won": 0, "bare": 0, "outgunned": 0, "quiet": 0, "cards": 0}
	for t in weeks:
		var cards := 0
		var fights := 0
		if a[2] == "staff" and c.sim.offensives.prepared_of(who).is_empty():
			var p: Dictionary = c.sim.offensives.proposal(who)
			if not p.is_empty():
				var chances: float = p["odds"]
				var r: Dictionary = c.sim.offensives.plan(p.merged({"kind": "offensive", "name": "Falcon", "commander": "", "camouflage": false, "decoy": "", "auto": true}))
				print("  w%d plan %s %s armies %d odds %.2f %s" % [c.world.turn, p["target"], p["plan"], p["armies"].size(), chances, "" if r["ok"] else r["text"]])
		c.step(c.advisor_orders() if a[2] == "adviser" else [])
		while c.phase == c.Phase.BATTLES:
			var b: Dictionary = c.world.pending_battles[0]
			var f: Dictionary = b["order"]["force"]
			var odds: float = c.sim.showdown.odds(b, who)
			var won := rng.randf() < clampf(odds - 0.35 * log(c.Difficulty.foe_on_field(c.world)), 0.02, 0.98)
			var hulls := func(x: Dictionary) -> int: return int(x.get("tank", x.get("tanks", 0))) + int(x.get("ifv", 0))
			print("  w%d %s %s dug %s odds %.2f | ours %s | theirs %s | %s" % [c.world.turn, b["order"]["type"], b["region"], b.get("dug", 0), odds, f["player"], f["enemy"], "won" if won else "lost"])
			if b["attacker"] == who and hulls.call(f["player"]) == 0:
				sum["bare"] += 1
			if hulls.call(f["enemy"]) > 2 * hulls.call(f["player"]) + 1:
				sum["outgunned"] += 1
			fights += 1
			sum["won"] += int(won)
			c.submit_result(b["region"], Losses.result(b, who, won, rng))
		for e in c.world.player_events.duplicate():
			cards += 1
			c.sim.events.choose(e["id"], 0)
		sum["fights"] += fights
		sum["cards"] += cards
		sum["quiet"] += int(fights == 0 and cards == 0)
		if c.world.winner != "" or not c.world.factions[who].get("aim", {}).get("verdict", "") in ["", "none"]:
			print("  end at week %d %s %s" % [c.world.turn, c.world.winner, c.world.factions[who].get("aim", {}).get("verdict", "")])
			break
	print("NEW %s %s | land %.1f | support %.0f stability %.0f | supply %.0f men %.0f" % [" ".join(a), sum, c.world.land(who), c.world.factions[who]["war_support"], c.world.factions[who]["stability"], c.world.factions[who]["stock"]["supply"], c.world.factions[who]["stock"]["manpower"]])
	quit()
