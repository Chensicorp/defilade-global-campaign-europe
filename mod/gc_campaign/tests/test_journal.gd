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

func test_a_crash_while_the_field_is_built_leaves_its_step() -> void:
	_clean()
	var j = Journal.new()
	j.open(DIR, "test")
	print("before the battle")
	j.step("Defilade builds the field")
	j.listen(true)
	print("[town] 4 of 4 blocks raised")
	print("C:\\Users\\Somebody Else\\AppData")
	j.listen(false)
	print("after the battle")
	check(j.check(true, "all is well") and not j.check(false, "the pack is there"), "a check gives back what it was told")
	var t := _text(j)
	check(t.find("> Defilade builds") > 0 and t.find("> Defilade builds") < t.find("| [town] 4 of 4"), "the step, then what Defilade said: " + t)
	check(not t.contains("before the battle") and not t.contains("after the battle"), "only while it loads")
	check(not t.contains("Somebody"), "no user name")
	check(t.contains("CHECK FAILED: the pack is there") and not t.contains("all is well"), "only a failed check is written")
	j.listen(true)
	for i in Journal.HEARD + 50:
		j.hear("line")
	eq(_text(j).count("| line"), Journal.HEARD, "a talkative game does not fill the disk")
	j.close()

func test_the_surroundings_are_written() -> void:
	_clean()
	var j = Journal.new()
	j.open(DIR, "test")
	var s := GDScript.new()
	s.source_code = "extends RefCounted\nconst SE_VERSION := \"1.3.2\"\nvar mods := {\"gore\": {\"manifest\": {\"version\": \"2.0\"}, \"status\": \"loaded\"}, \"odd\": 5}\n"
	s.reload()
	j.surroundings("v0.1.280", s.new())
	j.surroundings("", null)
	var t := _text(j)
	check(t.contains("Defilade v0.1.280, DefiladeSE 1.3.2") and t.contains("mod gore 2.0: loaded") and t.contains("mod odd ?: ?") and t.contains("MB free"), t)
	j.close()
	FileAccess.open(DIR + "/g.log", FileAccess.WRITE).store_string("x\n[version] v0.1.280  build 28 Dec\ny")
	eq(Journal.game_version(DIR + "/g.log"), "v0.1.280  build 28 Dec")
	eq(Journal.game_version(DIR + "/none.log"), "")

func test_one_file_without_names_after_a_crash() -> void:
	const Crash := preload("res://core/gc_crash.gd")
	_clean()
	var out := DIR + "/crash"
	DirAccess.make_dir_recursive_absolute(out)
	for f in DirAccess.get_files_at(out):
		DirAccess.remove_absolute(out.path_join(f))
	for i in 7:
		FileAccess.open(out + "/report_2020-01-0%d.txt" % (i + 1), FileAccess.WRITE).store_string("old")
	var j = Journal.new()
	j.open(DIR, "test")
	j.step("the last step")
	var path: String = j.path
	OS.remove_logger(j._errors)          # the process is gone, nobody closes the journal
	j._file = null
	FileAccess.open(DIR + "/godot.log", FileAccess.WRITE).store_string("the running game")
	FileAccess.open(DIR + "/godot2026-12-28.log", FileAccess.WRITE).store_string("START\n[steam] on: Big Joe (76561198000000001), app 5246700\n" + "filler line\n".repeat(9000)
		+ "ERROR at C:\\Users\\Joe Smith\\AppData\\Roaming\\x and C:/Users/Joe Smith/y\nBig Joe left\nTHE END")
	FileAccess.open(DIR + "/a.dmp", FileAccess.WRITE).store_string("d")
	var file: String = Crash.write(path, DIR, DIR, out)
	var t := FileAccess.get_file_as_string(file)
	check(t.contains("the last step") and t.contains("START") and t.contains("THE END") and t.contains("bytes left out") and t.contains("a.dmp"), "both logs are in it")
	check(not t.contains("the running game"), "the log of the game that runs now is another session")
	check(not t.contains("Joe") and not t.contains("7656119") and t.contains("C:\\Users\\(user)\\AppData") and t.contains("C:/Users/(user)/y"), "no names")
	eq(DirAccess.get_files_at(out).size(), Crash.KEEP)
	eq(Crash.write(DIR + "/none.txt", DIR, DIR, out), "", "no journal, no file")
	check(not FileAccess.get_file_as_string(Crash.write(path, DIR + "/nowhere", DIR + "/nowhere", out)).is_empty(), "no folder of Defilade: the journal alone")

func test_the_note_shows_the_file_until_it_is_closed() -> void:
	const Note := preload("res://ui/gc_crash_note.gd")
	var was: Callable = Note.show_file
	var shown := []
	Note.show_file = func(p): shown.append(p)
	var n = Note.new()
	n.sync(true)
	check(not n.visible, "nothing broke off")
	n.report = "user://x.txt"
	n.sync(false)
	check(not n.visible, "the corner is taken")
	n.sync(true)
	check(n.visible and shown.is_empty(), "shown, nothing opened by itself")
	n._go.pressed.emit()
	eq(shown, ["user://x.txt"])
	check(n.visible, "it stays until it is closed")
	n._off.pressed.emit()
	n.sync(true)
	check(not n.visible, "closed")
	n.free()
	Note.show_file = was

func test_every_way_into_a_battle_is_marked() -> void:
	var src := FileAccess.get_file_as_string("res://main.gd")
	var go := src.get_slice("func _begin_battle", 1).get_slice("\nfunc ", 0)
	check(go.find("listen(true)") < go.find("\"_start_match\"") and go.find("listen(true)") > 0, "it listens before Defilade takes the match")
	check(src.count("listen(false)") == 2, "and stops when the battle runs, or when it never came")
