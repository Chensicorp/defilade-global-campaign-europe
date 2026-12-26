extends SceneTree
## Not a test: what becomes of the operations over a year, by country.
## godot --headless --path mod/gc_campaign --script res://tests/offensive_report.gd -- [turns] [seed] [verbose]
const Campaign := preload("res://core/gc_campaign.gd")

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var turns: int = int(args[0]) if args.size() > 0 else 48
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", int(args[1]) if args.size() > 1 else 1, "")
	var tab := {}
	var seen := {}
	for t in turns:
		c.step([])
		c.auto_resolve_pending()
		for d in c.world.offensives_done:
			if seen.has(d["id"]):
				continue
			seen[d["id"]] = true
			var k := "%s %s" % [d["faction"], d["result"]]
			if not tab.has(k):
				tab[k] = [0, 0, 0.0, 0.0]
			tab[k][0] += 1
			tab[k][1] += int(d["plan"] == "waves")
			tab[k][2] += float(d["own_loss"])
			tab[k][3] += float(d["enemy_loss"])
	var keys: Array = tab.keys()
	keys.sort()
	for k in keys:
		print("%-16s %3d (waves %d) own loss %.0f, enemy loss %.0f" % [k, tab[k][0], tab[k][1], tab[k][2], tab[k][3]])
	var ukr := 0
	for id in c.world.regions:
		ukr += int(c.world.regions[id]["core"] == "UKR" and c.world.regions[id]["owner"] == "UKR")
	print("UKR holds %d/18; losses RUS %s UKR %s" % [ukr, c.world.factions["RUS"].get("losses"), c.world.factions["UKR"].get("losses")])
	if args.size() > 2:
		for e in c.world.log:
			if e["kind"] == "offensive" or (e["kind"] == "strike" and float(e.get("set_back", 0)) > 0) or (e["kind"] in ["capture", "peace"] and ("Укр" in e["text"] or "Росс" in e["text"])):
				print(e["turn"], " ", e["text"])
	quit()
