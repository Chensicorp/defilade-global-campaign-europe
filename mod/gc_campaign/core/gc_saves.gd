extends RefCounted
## The campaigns on disk, any number of them side by side, each in a folder of its own under `root`:
##   auto.json        where the campaign stands now, written after every change; the one before it stays next to it (.bak)
##   week_0012.json   where it stood when an earlier week ended; the last KEPT_WEEKS of them stay
##   save_<time>.json a save the player has made himself, with or without a name
## A file is written aside and then put in place: a game that dies while saving costs a week, not the campaign.
## The first line of a file is its card (what is in it), so that the list does not have to read whole campaigns; it is made from the campaign at that moment.
## `note`: what the player has to be told about his save, "" when all is well; the screen shows it once and clears it.

const Words := preload("gc_staff_words.gd")
const KEPT_WEEKS := 5
const AUTO := "auto.json"
const HEAD := "{\"card\": "

static var note := ""
static var root := "user://gc_campaign/saves"

# ------------------------------------------------------------------ one file

static func write(path: String, d: Dictionary, title := "") -> bool:
	## The order of the keys and every digit are kept: the week after a loaded save is the week it would have been.
	var f := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(HEAD + JSON.stringify(_card(d, title, int(Time.get_unix_time_from_system()))) + ",\n" + JSON.stringify(d, "", false, true).substr(1))
	f.close()
	if FileAccess.get_file_as_bytes(path + ".tmp").is_empty():
		return false
	if FileAccess.file_exists(path):
		DirAccess.copy_absolute(_abs(path), _abs(path + ".bak"))
	return DirAccess.rename_absolute(_abs(path + ".tmp"), _abs(path)) == OK

static func read(path: String, version: int) -> Dictionary:
	## The save, or the one before it when the last is damaged; {} when neither can be played. The files stay as they are.
	note = ""
	var d := _parse(path)
	if good(d, version):
		return d
	var newer: bool = int(d.get("version", 0)) > version
	var b := _parse(path + ".bak")
	if not newer and good(b, version):
		note = Words.pick("Последнее сохранение повреждено, кампания продолжается с предыдущего. Потеряно не больше одного хода.",
			"The last save is damaged, the campaign goes on from the one before it. No more than one turn is lost.")
		return b
	note = (Words.pick("Сохранение сделано в более новой версии мода и здесь не открывается. Обновите мод или выберите другое.", "The save was made with a newer version of the mod and cannot be opened here. Update the mod or choose another save.") if newer
		else Words.pick("Эта кампания шла на другой карте, здесь её не продолжить.", "That campaign was played on another map and cannot go on here.") if int(d.get("version", 0)) in range(1, version)
		else Words.pick("Сохранение не открылось: файл повреждён.", "The save could not be opened: the file is damaged.")) \
		+ " " + Words.pick("Файл не удалён, он лежит здесь: %s", "The file is not deleted, it lies here: %s") % _abs(path)
	return {}

static func good(d: Dictionary, version: int) -> bool:
	return int(d.get("version", 0)) == version and d.get("regions") is Dictionary and d.get("factions") is Dictionary and d.get("armies") is Dictionary \
		and d.get("units") is Dictionary and not d["regions"].is_empty() and d.has("turn") and d.has("month") and d.has("seed") and d.has("rng_state") and d.has("next_army")

static func card(path: String) -> Dictionary:
	## What is in a file: {title, player, book, turn, month, year, saved}; {} when it cannot be read.
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var line := f.get_line()
	f.close()
	if line.begins_with(HEAD):
		var j := JSON.new()
		return j.data if j.parse(line.trim_prefix(HEAD).trim_suffix(",")) == OK and j.data is Dictionary else {}
	var d := _parse(path)          # a save of the versions before: no card, the whole of it is read
	return _card(d, "", FileAccess.get_modified_time(path)) if d.get("factions") is Dictionary and d.has("turn") else {}

static func _card(d: Dictionary, title: String, saved: int) -> Dictionary:
	var who := player_of(d["factions"])
	var book: String = "power" if not d.get("power", {}).is_empty() else "europe" if d["factions"].get(who, {}).has("europe") else {"UKR": "home", "RUS": "staff"}.get(who, "")
	return {"title": title, "player": who, "book": book, "turn": d["turn"], "month": d.get("month", 1), "year": d.get("year", 2026), "saved": saved}

static func player_of(factions: Dictionary) -> String:
	## The country the player runs in a save: the one the AI does not control.
	var ids: Array = factions.keys()
	ids.sort()
	for f in ids:
		if not factions[f].get("ai", true):
			return f
	return ""

# ------------------------------------------------------------------ the campaigns

static func keep(c) -> bool:
	## The campaign as it stands now. A new one gets its folder here; when it has moved to another week, the one it leaves stays as a save of its own.
	if c.slot == "":
		c.slot = _free("%s_%s" % [Time.get_datetime_string_from_system().replace(":", "").replace("-", "").replace("T", "_"), c.player], "")
	var dir := root.path_join(c.slot)
	DirAccess.make_dir_recursive_absolute(_abs(dir))
	var now := dir.path_join(AUTO)
	var was := int(card(now).get("turn", c.world.turn))
	if was != int(c.world.turn):
		DirAccess.copy_absolute(_abs(now), _abs(dir.path_join("week_%04d.json" % was)))
		for old in _files(dir).filter(func(s): return s["kind"] == "week").slice(KEPT_WEEKS):
			drop(old["path"])
	return c.world.save_json(now)

static func keep_as(c, title: String) -> bool:
	## A save of the player's own, which nothing writes over.
	if not keep(c):
		return false
	return c.world.save_json(root.path_join(c.slot).path_join(_free("save_%d" % int(Time.get_unix_time_from_system()), ".json", c.slot)), title.strip_edges())

static func open(c, path: String, data_root: String) -> bool:
	## Loads a save into the campaign, which goes on in the folder the save lies in.
	if not c.load_game(path, "auto", data_root) or c.player == "":
		return false
	c.slot = path.get_base_dir().get_file()
	return true

static func games() -> Array:
	## [{slot, saves: [card + {path, kind: auto | save | week}]}]: the campaign played last stands first; in each the present state stands first, then the newest save.
	var out := []
	for slot in DirAccess.get_directories_at(root) if DirAccess.dir_exists_absolute(_abs(root)) else PackedStringArray():
		var saves := _files(root.path_join(slot))
		if not saves.is_empty():
			out.append({"slot": slot, "saves": saves})
	out.sort_custom(func(a, b): return a["saves"][0]["saved"] > b["saves"][0]["saved"] if a["saves"][0]["saved"] != b["saves"][0]["saved"] else a["slot"] > b["slot"])
	return out

static func last() -> String:
	## The campaign played last, "" when there is none.
	var g := games()
	return g[0]["saves"][0]["path"] if not g.is_empty() else ""

static func drop(path: String) -> void:
	for p in [path, path + ".bak"]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(_abs(p))

static func drop_game(slot: String) -> void:
	## The whole campaign with all its saves.
	if slot == "" or slot != slot.get_file():
		return
	for s in _files(root.path_join(slot)):
		drop(s["path"])
	DirAccess.remove_absolute(_abs(root.path_join(slot)))

static func take_over(path: String, started := true) -> void:
	## The one save of the versions before becomes a campaign of the list. started: false = nobody has chosen a country yet, then the first week in it was made by the mod itself.
	if not FileAccess.file_exists(path):
		return
	var c := card(path)
	if not started and int(c.get("turn", 0)) == 1:
		drop(path)
		return
	var dir := root.path_join(_free("first_%s" % c.get("player", ""), ""))
	DirAccess.make_dir_recursive_absolute(_abs(dir))
	for x in [".bak", ""]:
		if FileAccess.file_exists(path + x):
			DirAccess.rename_absolute(_abs(path + x), _abs(dir.path_join(AUTO + x)))

static func _files(dir: String) -> Array:
	var out := []
	for f in DirAccess.get_files_at(dir):
		if not f.ends_with(".json"):
			continue
		var c := card(dir.path_join(f))
		if c.is_empty():
			c = {"broken": true, "title": "", "player": "", "book": "", "turn": 0, "month": 1, "year": 2027, "saved": FileAccess.get_modified_time(dir.path_join(f))}
		c["path"] = dir.path_join(f)
		c["kind"] = "auto" if f == AUTO else f.get_slice("_", 0)
		out.append(c)
	out.sort_custom(func(a, b):
		if (a["kind"] == "auto") != (b["kind"] == "auto"):
			return a["kind"] == "auto"
		return a["saved"] > b["saved"] if a["saved"] != b["saved"] else a["turn"] > b["turn"])
	return out

static func _free(name: String, ext: String, inside := "") -> String:
	## A name nobody has: two saves of one second.
	var dir := root.path_join(inside)
	var n := name + ext
	var i := 2
	while FileAccess.file_exists(dir.path_join(n)) or DirAccess.dir_exists_absolute(_abs(dir.path_join(n))):
		n = "%s_%d%s" % [name, i, ext]
		i += 1
	return n

static func _parse(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var j := JSON.new()           # quiet: a damaged file is expected here, JSON.parse_string would print an error
	if j.parse(FileAccess.get_file_as_string(path)) != OK or not (j.data is Dictionary):
		return {}
	return j.data

static func _abs(path: String) -> String:
	return ProjectSettings.globalize_path(path)
