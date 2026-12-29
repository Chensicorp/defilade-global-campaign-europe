extends RefCounted
## The journal of one session: a plain text file in user://gc_campaign/journal/, written line by line, so that it survives a crash.
## Nothing is sent anywhere. The last KEEP sessions stay.

const KEEP := 30
const STALL := 4.0        # seconds without a tick: the player saw the game stand still
const EVERY := 30.0       # game seconds between two lines about a battle
const CLOSED := "session closed"
const HEARD := 400        # lines of Defilade itself for one battle that is being loaded
const Crash := preload("gc_crash.gd")

class Errors extends Logger:
	## Errors of the engine and of all scripts, the game's own included. Called from any thread.
	var journal: WeakRef
	func _log_message(message: String, _error: bool) -> void:
		var j = journal.get_ref()
		if j != null:
			j.hear(message)
	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor: bool, type: int, traces: Array[ScriptBacktrace]) -> void:
		var j = journal.get_ref()
		if j == null or type == ERROR_TYPE_WARNING:
			return
		var where := "%s:%d %s" % [file, line, function]
		var trace := ""
		for t in traces:
			if t.get_frame_count() > 0:
				trace = "%s:%d %s" % [t.get_frame_file(0), t.get_frame_line(0), t.get_frame_function(0)]
				break
		j.error(where, rationale if rationale != "" else code, trace)

var path := ""
var _file: FileAccess = null
var _lock := Mutex.new()
var _seen := {}            # error -> how many times
var _errors: Errors = null
var _tick_ms := 0
var _week := ""
var _log_at := 0
var _battle_t := -1.0
var _heard := -1           # lines of Defilade written since the battle began to load; -1 = not listening
var broken := ""           # the journal of the last session, if that broke off

func open(dir: String, build: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	var old := Array(DirAccess.get_files_at(dir)).filter(func(f): return f.ends_with(".txt"))
	old.sort()
	var last := FileAccess.get_file_as_string(dir.path_join(old[-1])) if not old.is_empty() else CLOSED
	while old.size() >= KEEP:
		DirAccess.remove_absolute(dir.path_join(old.pop_front()))
	path = dir.path_join(Time.get_datetime_string_from_system().replace(":", "-") + ".txt")
	_file = FileAccess.open(path, FileAccess.WRITE)
	line("session: %s, %s, %s, memory %d MB" % [build, OS.get_name(), RenderingServer.get_video_adapter_name(), int(OS.get_memory_info().get("physical", 0)) / 1048576])
	if not last.contains(CLOSED):
		broken = dir.path_join(old[-1])
		line("THE LAST SESSION DID NOT CLOSE NORMALLY: %s" % old[-1])
	_errors = Errors.new()
	_errors.journal = weakref(self)
	OS.add_logger(_errors)

func close() -> void:
	if _errors != null:
		OS.remove_logger(_errors)
		_errors = null
	if _file != null:
		for e in _seen:
			if _seen[e] > 1:
				line("error seen %d times: %s" % [_seen[e], e])
		line(CLOSED)
		_file.close()
		_file = null

func line(text: String) -> void:
	_lock.lock()
	if _file != null:
		_file.store_line("%s  %s" % [Time.get_time_string_from_system(), text])
		_file.flush()
	_lock.unlock()

func error(where: String, what: String, trace := "") -> void:
	## The same error comes every frame: it is written once and counted.
	var key := where + " | " + what
	_lock.lock()
	_seen[key] = int(_seen.get(key, 0)) + 1
	var first: bool = _seen[key] == 1 and _seen.size() <= 300
	_lock.unlock()
	if first:
		line("ERROR %s%s" % [key, " | from " + trace if trace != "" else ""])

func step(what: String) -> void:
	## Written before the step is taken: after a crash the last line says what was being done.
	line("   > " + what)

func check(ok: bool, what: String) -> bool:
	## The release build of Defilade does not report errors of scripts, so every step looks at its own result.
	if not ok:
		line("   CHECK FAILED: " + what)
	return ok

func listen(on: bool) -> void:
	## While a battle loads, no tick of ours comes for half a minute: Defilade's own messages show how far it got.
	_lock.lock()
	_heard = 0 if on else -1
	_lock.unlock()

func hear(message: String) -> void:
	## Called from any thread.
	_lock.lock()
	for one in message.split("\n", false):
		if _heard >= 0 and _heard < HEARD and one.strip_edges() != "":
			_heard += 1
			line("   | " + Crash.clean(one.strip_edges()).left(180))
	_lock.unlock()

static func memory() -> String:
	var m := OS.get_memory_info()
	return "memory: %d MB free, %d MB with the page file" % [int(m.get("free", 0)) / 1048576, int(m.get("available", 0)) / 1048576]

func surroundings(game_version: String, se: Object) -> void:
	## Once, when all mods are loaded: what a report of a player usually leaves out.
	line("Defilade %s, DefiladeSE %s, %s, %s, %d threads, %s" % [game_version if game_version != "" else "of an unknown version", _se_version(se), RenderingServer.get_current_rendering_driver_name(),
		OS.get_processor_name(), OS.get_processor_count(), memory()])
	var mods = se.get("mods") if se != null else null
	if mods is Dictionary:
		for id in mods:
			var m: Dictionary = mods[id] if mods[id] is Dictionary else {}
			var about: Dictionary = m.get("manifest", {}) if m.get("manifest") is Dictionary else {}
			line("   mod %s %s: %s" % [id, about.get("version", "?"), m.get("status", "?")])

static func _se_version(se: Object) -> String:
	var s = se.get_script() if se != null else null
	return str(s.get_script_constant_map().get("SE_VERSION", "?")) if s is Script else "?"

static func game_version(log_path: String) -> String:
	## From the log of the running game: "[version] v0.1.277  build 26 Dec 12:20"
	var f := FileAccess.open(log_path, FileAccess.READ)
	if f == null:
		return ""
	var m := RegEx.create_from_string("\\[version\\] ([^\\r\\n]+)").search(f.get_buffer(mini(f.get_length(), 40000)).get_string_from_utf8())
	return m.get_string(1).strip_edges() if m != null else ""

func tick(now_ms: int, phase: String) -> void:
	if _tick_ms > 0 and now_ms - _tick_ms > STALL * 1000.0:
		line(("   the field was built in %.0f s" % ((now_ms - _tick_ms) / 1000.0)) if phase == "loading" else "STALL: no answer for %.1f s (%s)" % [(now_ms - _tick_ms) / 1000.0, phase])
	_tick_ms = now_ms

func week(campaign, lang: String) -> void:
	## One block for every new week, every other country and every other campaign.
	var w = campaign.world
	var key := "%s|%d|%d|%s|%s" % [campaign.player, w.seed, w.turn, w.difficulty, lang]
	if key == _week:
		return
	if not key.begins_with("%s|%d|" % [campaign.player, w.seed]) or not _week.begins_with("%s|%d|" % [campaign.player, w.seed]):
		_log_at = maxi(0, w.log.size() - 30)      # a loaded campaign: only what has just happened
	_week = key
	var f: Dictionary = w.factions.get(campaign.player, {})
	line("WEEK %d: %s, %s, language %s, regions %d, stock %s, battles waiting %d" % [w.turn, campaign.player, str(w.difficulty) if str(w.difficulty) != "" else "no difficulty", lang,
		w.regions.values().filter(func(r): return r["owner"] == campaign.player).size(), JSON.stringify(f.get("stock", {})), w.pending_battles.size()])
	_log_at = mini(_log_at, w.log.size())
	for e in w.log.slice(_log_at):
		if campaign.player in [e.get("faction", ""), e.get("target", ""), e.get("attacker", ""), e.get("defender", "")]:
			line("   %s: %s" % [e.get("kind", "?"), e.get("text", "")])
	_log_at = w.log.size()

func battle_start(order: Dictionary) -> void:
	_battle_t = -1.0
	line("BATTLE %s: %s at %s, plan %s, weather %s" % [order.get("name"), order.get("type", "hold"), order.get("place", order.get("region", "?")),
		order.get("field", {}).get("plan", "none"), order.get("field", {}).get("weather", "?")])
	line("   sent: %s" % JSON.stringify(order.get("force", {})))

func battle_tick(raw: Dictionary, men: Array, panels) -> void:
	var t := float(raw["t"])
	if not raw["started"] or _battle_t >= 0.0 and t - _battle_t < EVERY:
		return
	_battle_t = t
	var hulls := [0, 0]
	for u in raw["units"]:
		hulls[clampi(int(u["side"]), 0, 1)] += int(u["hulls"])
	line("   %d s: ours %d men %d machines, theirs %d men %d machines, %s, panels %s, %d fps, %s" % [int(t), men[0], hulls[0], men[1], hulls[1],
		", ".join(raw["objectives"].map(func(o): return "%s %s" % [o["name"], o["state"]])), panels, int(Engine.get_frames_per_second()), memory()])

func battle_end(result: Dictionary) -> void:
	line("BATTLE OVER: %s (%s) after %d s, men %s of %s" % [result.get("outcome", "settled by the commanders"), result.get("why", ""), int(result.get("seconds", 0)),
		JSON.stringify(result.get("men_left", {})), JSON.stringify(result.get("men_start", {}))])
