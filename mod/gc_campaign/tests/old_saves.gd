extends SceneTree
## Opens saves of earlier versions and plays four weeks on: godot --headless --path mod/gc_campaign --script res://tests/old_saves.gd -- FILE...
## Work on copies. Says whether each opens, whether the men of the armies stay as they were, and who comes to the first battles.

const Campaign := preload("res://core/gc_campaign.gd")
const Saves := preload("res://core/gc_saves.gd")
const State := preload("res://core/gc_battle_state.gd")
const Machines := preload("res://core/gc_machines.gd")

func _init() -> void:
	for path in OS.get_cmdline_user_args():
		var raw = JSON.parse_string(FileAccess.get_file_as_string(path))
		var c = Campaign.new()
		var ok: bool = c.load_game(path, "auto", "res://data")
		print("%s: %s, version %s, week %s, player %s, note '%s'" % [path.get_file(), "opens" if ok else "DOES NOT OPEN", raw.get("version"), raw.get("turn"), c.player, Saves.note])
		if not ok:
			continue
		var men: int = c.world.armies.values().reduce(func(n, a): return n + Machines.men_of(a), 0)
		var was: float = raw["armies"].values().reduce(func(n, a): return n + float(a.get("people", 0.0)), 0.0)
		print("   armies %d of %d, men %d, in the file %d" % [c.world.armies.size(), raw["armies"].size(), men, int(was)])
		c.tactical_battles = true
		c.every_skirmish = true
		var drones := [0, 0]
		for week in 4:
			for b in c.world.pending_battles.duplicate():
				if b.has("order") and b["order"].has("force"):
					var f: Dictionary = b["order"]["force"]
					drones[0] += 1
					drones[1] += 1 if f["player"].has("recon") or f["enemy"].has("recon") else 0
					print("   %s: ours %s, theirs %s" % [b["region"], f["player"], f["enemy"]])
				c.settle(b["region"], "commander")
			c.step(c.advisor_orders())
		print("   four weeks on: week %d, battles %d, with drones %d" % [c.world.turn, drones[0], drones[1]])
	quit()
