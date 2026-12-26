extends "res://tests/gc_test.gd"
## The aim of the campaign and its end (gc_outcome.gd).

const Campaign := preload("res://core/gc_campaign.gd")

func _new(f: String):
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", 1, f)
	return c

func _give(c, f: String, n: int) -> void:
	## Exactly n key points of the homeland of f are its own (and the land between them), the rest belongs to Russia.
	var i := 0
	for id in c.sim.outcome.home(f):
		c.world.regions[id]["owner"] = f if i < n else "RUS"
		if c.world.hub(id):
			i += 1

func test_the_aim_follows_the_situation() -> void:
	for x in [["UKR", "liberate"], ["RUS", "conquer"], ["POL", "endure"]]:
		var c = _new(x[0])
		var a: Dictionary = c.sim.outcome.aim(x[0])
		eq(a.get("kind", ""), x[1], x[0])
		eq(c.sim.outcome.verdict(x[0]), "", "nothing is decided at the start")
		check(int(a["need"]) > 0)

func test_all_the_land_back_is_victory() -> void:
	var c = _new("UKR")
	_give(c, "UKR", 99)
	c.sim.outcome.check("UKR")
	var a: Dictionary = c.sim.outcome.aim("UKR")
	eq(a["verdict"], "victory")
	check(not a["card"].is_empty(), "the card waits for the player")
	a["card"] = {}
	c.sim.outcome.check("UKR")
	check(a["card"].is_empty(), "told once")

func test_the_end_of_the_war_decides_by_the_land() -> void:
	for x in [[0, "peace"], [-1, "lost"]]:
		var c = _new("UKR")
		var start: int = c.sim.outcome.aim("UKR")["start"]
		_give(c, "UKR", start + int(x[0]))
		for e in c.sim.outcome.wars("UKR"):
			c.world.make_peace("UKR", e)
		c.sim.outcome.check("UKR")
		eq(c.sim.outcome.aim("UKR")["verdict"], x[1])

func test_enemy_land_is_exchanged() -> void:
	var c = _new("UKR")
	var o = c.sim.outcome
	var lost: int = int(o.aim("UKR")["need"]) - o.have("UKR")
	var price := int(o.aim("UKR")["trade"])
	eq(price, 1, "key town for key town")
	var theirs := []
	for id in o.home("RUS"):
		if o.traded("UKR") < lost:
			theirs.append(id)
			c.world.regions[id]["owner"] = "UKR"
	check(c.world.land_in(theirs) > 3.0 and c.world.land_in(theirs) < 10.0, "a lot of land: %.1f" % c.world.land_in(theirs))
	eq(o.verdict("UKR"), "", "not before the end")
	c.world.turn += o.WEEKS
	eq(o.verdict("UKR"), "victory")
	for id in theirs.slice(-4):
		c.world.regions[id]["owner"] = "RUS"
	eq(o.verdict("UKR"), "stood")

func test_the_last_week_and_the_fall() -> void:
	var c = _new("POL")
	c.world.turn += c.sim.outcome.WEEKS
	c.sim.outcome.check("POL")
	eq(c.sim.outcome.aim("POL")["verdict"], "victory", "Poland came through whole")
	c = _new("UKR")
	_give(c, "UKR", 2)
	c.sim.outcome.check("UKR")
	eq(c.sim.outcome.aim("UKR")["verdict"], "defeat")

func test_a_save_survives_a_moved_mod() -> void:
	var c = _new("UKR")
	c.world.data_dir = "user://somewhere/else/data/world2026"
	c.world.save_json("user://moved.json")
	var d = Campaign.new()
	check(d.load_game("user://moved.json", "auto", "res://data"))
	eq(d.world.data_dir, "res://data/world2026")
	eq(d.player, "UKR")

func test_the_aim_is_saved() -> void:
	var c = _new("UKR")
	c.sim.outcome.fought("UKR", "decisive")
	var d = JSON.parse_string(JSON.stringify(c.world.to_dict()))
	c.world.from_dict(d)
	eq(int(c.sim.outcome.aim("UKR")["fights"]["decisive"]), 1)
