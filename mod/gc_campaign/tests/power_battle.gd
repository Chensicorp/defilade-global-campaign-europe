extends SceneTree
## For runs inside Defilade (tools/run_campaign.py): a game of its own (core/gc_power.gd) saved one week before a battle of the player.
##   godot --headless --path mod/gc_campaign --script res://tests/power_battle.gd -- PLAYER FOE DIR [SEED]
## DIR is the folder of the saves, for example .../app_userdata/Defilade/gc_campaign/saves_test

const Campaign := preload("res://core/gc_campaign.gd")
const Saves := preload("res://core/gc_saves.gd")
const Tx := preload("res://core/gc_text.gd")

func _init() -> void:
	var a := OS.get_cmdline_user_args()
	Tx.lang = "ru"
	var c = Campaign.new()
	c.new_power("res://data", int(a[3]) if a.size() > 3 else 5, a[0])
	c.tactical_battles = true
	if not c.world.at_war(a[0], a[1]):
		var r: Dictionary = c.sim.pacts.declare(a[0], a[1])
		if not r["ok"]:
			print("FAIL no war: ", r["text"])
			quit(1)
			return
	Saves.root = a[2]
	for i in 30:
		var before := JSON.stringify(c.world.to_dict())
		c.advise()
		c.step([])
		if not c.world.pending_battles.is_empty():
			var b: Dictionary = c.world.pending_battles[0]
			var d = Campaign.new()
			d.world = Campaign.World.new()
			d.world.from_dict(JSON.parse_string(before))
			print(JSON.stringify({"week": int(d.world.turn), "region": b["region"], "attacker": b["attacker"], "defender": b["defender"], "sortie": b.get("sortie", ""), "waiting": c.world.pending_battles.size()}))
			var f := FileAccess.open("user://power_battle.json", FileAccess.WRITE)
			f.store_string(before)
			f.close()
			var g = Campaign.new()
			if not g.load_game("user://power_battle.json", "auto", "res://data") or not Saves.keep(g):
				print("FAIL the save was not written")
				quit(1)
				return
			print("ok   ", g.player, " ", Saves.last())
			quit()
			return
	print("FAIL no battle in 30 weeks")
	quit(1)
