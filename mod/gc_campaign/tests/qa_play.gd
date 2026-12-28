extends SceneTree
## A whole campaign clicked through by a careless player: random desks, random buttons, random orders, battles won and lost,
## the save written and read back in the middle of everything. Looks at every window on the way.
##   godot --headless --path mod/gc_campaign --script res://tests/qa_play.gd -- PLAYER LANG WxH WEEKS SEED [PATH hydra|reform|europe] [calm]
##   ... -- PLAYER LANG WxH 0 SEED [PATH] I/N    every card of the scenario (with PATH: of that campaign) with every answer, part I of N
## Reports: windows that do not fit, texts of the other language, codes and unfilled places in texts, broken figures in the world,
## weeks that do not end, saves that change the campaign. Script errors go to stderr as usual. calm: no random clicks on the desks.

const Campaign := preload("res://core/gc_campaign.gd")
const Tx := preload("res://core/gc_text.gd")
const Look := preload("res://ui/gc_style.gd")
const Losses := preload("res://tests/field_losses.gd")
const Differ := preload("res://tests/test_truth_save.gd")

var screen = null
var who := "UKR"
var lang := "ru"
var weeks := 74
var path := ""
var calm := false
var skill := 0.0
var bad := {}
var seen := {}
var verdicts := []
var rng := RandomNumberGenerator.new()
var _save := ""
var _window: SubViewport = null
var _ru := RegEx.create_from_string("[ЫыЭэЁёЪъ]|(?<!\\p{L})(и|что|из|или|если|нет|бы)(?![\\p{L}-])")
var _cyr := RegEx.create_from_string("[А-Яа-яЁё]{3,}")
var _eng := RegEx.create_from_string("(?i)(?<![\\wáéíóúñ])(the|and|with|from|was|were|weeks?|your?|of|is)(?![\\wáéíóúñ])")
var _lat := RegEx.create_from_string("\\b[A-Za-z]{4,}\\b")
var _code := RegEx.create_from_string("%[sd.+]|<null>|\\bnull\\b|\\bnan\\b|\\binf\\b|\\{[a-z_]*\\}|\\b[a-z]+_[a-z_0-9]+\\b|\\[/?(color|b)\\b|\\bNil\\b")
var _where := ""
var spent := {"turn": 0, "save": 0, "checks": 0}

func _init() -> void:
	var a := OS.get_cmdline_user_args()
	who = a[0]
	lang = a[1]
	var wh: PackedStringArray = a[2].split("x")
	weeks = int(a[3])
	rng.seed = int(a[4])
	for x in a.slice(5):
		if x in ["hydra", "reform", "europe"]:
			path = x
		elif x == "calm":
			calm = true
		elif x.is_valid_float():
			skill = float(x)
	_save = "user://qa_%s.json" % "_".join(a).replace("/", "-")
	Tx.cfg = "user://qa_%s.cfg" % "_".join(a).replace("/", "-")
	DirAccess.remove_absolute(Tx.cfg)
	Tx.lang = lang
	if Tx.BOOKS.has(lang):
		Tx.unknown = {}
	_window = SubViewport.new()
	_window.size = Vector2i(int(wh[0]), int(wh[1]))
	root.add_child(_window)
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", int(a[4]), who, "", "europe" if path == "europe" else "")
	screen = load("res://ui/gc_screen.gd").new()
	screen.data_dir = "res://data"
	screen.player = who
	screen.tactical = true
	screen.campaign = c
	screen.fight_requested.connect(_fight)
	screen.changed.connect(func():
		var t0 := Time.get_ticks_msec()
		screen.campaign.world.save_json(_save)
		spent["save"] += Time.get_ticks_msec() - t0)
	_window.add_child(screen)
	process_frame.connect(_play, CONNECT_ONE_SHOT)

func _fight(b: Dictionary) -> void:
	var c = screen.campaign
	if c.phase != c.Phase.BATTLES or not b in c.world.pending_battles:
		_note("a battle is asked for that is not waiting")
		return
	if b.has("sortie"):
		var ok := rng.randf() < 0.6
		c.submit_result(b["region"], {"outcome": "won" if ok else "lost", "men_start": {"BLUE": 100, "RED": 100}, "units_left": {}, "men_left": {"BLUE": 75 if ok else 40, "RED": 20 if ok else 70}})
	else:
		c.submit_result(b["region"], Losses.result(b, who, rng.randf() < clampf(c.sim.showdown.odds(b, who) + skill, 0.02, 0.98), rng))
	screen.changed.emit()
	screen.refresh()

func _choose(c) -> void:
	if path != "europe":
		c.sim.staff.choose(path)

func _wait(n := 2) -> void:
	for i in n:
		await process_frame

func _note(what: String) -> void:
	if not bad.has(what):
		bad[what] = "week %d" % (int(screen.campaign.world.turn) if screen.campaign != null else 0)
		print("BAD [%s] %s: %s" % [" ".join(OS.get_cmdline_user_args()), bad[what], what])

func _play() -> void:
	await _wait()
	if path != "":
		_choose(screen.campaign)
		screen.campaign.sim.outcome.aim(who)["told"] = true
		screen.refresh()
	if weeks == 0:
		await _all_cards()
		_end()
		return
	screen.open_intro()
	await _cards("start")
	var stuck := 0
	for i in weeks:
		var c = screen.campaign
		if c.phase == c.Phase.OVER:
			break
		var t: int = c.world.turn
		_where = "week %d" % t
		if t % 10 == 0:
			print("at week %d, %d s, ms a week: turn %d, save %d, checks %d" % [t, Time.get_ticks_msec() / 1000, spent["turn"] / 10, spent["save"] / 10, spent["checks"] / 10])
			spent = {"turn": 0, "save": 0, "checks": 0}
		if not calm:
			for k in 2:
				await _meddle()
		if screen.campaign.phase == screen.campaign.Phase.ORDERS:
			screen.advisor()
			var t0 := Time.get_ticks_msec()
			screen.end_turn()
			spent["turn"] += Time.get_ticks_msec() - t0
		await _cards("cards")
		for k in 6:
			if screen.campaign.phase != screen.campaign.Phase.BATTLES:
				break
			screen.open_battle()
			await _cards("battle")
			if screen.campaign.phase == screen.campaign.Phase.BATTLES and k > 2:
				screen.resolve_pending()
				await _cards("battle")
		if screen.campaign.world.turn == t and screen.campaign.phase != screen.campaign.Phase.OVER:
			stuck += 1
			if stuck > 2:
				_note("the week does not end")
				break
		else:
			stuck = 0
		var t1 := Time.get_ticks_msec()
		_world()
		_look("map")
		spent["checks"] += Time.get_ticks_msec() - t1
		if i % 7 == 3:
			await _reload()
	_end()

func _end() -> void:
	for x in ["", ".bak", ".old", ".tmp"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(_save + x))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Tx.cfg))
	var name := " ".join(OS.get_cmdline_user_args())
	var c = screen.campaign
	print("DONE [%s] turn %d, windows %s, verdicts %s, fate %s, ending %s" % [name, c.world.turn, seen.keys(), verdicts, str(c.sim.giant.fate()) if c.sim.giant.on() else "-", str(c.sim.staff.s().get("ending", "")) if c.sim.staff.on(who) else "-"])
	quit(0 if bad.is_empty() else 1)

func _reload() -> void:
	## The save as it stands is opened again: the same world, and the player goes on with it.
	var c = screen.campaign
	c.world.save_json(_save)
	var d = Campaign.new()
	if not d.load_game(_save, "auto", "res://data"):
		_note("the save does not open")
		return
	if d.player != who:
		_note("the save belongs to %s" % d.player)
	if d.phase != c.phase:
		_note("the save opens in phase %s instead of %s" % [d.phase_name(), c.phase_name()])
	for x in Differ.new()._differs(c.world.to_dict(), d.world.to_dict()).slice(0, 4):
		_note("the save differs: " + x)
	d.tactical_battles = true
	screen.set_campaign(d)
	await _cards("after loading")

# ------------------------------------------------------------------ clicks

func _live(d: Node) -> Array:
	return d.find_children("*", "Button", true, false).filter(func(b): return not b.disabled and b.is_visible_in_tree() and b.text != "✕" and not (b is OptionButton))

func _is_start(d) -> bool:
	return "_sandbox" in d

func _shut(d) -> void:
	if not is_instance_valid(d) or d.is_queued_for_deletion():
		return
	if d.has_method("_close"):
		d._close()
	else:
		d.queue_free()

func _cards(when: String) -> void:
	var same := 0
	var last = null
	for i in 90:
		await _wait(2)
		var d = screen._event_dlg
		if d == null or not is_instance_valid(d) or d.is_queued_for_deletion():
			await _wait(2)
			if screen._event_dlg == null:
				return
			continue
		_look(_name_of(d) + " (" + when + ")")
		if _is_start(d):
			_shut(d)
			continue
		same = same + 1 if d == last else 0
		last = d
		var live := _live(d)
		if same > 6 or live.is_empty():
			_shut(d)
			continue
		live[rng.randi() % live.size()].pressed.emit()
	_note("cards without end, " + when)

func _name_of(d) -> String:
	return str(d.get_script().resource_path).get_file().get_basename()

func _meddle() -> void:
	## A careless hand on the map and in one of the desks.
	var c = screen.campaign
	var w = c.world
	if c.phase != c.Phase.ORDERS:
		return
	var all: Array = w.regions.keys()
	match rng.randi() % 3:
		0:
			screen._on_region(all[rng.randi() % all.size()])
		1:
			var mine: Array = w.armies_of(who)
			if not mine.is_empty():
				var a: Dictionary = mine[rng.randi() % mine.size()]
				screen._on_army(a["id"], rng.randf() < 0.3)
				await _wait(1)
				_look("bar")
				var to: Array = w.regions[a["region"]]["neighbors"] if rng.randf() < 0.7 else all
				var goal: String = to[rng.randi() % to.size()]
				screen._on_hover(goal)
				screen.order_to(goal)
				await _wait(1)
				if screen._event_dlg != null:
					await _cards("attack")
				var acts := ["send", "stop", "split", "join", "plan"]
				screen._on_bar(acts[rng.randi() % acts.size()])
				await _cards("bar")
		2:
			var own: Array = w.regions_of(who)
			if not own.is_empty():
				screen.select(own[rng.randi() % own.size()])
	await _cards("map")
	if c.phase != c.Phase.ORDERS:
		return
	var desks := ["diplomacy", "armies", "offensive", "strike", "forces", "politics", "staff", "focus", "supply", "recruit", "build", "aid", "posture", "clear", "credits"]
	var key: String = desks[rng.randi() % desks.size()]
	var b: Button = screen._buttons[key]
	if b.disabled or not b.is_visible_in_tree():
		return
	b.pressed.emit()
	await _wait(2)
	if key == "supply" and screen._supply != null:
		_look("supply")
		for i in 4:
			if screen._supply == null:
				break
			var live := _live(screen._supply)
			if live.is_empty():
				break
			live[rng.randi() % live.size()].pressed.emit()
			await _cards("supply")
			_look("supply")
		if screen._supply != null:
			screen._supply._close()
		await _cards("supply")
		return
	for i in 7:
		var d = screen._event_dlg
		if d == null or not is_instance_valid(d) or d.is_queued_for_deletion() or _is_start(d):
			break
		_look("%s (%s)" % [_name_of(d), key])
		for s in d.find_children("*", "HSlider", true, false):
			if rng.randf() < 0.3:
				s.value = rng.randf_range(s.min_value, s.max_value)
		for o in d.find_children("*", "OptionButton", true, false):
			if rng.randf() < 0.1 and o.item_count > 0 and is_instance_valid(o):
				var n: int = rng.randi() % int(o.item_count)
				o.select(n)
				o.item_selected.emit(n)
				await _wait(1)
				break
		d = screen._event_dlg
		if d == null or not is_instance_valid(d) or d.is_queued_for_deletion():
			break
		var live := _live(d)
		if live.is_empty():
			break
		live[rng.randi() % live.size()].pressed.emit()
		await _wait(2)
	if screen._event_dlg != null and is_instance_valid(screen._event_dlg):
		_shut(screen._event_dlg)
	await _cards(key)

# ------------------------------------------------------------------ checks

func _world() -> void:
	var w = screen.campaign.world
	_numbers(w.to_dict(), "")
	for id in w.armies:
		var a: Dictionary = w.armies[id]
		if not w.regions.has(a["region"]):
			_note("an army stands nowhere: %s" % str(a["region"]))
		elif not w.factions.has(a["faction"]):
			_note("an army of nobody: %s" % a["faction"])
		if float(a["org"]) < -0.001 or float(a["org"]) > 1.001 or float(a["strength"]) < 0.0:
			_note("an army with org %.2f strength %.2f" % [a["org"], a["strength"]])
		if int(a.get("people", 0)) < 0:
			_note("an army with %s men" % a["people"])
	for id in w.regions:
		if w.regions[id]["owner"] != "" and not w.factions.has(w.regions[id]["owner"]):
			_note("a region of nobody: %s" % id)
	for f in w.factions:
		for k in ["supply", "manpower"]:
			if float(w.factions[f]["stock"][k]) < -0.5:
				_note("%s has %s %.1f" % [f, k, w.factions[f]["stock"][k]])
		for k in ["stability", "war_support"]:
			var v := float(w.factions[f].get(k, 50.0))
			if v < 0.0 or v > 100.0:
				_note("%s has %s %.1f" % [f, k, v])
	var aim: Dictionary = screen.campaign.sim.outcome.aim(who)
	var v := str(aim.get("verdict", ""))
	if v != "" and (verdicts.is_empty() or verdicts[-1].get_slice("@", 0) != v):
		verdicts.append("%s@%d" % [v, w.turn])

func _numbers(x, at: String) -> void:
	if x is float and (is_nan(x) or is_inf(x)):
		_note("broken figure at " + at)
	elif x is Dictionary:
		for k in x:
			_numbers(x[k], at + "/" + str(k))
	elif x is Array:
		for i in x.size():
			_numbers(x[i], at + "[]")

func _look(where: String) -> void:
	seen[where.get_slice(" (", 0)] = true
	var frame := Rect2(Vector2.ZERO, Vector2(_window.size)).grow(1.0)
	var top = screen._event_dlg if screen._event_dlg != null else screen
	var plate = top._plate if top != screen and "_plate" in top and top._plate != null and is_instance_valid(top._plate) else null
	if plate != null and not frame.encloses(plate.get_global_rect()):
		_note("%s: the window %s is bigger than the screen" % [where, plate.get_global_rect()])
	for x in top.find_children("*", "Control", true, false):
		if not (x is Label or x is Button or x is RichTextLabel) or not x.is_visible_in_tree():
			continue
		_words(where, x.get_parsed_text() if x is RichTextLabel else x.text)
		if x.tooltip_text != "":
			_words(where + " tooltip", x.tooltip_text)
		if (x is Button or x is Label) and x.clip_text and not (x is OptionButton):
			var f: Font = x.get_theme_font("font")
			var wide := f.get_string_size(x.text, HORIZONTAL_ALIGNMENT_LEFT, -1, x.get_theme_font_size("font_size")).x
			if wide > x.size.x + 1.0:
				_note("%s: «%s» does not fit its button (%d of %d)" % [where, x.text, wide, x.size.x])
		if plate != null and (x is Label or x is Button) and x.size.x > 0.0:
			var r: Rect2 = x.get_global_rect()
			var p: Rect2 = plate.get_global_rect().grow(2.0)
			if r.position.x < p.position.x or r.end.x > p.end.x:
				_note("%s: «%s» sticks out of the window (%d..%d of %d..%d)" % [where, x.text.left(60), r.position.x, r.end.x, p.position.x, p.end.x])

func _words(where: String, s: String) -> void:
	if s == "" or s.begins_with("http") or where.contains("credits"):
		return
	if s in ["English", "Español", "Українська", "Русский"]:          # the choice of the language on the first screen
		return
	s = s.get_slice("Photo: ", 0).get_slice("Фото: ", 0).get_slice("Foto: ", 0)          # a photographer keeps his name
	var hit := _code.search(s)
	if hit != null and not "http" in s:
		_note("%s: code in the text «%s» … %s" % [where, hit.get_string(), s.substr(maxi(0, hit.get_start() - 50), 110).replace("\n", " ")])
	if lang != "ru":
		var m := (_ru if lang == "uk" else _cyr).search(s)
		if m != null and not s in Tx.LANGS.values():
			_note("%s: Russian text … %s" % [where, s.substr(maxi(0, m.get_start() - 40), 110).replace("\n", " ")])
		if Tx.BOOKS.has(lang):
			m = _eng.search(s)
			if m != null:
				_note("%s: English text … %s" % [where, s.substr(maxi(0, m.get_start() - 40), 110).replace("\n", " ")])
			for k in Tx.unknown.keys().filter(func(k): return not k in Tx.LANGS.values()):
				_note("no %s: %s" % [lang, k])
			Tx.unknown = {}
	else:
		for m in _lat.search_all(s):
			if not m.get_string() in ["English", "Defilade", "Leopard", "Bradley", "Grad", "HIMARS", "Patriot", "Shahed", "Telegram", "Starlink", "ATACMS", "Storm", "Shadow", "Taurus", "Shift", "AIWA", "Ever", "Given", "Northern", "Rock", "Eithne", "Troll", "Nexus"]:
				_note("%s: Latin word «%s» … %s" % [where, m.get_string(), s.substr(maxi(0, m.get_start() - 40), 100).replace("\n", " ")])

# ------------------------------------------------------------------ every card

func _all_cards() -> void:
	## Every page of the scenario with every answer; for RUS also the pages of the General Staff and its ends. "I/N": this part of them.
	var part: PackedStringArray = Array(OS.get_cmdline_user_args()).filter(func(x): return "/" in x)[0].split("/")
	var n := 0
	if path in ["", "europe"]:
		for id in screen.campaign.sim.events.events.keys():
			if path == "europe" and not screen.campaign.sim.events.events[id].get("book", false):
				continue
			n += 1
			if n % int(part[1]) == int(part[0]):
				await _event_card(str(id))
		return
	var ids := []
	for id in screen.campaign.sim.staff.stories.book:
		for at in screen.campaign.sim.staff.stories.book[id]["nodes"]:
			ids.append([id, "@%s/%s" % [id, at]])
	for x in screen.campaign.sim.staff.book.get("cards", []):
		ids.append(["", x["id"]])
	for x in ids:
		n += 1
		if n % int(part[1]) == int(part[0]):
			await _staff_card(x[0], x[1])

func _fresh() -> void:
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", 3, who, "", "europe" if path == "europe" else "")
	c.tactical_battles = true
	if path != "":
		_choose(c)
	screen._event_dlg = null
	c.sim.outcome.aim(who)["told"] = true
	screen.set_campaign(c)
	await _wait(2)

var _made := 0

func _event_card(id: String) -> void:
	var opts: int = screen.campaign.sim.events.events[id].get("options", []).size()
	for i in maxi(1, opts):
		if _made % 40 == 0:
			await _fresh()
		_made += 1
		var c = screen.campaign
		var ev = c.sim.events
		var e: Dictionary = ev.events[id]
		_where = id
		c.world.player_events.clear()
		c.world.factions[who]["ai"] = false
		if e.get("radiant", false):
			ev.radiant.call_up(id, who)
			if c.world.player_events.is_empty():
				_note("%s cannot be called up" % id)
				return
			screen.open_event(id)
		elif e.get("country", null) == null or screen.EventCard.style_of(e) == "news":
			screen.open_news(id)
		else:
			var f: String = who if str(e["country"]) in ["ANY", ""] else str(e["country"])
			var reg: String = ev._region(e)
			if reg in ["RANDOM", "RANDOM_PORT", "CAPITAL"]:
				reg = str(c.world.factions[f]["capital"])
			c.world.player_events.append({"id": id, "turn": c.world.turn, "country": f, "region": reg})
			screen.open_event(id)
		await _wait(3)
		var d = screen._event_dlg
		if d == null:
			_note("%s does not open" % id)
			continue
		_fits(id, d)
		_look("event " + id)
		var news: bool = d.news
		if news:
			_shut(d)
		else:
			var live := _live(d)
			if i >= live.size():
				_note("%s has no button for the answer %d" % [id, i])
				_shut(d)
			else:
				live[i].pressed.emit()
				await _wait(3)
				_look("event %s after %d" % [id, i])
				_shut(d)
		await _wait(2)
		screen._event_dlg = null
		_world_dirty()
		if news:
			return

func _fits(id: String, d) -> void:
	## The picture is there and the first answer is on the screen without scrolling.
	var e: Dictionary = d.ev.events.get(id, {}) if "ev" in d else {}
	var img := str(d.ev.card(id).get("image", "")) if not e.is_empty() else ""
	if not e.is_empty() and (img == "" or not FileAccess.file_exists(d.ev.folder().path_join("images/%s.jpg" % img))):
		_note("%s has no picture «%s»" % [id, img])
	var live := _live(d)
	if live.is_empty():
		_note("%s has no live button" % id)
	elif live[-1].get_global_rect().end.y > _window.size.y:
		_note("%s: the last answer lies %d px under the screen" % [id, live[-1].get_global_rect().end.y - _window.size.y])

func _world_dirty() -> void:
	_numbers(screen.campaign.world.to_dict()["factions"], "/factions")

func _staff_card(story: String, id: String) -> void:
	var i := 0
	while i < 9:
		if _made % 40 == 0:
			await _fresh()
		_made += 1
		_where = id
		var S = screen.campaign.sim.staff
		var st: Dictionary = S.s()
		st["cash"] = 9000.0
		st["ending"] = ""
		var hero := ""
		if story != "":
			S.stories.tales().erase(story)
			S.stories.start(story)
			S.stories.tales()[story]["node"] = id.get_slice("/", 1)
			S.stories.tales()[story]["town"] = "ukr_kharkiv"
			hero = str(S.stories.book[story].get("hero", ""))
		else:
			hero = "staff_1"
		st["ask"] = {"kind": "card", "card": id, "who": hero}
		var n: int = S.card(id)["options"].size()
		if n == 0:
			_note("%s has no answers" % id)
			return
		screen._staff_window().open_ask()
		await _wait(3)
		var d = screen._event_dlg
		if i == 0:
			var live := _live(d)
			if live.is_empty():
				_note("%s has no live button" % id)
			_look("staff " + id)
		var live2 := _live(d)
		if i < live2.size():
			live2[i].pressed.emit()
			await _wait(3)
			_look("staff %s after %d" % [id, i])
		_shut(d)
		await _wait(2)
		screen._event_dlg = null
		i += 1
		if i >= n:
			return
