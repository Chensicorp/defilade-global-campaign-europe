extends "res://tests/gc_test.gd"
## The save on disk: damaged, foreign and older files.

const Campaign := preload("res://core/gc_campaign.gd")
const Saves := preload("res://core/gc_saves.gd")
const P := "user://test_save.json"

func _clean() -> void:
	for x in ["", ".bak", ".tmp"]:
		if FileAccess.file_exists(P + x):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(P + x))

func _put(text: String) -> void:
	var f := FileAccess.open(P, FileAccess.WRITE)
	f.store_string(text)
	f.close()

func _two_weeks():
	_clean()
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", 3, "UKR")
	check(c.world.save_json(P))
	c.step([])
	c.auto_resolve_pending()
	check(c.world.save_json(P), "written over the one before")
	return c

func test_a_good_save_opens_quietly() -> void:
	var c = _two_weeks()
	var d = Campaign.new()
	check(d.load_game(P, "auto", "res://data"))
	eq(d.world.turn, c.world.turn)
	eq(Saves.note, "")
	check(not FileAccess.file_exists(P + ".tmp"))

func test_a_torn_save_falls_back_to_the_week_before() -> void:
	var c = _two_weeks()
	_put(FileAccess.get_file_as_string(P).left(5000))
	var d = Campaign.new()
	check(d.load_game(P, "auto", "res://data"))
	eq(d.world.turn, c.world.turn - 1)
	check(Saves.note != "")
	eq(d.player, "UKR")

func test_a_file_nobody_can_read_is_kept_and_told_about() -> void:
	_clean()
	_put("not a save")
	check(not Campaign.new().load_game(P, "auto", "res://data"))
	check(Saves.note.contains("test_save.json"), Saves.note)
	eq(FileAccess.get_file_as_string(P), "not a save")

func test_a_save_of_a_newer_mod() -> void:
	var c = _two_weeks()
	var d: Dictionary = c.world.to_dict()
	d["version"] = 99
	_put(JSON.stringify(d))
	check(not Campaign.new().load_game(P, "auto", "res://data"))
	check(Saves.note != "" and FileAccess.file_exists(P))
	_clean()

func test_the_campaign_before_leaves_the_memory() -> void:
	## Every part of the simulation held the whole of it and the other way round: each load kept the campaign before for good.
	var c = _two_weeks()
	var old := [weakref(c.world), weakref(c.sim), weakref(c.sim.events), weakref(c.sim.events.radiant), weakref(c.sim.staff), weakref(c.sim.staff.stories), weakref(c.sim.machines)]
	check(c.load_game(P, "auto", "res://data"), "another one into the same campaign")
	eq(old.filter(func(x): return x.get_ref() != null).size(), 0, "the week before it is gone")
	c.step(c.advisor_orders())
	old = [weakref(c), weakref(c.world), weakref(c.sim), weakref(c.sim.events), weakref(c.sim.staff.stories), weakref(c.sim.showdown)]
	c = Campaign.new()
	check(c.load_game(P, "auto", "res://data"))
	eq(old.filter(func(x): return x.get_ref() != null).size(), 0, "a new campaign frees the old one")
	c.step(c.advisor_orders())
	check(c.world.turn > 1, "and the new one goes on")
	_clean()

# ------------------------------------------------------------------ many campaigns

func _folder() -> void:
	Saves.root = "user://test_saves"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(Saves.root))
	for g in DirAccess.get_directories_at(Saves.root):
		for f in DirAccess.get_files_at(Saves.root.path_join(g)):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(Saves.root.path_join(g).path_join(f)))
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Saves.root.path_join(g)))

func _begin(who: String):
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", 3, who, "", "europe" if who == "POL" else "")
	return c

func _week(c) -> void:
	c.step([])
	c.auto_resolve_pending()
	check(Saves.keep(c))

func _open(path: String):
	var c = Campaign.new()
	check(Saves.open(c, path, "res://data"), path)
	return c

func test_a_new_campaign_does_not_erase_the_others() -> void:
	_folder()
	eq(Saves.games(), [])
	eq(Saves.last(), "")
	var a = _begin("UKR")
	check(Saves.keep(a))
	_week(a)
	var b = _begin("POL")
	check(Saves.keep(b))
	check(a.slot != "" and b.slot != "" and a.slot != b.slot, "a folder each")
	var g := Saves.games()
	eq(g.size(), 2)
	var by := {}
	for x in g:
		by[x["saves"][0]["player"]] = x["saves"][0]
	eq(int(by["UKR"]["turn"]), a.world.turn)
	eq(by["UKR"]["book"], "home")
	eq(int(by["POL"]["turn"]), 1)
	eq(by["POL"]["book"], "europe")
	var c = _open(by["UKR"]["path"])
	eq(c.player, "UKR")
	eq(c.slot, a.slot)
	check(c.world.rng.state == a.world.rng.state and c.world.factions["UKR"]["stock"]["supply"] == a.world.factions["UKR"]["stock"]["supply"], "the same campaign")
	Saves.drop_game(b.slot)
	eq(Saves.games().size(), 1, "one is deleted, the other stays")
	eq(Saves.last(), by["UKR"]["path"])

func test_the_weeks_behind_stay_for_a_while() -> void:
	_folder()
	var a = _begin("UKR")
	check(Saves.keep(a))
	check(Saves.keep_as(a, " До наступления "))
	for i in Saves.KEPT_WEEKS + 2:
		_week(a)
	var s: Array = Saves.games()[0]["saves"]
	eq(int(s[0]["turn"]), a.world.turn)
	eq(s[0]["kind"], "auto")
	eq(s.filter(func(x): return x["kind"] == "week").map(func(x): return int(x["turn"])), range(a.world.turn - 1, a.world.turn - 1 - Saves.KEPT_WEEKS, -1), "the last weeks, the newest first")
	var mine: Array = s.filter(func(x): return x["kind"] == "save")
	eq(mine.size(), 1, "the player's own save is never pushed out")
	eq(mine[0]["title"], "До наступления")
	eq(int(mine[0]["turn"]), 1)
	# Back to the first week and on from there: the week the campaign had reached is not lost.
	var late: int = a.world.turn
	var b = _open(mine[0]["path"])
	eq(b.world.turn, 1)
	eq(b.slot, a.slot)
	check(Saves.keep(b))
	s = Saves.games()[0]["saves"]
	eq(int(s[0]["turn"]), 1, "the campaign stands where it was taken up")
	check(s.any(func(x): return x["kind"] == "week" and int(x["turn"]) == late), "and the later week can be taken up again")
	Saves.drop(mine[0]["path"])
	check(not Saves.games()[0]["saves"].any(func(x): return x["kind"] == "save"))

func test_the_one_save_of_before_is_taken_over() -> void:
	_folder()
	_clean()
	var a = _begin("RUS")
	a.step([])
	a.auto_resolve_pending()
	_put(JSON.stringify(a.world.to_dict(), "\t", false, true))          # as 1.2 wrote it: without a card
	Saves.take_over(P, false)
	check(not FileAccess.file_exists(P), "it moves, it is not doubled")
	var s: Dictionary = Saves.games()[0]["saves"][0]
	eq([s["player"], s["book"], int(s["turn"])], ["RUS", "staff", a.world.turn])
	eq(_open(Saves.last()).world.turn, a.world.turn)
	# The first week the mod itself made for the picture behind the first screen is nobody's campaign.
	_folder()
	_put(JSON.stringify(_begin("UKR").world.to_dict()))
	Saves.take_over(P, false)
	eq(Saves.games(), [])
	_put(JSON.stringify(_begin("UKR").world.to_dict()))
	Saves.take_over(P, true)
	eq(Saves.games().size(), 1, "but the one a player has begun is")
	Saves.take_over(P)
	eq(Saves.games().size(), 1, "nothing to take over")
	_folder()

func test_a_damaged_campaign_does_not_hide_the_others() -> void:
	_folder()
	var a = _begin("UKR")
	check(Saves.keep(a))
	var dir := Saves.root.path_join("broken")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	FileAccess.open(dir.path_join("auto.json"), FileAccess.WRITE).store_string("{\"card\": oh")
	var g := Saves.games()
	eq(g.size(), 2)
	eq(g.filter(func(x): return x["saves"][0].has("broken")).size(), 1)
	check(not Saves.open(Campaign.new(), dir.path_join("auto.json"), "res://data"))
	check(Saves.note != "")
	Saves.note = ""
	Saves.drop_game("")
	Saves.drop_game("..")
	eq(Saves.games().size(), 2, "nothing outside the list is deleted")
	_folder()
