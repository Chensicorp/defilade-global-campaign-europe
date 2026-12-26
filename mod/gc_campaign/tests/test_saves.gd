extends "res://tests/gc_test.gd"
## The save on disk: damaged, foreign and older files.

const Campaign := preload("res://core/gc_campaign.gd")
const Saves := preload("res://core/gc_saves.gd")
const P := "user://test_save.json"

func _clean() -> void:
	for x in ["", ".bak", ".old", ".tmp"]:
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
	check(Saves.note.contains("test_save.json.old"), Saves.note)
	eq(FileAccess.get_file_as_string(P + ".old"), "not a save")

func test_a_save_of_a_newer_mod() -> void:
	var c = _two_weeks()
	var d: Dictionary = c.world.to_dict()
	d["version"] = 99
	_put(JSON.stringify(d))
	check(not Campaign.new().load_game(P, "auto", "res://data"))
	check(Saves.note != "" and FileAccess.file_exists(P + ".old"))
	_clean()
