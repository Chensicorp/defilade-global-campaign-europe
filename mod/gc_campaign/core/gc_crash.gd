extends RefCounted
## After a session that broke off: one text file the player can send, without his names in it.
## Put together from the journal of that session and the end of Defilade's own log. Nothing is sent anywhere.

const KEEP := 5
const TAIL := 60000           # bytes of the end of Defilade's log
const HEAD := 6000            # and of its beginning: graphics card, version, settings
const LATE := 3600            # seconds: a log older than this before the end of the journal belongs to another session

static func clean(text: String) -> String:
	## Without the Windows or home folder's user name, the Steam name and the Steam number.
	var steam := RegEx.create_from_string("\\[steam\\] on: (.+?) \\(7656\\d{13}\\)").search(text)
	if steam != null and steam.get_string(1).strip_edges().length() >= 3:
		text = text.replace(steam.get_string(1), "(Steam name)")
	text = RegEx.create_from_string("7656\\d{13}").sub(text, "(Steam number)", true)
	return RegEx.create_from_string("(?i)((?:\\b[a-z]:)?[\\\\/]+(?:users|home)[\\\\/]+)[^\\\\/\\r\\n\"'<>|:*?]+").sub(text, "$1(user)", true)

static func _files(dir: String) -> Array:
	return Array(DirAccess.get_files_at(dir)) if DirAccess.dir_exists_absolute(dir) else []

static func game_log(dir: String, journal: String) -> String:
	## Defilade's log of the session of this journal: it renames the last one at every start. "" when there is none.
	var best := ""
	var when := FileAccess.get_modified_time(journal) - LATE
	for f in _files(dir):
		if f.begins_with("godot") and f.ends_with(".log") and f != "godot.log":
			var at := FileAccess.get_modified_time(dir.path_join(f))
			if at >= when:
				when = at
				best = dir.path_join(f)
	return best

static func ends(path: String) -> String:
	## The beginning and the end of a long file, whole lines only.
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var size := f.get_length()
	if size <= HEAD + TAIL:
		return f.get_buffer(size).get_string_from_utf8()
	var head := f.get_buffer(HEAD)
	f.seek(size - TAIL)
	var tail := f.get_buffer(TAIL)
	return "%s\n... %d bytes left out ...\n%s" % [head.slice(0, maxi(0, head.rfind(10))).get_string_from_utf8(), size - HEAD - TAIL,
		tail.slice(tail.find(10) + 1).get_string_from_utf8()]

static func write(journal: String, logs: String, dumps: String, dir: String) -> String:
	## -> the file, or "" when there was nothing to write or no place for it
	var told := FileAccess.get_file_as_string(journal)
	if told == "":
		return ""
	DirAccess.make_dir_recursive_absolute(dir)
	var old := _files(dir).filter(func(f): return f.begins_with("report_") and f.ends_with(".txt"))
	old.sort()
	while old.size() >= KEEP:
		DirAccess.remove_absolute(dir.path_join(old.pop_front()))
	var out := "GLOBAL CAMPAIGN: EUROPE, a session that broke off\nNames of the Windows and Steam accounts were taken out. Look through it before you send it.\n"
	var fell := _files(dumps).filter(func(f): return f.ends_with(".dmp") and FileAccess.get_modified_time(dumps.path_join(f)) >= FileAccess.get_modified_time(journal) - 60)
	out += "Crash dumps of Defilade from that time: %s\n" % (", ".join(fell) if not fell.is_empty() else "none found")
	var game := game_log(logs, journal)
	out += "\n===== JOURNAL OF THE MOD: %s\n%s\n" % [journal.get_file(), told]
	out += "\n===== LOG OF DEFILADE: %s\n%s\n" % [game.get_file() if game != "" else "not found", ends(game) if game != "" else ""]
	var path := dir.path_join("report_" + journal.get_file())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return ""
	f.store_string(clean(out))
	f.close()
	return path
