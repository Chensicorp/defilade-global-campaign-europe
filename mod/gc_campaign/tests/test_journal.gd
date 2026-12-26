extends "res://tests/gc_test.gd"

const Journal := preload("res://core/gc_journal.gd")
const Campaign := preload("res://core/gc_campaign.gd")
const DIR := "user://gc_test_journal"

func _clean() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	for f in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR.path_join(f))

func _text(j) -> String:
	return FileAccess.get_file_as_string(j.path)

func test_a_session_is_readable_while_it_runs() -> void:
	_clean()
	var j = Journal.new()
	j.open(DIR, "test")
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", 5, "RUS")
	j.week(c, "ru")
	j.week(c, "ru")
	eq(_text(j).count("WEEK"), 1, "a week is written once")
	j.battle_start({"name": "b1", "type": "take", "place": "Dnipro", "force": {"player": {"rifles": 22}}, "field": {"plan": "waves"}})
	var raw := {"started": true, "t": 5.0, "objectives": [{"name": "TAKE", "state": "active"}], "units": [{"side": 0, "men": 5, "hulls": 0}, {"side": 1, "men": 3, "hulls": 1}]}
	j.battle_tick(raw, [5, 3], true)
	raw["t"] = 20.0
	j.battle_tick(raw, [5, 3], true)
	raw["t"] = 40.0
	j.battle_tick(raw, [5, 3], true)
	eq(_text(j).count("ours 5 men"), 2, "every half a minute")
	check(_text(j).contains("plan waves") and _text(j).contains("\"rifles\":22"), "who was sent and how")
	j.battle_end({"outcome": "lost", "why": "called off"})
	check(_text(j).contains("BATTLE OVER: lost"))
	j.tick(1000, "menu")
	j.tick(2000, "menu")
	j.tick(9000, "battle")
	eq(_text(j).count("STALL"), 1)
	j.close()

func test_an_error_is_written_once_and_counted() -> void:
	_clean()
	var j = Journal.new()
	j.open(DIR, "test")
	for i in 5:
		j.error("a.gd:3 f", "broken")
	eq(_text(j).count("ERROR"), 1)
	j.close()
	check(_text(j).contains("error seen 5 times"))

func test_a_crash_is_noticed_and_old_journals_go() -> void:
	_clean()
	for i in 35:
		FileAccess.open(DIR + "/2020-01-01T00-00-%02d.txt" % i, FileAccess.WRITE).store_string("no end")
	var j = Journal.new()
	j.open(DIR, "test")
	check(_text(j).contains("DID NOT CLOSE NORMALLY"))
	eq(DirAccess.get_files_at(DIR).size(), Journal.KEEP)
	j.close()
	var k = Journal.new()
	k.path = ""
	_clean()
	FileAccess.open(DIR + "/2020-01-01T00-00-00.txt", FileAccess.WRITE).store_string(Journal.CLOSED)
	k.open(DIR, "test")
	check(not _text(k).contains("DID NOT CLOSE"))
	k.close()
